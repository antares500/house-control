import Foundation

/// Un servidor Home Assistant en la red local (o donde sea alcanzable), por su API REST con
/// un token de acceso de larga duración. Las luces e interruptores se vuelven lámparas, las
/// entidades `climate` se vuelven aires acondicionados y los sensores de temperatura pueden
/// hacer de lectura de habitación de un aire, las entidades `camera` muestran sus fotos y su
/// emisión en directo (HLS), las entidades `vacuum` son aspiradoras robot, las entidades
/// `media_player` (salvo altavoces) son televisores, con las teclas de navegación de la
/// entidad `remote` del mismo dispositivo donde la hay. Una suscripción WebSocket avisa al concentrador en el momento en que algo cambia.
@MainActor
public final class HomeAssistantService: DeviceService, CameraSource {
    public let id = "homeassistant"
    public let title = "Home Assistant"
    public var onChange: (() -> Void)?

    struct Config: Codable {
        var url: String
        var token: String
        var name: String?
        var version: String?
    }

    private let vault: SecretStore
    private var config: Config?
    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var socketRetry: Task<Void, Never>?
    /// Los nombres propios de cada entidad climate para las velocidades de ventilador y modos del panel, de la última lectura.
    /// Para una aspiradora, `fanNames` guarda sus nombres para las potencias de aspiración del panel.
    private var fanNames: [String: [String: String]] = [:]
    private var modeNames: [String: [String: String]] = [:]
    /// Las entidades enlazadas en el plano: solo sus cambios merecen una lectura.
    private var watched: Set<String> = []
    /// Lo que una entidad vacuum no dice de sí misma: las demás entidades de su dispositivo
    /// (batería, área limpiada, cargando…) y las habitaciones a las que se la puede mandar. Ambas
    /// cambian rara vez y cuestan peticiones extra, así que se vuelven a buscar solo cada pocos minutos.
    private struct VacuumExtras {
        var related: [String]
        var rooms: [[String: String]]
        var fetched: Date
    }
    private var vacuumExtras: [String: VacuumExtras] = [:]
    /// Lo que el media player de un televisor no dice de sí mismo: la entidad remote de su
    /// dispositivo y las integraciones tras ambas (ver `TVLinks`), buscado otra vez solo cada pocos minutos.
    private var tvLinks: [String: TVLinks] = [:]
    /// El `supported_features` y `source_list` de cada media player de la última lectura.
    private var tvFeatureBits: [String: Int] = [:]
    private var tvSources: [String: [String]] = [:]
    private var changePending = false

    public init(vault: SecretStore) {
        self.vault = vault
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        session = URLSession(configuration: configuration)
        config = vault.read().flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
        if config != nil { listen() }
    }

    public var isConnected: Bool { config != nil }

    public var info: [String: Any] {
        guard let config else { return ["connected": false] }
        return ["connected": true, "url": config.url, "name": config.name ?? "Home Assistant", "version": config.version ?? ""]
    }

    /// Para el iPhone: el Mac comparte su conexión por la sincronización emparejada y cifrada.
    public var shareable: [String: Any]? {
        guard let config else { return nil }
        return ["url": config.url, "token": config.token, "name": config.name ?? "", "version": config.version ?? ""]
    }

    // MARK: - Conectar

    /// Comprueba la dirección y el token, después los guarda.
    public func connect(url raw: String, token: String) async throws {
        let url = try Self.normalize(raw)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw ServiceFailure("Pega un token de acceso de larga duración (tu perfil en Home Assistant → Seguridad).") }
        var candidate = Config(url: url, token: token)
        let about = try await request("GET", "/api/config", config: candidate) as? [String: Any] ?? [:]
        candidate.name = about["location_name"] as? String
        candidate.version = about["version"] as? String
        config = candidate
        vault.write(try? JSONEncoder().encode(candidate))
        listen()
    }

    /// Toma una conexión compartida por el Mac; nil la quita.
    public func adopt(_ shared: [String: Any]?) {
        guard let shared, let url = shared["url"] as? String, let token = shared["token"] as? String else {
            if config != nil { disconnect() }
            return
        }
        let name = (shared["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        guard config?.url != url || config?.token != token || config?.name != name else { return }
        config = Config(url: url, token: token, name: name, version: shared["version"] as? String)
        vault.write(try? JSONEncoder().encode(config))
        listen()
    }

    public func watch(_ ids: Set<String>) { watched = ids }

    public func disconnect() {
        config = nil
        vault.write(nil)
        socketRetry?.cancel()
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        vacuumExtras = [:]
        tvLinks = [:]
    }

    /// "homeassistant.local:8123" → "http://homeassistant.local:8123".
    static func normalize(_ raw: String) throws -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { throw ServiceFailure("Introduce la dirección de tu Home Assistant, por ejemplo http://homeassistant.local:8123") }
        if !s.contains("://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), url.host != nil, ["http", "https"].contains(url.scheme ?? "") else {
            throw ServiceFailure("«\(raw)» no es una dirección web")
        }
        if url.port == nil, url.scheme == "http", (url.host ?? "").hasSuffix(".local") || url.host == "homeassistant" {
            s += ":8123" // el puerto por defecto de Home Assistant, que la gente omite
        }
        return s
    }

    // MARK: - Dispositivos

    public func devices() async throws -> [ServiceDevice] {
        let states = try await request("GET", "/api/states") as? [[String: Any]] ?? []
        let areas = (try? await areaNames(for: states.compactMap { $0["entity_id"] as? String })) ?? [:]
        return states.compactMap { state in
            guard var device = Self.device(from: state) else { return nil }
            device.room = areas[device.id]
            return device
        }.sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) }
    }

    /// El área de cada entidad, en una petición de plantilla (la API REST no tiene endpoint de áreas).
    private func areaNames(for ids: [String]) async throws -> [String: String] {
        let template = "{% for e in states %}{{ e.entity_id }}\t{{ area_name(e.entity_id) or '' }}\n{% endfor %}"
        guard let text = try await request("POST", "/api/template", body: ["template": template], raw: true) as? String else { return [:] }
        var out: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            if parts.count == 2, !parts[1].isEmpty, parts[1] != "None" { out[parts[0]] = parts[1] }
        }
        return out
    }

    public func read(_ ids: Set<String>) async throws -> [String: DeviceReading] {
        guard !ids.isEmpty else { return [:] }
        let states = try await request("GET", "/api/states") as? [[String: Any]] ?? []
        await refreshVacuumExtras(states.filter { ($0["entity_id"] as? String).map { $0.hasPrefix("vacuum.") && ids.contains($0) } ?? false })
        await refreshTVLinks(ids.filter { $0.hasPrefix("media_player.") }, known: Set(states.compactMap { $0["entity_id"] as? String }))
        let byId = Dictionary(states.compactMap { s in (s["entity_id"] as? String).map { ($0, s) } }) { a, _ in a }
        var out: [String: DeviceReading] = [:]
        for state in states {
            guard let id = state["entity_id"] as? String, ids.contains(id) else { continue }
            let attributes = state["attributes"] as? [String: Any] ?? [:]
            if id.hasPrefix("climate.") {
                fanNames[id] = FanNames.table(attributes["fan_modes"] as? [String] ?? [])
                modeNames[id] = Self.modeTable(attributes["hvac_modes"] as? [String] ?? [])
            }
            if id.hasPrefix("vacuum.") {
                fanNames[id] = VacuumVocabulary.fanTable(attributes["fan_speed_list"] as? [String] ?? [])
                let extras = vacuumExtras[id]
                out[id] = Self.reading(from: state, related: extras?.related.compactMap { byId[$0] } ?? [], rooms: extras?.rooms ?? [])
                continue
            }
            if id.hasPrefix("media_player.") {
                tvFeatureBits[id] = (attributes["supported_features"] as? NSNumber)?.intValue ?? 0
                tvSources[id] = attributes["source_list"] as? [String] ?? []
                out[id] = Self.reading(from: state, tv: tvLinks[id] ?? TVLinks())
                continue
            }
            out[id] = Self.reading(from: state)
        }
        return out
    }

    /// Busca, para los estados vacuum dados, las entidades del mismo dispositivo y las
    /// habitaciones (áreas de `vacuum.clean_area`) donde eso tiene más de unos minutos.
    private func refreshVacuumExtras(_ states: [[String: Any]]) async {
        let due = states.filter { state in
            guard let id = state["entity_id"] as? String else { return false }
            return (vacuumExtras[id]?.fetched.timeIntervalSinceNow ?? -.infinity) < -600
        }
        guard !due.isEmpty else { return }
        let ids = due.compactMap { $0["entity_id"] as? String }
        let related = (try? await relatedEntities(of: ids)) ?? [:]
        for state in due {
            guard let id = state["entity_id"] as? String else { continue }
            let attributes = state["attributes"] as? [String: Any] ?? [:]
            let features = (attributes["supported_features"] as? NSNumber)?.intValue ?? 0
            var rooms: [[String: String]] = []
            if features & Self.cleanArea != 0 {
                rooms = (try? await vacuumRooms(id)) ?? vacuumExtras[id]?.rooms ?? []
            }
            vacuumExtras[id] = VacuumExtras(related: related[id] ?? vacuumExtras[id]?.related ?? [],
                                            rooms: rooms, fetched: Date())
        }
    }

    /// Los sensores y sensores binarios del mismo dispositivo que cada entidad, en una petición
    /// de plantilla. En Home Assistant actual la batería de una aspiradora es un sensor así, no un
    /// atributo; integraciones como Roborock añaden el área y el tiempo limpiados del mismo modo.
    private func relatedEntities(of ids: [String]) async throws -> [String: [String]] {
        let safe = ids.filter { $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." } }
        guard !safe.isEmpty else { return [:] }
        let list = safe.map { "'\($0)'" }.joined(separator: ",")
        let template = "{% for v in [\(list)] %}{% set d = device_id(v) %}{{ v }}\t"
            + "{{ (device_entities(d) | select('match', '(binary_)?sensor[.]') | join(',')) if d else '' }}\n{% endfor %}"
        guard let text = try await request("POST", "/api/template", body: ["template": template], raw: true) as? String else { return [:] }
        var out: [String: [String]] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            if parts.count == 2 { out[parts[0]] = parts[1].split(separator: ",").map(String.init) }
        }
        return out
    }

    /// Las áreas que una aspiradora puede limpiar de una en una: las que el usuario mapeó a los
    /// segmentos propios de la aspiradora (sus ajustes de entidad en Home Assistant), que solo dice la API WebSocket.
    private func vacuumRooms(_ id: String) async throws -> [[String: String]] {
        let answers = try await socketCalls([["type": "config/entity_registry/get", "entity_id": id],
                                             ["type": "config/area_registry/list"]])
        return Self.vacuumRooms(entry: answers[0] as? [String: Any] ?? [:], areas: answers[1] as? [[String: Any]] ?? [])
    }

    /// Busca, para los media players dados, la entidad remote del dispositivo de cada uno y las
    /// integraciones tras ambas, donde eso tiene más de unos minutos. `known`: cada id de
    /// entidad, para un remote con el nombre del media player cuando el registro de dispositivos no lo dice.
    private func refreshTVLinks(_ ids: Set<String>, known: Set<String>) async {
        let due = ids.filter { (tvLinks[$0]?.fetched.timeIntervalSinceNow ?? -.infinity) < -600 }
        guard !due.isEmpty else { return }
        let found = try? await tvRemotes(of: due.sorted())
        for id in due {
            var links = found?[id] ?? tvLinks[id] ?? TVLinks()
            let guess = "remote." + id.dropFirst("media_player.".count)
            if links.remote == nil, known.contains(guess) { links.remote = guess }
            links.fetched = Date()
            tvLinks[id] = links
        }
    }

    /// Para cada media player, en una petición de plantilla: la entidad remote de su dispositivo
    /// (o una con su nombre), y de qué integración viene cada una de las dos, cuando es una cuyos
    /// comandos de mando conoce House Control (`integration_entities` lo dice).
    private func tvRemotes(of ids: [String]) async throws -> [String: TVLinks] {
        let safe = ids.filter { $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." } }
        guard !safe.isEmpty else { return [:] }
        let list = safe.map { "'\($0)'" }.joined(separator: ",")
        let platforms = Self.tvPlatforms.map { "'\($0)'" }.joined(separator: ",")
        let template = "{% set known = [\(platforms)] %}{% for v in [\(list)] %}{% set d = device_id(v) %}"
            + "{% set r = (device_entities(d) | select('match', 'remote[.]') | list) if d else [] %}"
            + "{% set guess = 'remote.' ~ v.split('.')[1] %}{% if not r and states(guess) not in ['unknown'] %}{% set r = [guess] %}{% endif %}"
            + "{{ v }}\t{{ r[0] if r else '' }}\t{% for k in known if v in integration_entities(k) %}{{ k }}{% endfor %}"
            + "\t{% for k in known if r and r[0] in integration_entities(k) %}{{ k }}{% endfor %}\n{% endfor %}"
        guard let text = try await request("POST", "/api/template", body: ["template": template], raw: true) as? String else { return [:] }
        return Self.tvLinks(fromTemplate: text)
    }

    public func send(kind: DeviceKind, id: String, patch: [String: Any], state: [String: Any]) async throws {
        if id.hasPrefix("media_player.") {
            // Las teclas y apps dependen del mando e integración del televisor, conocidos de una lectura; el
            // primer comando tras un arranque puede venir antes de cualquiera.
            if tvFeatureBits[id] == nil || (tvLinks[id] == nil && (patch["key"] != nil || patch["app"] != nil)),
               let entity = try? await request("GET", "/api/states/\(id)") as? [String: Any] {
                let attributes = entity["attributes"] as? [String: Any] ?? [:]
                tvFeatureBits[id] = (attributes["supported_features"] as? NSNumber)?.intValue ?? 0
                tvSources[id] = attributes["source_list"] as? [String] ?? []
                if tvLinks[id] == nil {
                    let all = (try? await request("GET", "/api/states") as? [[String: Any]]) ?? []
                    await refreshTVLinks([id], known: Set(all.compactMap { $0["entity_id"] as? String }))
                }
            }
            for call in Self.tvCalls(for: id, patch: patch, state: state, links: tvLinks[id] ?? TVLinks(),
                                     features: tvFeatureBits[id], sources: tvSources[id] ?? []) {
                _ = try await request("POST", "/api/services/\(call.domain)/\(call.service)", body: call.data)
            }
            return
        }
        // Una potencia de aspiración se envía por el nombre propio de la aspiradora para ella, conocido de una lectura; el
        // primer comando tras un arranque puede venir antes de cualquiera.
        if id.hasPrefix("vacuum."), patch["fan"] != nil, fanNames[id] == nil,
           let entity = try? await request("GET", "/api/states/\(id)") as? [String: Any] {
            let attributes = entity["attributes"] as? [String: Any] ?? [:]
            fanNames[id] = VacuumVocabulary.fanTable(attributes["fan_speed_list"] as? [String] ?? [])
        }
        for call in Self.calls(for: id, patch: patch, state: state,
                               fans: fanNames[id] ?? [:], modes: modeNames[id] ?? [:]) {
            _ = try await request("POST", "/api/services/\(call.domain)/\(call.service)", body: call.data)
        }
    }

    // MARK: - Mapeo (estático, para que las pruebas lo ejecuten sin servidor)

    static func device(from state: [String: Any]) -> ServiceDevice? {
        guard let id = state["entity_id"] as? String else { return nil }
        let attributes = state["attributes"] as? [String: Any] ?? [:]
        let name = attributes["friendly_name"] as? String ?? id
        let domain = id.split(separator: ".").first.map(String.init) ?? ""
        var device: ServiceDevice
        switch domain {
        case "light":
            device = ServiceDevice(id: id, name: name, kind: .light)
            let modes = attributes["supported_color_modes"] as? [String] ?? []
            device.capabilities = lightCapabilities(modes)
            device.detail = "luz · " + (modes.isEmpty ? "encendido/apagado" : modes.joined(separator: ", "))
        case "switch":
            device = ServiceDevice(id: id, name: name, kind: .light)
            device.detail = "interruptor · encendido/apagado"
        case "climate":
            device = ServiceDevice(id: id, name: name, kind: .ac)
            if let lo = attributes.double("min_temp"), let hi = attributes.double("max_temp") {
                device.range = (max(lo, 10), min(hi, 32))
            }
            device.detail = "clima · " + (attributes["hvac_modes"] as? [String] ?? []).joined(separator: ", ")
        case "camera":
            device = ServiceDevice(id: id, name: name, kind: .camera)
            device.detail = (["cámara"] + [attributes["brand"] as? String, attributes["model_name"] as? String]
                .compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: " · ")
        case "vacuum":
            device = ServiceDevice(id: id, name: name, kind: .vacuum)
            let speeds = attributes["fan_speed_list"] as? [String] ?? []
            device.detail = "aspiradora" + (speeds.isEmpty ? "" : " · " + speeds.joined(separator: ", "))
        case "media_player":
            // Los altavoces (y los grupos de altavoces de Sonos, Cast…) no son televisores; los
            // receptores y reproductores que no dicen qué son bien pueden serlo.
            let deviceClass = attributes["device_class"] as? String
            guard deviceClass != "speaker" else { return nil }
            device = ServiceDevice(id: id, name: name, kind: .tv)
            device.detail = "reproductor multimedia" + (deviceClass.map { " · \($0)" } ?? "")
        case "sensor":
            guard isTemperature(attributes) else { return nil }
            device = ServiceDevice(id: id, name: name, kind: .sensor)
            device.detail = "sensor de temperatura"
        default:
            return nil
        }
        device.online = !["unavailable", "unknown"].contains(state["state"] as? String ?? "")
        return device
    }

    static func lightCapabilities(_ modes: [String]) -> [String] {
        var caps: [String] = []
        if modes.contains(where: { $0 != "onoff" }) { caps.append("brightness") }
        if modes.contains("color_temp") { caps.append("temp") }
        if modes.contains(where: { ["hs", "xy", "rgb", "rgbw", "rgbww"].contains($0) }) { caps.append("color") }
        return caps
    }

    static func isTemperature(_ attributes: [String: Any]) -> Bool {
        (attributes["device_class"] as? String) == "temperature"
            || ["°C", "°F"].contains(attributes["unit_of_measurement"] as? String ?? "")
    }

    /// Los modos de aire del panel y los nombres de la entidad climate para ellos.
    static func modeTable(_ hvacModes: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for (panel, names) in [("cool", ["cool"]), ("heat", ["heat"]), ("dry", ["dry"]),
                               ("fan", ["fan_only"]), ("auto", ["auto", "heat_cool"])] {
            if let name = names.first(where: hvacModes.contains) { out[panel] = name }
        }
        return out
    }

    // Bits VacuumEntityFeature (homeassistant/components/vacuum/const.py).
    static let vacuumStop = 8, vacuumFanSpeed = 32, vacuumLocate = 512, cleanArea = 16384

    /// `related` son los estados de las entidades del mismo dispositivo (ver `relatedEntities`),
    /// `rooms` lo que encontró `vacuumRooms`; ambos solo importan para una aspiradora. `tv`: el
    /// remote e integración de un media player (ver `TVLinks`).
    static func reading(from state: [String: Any], related: [[String: Any]] = [],
                        rooms: [[String: String]] = [], tv links: TVLinks = TVLinks()) -> DeviceReading {
        let id = state["entity_id"] as? String ?? ""
        let value = state["state"] as? String ?? ""
        let attributes = state["attributes"] as? [String: Any] ?? [:]
        var reading = DeviceReading(online: !["unavailable", "unknown"].contains(value))
        guard reading.online else {
            if id.hasPrefix("camera.") { reading.camera = ["online": false] }
            if id.hasPrefix("media_player.") { reading.tv = ["on": false] }
            return reading
        }
        if id.hasPrefix("media_player.") {
            (reading.tv, reading.tvFeatures) = tv(value, attributes, links: links)
            return reading
        }

        if id.hasPrefix("light.") || id.hasPrefix("switch.") {
            var light: [String: Any] = ["on": value == "on"]
            if value == "on", let b = attributes.double("brightness") { light["brightness"] = max(0.05, min(1, b / 255)) }
            switch attributes["color_mode"] as? String {
            case "color_temp":
                if let k = attributes.double("color_temp_kelvin") { light["temp"] = max(2200, min(6500, k)); light["color"] = NSNull() }
            case "hs", "xy", "rgb", "rgbw", "rgbww":
                if let rgb = attributes["rgb_color"] as? [Any], rgb.count == 3 {
                    let c = rgb.compactMap { ($0 as? NSNumber)?.doubleValue }
                    if c.count == 3 { light["color"] = ColorMath.hex(r: c[0] / 255, g: c[1] / 255, b: c[2] / 255) }
                }
            default: break
            }
            reading.light = light
        } else if id.hasPrefix("climate.") {
            let modes = modeTable(attributes["hvac_modes"] as? [String] ?? [])
            var ac: [String: Any] = ["on": value != "off"]
            // Encendido, pero sin funcionar ahora mismo: un termostato cuya habitación ya está bastante caliente (o fría).
            let action = attributes["hvac_action"] as? String
            ac["idle"] = value != "off" && (action == "idle" || action == "off")
            if let mode = modes.first(where: { $0.value == value })?.key { ac["mode"] = mode }
            if let t = attributes.double("temperature") {
                ac["target"] = t
            } else if let lo = attributes.double("target_temp_low"), let hi = attributes.double("target_temp_high") {
                ac["target"] = ((lo + hi) / 2).rounded()
            }
            if let room = attributes.double("current_temperature") { ac["roomTemp"] = room }
            let fans = FanNames.table(attributes["fan_modes"] as? [String] ?? [])
            if let current = attributes["fan_mode"] as? String, let fan = FanNames.panel(current), fans[fan] != nil { ac["fan"] = fan }
            let swings = attributes["swing_modes"] as? [String] ?? []
            if let swing = attributes["swing_mode"] as? String, !swings.isEmpty { ac["swing"] = swing == "off" ? "off" : "swing" }
            let presets = attributes["preset_modes"] as? [String] ?? []
            let preset = attributes["preset_mode"] as? String ?? ""
            if presets.contains("sleep") { ac["sleep"] = preset == "sleep" }
            if presets.contains("eco") { ac["eco"] = preset == "eco" }
            reading.ac = ac
            reading.features = [
                "modes": ["cool", "heat", "dry", "fan", "auto"].filter { modes[$0] != nil },
                "fans": FanNames.order.filter { fans[$0] != nil },
                "swing": swings.contains("off") && swings.count > 1,
                "sleep": presets.contains("sleep"), "eco": presets.contains("eco"),
            ]
        } else if id.hasPrefix("camera.") {
            let features = (attributes["supported_features"] as? NSNumber)?.intValue ?? 0
            var camera: [String: Any] = ["online": true]
            // Una cámara apagada es "idle", como una encendida pero sin emitir ahora mismo: si está
            // encendida no se puede leer, así que el panel conserva lo último que pidió. Solo una
            // integración que dice "off" directamente se toma por su palabra.
            if value == "off" { camera["on"] = false }
            camera["record"] = value == "recording"
            // El atributo está solo mientras la detección de movimiento está encendida.
            camera["motion"] = attributes["motion_detection"] as? Bool == true
            reading.camera = camera
            reading.cameraFeatures = [
                "privacy": features & 1 != 0, // CameraEntityFeature.ON_OFF
                "motion": true,
                "record": false, "night": false, "flip": false, "led": false, "ptz": false,
                "snapshot": true,
                "stream": features & 2 != 0, // CameraEntityFeature.STREAM
            ]
        } else if id.hasPrefix("vacuum.") {
            (reading.vacuum, reading.vacuumFeatures) = vacuum(value, attributes, related: related, rooms: rooms)
        } else if id.hasPrefix("sensor."), let t = Double(value) {
            reading.temperature = (attributes["unit_of_measurement"] as? String) == "°F" ? (t - 32) * 5 / 9 : t
        }
        return reading
    }

    /// Una entidad vacuum en los términos del panel (`VacuumVocabulary`), y lo que puede hacer.
    static func vacuum(_ value: String, _ attributes: [String: Any], related: [[String: Any]],
                       rooms: [[String: String]]) -> ([String: Any], [String: Any]) {
        let features = (attributes["supported_features"] as? NSNumber)?.intValue ?? 0
        func attrs(_ s: [String: Any]) -> [String: Any] { s["attributes"] as? [String: Any] ?? [:] }
        func id(_ s: [String: Any]) -> String { s["entity_id"] as? String ?? "" }
        func live(_ s: [String: Any]) -> String? {
            let v = s["state"] as? String ?? ""
            return ["unavailable", "unknown", ""].contains(v) ? nil : v
        }
        // Las integraciones nombran estas entidades de forma distinta; su clase de dispositivo y unidad dicen qué son.
        let sensors = related.filter { id($0).hasPrefix("sensor.") && !id($0).contains("total") }
        let batterySensor = sensors.first { attrs($0)["device_class"] as? String == "battery" }
        let charging = related.first {
            id($0).hasPrefix("binary_sensor.") && attrs($0)["device_class"] as? String == "battery_charging"
        }.flatMap(live) == "on"

        var vacuum: [String: Any] = [:]
        var status = VacuumVocabulary.statuses.contains(value) ? value : "idle"
        if status == "docked", charging { status = "charging" }
        vacuum["status"] = status
        // `battery_level` ya no está en las entidades vacuum en Home Assistant actual; las viejas lo tienen.
        if let level = attributes.double("battery_level") ?? batterySensor.flatMap(live).flatMap(Double.init) {
            vacuum["battery"] = Int(max(0, min(100, level)).rounded())
        }
        let table = VacuumVocabulary.fanTable(attributes["fan_speed_list"] as? [String] ?? [])
        if let current = attributes["fan_speed"] as? String, let fan = VacuumVocabulary.fan(current), table[fan] != nil {
            vacuum["fan"] = fan
        }
        let areaSensor = sensors.first { (attrs($0)["unit_of_measurement"] as? String).map { ["m²", "m2"].contains($0) } ?? false }
        if let area = attributes.double("cleaned_area") ?? areaSensor.flatMap(live).flatMap(Double.init) {
            vacuum["area"] = area
        }
        let timeSensor = sensors.first {
            attrs($0)["device_class"] as? String == "duration" && id($0).contains("clean") && id($0).contains("time")
        }
        if let sensor = timeSensor, let t = live(sensor).flatMap(Double.init) {
            switch attrs(sensor)["unit_of_measurement"] as? String {
            case "s": vacuum["time"] = Int((t / 60).rounded())
            case "h": vacuum["time"] = Int((t * 60).rounded())
            default: vacuum["time"] = Int(t.rounded())
            }
        }
        if status == "error" {
            // Las aspiradoras legacy dicen qué va mal en `status`; Roborock y otras en un sensor "…error".
            let fromSensor = sensors.first { id($0).hasSuffix("error") }.flatMap(live).flatMap { $0 == "none" ? nil : $0 }
            if let text = (attributes["status"] as? String) ?? fromSensor {
                vacuum["error"] = text.replacingOccurrences(of: "_", with: " ")
            }
        }
        let known: [String: Any] = [
            "fans": features & vacuumFanSpeed != 0 ? VacuumVocabulary.fans.filter { table[$0] != nil } : [],
            "mops": [String](), // Home Assistant no tiene control de caudal de agua para aspiradoras
            "locate": features & vacuumLocate != 0,
            "stop": features & vacuumStop != 0,
            "rooms": features & cleanArea != 0 ? rooms : [],
        ]
        return (vacuum, known)
    }

    /// Las áreas de `entry.options.vacuum.area_mapping` (id de área → segmentos de la aspiradora), por nombre.
    static func vacuumRooms(entry: [String: Any], areas: [[String: Any]]) -> [[String: String]] {
        let options = (entry["options"] as? [String: Any])?["vacuum"] as? [String: Any]
        let mapping = options?["area_mapping"] as? [String: Any] ?? [:]
        var names: [String: String] = [:]
        for area in areas {
            if let id = area["area_id"] as? String { names[id] = area["name"] as? String }
        }
        return mapping.compactMap { id, segments in
            (segments as? [Any])?.isEmpty == false ? ["id": id, "name": names[id] ?? id] : nil
        }.sorted { ($0["name"] ?? "") < ($1["name"] ?? "") }
    }

    // MARK: - Televisores

    // Bits MediaPlayerEntityFeature (homeassistant/components/media_player/const.py).
    static let mpPause = 1, mpVolumeSet = 4, mpVolumeMute = 8, mpPrevious = 16, mpNext = 32,
               mpTurnOn = 128, mpTurnOff = 256, mpPlayMedia = 512, mpVolumeStep = 1024,
               mpSelectSource = 2048, mpStop = 4096, mpPlay = 16384

    /// Lo que un media player no dice de sí mismo: la entidad `remote` del mismo dispositivo
    /// (Android TV Remote, Apple TV, Samsung, Roku, Sony y Philips hacen una) y la integración de
    /// cada una, que decide los nombres de los comandos del mando.
    struct TVLinks {
        var remote: String?
        var platform: String?
        var remotePlatform: String?
        var fetched = Date.distantPast
    }

    /// Las integraciones cuyos comandos de mando (o servicios de tecla) se conocen.
    static let tvPlatforms = ["androidtv_remote", "apple_tv", "samsungtv", "roku", "webostv", "androidtv", "braviatv", "philips_js"]

    /// Líneas de "media player \t remote \t su integración \t la integración del remote".
    static func tvLinks(fromTemplate text: String) -> [String: TVLinks] {
        var out: [String: TVLinks] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            // Home Assistant recorta la respuesta, y con ella los campos vacíos de la última línea.
            guard parts[0].hasPrefix("media_player.") else { continue }
            func value(_ i: Int) -> String? { i < parts.count && !parts[i].isEmpty ? parts[i] : nil }
            out[parts[0]] = TVLinks(remote: value(1).flatMap { $0.hasPrefix("remote.") ? $0 : nil },
                                    platform: value(2), remotePlatform: value(3))
        }
        return out
    }

    /// Las teclas del panel que manejan los servicios propios de un media player, y los bits de
    /// función que cada una necesita (cualquiera de los conjuntos, todos los bits de un conjunto, como los comprueba Home Assistant).
    static let tvMediaKeys: [String: (service: String, needs: [Int])] = [
        "playpause": ("media_play_pause", [mpPlay | mpPause]), "play": ("media_play", [mpPlay]),
        "pause": ("media_pause", [mpPause]), "stop": ("media_stop", [mpStop]),
        "next": ("media_next_track", [mpNext]), "previous": ("media_previous_track", [mpPrevious]),
        "volumeUp": ("volume_up", [mpVolumeSet, mpVolumeStep]), "volumeDown": ("volume_down", [mpVolumeSet, mpVolumeStep]),
        "mute": ("volume_mute", [mpVolumeMute]), "power": ("turn_off", [mpTurnOff]),
    ]

    static func supports(_ features: Int, _ needs: [Int]) -> Bool {
        needs.contains { features & $0 == $0 }
    }

    private static let digits = (0...9).map(String.init)

    /// Las teclas del panel → comandos `remote.send_command`, por la integración del remote.
    /// Los nombres de código de tecla de Android TV Remote son el defecto: la mayoría de mandos
    /// de televisor en Home Assistant que no son uno de estos vienen de integraciones modeladas en él.
    static func remoteCommands(_ platform: String?) -> [String: String] {
        switch platform {
        case "apple_tv":
            return ["up": "up", "down": "down", "left": "left", "right": "right", "ok": "select",
                    "back": "menu", "home": "home", "menu": "top_menu",
                    "playpause": "play_pause", "play": "play", "pause": "pause", "stop": "stop",
                    "next": "next", "previous": "previous", "rewind": "skip_backward", "forward": "skip_forward",
                    "volumeUp": "volume_up", "volumeDown": "volume_down"]
        case "samsungtv":
            var keys = ["up": "KEY_UP", "down": "KEY_DOWN", "left": "KEY_LEFT", "right": "KEY_RIGHT", "ok": "KEY_ENTER",
                        "back": "KEY_RETURN", "home": "KEY_HOME", "menu": "KEY_MENU", "info": "KEY_INFO", "guide": "KEY_GUIDE",
                        "input": "KEY_SOURCE", "play": "KEY_PLAY", "pause": "KEY_PAUSE", "stop": "KEY_STOP",
                        "rewind": "KEY_REWIND", "forward": "KEY_FF", "volumeUp": "KEY_VOLUP", "volumeDown": "KEY_VOLDOWN",
                        "mute": "KEY_MUTE", "channelUp": "KEY_CHUP", "channelDown": "KEY_CHDOWN", "power": "KEY_POWER"]
            for d in digits { keys[d] = "KEY_\(d)" }
            return keys
        case "roku":
            return ["up": "up", "down": "down", "left": "left", "right": "right", "ok": "select", "back": "back",
                    "home": "home", "menu": "info", "playpause": "play", "rewind": "reverse", "forward": "forward",
                    "volumeUp": "volume_up", "volumeDown": "volume_down", "mute": "volume_mute",
                    "channelUp": "channel_up", "channelDown": "channel_down", "power": "power"]
        case "braviatv":
            var keys = ["up": "Up", "down": "Down", "left": "Left", "right": "Right", "ok": "Confirm", "back": "Return",
                        "home": "Home", "menu": "Options", "info": "Display", "guide": "EPG", "input": "Input",
                        "play": "Play", "pause": "Pause", "stop": "Stop", "next": "Next", "previous": "Prev",
                        "rewind": "Rewind", "forward": "Forward", "volumeUp": "VolumeUp", "volumeDown": "VolumeDown",
                        "mute": "Mute", "channelUp": "ChannelUp", "channelDown": "ChannelDown"]
            for d in digits { keys[d] = "Num\(d)" }
            return keys
        case "philips_js":
            var keys = ["up": "CursorUp", "down": "CursorDown", "left": "CursorLeft", "right": "CursorRight", "ok": "Confirm",
                        "back": "Back", "home": "Home", "menu": "Options", "info": "Info", "input": "Source",
                        "playpause": "PlayPause", "play": "Play", "pause": "Pause", "stop": "Stop", "next": "Next",
                        "previous": "Previous", "rewind": "Rewind", "forward": "FastForward", "volumeUp": "VolumeUp",
                        "volumeDown": "VolumeDown", "mute": "Mute", "channelUp": "ChannelStepUp",
                        "channelDown": "ChannelStepDown", "power": "Standby"]
            for d in digits { keys[d] = "Digit\(d)" }
            return keys
        default: // androidtv_remote y cualquier otra cosa: códigos de tecla Android sin "KEYCODE_"
            var keys = ["up": "DPAD_UP", "down": "DPAD_DOWN", "left": "DPAD_LEFT", "right": "DPAD_RIGHT", "ok": "DPAD_CENTER",
                        "back": "BACK", "home": "HOME", "menu": "MENU", "info": "INFO", "guide": "GUIDE",
                        "settings": "SETTINGS", "input": "TV_INPUT", "playpause": "MEDIA_PLAY_PAUSE", "play": "MEDIA_PLAY",
                        "pause": "MEDIA_PAUSE", "stop": "MEDIA_STOP", "next": "MEDIA_NEXT", "previous": "MEDIA_PREVIOUS",
                        "rewind": "MEDIA_REWIND", "forward": "MEDIA_FAST_FORWARD", "volumeUp": "VOLUME_UP",
                        "volumeDown": "VOLUME_DOWN", "mute": "VOLUME_MUTE", "channelUp": "CHANNEL_UP",
                        "channelDown": "CHANNEL_DOWN", "power": "POWER"]
            for d in digits { keys[d] = d }
            return keys
        }
    }

    /// LG webOS no tiene entidad remote: su media player acepta `webostv.button` en su lugar.
    static let webOSButtons: [String: String] = {
        var keys = ["up": "UP", "down": "DOWN", "left": "LEFT", "right": "RIGHT", "ok": "ENTER", "back": "BACK",
                    "home": "HOME", "menu": "MENU", "info": "INFO", "guide": "GUIDE", "play": "PLAY", "pause": "PAUSE",
                    "stop": "STOP", "rewind": "REWIND", "forward": "FASTFORWARD", "volumeUp": "VOLUMEUP",
                    "volumeDown": "VOLUMEDOWN", "mute": "MUTE", "channelUp": "CHANNELUP", "channelDown": "CHANNELDOWN"]
        for d in (0...9).map(String.init) { keys[d] = d }
        return keys
    }()

    /// Android TV sobre ADB (la integración `androidtv`) tampoco tiene: `androidtv.adb_command`.
    static let adbCommands: [String: String] = [
        "up": "UP", "down": "DOWN", "left": "LEFT", "right": "RIGHT", "ok": "CENTER", "back": "BACK", "home": "HOME",
        "menu": "MENU", "settings": "SETTINGS", "input": "INPUT", "volumeUp": "VOLUME_UP", "volumeDown": "VOLUME_DOWN",
        "mute": "MUTE", "power": "POWER",
    ]

    /// Cómo llega al televisor una tecla que no es uno de los servicios propios del media player,
    /// si puede: el comando de la entidad remote, o el servicio de tecla de una integración sin remote.
    static func keyRoute(_ key: String, id: String, links: TVLinks) -> Call? {
        if let remote = links.remote, let command = remoteCommands(links.remotePlatform ?? links.platform)[key] {
            return Call(domain: "remote", service: "send_command", data: ["entity_id": remote, "command": command])
        }
        if links.platform == "webostv", let button = webOSButtons[key] {
            return Call(domain: "webostv", service: "button", data: ["entity_id": id, "button": button])
        }
        if links.platform == "androidtv", let command = adbCommands[key] {
            return Call(domain: "androidtv", service: "adb_command", data: ["entity_id": id, "command": command])
        }
        return nil
    }

    /// Un media player en los términos del panel (`TVVocabulary`), y lo que puede hacer.
    static func tv(_ value: String, _ attributes: [String: Any], links: TVLinks) -> ([String: Any], [String: Any]) {
        let features = (attributes["supported_features"] as? NSNumber)?.intValue ?? 0
        var tv: [String: Any] = ["on": !["off", "standby"].contains(value)]
        switch value {
        case "playing", "buffering": tv["playing"] = "playing"
        case "paused": tv["playing"] = "paused"
        case "idle": tv["playing"] = "idle"
        default: break // "on": si algo suena no se sabe
        }
        if let level = attributes.double("volume_level") { tv["volume"] = Int((max(0, min(1, level)) * 100).rounded()) }
        if let muted = attributes["is_volume_muted"] as? Bool { tv["muted"] = muted }
        if let source = attributes["source"] as? String, !source.isEmpty { tv["source"] = source }
        let appId = (attributes["app_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let app = (attributes["app_name"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) ?? appId.map(TVVocabulary.appName) {
            tv["app"] = app
        }
        if let appId { tv["appId"] = appId }
        if let title = (attributes["media_title"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) {
            let by = [attributes["media_series_title"], attributes["media_artist"]]
                .compactMap { $0 as? String }.first { !$0.isEmpty && $0 != title }
            tv["title"] = by.map { "\($0) · \(title)" } ?? title
        }

        let remoteKeys = links.remote != nil ? remoteCommands(links.remotePlatform ?? links.platform)
            : links.platform == "webostv" ? webOSButtons : links.platform == "androidtv" ? adbCommands : [:]
        let keys = TVVocabulary.keys.filter { key in
            remoteKeys[key] != nil || tvMediaKeys[key].map { supports(features, $0.needs) } == true
        }
        let sources = features & mpSelectSource != 0 ? (attributes["source_list"] as? [String] ?? []) : []
        let known: [String: Any] = [
            "power": features & mpTurnOn != 0,
            "volume": features & mpVolumeSet != 0 ? "level" : features & mpVolumeStep != 0 ? "steps" : "none",
            "mute": features & mpVolumeMute != 0,
            "keys": keys,
            // Android TV Remote abre cualquier app por su paquete, pero no puede listarlas: las comunes.
            "apps": links.platform == "androidtv_remote" && features & mpPlayMedia != 0 ? TVVocabulary.androidTVApps : [],
            "sources": sources.map { ["id": $0, "name": $0] },
            "text": false,
        ]
        return (tv, known)
    }

    /// Las llamadas a servicio para un cambio hecho a un televisor en el panel. `features`: el
    /// `supported_features` del media player cuando se conoce; `sources` su `source_list`.
    static func tvCalls(for id: String, patch: [String: Any], state: [String: Any], links: TVLinks,
                        features: Int?, sources: [String]) -> [Call] {
        func call(_ service: String, _ data: [String: Any] = [:]) -> Call {
            Call(domain: "media_player", service: service, data: ["entity_id": id].merging(data) { $1 })
        }
        func can(_ needs: [Int]) -> Bool { features.map { supports($0, needs) } ?? true }
        var out: [Call] = []
        if let on = patch["on"] as? Bool { out.append(call(on ? "turn_on" : "turn_off")) }
        if let source = patch["source"] as? String { out.append(call("select_source", ["source": source])) }
        if let app = patch["app"] as? String {
            let name = TVVocabulary.appName(app)
            if links.platform == "androidtv_remote" {
                out.append(call("play_media", ["media_content_type": "app", "media_content_id": app]))
            } else if let source = sources.first(where: { $0 == app })
                        ?? sources.first(where: { $0.caseInsensitiveCompare(app) == .orderedSame || $0.caseInsensitiveCompare(name) == .orderedSame }) {
                out.append(call("select_source", ["source": source]))
            } else if app.contains("://"), can([mpPlayMedia]) {
                out.append(call("play_media", ["media_content_type": "url", "media_content_id": app]))
            }
        }
        if let volume = (patch["volume"] as? NSNumber)?.doubleValue {
            let level = max(0, min(100, volume))
            if !can([mpVolumeSet]), can([mpVolumeStep]), let current = (state["volume"] as? NSNumber)?.doubleValue {
                // Solo pasos: uno hacia el nivel pedido.
                if level != current { out.append(call(level > current ? "volume_up" : "volume_down")) }
            } else {
                out.append(call("volume_set", ["volume_level": level.rounded() / 100]))
            }
        }
        if let muted = patch["muted"] as? Bool { out.append(call("volume_mute", ["is_volume_muted": muted])) }
        if let key = patch["key"] as? String {
            let media = tvMediaKeys[key]
            if let media, features.map({ supports($0, media.needs) }) == true || (features == nil && keyRoute(key, id: id, links: links) == nil) {
                switch key {
                case "power":
                    out.append(call(state["on"] as? Bool == false ? "turn_on" : "turn_off"))
                case "mute":
                    out.append(call("volume_mute", ["is_volume_muted": !(state["muted"] as? Bool ?? false)]))
                default:
                    out.append(call(media.service))
                }
            } else if let route = keyRoute(key, id: id, links: links) {
                out.append(route)
            }
        }
        return out
    }

    struct Call {
        var domain: String
        var service: String
        var data: [String: Any]
    }

    static func calls(for id: String, patch: [String: Any], state: [String: Any],
                      fans: [String: String], modes: [String: String]) -> [Call] {
        let domain = id.split(separator: ".").first.map(String.init) ?? ""
        let target: [String: Any] = ["entity_id": id]
        func call(_ service: String, _ data: [String: Any] = [:], domain d: String = domain) -> Call {
            Call(domain: d, service: service, data: target.merging(data) { $1 })
        }

        if domain == "media_player" {
            return tvCalls(for: id, patch: patch, state: state, links: TVLinks(), features: nil, sources: [])
        }
        if domain == "switch" {
            guard let on = patch["on"] as? Bool else { return [] }
            return [call(on ? "turn_on" : "turn_off")]
        }
        if domain == "vacuum" {
            var out: [Call] = []
            // La aspiración primero, para que una limpieza empezada con ella corra a esa potencia desde el principio.
            if let fan = patch["fan"] as? String, let name = fans[fan] {
                out.append(call("set_fan_speed", ["fan_speed": name]))
            }
            switch patch["action"] as? String {
            case "clean":
                // Las habitaciones son áreas de Home Assistant que el usuario mapeó a los segmentos de la aspiradora.
                let rooms = (patch["rooms"] as? [Any] ?? []).compactMap { $0 as? String }
                out.append(rooms.isEmpty ? call("start") : call("clean_area", ["cleaning_area_id": rooms]))
            case "pause": out.append(call("pause"))
            case "stop": out.append(call("stop"))
            case "dock": out.append(call("return_to_base"))
            case "locate": out.append(call("locate"))
            default: break
            }
            return out
        }
        if domain == "camera" {
            var out: [Call] = []
            if let on = patch["on"] as? Bool { out.append(call(on ? "turn_on" : "turn_off")) }
            if let motion = patch["motion"] as? Bool {
                out.append(call(motion ? "enable_motion_detection" : "disable_motion_detection"))
            }
            return out
        }
        if domain == "light" {
            if patch["on"] as? Bool == false { return [call("turn_off")] }
            var data: [String: Any] = [:]
            if let b = patch["brightness"] as? Double { data["brightness_pct"] = Int((b * 100).rounded()) }
            if let k = patch["temp"] as? Double { data["color_temp_kelvin"] = Int(k) }
            if let hex = patch["color"] as? String, let (r, g, b) = ColorMath.rgb(hex) {
                data["rgb_color"] = [Int(r * 255), Int(g * 255), Int(b * 255)]
            }
            guard !data.isEmpty || patch["on"] as? Bool == true else { return [] }
            return [call("turn_on", data)]
        }
        guard domain == "climate" else { return [] }

        var out: [Call] = []
        let on = patch["on"] as? Bool
        if on == false { return [call("set_hvac_mode", ["hvac_mode": "off"])] }
        // Elegir un modo es lo que enciende una entidad climate.
        if on == true || patch["mode"] != nil {
            let mode = (patch["mode"] as? String) ?? (state["mode"] as? String) ?? "cool"
            if let name = modes[mode] ?? modes.values.first { out.append(call("set_hvac_mode", ["hvac_mode": name])) }
        }
        if let t = patch["target"] as? Double {
            out.append(call("set_temperature", ["temperature": t]))
        }
        if let fan = patch["fan"] as? String, let name = fans[fan] {
            out.append(call("set_fan_mode", ["fan_mode": name]))
        }
        if let swing = patch["swing"] as? String {
            out.append(call("set_swing_mode", ["swing_mode": swing == "off" ? "off" : "on"]))
        }
        for preset in ["sleep", "eco"] {
            if let enabled = patch[preset] as? Bool {
                out.append(call("set_preset_mode", ["preset_mode": enabled ? preset : "none"]))
            }
        }
        return out
    }

    // MARK: - Cámaras

    /// La imagen de la cámara ahora mismo (`/api/camera_proxy`), en JPEG.
    public func cameraSnapshot(_ id: String) async throws -> Data {
        guard id.hasPrefix("camera.") else { throw ServiceFailure("\(id) no es una cámara") }
        guard let data = try await request("GET", "/api/camera_proxy/\(id)", data: true) as? Data, !data.isEmpty else {
            throw ServiceFailure("Home Assistant no envió imagen para \(id)")
        }
        return data
    }

    /// Una emisión HLS de la cámara, pedida por la API WebSocket (`camera/stream`). La dirección
    /// que da lleva su propio token de corta vida, para que la página la reproduzca tal cual.
    public func cameraStream(_ id: String) async throws -> CameraStream? {
        guard let config else { return nil }
        let answers = try await socketCalls([["type": "camera/stream", "entity_id": id, "format": "hls"]])
        // Sin emisión para esta cámara (sin integración `stream`, o la cámara no puede): solo fotos.
        guard let path = (answers.first as? [String: Any])?["url"] as? String else { return nil }
        return CameraStream(kind: "hls", url: Self.absolute(path, base: config.url))
    }

    /// Ejecuta comandos de la API WebSocket uno tras otro en una conexión propia y devuelve el
    /// `result` de cada uno, nil donde Home Assistant lo rechazó: para lo que la API REST no
    /// puede hacer (la emisión de una cámara, los registros de entidades y áreas).
    private func socketCalls(_ commands: [[String: Any]]) async throws -> [Any?] {
        guard let config, var parts = URLComponents(string: config.url + "/api/websocket") else {
            throw ServiceFailure("Conecta Home Assistant primero")
        }
        parts.scheme = parts.scheme == "https" ? "wss" : "ws"
        guard let url = parts.url else { throw ServiceFailure("Conecta Home Assistant primero") }
        let task = session.webSocketTask(with: url)
        task.resume()
        defer { task.cancel(with: .goingAway, reason: nil) }
        func receive() async throws -> [String: Any] {
            let message = try await task.receive()
            guard case .string(let text) = message,
                  let json = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return [:] }
            return json
        }
        _ = try await receive() // auth_required
        try await task.send(.string(Self.json(["type": "auth", "access_token": config.token])))
        let auth = try await receive()
        guard auth["type"] as? String == "auth_ok" else {
            throw ServiceFailure("Home Assistant rechazó el token. Crea un token de acceso de larga duración nuevo y conecta otra vez.")
        }
        var results = [Any?](repeating: nil, count: commands.count)
        for (index, command) in commands.enumerated() {
            try await task.send(.string(Self.json(command.merging(["id": index + 1]) { $1 })))
            for _ in 0..<20 {
                let answer = try await receive()
                guard answer["id"] as? Int == index + 1 else { continue }
                if answer["success"] as? Bool == true { results[index] = answer["result"] }
                break
            }
        }
        return results
    }

    static func absolute(_ path: String, base: String) -> String {
        path.hasPrefix("http://") || path.hasPrefix("https://") ? path : base + (path.hasPrefix("/") ? "" : "/") + path
    }

    // MARK: - HTTP

    @discardableResult
    private func request(_ method: String, _ path: String, body: [String: Any]? = nil,
                         raw: Bool = false, data wantsData: Bool = false, config: Config? = nil) async throws -> Any? {
        guard let config = config ?? self.config, let url = URL(string: config.url + path) else {
            throw ServiceFailure("Conecta Home Assistant primero")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ServiceFailure("Home Assistant en \(config.url) no respondió: \(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: break
        case 401, 403: throw ServiceFailure("Home Assistant rechazó el token. Crea un token de acceso de larga duración nuevo y conecta otra vez.")
        case 404: throw ServiceFailure("Home Assistant no conoce \(path). ¿Está activada la API?")
        default:
            let text = String(data: data, encoding: .utf8)?.prefix(200) ?? ""
            throw ServiceFailure("Home Assistant respondió \(status) \(text)")
        }
        if wantsData { return data }
        if raw { return String(data: data, encoding: .utf8) }
        return data.isEmpty ? nil : try? JSONSerialization.jsonObject(with: data)
    }

    // MARK: - Actualizaciones en directo

    /// Se suscribe a cambios de estado de las entidades que importan al concentrador, y lo dice
    /// por `onChange`. Se reconecta solo; el sondeo cubre los huecos.
    private func listen() {
        socketRetry?.cancel()
        socket?.cancel(with: .goingAway, reason: nil)
        guard let config, var parts = URLComponents(string: config.url + "/api/websocket") else { return }
        parts.scheme = parts.scheme == "https" ? "wss" : "ws"
        guard let url = parts.url else { return }
        let task = session.webSocketTask(with: url)
        socket = task
        task.resume()
        Task { @MainActor [weak self] in
            await self?.run(task, token: config.token)
        }
    }

    private func run(_ task: URLSessionWebSocketTask, token: String) async {
        do {
            _ = try await task.receive() // auth_required
            try await task.send(.string(Self.json(["type": "auth", "access_token": token])))
            _ = try await task.receive() // auth_ok
            try await task.send(.string(Self.json(["id": 1, "type": "subscribe_events", "event_type": "state_changed"])))
            while task === socket {
                let message = try await task.receive()
                guard case .string(let text) = message,
                      let event = (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["event"] as? [String: Any],
                      let entity = (event["data"] as? [String: Any])?["entity_id"] as? String,
                      watched.contains(entity) || isWatchedRemote(entity), !changePending else { continue }
                // Una ráfaga de cambios (una escena) se vuelve una lectura.
                changePending = true
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    self?.changePending = false
                    self?.onChange?()
                }
            }
        } catch {
            guard task === socket, config != nil else { return }
            socketRetry = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled else { return }
                self?.listen()
            }
        }
    }

    /// La entidad remote de un televisor enlazado: conmutar el televisor con su propio mando puede cambiar solo ella.
    private func isWatchedRemote(_ entity: String) -> Bool {
        entity.hasPrefix("remote.") && tvLinks.contains { watched.contains($0.key) && $0.value.remote == entity }
    }

    private static func json(_ object: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: object)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

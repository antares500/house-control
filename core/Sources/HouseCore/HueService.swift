import CryptoKit
import Foundation

/// Un Philips Hue Bridge en la red local, por su propia API (CLIP v2). Sin nube y sin cuenta:
/// el bridge entrega una clave cuando se pulsa su botón redondo. Las lámparas Hue se vuelven
/// las lámparas del plano; la temperatura que informan los sensores de movimiento Hue puede
/// hacer de lectura de habitación de un aire, y su movimiento, luz ambiental y batería se
/// enseñan como estado actual con la fecha del último informe del bridge cuando la trae.
/// El sensor de contacto Secure se lista igual, en solo lectura: abierto o cerrado según
/// el último informe del bridge, con su fecha y su batería, sin avisos ni centro de
/// seguridad, que son de la cuenta Hue. Los interruptores, botones y el dial se listan
/// también como dato en solo lectura (qué botón, su último evento con fecha si el bridge
/// la da y su batería): qué hace cada pulsación se configura en la app oficial.
/// El bridge no expone historial de sensor ni de enchufe: solo el estado actual. El stream de eventos del bridge avisa al concentrador al momento cuando una lámpara cambia en otro sitio.
@MainActor
public final class HueService: DeviceService {
    public let id = "hue"
    public let title = "Philips Hue"
    public var onChange: (() -> Void)?

    struct Config: Codable {
        var host: String
        var key: String
        var bridgeId: String?
        var name: String?
        /// SHA-256 del certificado del bridge, recordado cuando se emparejó: el certificado del
        /// bridge es autofirmado, así que se confía en el primer uso y se comprueba desde entonces.
        var certificate: String?
    }

    private let vault: SecretStore
    private var config: Config?
    private let trust = BridgeTrust()
    private let session: URLSession
    /// El stream de eventos se mantiene abierto horas: obtiene una sesión sin el timeout corto.
    private let streamSession: URLSession
    private var stream: Task<Void, Never>?
    private var watched: Set<String> = []
    /// Los recursos hermanos de cada sensor listado (movimiento, luz ambiental, batería),
    /// por el id de su recurso de temperatura: el flujo de eventos nombra esos ids, no el
    /// de temperatura, y sin esto un cambio de movimiento no despertaría al concentrador.
    private var sensorSiblings: [String: Set<String>] = [:]
    /// El rango de blanco que cada lámpara declara (`mirek_schema`), recordado al listar o leer:
    /// al escribir hay que limitar el mirek a ese rango, y el envío solo trae el id y el cambio.
    private var mirekRanges: [String: (min: Double, max: Double)] = [:]
    /// Los ids que el bridge declara enchufes (arquetipo «plug»), recordados al listar o
    /// leer: el envío solo trae el id y el cambio, y un enchufe no debe recibir brillo,
    /// blanco ni color aunque el panel los pida por error.
    private var enchufes: Set<String> = []

    public init(vault: SecretStore) {
        self.vault = vault
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        session = URLSession(configuration: configuration, delegate: trust, delegateQueue: nil)
        let long = URLSessionConfiguration.ephemeral
        long.timeoutIntervalForRequest = 600 // el bridge envía un keep-alive bien dentro de este plazo
        streamSession = URLSession(configuration: long, delegate: trust, delegateQueue: nil)
        config = vault.read().flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
        if let config { trust.pin(host: config.host, fingerprint: config.certificate); listen() }
    }

    public var isConnected: Bool { config != nil }

    public var info: [String: Any] {
        guard let config else { return ["connected": false] }
        return ["connected": true, "host": config.host, "name": config.name ?? "Hue Bridge", "bridgeId": config.bridgeId ?? ""]
    }

    public var shareable: [String: Any]? {
        guard let config, let data = try? JSONEncoder().encode(config) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    public func adopt(_ shared: [String: Any]?) {
        guard let shared, let data = try? JSONSerialization.data(withJSONObject: shared),
              let incoming = try? JSONDecoder().decode(Config.self, from: data) else {
            if config != nil { disconnect() }
            return
        }
        guard incoming.host != config?.host || incoming.key != config?.key else { return }
        config = incoming
        vault.write(data)
        trust.pin(host: incoming.host, fingerprint: incoming.certificate)
        listen()
    }

    public func disconnect() {
        config = nil
        vault.write(nil)
        stream?.cancel()
        stream = nil
    }

    public func watch(_ ids: Set<String>) { watched = ids }

    // MARK: - Emparejamiento

    /// Pide una clave al bridge en `host`. Lanza `ButtonNotPressed` hasta que alguien pulsa el
    /// botón redondo del bridge (entonces acepta emparejar durante 30 segundos).
    public struct ButtonNotPressed: LocalizedError {
        public var errorDescription: String? { "Pulsa el botón redondo del Hue Bridge." }
    }

    public func pair(host raw: String, bridgeId: String? = nil, name: String? = nil) async throws {
        let host = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !host.isEmpty, let url = URL(string: "https://\(host)/api") else { throw ServiceFailure("Introduce la dirección del bridge") }
        trust.pin(host: host, fingerprint: nil) // confiar en el primer uso, recordar abajo
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        #if os(iOS)
        let device = "iPhone"
        #else
        let device = "Mac"
        #endif
        request.httpBody = try JSONSerialization.data(withJSONObject: ["devicetype": "house_control#\(device)", "generateclientkey": true])
        let data: Data
        do {
            (data, _) = try await session.data(for: request)
        } catch {
            throw ServiceFailure("Ningún Hue Bridge respondió en \(host): \(error.localizedDescription)")
        }
        let answer = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]])?.first ?? [:]
        if let error = answer["error"] as? [String: Any] {
            if (error["type"] as? Int) == 101 { throw ButtonNotPressed() }
            throw ServiceFailure("El bridge dijo: \(error["description"] as? String ?? "error")")
        }
        guard let key = (answer["success"] as? [String: Any])?["username"] as? String else {
            throw ServiceFailure("El bridge en \(host) no respondió como un Hue Bridge")
        }
        var paired = Config(host: host, key: key, bridgeId: bridgeId, name: name, certificate: trust.fingerprint(for: host))
        config = paired
        // Rellenar el nombre propio del bridge para el editor.
        if let bridge = try? await get("/clip/v2/resource/bridge").first,
           let device = try? await get("/clip/v2/resource/device").first(where: {
               (($0["services"] as? [[String: Any]]) ?? []).contains { $0["rid"] as? String == bridge["id"] as? String }
           }) {
            paired.bridgeId = bridge["bridge_id"] as? String ?? bridgeId
            paired.name = (device["metadata"] as? [String: Any])?["name"] as? String ?? name
        }
        config = paired
        vault.write(try? JSONEncoder().encode(paired))
        listen()
    }

    // MARK: - Dispositivos

    public func devices() async throws -> [ServiceDevice] {
        async let lights = get("/clip/v2/resource/light")
        async let rooms = get("/clip/v2/resource/room")
        async let sensors = get("/clip/v2/resource/temperature")
        async let hardware = get("/clip/v2/resource/device")
        async let links = get("/clip/v2/resource/zigbee_connectivity")
        // Movimiento, luz ambiental y batería de los sensores: si un bridge viejo no los
        // da, el listado sigue y esas lecturas simplemente no se enseñan.
        async let motions = try? get("/clip/v2/resource/motion")
        async let lightLevels = try? get("/clip/v2/resource/light_level")
        async let powers = try? get("/clip/v2/resource/device_power")
        async let contacts = try? get("/clip/v2/resource/contact")
        async let buttons = try? get("/clip/v2/resource/button")
        async let rotaries = try? get("/clip/v2/resource/relative_rotary")
        let (lightList, roomList, sensorList, deviceList, linkList) = try await (lights, rooms, sensors, hardware, links)
        let motionList = await motions ?? []
        let lightLevelList = await lightLevels ?? []
        let powerList = await powers ?? []
        let contactList = await contacts ?? []
        let buttonList = await buttons ?? []
        let rotaryList = await rotaries ?? []

        let roomOf = Self.roomIndex(roomList)
        let deviceName = Dictionary(deviceList.compactMap { d -> (String, String)? in
            guard let id = d["id"] as? String, let name = (d["metadata"] as? [String: Any])?["name"] as? String else { return nil }
            return (id, name)
        }, uniquingKeysWith: { a, _ in a })
        // Solo un estado declarado y distinto de «connected» marca sin conexión: sin
        // recurso de conectividad (o sin estado en él) no se afirma ni una cosa ni otra
        // aquí; el modelo común enseña «en línea» por defecto, y eso consta en la matriz.
        let offline = Set(linkList.compactMap { l -> String? in
            guard let status = l["status"] as? String, !status.isEmpty, status != "connected" else { return nil }
            return (l["owner"] as? [String: Any])?["rid"] as? String
        })

        var out: [ServiceDevice] = []
        for light in lightList {
            guard var device = Self.device(fromLight: light) else { continue }
            if device.outlet {
                enchufes.insert(device.id)
                mirekRanges[device.id] = nil
            } else {
                enchufes.remove(device.id)
                if let range = Self.mirekRange(light) { mirekRanges[device.id] = range }
            }
            let owner = (light["owner"] as? [String: Any])?["rid"] as? String ?? ""
            device.room = roomOf[owner]
            device.online = !offline.contains(owner)
            out.append(device)
        }
        // El mismo sensor físico informa temperatura, movimiento, luz ambiental y batería
        // en recursos distintos del bridge, unidos por el dueño (`owner.rid`). Cada lectura
        // se enseña solo si el bridge la da por válida, con la fecha de su último informe
        // cuando la trae (`changed`): sin fecha no se dice «ahora», y la batería, cuyo
        // recurso no trae fecha en lo que el cliente lee, va sin ella. No hay historial:
        // el bridge expone el estado actual y el último cambio, no una serie.
        func byOwner(_ list: [[String: Any]]) -> [String: [String: Any]] {
            Dictionary(list.compactMap { r -> (String, [String: Any])? in
                guard let owner = (r["owner"] as? [String: Any])?["rid"] as? String else { return nil }
                return (owner, r)
            }, uniquingKeysWith: { a, _ in a })
        }
        let motionOf = byOwner(motionList)
        let lightLevelOf = byOwner(lightLevelList)
        let powerOf = byOwner(powerList)
        var siblings: [String: Set<String>] = [:]
        for sensor in sensorList {
            guard let id = sensor["id"] as? String else { continue }
            let owner = (sensor["owner"] as? [String: Any])?["rid"] as? String ?? ""
            var device = ServiceDevice(id: id, name: deviceName[owner] ?? "Sensor Hue", kind: .sensor, room: roomOf[owner])
            var parts: [String] = []
            if let text = Self.temperatureText(sensor) { parts.append(text) }
            if let motion = motionOf[owner], let text = Self.motionText(motion) { parts.append(text) }
            if let level = lightLevelOf[owner], let text = Self.lightLevelText(level) { parts.append(text) }
            if let power = powerOf[owner], let text = Self.batteryText(power) { parts.append(text) }
            device.detail = parts.isEmpty ? "sensor sin lecturas válidas ahora mismo" : parts.joined(separator: " · ")
            device.online = !offline.contains(owner)
            out.append(device)
            var ids: Set<String> = []
            for resource in [motionOf[owner], lightLevelOf[owner], powerOf[owner]] {
                if let rid = resource?["id"] as? String { ids.insert(rid) }
            }
            if !ids.isEmpty { siblings[id] = ids }
        }
        // El sensor de contacto Secure no informa temperatura, así que no entra por el
        // recurso anterior: es su propio recurso (`contact`), con el estado de su último
        // informe (`contact_report`) y la batería de su dueño. Se lista como sensor en
        // solo lectura, marcado con la capacidad «contact» para que ningún selector de
        // termómetro lo ofrezca como si midiera la habitación; no se coloca en el plano
        // ni avisa, eso es del centro de seguridad de la cuenta Hue.
        for contact in contactList {
            guard let id = contact["id"] as? String else { continue }
            let owner = (contact["owner"] as? [String: Any])?["rid"] as? String ?? ""
            var device = ServiceDevice(id: id, name: deviceName[owner] ?? "Sensor de contacto Hue", kind: .sensor, room: roomOf[owner])
            device.capabilities = ["contact"]
            var parts: [String] = []
            if let text = Self.contactText(contact) { parts.append(text) }
            if let power = powerOf[owner], let text = Self.batteryText(power) { parts.append(text) }
            device.detail = parts.isEmpty ? "sensor de contacto sin lectura válida ahora mismo" : parts.joined(separator: " · ")
            device.online = !offline.contains(owner)
            out.append(device)
            if let rid = powerOf[owner]?["id"] as? String { siblings[id] = [rid] }
        }
        // Interruptores, botones y dial: un recurso por botón físico
        // (`button`, con su `metadata.control_id`) y uno por dial
        // (`relative_rotary`), unidos por el dueño igual que los
        // sensores. Se listan como dato en solo lectura con la
        // capacidad «button» para que ningún selector de termómetro
        // los ofrezca como si midieran la habitación y el editor los
        // agrupe aparte; configurar qué hace cada pulsación es de la
        // app oficial y aquí no se promete. Un dueño que ya salió
        // como sensor de temperatura/contacto no se duplica: sus
        // botones se añaden a ese mismo dispositivo.
        var controlesPorDueno: [String: [String]] = [:]
        var idsControlPorDueno: [String: Set<String>] = [:]
        var ordenDuenos: [String] = []
        func anadirControl(_ dueno: String, _ texto: String) {
            if controlesPorDueno[dueno] == nil { ordenDuenos.append(dueno) }
            controlesPorDueno[dueno, default: []].append(texto)
        }
        let botonesOrdenados = buttonList.sorted {
            (Self.controlID($0) ?? Int.max) < (Self.controlID($1) ?? Int.max)
        }
        for boton in botonesOrdenados {
            guard boton["id"] as? String != nil else { continue }
            let owner = (boton["owner"] as? [String: Any])?["rid"] as? String ?? ""
            anadirControl(owner, Self.buttonText(boton))
            if let rid = boton["id"] as? String {
                idsControlPorDueno[owner, default: []].insert(rid)
            }
        }
        for dial in rotaryList {
            guard dial["id"] as? String != nil else { continue }
            let owner = (dial["owner"] as? [String: Any])?["rid"] as? String ?? ""
            anadirControl(owner, Self.rotaryText(dial))
            if let rid = dial["id"] as? String {
                idsControlPorDueno[owner, default: []].insert(rid)
            }
        }
        for owner in ordenDuenos where !owner.isEmpty {
            let textos = controlesPorDueno[owner] ?? []
            // El dispositivo ya listado de ese dueño se reconoce por
            // su recurso de temperatura/contacto; si no lo hay, el
            // interruptor nace como dispositivo propio.
            let yaListado = (sensorList + contactList).first {
                (($0["owner"] as? [String: Any])?["rid"] as? String) == owner
            }?["id"] as? String
            if let yaListado,
               let indice = out.firstIndex(where: { $0.id == yaListado }) {
                // Sin capacidad «button» aquí: ese dispositivo ya
                // mide temperatura o contacto y debe seguir en su
                // grupo y, si mide, en el selector de termómetro.
                out[indice].detail += " · " + textos.joined(separator: " · ")
                siblings[yaListado, default: []]
                    .formUnion(idsControlPorDueno[owner] ?? [])
                continue
            }
            var device = ServiceDevice(
                id: owner,
                name: deviceName[owner] ?? "Interruptor Hue",
                kind: .sensor, room: roomOf[owner])
            device.capabilities = ["button"]
            var parts = textos
            if let power = powerOf[owner],
               let text = Self.batteryText(power) { parts.append(text) }
            device.detail = parts.joined(separator: " · ")
            device.online = !offline.contains(owner)
            out.append(device)
            siblings[owner, default: []]
                .formUnion(idsControlPorDueno[owner] ?? [])
        }
        sensorSiblings = siblings
        return out.sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) }
    }

    public func read(_ ids: Set<String>) async throws -> [String: DeviceReading] {
        guard !ids.isEmpty else { return [:] }
        async let lights = get("/clip/v2/resource/light")
        async let sensors = get("/clip/v2/resource/temperature")
        async let contacts = try? get("/clip/v2/resource/contact")
        async let links = try? get("/clip/v2/resource/zigbee_connectivity")
        let (lightList, sensorList) = try await (lights, sensors)
        let contactList = await contacts ?? []
        let linkList = await links ?? []
        // Sin conexión Zigbee declarada, la lectura no se da por actual: el concentrador
        // no aplica la luz ni usa la temperatura como si fuera de ahora.
        let offline = Set(linkList.compactMap { l -> String? in
            guard let status = l["status"] as? String, !status.isEmpty, status != "connected" else { return nil }
            return (l["owner"] as? [String: Any])?["rid"] as? String
        })
        var out: [String: DeviceReading] = [:]
        for light in lightList {
            guard let id = light["id"] as? String, ids.contains(id) else { continue }
            var features: [String: Any]?
            if Self.esEnchufe(light) {
                enchufes.insert(id)
                mirekRanges[id] = nil
            } else {
                enchufes.remove(id)
            }
            if !Self.esEnchufe(light), let range = Self.mirekRange(light) {
                mirekRanges[id] = range
                let kelvin = Self.kelvinRange(mirek: range)
                features = ["tempMin": kelvin.min, "tempMax": kelvin.max]
            }
            let owner = (light["owner"] as? [String: Any])?["rid"] as? String ?? ""
            out[id] = DeviceReading(light: Self.lightState(light), lightFeatures: features, online: !offline.contains(owner))
        }
        for sensor in sensorList {
            guard let id = sensor["id"] as? String, ids.contains(id) else { continue }
            let owner = (sensor["owner"] as? [String: Any])?["rid"] as? String ?? ""
            // El termómetro también va en su sitio: su medida actual
            // en la hoja del objeto 3D, con la fecha de su último
            // informe si el bridge la trae (`changed`) y sin fecha
            // fingida si no (el bridge no da historial de sensor;
            // solo el estado actual).
            var datos: [String: Any]?
            if let temperatura = Self.temperature(sensor) {
                var actual: [String: Any] = [
                    "texto": "\(Self.decimalText(temperatura)) °C",
                ]
                let informe = (sensor["temperature"]
                    as? [String: Any])?["temperature_report"]
                    as? [String: Any]
                if let fecha = Self.changedDate(informe) {
                    actual["at"] = fecha.timeIntervalSince1970 * 1000
                }
                datos = [
                    "actual": actual,
                    "etiquetaActivo": "Activo",
                    "etiquetaInactivo": "Inactivo",
                ]
            }
            out[id] = DeviceReading(temperature: Self.temperature(sensor),
                                    datos: datos,
                                    online: !offline.contains(owner))
        }
        // Sensor de contacto Secure: abierta/cerrada en su sitio
        // (la hoja de la puerta/ventana gira con este dato). Sin
        // informe válido no hay dato: no se finge un estado. El
        // bridge no expone historial, así que no hay intervalos
        // del día que enseñar, solo el actual con su fecha si el
        // informe la trae.
        for contact in contactList {
            guard let id = contact["id"] as? String, ids.contains(id),
                  let abierta = Self.contactAbierta(contact) else {
                continue
            }
            let owner = (contact["owner"] as? [String: Any])?["rid"] as? String ?? ""
            var actual: [String: Any] = [
                "texto": abierta ? "Abierta" : "Cerrada",
                "activo": abierta,
            ]
            if let fecha = Self.changedDate(
                contact["contact_report"] as? [String: Any]) {
                actual["at"] = fecha.timeIntervalSince1970 * 1000
            }
            out[id] = DeviceReading(
                datos: [
                    "actual": actual,
                    "etiquetaActivo": "Abierta",
                    "etiquetaInactivo": "Cerrada",
                ],
                online: !offline.contains(owner))
        }
        return out
    }

    public func send(kind: DeviceKind, id: String, patch: [String: Any], state: [String: Any]) async throws {
        guard kind == .light else { throw ServiceFailure("Hue no tiene aires acondicionados") }
        // Un enchufe declarado solo enciende y apaga: brillo, blanco y color se quedan
        // fuera del envío aunque vengan en el cambio, sin payload inventado al bridge.
        let cambio = enchufes.contains(id) ? patch.filter { $0.key == "on" } : patch
        let body = Self.lightBody(patch: DeviceKind.withPower(cambio, state: state), mirekRange: mirekRanges[id])
        guard !body.isEmpty else { return }
        let answer = try await call("PUT", "/clip/v2/resource/light/\(id)", body: body)
        if let errors = answer["errors"] as? [[String: Any]], let first = errors.first {
            throw ServiceFailure("Hue: \(first["description"] as? String ?? "el bridge rechazó el cambio")")
        }
    }

    // MARK: - Mapeo

    static func roomIndex(_ rooms: [[String: Any]]) -> [String: String] {
        var out: [String: String] = [:]
        for room in rooms {
            guard let name = (room["metadata"] as? [String: Any])?["name"] as? String else { continue }
            for child in room["children"] as? [[String: Any]] ?? [] {
                if let rid = child["rid"] as? String { out[rid] = name }
            }
        }
        return out
    }

    static func device(fromLight light: [String: Any]) -> ServiceDevice? {
        // Sin id legible no hay dispositivo: un id vacío crearía un
        // fantasma accionable contra `PUT /clip/v2/resource/light/`.
        guard let id = light["id"] as? String,
              !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        let name = (light["metadata"] as? [String: Any])?["name"] as? String ?? "Luz Hue"
        var device = ServiceDevice(id: id, name: name, kind: .light)
        var caps: [String] = []
        // La capacidad solo se ofrece si el bloque viene como objeto,
        // que es como el bridge lo declara: un `dimming` de otro tipo
        // (texto, número, nulo) no declara atenuación alguna y no debe
        // dar un deslizador escribible que el bridge rechazaría.
        if light["dimming"] as? [String: Any] != nil { caps.append("brightness") }
        if light["color_temperature"] as? [String: Any] != nil { caps.append("temp") }
        if light["color"] as? [String: Any] != nil { caps.append("color") }
        device.capabilities = caps
        let archetype = (light["metadata"] as? [String: Any])?["archetype"] as? String ?? "light"
        // El enchufe inteligente Hue entra como recurso de luz, pero el bridge lo declara:
        // con arquetipo «plug» es un enchufe del plano (solo encendido/apagado, sin
        // deslizador ni color), se llame como se llame; sin esa declaración no se adivina.
        device.outlet = Self.esEnchufe(light)
        if device.outlet {
            // Un enchufe no atenúa ni cambia de color aunque su recurso de luz traiga esos
            // bloques: sin capacidades, para que ninguna vista le invente un deslizador.
            // El estado actual es el que el bridge declara en `on.on`; si no lo trae, se
            // dice que no consta en vez de suponer apagado. El recurso no trae fecha de
            // cambio en lo que el cliente lee, así que no se enseña ninguna.
            device.capabilities = []
            if let on = (light["on"] as? [String: Any])?["on"] as? Bool {
                device.detail = on ? "enchufe · encendido" : "enchufe · apagado"
            } else {
                device.detail = "enchufe · estado no informado por el bridge"
            }
            if let alEncender = Self.textoAlEncender(light) {
                device.detail += " · " + alEncender
            }
            return device
        }
        device.detail = "\(archetype.replacingOccurrences(of: "_", with: " ")) · " + (caps.isEmpty ? "encendido/apagado" : caps.joined(separator: ", "))
        // El blanco real de esta lámpara, si lo declara: viaja como funciones para que el
        // editor y la hoja de luz limiten el deslizador a él en vez del 2200–6500 fijo.
        if let range = mirekRange(light) {
            let kelvin = kelvinRange(mirek: range)
            device.features = ["tempMin": kelvin.min, "tempMax": kelvin.max]
            device.detail += " · blanco \(kelvin.min)–\(kelvin.max) K"
        }
        if let alEncender = Self.textoAlEncender(light) {
            device.detail += " · " + alEncender
        }
        return device
    }

    /// Qué declara el bridge que hará al volver la corriente
    /// (`powerup`), en solo lectura: se enseña el preset tal como
    /// lo declara y, si viene, el modo de encendido; sin bloque
    /// `powerup` no se afirma nada y configurarlo sigue en la app
    /// oficial. Nombres de campo sin verificar contra un bridge
    /// real, como el resto de recursos CLIP v2 recientes.
    static func textoAlEncender(_ light: [String: Any]) -> String? {
        guard let powerup = light["powerup"] as? [String: Any] else {
            return nil
        }
        var partes: [String] = []
        if let preset = powerup["preset"] as? String, !preset.isEmpty {
            partes.append("preset «\(preset)»")
        }
        let modo = (powerup["on"] as? [String: Any])?["mode"] as? String
        switch modo {
        case "on": partes.append("encendida")
        case "off": partes.append("apagada")
        case "previous": partes.append("como estaba")
        case let otro? where !otro.isEmpty:
            partes.append("modo «\(otro)»")
        default: break
        }
        guard !partes.isEmpty else { return nil }
        return "al volver la corriente: " + partes.joined(separator: ", ")
    }

    /// Verdadero solo si el bridge declara el recurso como enchufe (arquetipo «plug»);
    /// sin esa declaración no se adivina por el nombre ni por los bloques que traiga.
    static func esEnchufe(_ light: [String: Any]) -> Bool {
        (light["metadata"] as? [String: Any])?["archetype"] as? String == "plug"
    }

    static func lightState(_ light: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        if let on = (light["on"] as? [String: Any])?["on"] as? Bool { out["on"] = on }
        // Un enchufe no tiene brillo, blanco ni color que enseñar aunque su recurso de
        // luz traiga esos bloques: su estado es solo encendido/apagado, como en el listado.
        if esEnchufe(light) { return out }
        if let b = (light["dimming"] as? [String: Any])?.double("brightness") { out["brightness"] = max(0.05, min(1, b / 100)) }
        let ct = light["color_temperature"] as? [String: Any]
        if ct?["mirek_valid"] as? Bool == true, let mirek = ct?.double("mirek") {
            // Limitado al blanco que la lámpara declara; sin declaración, el rango del panel.
            let kelvin = mirekRange(light).map { kelvinRange(mirek: $0) }
            out["temp"] = max(Double(kelvin?.min ?? 2200), min(Double(kelvin?.max ?? 6500), ColorMath.kelvin(mired: mirek)))
            out["color"] = NSNull()
        } else if let xy = (light["color"] as? [String: Any])?["xy"] as? [String: Any],
                  let x = xy.double("x"), let y = xy.double("y") {
            out["color"] = ColorMath.hex(x: x, y: y)
        }
        return out
    }

    /// Verdadero solo si el recurso no se declara desactivado ni su lectura inválida
    /// (`enabled` / `<algo>_valid` en falso). Que el campo no venga no invalida: hay
    /// bridges que no lo traen, y el informe sigue siendo el que el bridge da.
    static func readingIsValid(_ resource: [String: Any], block: [String: Any]?, validKey: String) -> Bool {
        if resource["enabled"] as? Bool == false { return false }
        if block?[validKey] as? Bool == false { return false }
        return true
    }

    static func temperature(_ sensor: [String: Any]) -> Double? {
        let t = sensor["temperature"] as? [String: Any]
        guard readingIsValid(sensor, block: t, validKey: "temperature_valid") else { return nil }
        return (t?["temperature_report"] as? [String: Any])?.double("temperature") ?? t?.double("temperature")
    }

    /// La fecha del último informe tal como la da el bridge (`changed`, ISO 8601), en
    /// hora local y en español; nil si no viene o no se entiende, y entonces no se
    /// enseña fecha ninguna en vez de inventarla.
    static func changedText(_ report: [String: Any]?) -> String? {
        guard let raw = report?["changed"] as? String, !raw.isEmpty else { return nil }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.dateFormat = "dd/MM/yyyy HH:mm"
        return formatter.string(from: date)
    }

    static func withChanged(_ text: String, report: [String: Any]?) -> String {
        guard let changed = changedText(report) else { return text }
        return "\(text) (último cambio \(changed))"
    }

    static func decimalText(_ value: Double, digits: Int = 1) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = digits
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func temperatureText(_ sensor: [String: Any]) -> String? {
        let block = sensor["temperature"] as? [String: Any]
        guard readingIsValid(sensor, block: block, validKey: "temperature_valid") else {
            return "temperatura sin lectura válida"
        }
        guard let value = temperature(sensor) else { return nil }
        let report = block?["temperature_report"] as? [String: Any]
        return withChanged("\(decimalText(value)) °C", report: report)
    }

    static func motionText(_ resource: [String: Any]) -> String? {
        let block = resource["motion"] as? [String: Any]
        guard readingIsValid(resource, block: block, validKey: "motion_valid") else {
            return "movimiento sin lectura válida"
        }
        let report = block?["motion_report"] as? [String: Any]
        guard let moving = report?["motion"] as? Bool ?? block?["motion"] as? Bool else { return nil }
        return withChanged(moving ? "movimiento" : "sin movimiento", report: report)
    }

    /// Abierto o cerrado según el último informe del bridge (`contact_report.state`:
    /// «contact» es cerrado y «no_contact» abierto), con la fecha de ese informe cuando
    /// la trae. Desactivado se dice tal cual; sin informe o con un estado desconocido no
    /// se afirma ni abierto ni cerrado.
    /// Abierta según el último informe; nil si está desactivado o
    /// el estado no consta (no se afirma ni abierta ni cerrada).
    static func contactAbierta(_ resource: [String: Any]) -> Bool? {
        if resource["enabled"] as? Bool == false { return nil }
        let report = resource["contact_report"] as? [String: Any]
        switch report?["state"] as? String {
        case "contact": return false
        case "no_contact": return true
        default: return nil
        }
    }

    /// Fecha del último informe (`changed`, ISO 8601) tal como la
    /// da el bridge; nil si no viene o no se entiende.
    static func changedDate(_ report: [String: Any]?) -> Date? {
        guard let raw = report?["changed"] as? String,
              !raw.isEmpty else { return nil }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime,
                                .withFractionalSeconds]
        return parser.date(from: raw)
            ?? ISO8601DateFormatter().date(from: raw)
    }

    static func contactText(_ resource: [String: Any]) -> String? {
        if resource["enabled"] as? Bool == false { return "sensor de contacto desactivado" }
        let report = resource["contact_report"] as? [String: Any]
        switch report?["state"] as? String {
        case "contact": return withChanged("contacto · cerrado", report: report)
        case "no_contact": return withChanged("contacto · abierto", report: report)
        default: return nil
        }
    }

    /// Número de botón dentro de su interruptor, si el bridge lo
    /// declara en `metadata.control_id`; sin declaración, nil y no
    /// se numera por orden de llegada como si constara.
    static func controlID(_ resource: [String: Any]) -> Int? {
        guard let value = (resource["metadata"] as? [String: Any])?
            .double("control_id"), value >= 0 else { return nil }
        return Int(value)
    }

    /// Fecha de un informe de botón/dial (`updated`, ISO 8601) en
    /// hora local; la fecha cero que el bridge pone en un botón
    /// nunca pulsado no es una fecha y no se enseña.
    static func updatedText(_ report: [String: Any]?) -> String? {
        guard let raw = report?["updated"] as? String, !raw.isEmpty
        else { return nil }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        guard let date, date.timeIntervalSince1970 > 0 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.dateFormat = "dd/MM/yyyy HH:mm"
        return formatter.string(from: date)
    }

    /// Último evento de un botón tal como lo declara el bridge
    /// (`button.button_report.event`, o `button_report` a secas en
    /// puentes que lo dan así): pulsación, pulsación larga,
    /// repetición o suelta, con la fecha del informe cuando viene.
    /// Sin informe o con un evento desconocido no se afirma que se
    /// haya pulsado: se dice que no consta.
    static func buttonText(_ resource: [String: Any]) -> String {
        let nombre = controlID(resource).map { "botón \($0)" } ?? "botón"
        if resource["enabled"] as? Bool == false {
            return "\(nombre) desactivado"
        }
        let boton = resource["button"] as? [String: Any]
        let report = (boton?["button_report"] as? [String: Any])
            ?? (resource["button_report"] as? [String: Any])
        let evento: String?
        switch report?["event"] as? String {
        case "initial_press": evento = "pulsación"
        case "long_press": evento = "pulsación larga"
        case "repeat": evento = "manteniendo"
        case "short_release": evento = "suelta corta"
        case "long_release": evento = "suelta larga"
        default: evento = nil
        }
        guard let evento else { return "\(nombre): sin pulsación registrada" }
        if let fecha = updatedText(report) {
            return "\(nombre): \(evento) (\(fecha))"
        }
        return "\(nombre): \(evento)"
    }

    /// Último giro de un dial (`relative_rotary.rotary_report`):
    /// sentido y acción solo si el bridge los declara, con fecha
    /// cuando la trae. Sin informe no se inventa un giro.
    static func rotaryText(_ resource: [String: Any]) -> String {
        if resource["enabled"] as? Bool == false {
            return "dial desactivado"
        }
        let bloque = resource["relative_rotary"] as? [String: Any]
        let report = (bloque?["rotary_report"] as? [String: Any])
            ?? (resource["rotary_report"] as? [String: Any])
        let rotacion = report?["rotation"] as? [String: Any]
        let direccion: String? = rotacion?["direction"] as? String
        let sentido: String?
        switch direccion {
        case "clock_wise": sentido = "a la derecha"
        case "counter_clock_wise": sentido = "a la izquierda"
        default: sentido = nil
        }
        guard report?["action"] as? String != nil || sentido != nil
        else { return "dial: sin giro registrado" }
        var texto = "dial: giro"
        if let sentido { texto += " \(sentido)" }
        if let fecha = updatedText(report) { texto += " (\(fecha))" }
        return texto
    }

    /// Lux desde el nivel logarítmico que declara Hue (`10000·log10(lux)+1`); el cero es
    /// el «sin luz» del bridge y no pasa por la fórmula (daría ~1 lux en la oscuridad).
    static func lux(level: Double) -> Double? {
        guard level >= 0, level <= 65535 else { return nil }
        if level == 0 { return 0 }
        return pow(10, (level - 1) / 10000)
    }

    static func lightLevelText(_ resource: [String: Any]) -> String? {
        let block = resource["light"] as? [String: Any]
        guard readingIsValid(resource, block: block, validKey: "light_level_valid") else {
            return "luz ambiental sin lectura válida"
        }
        let report = block?["light_level_report"] as? [String: Any]
        guard let level = report?.double("light_level") ?? block?.double("light_level"),
              let lux = lux(level: level) else { return nil }
        let text = lux < 10 ? decimalText(lux) : decimalText(lux.rounded(), digits: 0)
        return withChanged("luz ambiental \(text) lux", report: report)
    }

    static func batteryText(_ resource: [String: Any]) -> String? {
        let state = resource["power_state"] as? [String: Any]
        guard let level = state?.double("battery_level"), level >= 0, level <= 100 else { return nil }
        var text = "batería \(Int(level.rounded())) %"
        switch state?["battery_state"] as? String {
        case "low": text += " (baja)"
        case "critical": text += " (crítica)"
        default: break // «normal» o un estado desconocido: no se añade palabra alguna
        }
        return text
    }

    /// El rango de mirek que la lámpara declara en `color_temperature.mirek_schema`
    /// (`mirek_minimum` es su blanco más frío y `mirek_maximum` el más cálido), o nil si no
    /// lo declara o viene imposible: entonces no se inventa ningún rango.
    static func mirekRange(_ light: [String: Any]) -> (min: Double, max: Double)? {
        let schema = (light["color_temperature"] as? [String: Any])?["mirek_schema"] as? [String: Any]
        guard let lo = schema?.double("mirek_minimum"), let hi = schema?.double("mirek_maximum"),
              lo > 0, hi > lo else { return nil }
        return (lo, hi)
    }

    /// Ese rango en kelvin enteros para el panel: el mirek menor es el blanco más frío.
    static func kelvinRange(mirek range: (min: Double, max: Double)) -> (min: Int, max: Int) {
        (Int(ColorMath.kelvin(mired: range.max).rounded()), Int(ColorMath.kelvin(mired: range.min).rounded()))
    }

    static func lightBody(patch: [String: Any], mirekRange range: (min: Double, max: Double)? = nil) -> [String: Any] {
        var body: [String: Any] = [:]
        if let on = patch["on"] as? Bool { body["on"] = ["on": on] }
        if let b = patch["brightness"] as? Double { body["dimming"] = ["brightness": (b * 1000).rounded() / 10] }
        if let k = patch["temp"] as? Double {
            var mirek = ColorMath.mired(kelvin: k)
            if let range { mirek = max(range.min, min(range.max, mirek)) }
            body["color_temperature"] = ["mirek": Int(mirek.rounded())]
        }
        if let hex = patch["color"] as? String, let (x, y) = ColorMath.xy(hex) { body["color"] = ["xy": ["x": x, "y": y]] }
        return body
    }

    // MARK: - HTTP

    private func get(_ path: String) async throws -> [[String: Any]] {
        try Self.recursos(de: try await call("GET", path))
    }

    /// Los recursos de una respuesta CLIP v2, o un fallo si no se
    /// pueden leer: un `errors` con contenido es el bridge rechazando
    /// la lectura y un `data` que no es una lista de objetos no es un
    /// listado. Antes ambas cosas se convertían en lista vacía, así
    /// que un listado ilegible se enseñaba como «sin dispositivos» y
    /// borraba los conocidos. Una lista vacía legible (`data: []` sin
    /// errores) sí es «no hay ninguno» y se devuelve tal cual. Los
    /// recursos opcionales se piden con `try?`, así que un bridge que
    /// no los da sigue sin tumbar el listado principal.
    static func recursos(de respuesta: [String: Any]) throws -> [[String: Any]] {
        if let errores = respuesta["errors"] {
            guard let lista = errores as? [[String: Any]], lista.isEmpty else {
                let descripcion = (errores as? [[String: Any]])?.first?["description"] as? String
                throw ServiceFailure("Hue: \(descripcion ?? "el bridge rechazó la lectura")")
            }
        }
        guard let data = respuesta["data"] as? [[String: Any]] else {
            throw ServiceFailure("Hue: el bridge respondió sin un listado legible")
        }
        return data
    }

    private func call(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let config, let url = URL(string: "https://\(config.host)\(path)") else { throw ServiceFailure("Empareja un Hue Bridge primero") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(config.key, forHTTPHeaderField: "hue-application-key")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ServiceFailure("El Hue Bridge en \(config.host) no respondió: \(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 403 || status == 401 { throw ServiceFailure("El Hue Bridge ya no acepta la clave de este Mac. Emparejalo otra vez.") }
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard (200..<300).contains(status) else {
            let reason = ((json["errors"] as? [[String: Any]])?.first?["description"] as? String) ?? "estado \(status)"
            throw ServiceFailure("Hue: \(reason)")
        }
        return json
    }

    // MARK: - Stream de eventos

    private func listen() {
        stream?.cancel()
        guard let config, let url = URL(string: "https://\(config.host)/eventstream/clip/v2") else { return }
        stream = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                var request = URLRequest(url: url, timeoutInterval: 3600)
                request.setValue(config.key, forHTTPHeaderField: "hue-application-key")
                request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                do {
                    guard let session = self?.streamSession, let trust = self?.trust else { return }
                    let (bytes, _) = try await session.bytes(for: request, delegate: trust)
                    for try await line in bytes.lines where line.hasPrefix("data:") {
                        guard let self else { return }
                        let ids = self.watched.union(self.watched.flatMap { self.sensorSiblings[$0] ?? [] })
                        if ids.contains(where: { line.contains($0) }) { self.onChange?() }
                    }
                } catch {}
                try? await Task.sleep(nanoseconds: 10_000_000_000) // el bridge se reinició o se cayó el Wi-Fi
            }
        }
    }
}

/// Confía en el certificado autofirmado de cada Hue Bridge la primera vez, y solo en ese
/// certificado después.
final class BridgeTrust: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var pins: [String: String?] = [:]
    private var seen: [String: String] = [:]

    func pin(host: String, fingerprint: String?) {
        lock.lock(); defer { lock.unlock() }
        pins[Self.bare(host)] = .some(fingerprint)
    }

    func fingerprint(for host: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return seen[Self.bare(host)]
    }

    /// "192.168.1.2:8443" → "192.168.1.2", "[fe80::1]:443" → "fe80::1": lo que nombran los retos TLS.
    static func bare(_ host: String) -> String {
        if host.hasPrefix("["), let end = host.firstIndex(of: "]") {
            return String(host[host.index(after: host.startIndex)..<end])
        }
        let parts = host.split(separator: ":")
        return parts.count == 2 ? String(parts[0]) : host
    }

    // Una tarea en streaming (el stream de eventos) pregunta a su delegado de tarea, las demás al de la sesión.
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let host = challenge.protectionSpace.host
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let fingerprint = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
        lock.lock()
        let expected = pins[host]
        seen[host] = fingerprint
        lock.unlock()
        switch expected {
        case .none: completionHandler(.performDefaultHandling, nil)          // no es un bridge que conozcamos
        case .some(nil): completionHandler(.useCredential, URLCredential(trust: trust)) // emparejando ahora
        case .some(let pinned?):
            completionHandler(pinned == fingerprint ? .useCredential : .cancelAuthenticationChallenge,
                              pinned == fingerprint ? URLCredential(trust: trust) : nil)
        }
    }
}

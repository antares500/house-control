import Foundation

/// Todo lo que hay entre la interfaz y los dispositivos reales, compartido por la app del Mac
/// y la del iPhone: qué plataformas están conectadas (Smart Life, Home Assistant, Philips Hue,
/// Homebridge, Apple Home), qué dispositivo del plano se enlaza con qué dispositivo real,
/// enviar los cambios hechos en el panel y leer de vuelta el estado de los dispositivos.
@MainActor
public final class DeviceHub {
    public let log: EventLog
    /// Smart Life, en las compilaciones que lo incluyen (HouseSmartLife); nil en el resto.
    public let cloud: LinkedCloud?
    public let homeAssistant: HomeAssistantService
    public let hue: HueService
    public let homebridge: HomebridgeService
    public let roborock: RoborockService
    /// Los televisores emparejados con este dispositivo (Android TV, Samsung, LG, Roku, Cast), cada uno hablado directamente.
    public let tvs: TVService
    /// Apple Home: HomeKit en el iPhone, el catálogo del iPhone en el Mac.
    public let homeKit: DeviceService
    /// Servicios inyectados por la aplicación (los proveedores directos de
    /// HouseProvidersBridge: Aqara, Tapo, Xiaomi, Ring, SmartThings, 4HEAT,
    /// Ariston NET). HouseCore no conoce esas marcas; entran como
    /// `DeviceService` y participan en el listado, el sondeo del plano y
    /// los comandos igual que el resto. Sus credenciales no viajan entre
    /// dispositivos emparejados: cada aplicación conecta las suyas.
    public let serviciosExtra: [DeviceService]
    /// Las plataformas que no son Smart Life, por el id que usa `link.service` del plano.
    public var services: [DeviceService] {
        [homeAssistant, hue, homebridge, roborock, tvs, homeKit] + serviciosExtra
    }
    private func service(_ id: String) -> DeviceService? { services.first { $0.id == id } }
    /// Smart Life cuando forma parte de esta compilación y tiene sesión iniciada.
    private var connectedCloud: LinkedCloud? { cloud?.isConnected == true ? cloud : nil }
    /// Id de dispositivo de la app -> su enlace Smart Life, para los dispositivos del plano activo.
    private var links: [String: (kind: String, link: [String: Any])] = [:]
    /// Id de dispositivo de la app -> su enlace a otra plataforma.
    private struct Link {
        var kind: DeviceKind
        var service: String
        var id: String
        /// Un sensor de temperatura para la lectura de habitación de un aire, en cualquier plataforma.
        var sensor: (service: String, id: String)?
    }
    private var serviceLinks: [String: Link] = [:]
    /// Sensores de otras plataformas que informan de la habitación de un aire Smart Life.
    private var tuyaSensors: [String: (service: String, id: String)] = [:]
    private var refresh: Task<Void, Never>?
    /// El comando en curso para cada dispositivo real; el siguiente espera a que termine.
    private var commandTails: [String: Task<Void, Never>] = [:]

    /// Se llama después de que un comando falló de un modo que deja el panel descompasado con
    /// los dispositivos, para que el dueño pueda leer su estado otra vez.
    public var onStale: (() -> Void)?

    /// `secret(name)` es donde se guardan las credenciales de una plataforma («smartlife»,
    /// «homeassistant», «hue», «homebridge»); por defecto `<name>.json` en `directory`, legible solo
    /// por su usuario. `homeKit` es HomeKit en el iPhone; sin él, Apple Home es el catálogo que envió un iPhone emparejado.
    /// `cloud` crea el cliente Smart Life (`SmartLifePlatform.init` donde viene integrado).
    public init(directory: URL, secret: ((String) -> SecretStore)? = nil, homeKit: DeviceService? = nil,
                cloud: (@MainActor (URL, (String) -> SecretStore) -> LinkedCloud)? = nil,
                serviciosExtra: [DeviceService] = []) {
        let vault = secret ?? { FileSecretStore(url: directory.appendingPathComponent("\($0).json")) }
        log = EventLog(directory: directory)
        stampsURL = directory.appendingPathComponent("connections-sync.json")
        self.cloud = cloud?(directory, vault)
        homeAssistant = HomeAssistantService(vault: vault("homeassistant"))
        hue = HueService(vault: vault("hue"))
        homebridge = HomebridgeService(vault: vault("homebridge"))
        roborock = RoborockService(vault: vault("roborock"))
        tvs = TVService(vault: vault("tvs"))
        self.homeKit = homeKit ?? RemoteCatalogService(id: "homekit", title: "Apple Home",
                                                       file: directory.appendingPathComponent("homekit-devices.json"))
        self.serviciosExtra = serviciosExtra
        for service in services {
            service.onChange = { [weak self] in self?.scheduleRefresh() }
        }
    }

    /// Los cambios que informa una plataforma llegan en ráfagas: una lectura para todos.
    private func scheduleRefresh() {
        refresh?.cancel()
        refresh = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.onStale?()
        }
    }

    // MARK: - Enlaces

    public var isConnected: Bool { connectedCloud != nil || services.contains { $0.isConnected && $0.controlsDevices } }
    public var hasLinks: Bool { !links.isEmpty || !serviceLinks.isEmpty }
    /// Verdadero cuando hay siquiera algo que leer.
    public var canPoll: Bool {
        (connectedCloud != nil && !links.isEmpty)
            || serviceLinks.values.contains { service($0.service).map { $0.isConnected && $0.controlsDevices } ?? false }
    }
    public var linkedDeviceCount: Int { links.count + serviceLinks.values.filter { !$0.id.isEmpty }.count }

    /// Toma los enlaces de dispositivo de `plan`; nil (una demo incluida) significa que todo es simulado.
    public func setLinks(from plan: [String: Any]?) {
        links = [:]
        serviceLinks = [:]
        tuyaSensors = [:]
        defer { watchLinks() }
        guard let plan else { return }
        for (kind, key) in [("light", "lights"), ("ac", "acs"), ("camera", "cameras"), ("vacuum", "vacuums"), ("tv", "tvs"), ("objeto", "objetos")] {
            for device in plan[key] as? [[String: Any]] ?? [] {
                guard let id = device["id"] as? String else { continue }
                let sensor = Self.sensorLink(device["sensor"])
                if let link = device["link"] as? [String: Any], let service = link["service"] as? String,
                   let target = link["id"] as? String, !target.isEmpty {
                    serviceLinks[id] = Link(kind: DeviceKind(rawValue: kind) ?? .light, service: service, id: target, sensor: sensor)
                } else if cloud != nil, let link = device["tuya"] as? [String: Any],
                          let deviceId = link["deviceId"] as? String, !deviceId.isEmpty {
                    links[id] = (kind, link)
                    if let sensor { tuyaSensors[id] = sensor }
                } else if let sensor, kind == "ac" {
                    // Un aire simulado aún puede mostrar una temperatura de habitación real.
                    serviceLinks[id] = Link(kind: .ac, service: "", id: "", sensor: sensor)
                }
            }
        }
    }

    /// `{"service": "hue", "id": "…"}` en un plano.
    private static func sensorLink(_ value: Any?) -> (service: String, id: String)? {
        guard let sensor = value as? [String: Any], let service = sensor["service"] as? String,
              let id = sensor["id"] as? String, !id.isEmpty else { return nil }
        return (service, id)
    }

    /// Dice a cada plataforma cuáles de sus dispositivos usa el plano, para sus actualizaciones en directo.
    private func watchLinks() {
        var ids: [String: Set<String>] = [:]
        for link in serviceLinks.values {
            if !link.id.isEmpty { ids[link.service, default: []].insert(link.id) }
            if let sensor = link.sensor { ids[sensor.service, default: []].insert(sensor.id) }
        }
        for sensor in tuyaSensors.values { ids[sensor.service, default: []].insert(sensor.id) }
        for service in services { service.watch(ids[service.id] ?? []) }
    }

    // MARK: - Comandos

    /// Envía un cambio hecho en el panel al dispositivo real y cuenta al panel cómo fue, para
    /// que un cambio rechazado se pueda revertir allí. Los comandos a un dispositivo corren
    /// estrictamente uno tras otro, en el orden en que se llama a esto.
    public func command(_ message: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        if let id = message["id"] as? String, let link = serviceLinks[id], !link.id.isEmpty {
            commandService(link, appId: id, message, reply: reply)
            return
        }
        guard let cloud = connectedCloud, let id = message["id"] as? String, let entry = links[id],
              let deviceId = entry.link["deviceId"] as? String else {
            reply(["ok": true]) // dispositivo simulado: nada que enviar
            return
        }
        let patch = message["patch"] as? [String: Any] ?? [:]
        let state = message["state"] as? [String: Any] ?? [:]
        let previous = commandTails[deviceId]
        commandTails[deviceId] = Task { @MainActor in
            await previous?.value
            do {
                try await cloud.command(appId: id, kind: entry.kind, link: entry.link, patch: patch, state: state, log: log)
                reply(["ok": true])
            } catch let rejected as CommandRejection {
                reply(["error": rejected.message, "failed": rejected.fields])
            } catch {
                reply(["error": error.localizedDescription])
                // El panel mostró el cambio de forma optimista: traer de vuelta el estado real.
                onStale?()
            }
        }
    }

    private func commandService(_ link: Link, appId: String, _ message: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        guard let service = service(link.service), service.isConnected, service.controlsDevices else {
            reply(["ok": true]) // no alcanzable desde aquí (Apple Home en el Mac): simulado
            return
        }
        let patch = message["patch"] as? [String: Any] ?? [:]
        let state = message["state"] as? [String: Any] ?? [:]
        let key = "\(link.service):\(link.id)"
        let previous = commandTails[key]
        commandTails[key] = Task { @MainActor in
            await previous?.value
            let what = patch.keys.sorted().map { "\($0)=\(patch[$0] ?? "")" }.joined(separator: " ")
            do {
                try await service.send(kind: link.kind, id: link.id, patch: patch, state: state)
                log.write("\(appId) [\(service.title)] \(what) → ok")
                reply(["ok": true])
            } catch {
                log.write("\(appId) [\(service.title)] \(what) → \(error.localizedDescription)")
                reply(["error": error.localizedDescription])
                onStale?()
            }
        }
    }

    // MARK: - Estado

    /// Lo que los dispositivos enlazados informan ahora mismo, con la forma que acepta el
    /// `applyRemote` del panel. Nil cuando nada está conectado o no se pudo llegar a la nube.
    public func poll() async -> [String: Any]? {
        async let tuyaPart = pollCloud()
        async let servicePart = pollServices()
        let (fromTuya, fromServices) = await (tuyaPart, servicePart)
        guard fromTuya != nil || fromServices != nil else { return nil }
        var merged: [String: Any] = [:]
        for key in ["lights", "lightFeatures", "acs", "features", "cameras", "cameraFeatures", "vacuums", "vacuumFeatures", "tvs", "tvFeatures", "objetos", "datos"] {
            var section = fromTuya?[key] as? [String: Any] ?? [:]
            for (id, value) in fromServices?[key] as? [String: Any] ?? [:] {
                if var existing = section[id] as? [String: Any], let more = value as? [String: Any] {
                    existing.merge(more) { $1 }
                    section[id] = existing
                } else {
                    section[id] = value
                }
            }
            merged[key] = section
        }
        return merged
    }

    /// Home Assistant, Hue, Homebridge y Apple Home, a cada uno se le pregunta una vez por todos sus dispositivos enlazados.
    private func pollServices() async -> [String: Any]? {
        var wanted: [String: Set<String>] = [:]
        for link in serviceLinks.values {
            if !link.id.isEmpty { wanted[link.service, default: []].insert(link.id) }
            if let sensor = link.sensor { wanted[sensor.service, default: []].insert(sensor.id) }
        }
        for sensor in tuyaSensors.values { wanted[sensor.service, default: []].insert(sensor.id) }
        var readings: [String: [String: DeviceReading]] = [:]
        var answered = false
        for (serviceId, ids) in wanted {
            guard let service = service(serviceId), service.isConnected, service.controlsDevices,
                  let result = try? await service.read(ids) else { continue }
            readings[serviceId] = result
            answered = true
        }
        guard answered else { return nil }
        var lights: [String: Any] = [:], lightFeatures: [String: Any] = [:], acs: [String: Any] = [:], features: [String: Any] = [:]
        var cameras: [String: Any] = [:], cameraFeatures: [String: Any] = [:]
        var vacuums: [String: Any] = [:], vacuumFeatures: [String: Any] = [:]
        var tvs: [String: Any] = [:], tvFeatures: [String: Any] = [:]
        var objetos: [String: Any] = [:], datos: [String: Any] = [:]
        for (id, link) in serviceLinks {
            // Datos en su sitio de cualquier objeto enlazado (puerta,
            // ducha, sensor, y también luz/aire/cámara si su capacidad
            // los da): viajan aparte, por id del plano.
            if let lectura = readings[link.service]?[link.id],
               var suyos = lectura.datos {
                // Sin conexión, el actual es la última lectura, no
                // el estado de ahora: viaja marcado y el 3D lo
                // enseña como tal, sin girar la hoja ni encender
                // la pantalla del termómetro como si constara.
                if lectura.online == false {
                    suyos["online"] = false
                }
                datos[id] = suyos
            }
            if link.kind == .objeto, let reading = readings[link.service]?[link.id] {
                objetos[id] = ["online": reading.online]
                continue
            }
            if link.kind == .tv, let reading = readings[link.service]?[link.id] {
                tvs[id] = (reading.tv ?? [:]).merging(["online": reading.online]) { a, _ in a }
                if let known = reading.tvFeatures { tvFeatures[id] = known }
                continue
            }
            if link.kind == .camera, let reading = readings[link.service]?[link.id] {
                // Como tele y aspirador: `online` viaja siempre,
                // también cuando hay estado; sin él el objeto 3D
                // enseñaba «en directo» de una cámara sin conexión.
                cameras[id] = (reading.camera ?? [:])
                    .merging(["online": reading.online]) { a, _ in a }
                if let known = reading.cameraFeatures { cameraFeatures[id] = known }
                continue
            }
            if link.kind == .vacuum, let reading = readings[link.service]?[link.id] {
                vacuums[id] = (reading.vacuum ?? [:]).merging(["online": reading.online]) { a, _ in a }
                if let known = reading.vacuumFeatures { vacuumFeatures[id] = known }
                continue
            }
            let reading = readings[link.service]?[link.id]
            if link.kind == .light, let light = reading?.light, reading?.online != false { lights[id] = light }
            if link.kind == .light, let known = reading?.lightFeatures { lightFeatures[id] = known }
            if link.kind == .ac {
                var ac = reading?.online == false ? [:] : reading?.ac ?? [:]
                // Una temperatura de un sensor sin conexión no es la de ahora: no se usa.
                if let sensor = link.sensor, let reading = readings[sensor.service]?[sensor.id],
                   reading.online != false, let t = reading.temperature { ac["roomTemp"] = t }
                if !ac.isEmpty { acs[id] = ac }
                if let known = reading?.features { features[id] = known }
            }
        }
        for (id, sensor) in tuyaSensors {
            if let reading = readings[sensor.service]?[sensor.id], reading.online != false,
               let t = reading.temperature { acs[id] = ["roomTemp": t] }
        }
        return ["lights": lights, "lightFeatures": lightFeatures, "acs": acs, "features": features, "cameras": cameras, "cameraFeatures": cameraFeatures,
                "vacuums": vacuums, "vacuumFeatures": vacuumFeatures, "tvs": tvs, "tvFeatures": tvFeatures,
                "objetos": objetos, "datos": datos]
    }

    private func pollCloud() async -> [String: Any]? {
        guard let cloud = connectedCloud, !links.isEmpty else { return nil }
        return await cloud.poll(links)
    }

    // MARK: - Cámaras

    /// Una foto fija de la cámara `appId` del plano, en JPEG, desde la plataforma a la que está enlazada.
    public func cameraSnapshot(appId: String) async throws -> Data {
        if let link = serviceLinks[appId], link.kind == .camera, !link.id.isEmpty {
            guard let source = service(link.service) as? CameraSource, service(link.service)?.isConnected == true else {
                throw ServiceFailure("Conecta \(service(link.service)?.title ?? link.service) para ver esta cámara")
            }
            return try await source.cameraSnapshot(link.id)
        }
        if let cloud = connectedCloud, let entry = links[appId], entry.kind == "camera", let deviceId = entry.link["deviceId"] as? String {
            return try await cloud.cameraSnapshot(deviceId: deviceId)
        }
        throw ServiceFailure("Esta cámara no está enlazada a una plataforma conectada")
    }

    /// Una emisión en directo de la cámara `appId` del plano, o nil cuando su plataforma no tiene para ella.
    public func cameraStream(appId: String) async throws -> CameraStream? {
        if let link = serviceLinks[appId], link.kind == .camera, !link.id.isEmpty {
            guard let source = service(link.service) as? CameraSource, service(link.service)?.isConnected == true else { return nil }
            return try await source.cameraStream(link.id)
        }
        if let cloud = connectedCloud, let entry = links[appId], entry.kind == "camera", let deviceId = entry.link["deviceId"] as? String {
            return try await cloud.cameraStream(deviceId: deviceId)
        }
        return nil
    }

    /// Cada dispositivo de cada plataforma conectada, en los términos del editor, más lo que salió
    /// mal con las plataformas a las que no se pudo preguntar.
    public func allDevices() async -> (devices: [[String: Any]], errors: [String: String]) {
        var devices: [[String: Any]] = []
        var errors: [String: String] = [:]
        if let cloud = connectedCloud {
            do {
                devices += try await cloud.devices()
            } catch {
                errors["smartlife"] = error.localizedDescription
            }
        }
        for service in services where service.isConnected {
            do {
                devices += try await service.devices().map { $0.dictionary(service: service.id) }
            } catch {
                errors[service.id] = error.localizedDescription
            }
        }
        return (devices, errors)
    }

    /// Lo que el editor y los ajustes muestran de cada plataforma.
    public var servicesInfo: [String: Any] {
        var out: [String: Any] = [:]
        if let cloud { out["smartlife"] = cloud.info }
        for service in services { out[service.id] = service.info }
        return out
    }

    // MARK: - Conexiones compartidas entre el Mac y sus iPhones

    /// Las plataformas cuya conexión viaja entre dispositivos emparejados. (Apple Home es del
    /// propio móvil; una sesión Smart Life no se puede compartir, Tuya rota sus tokens.)
    public static let shareablePlatforms = ["homeassistant", "hue", "homebridge", "roborock", "tv"]

    /// Cuándo se conectó o desconectó por última vez cada plataforma compartible en este
    /// dispositivo, o se adoptó de otro: el lado más nuevo gana cuando dos dispositivos discrepan.
    private var stamps: [String: Double] {
        get {
            guard let data = try? Data(contentsOf: stampsURL),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Double] else { return [:] }
            return json
        }
        set { try? JSONSerialization.data(withJSONObject: newValue).write(to: stampsURL, options: .atomic) }
    }
    private let stampsURL: URL

    private func shareable(_ id: String) -> [String: Any]? {
        switch id {
        case "homeassistant": homeAssistant.shareable
        case "hue": hue.shareable
        case "homebridge": homebridge.shareable
        case "roborock": roborock.shareable
        case "tv": tvs.shareable
        default: nil
        }
    }

    /// Conecta Home Assistant (comprobando antes la dirección y el token) y recuerda cuándo.
    public func connectHomeAssistant(url: String, token: String) async throws {
        try await homeAssistant.connect(url: url, token: token)
        stamp("homeassistant")
    }

    /// Se empareja con un Hue Bridge; lanza `HueService.ButtonNotPressed` hasta que se pulsa su botón.
    public func pairHue(host: String, bridgeId: String?, name: String?) async throws {
        try await hue.pair(host: host, bridgeId: bridgeId, name: name)
        stamp("hue")
    }

    /// Inicia sesión en una interfaz Homebridge; lanza `HomebridgeService.CodeRequired` cuando la
    /// cuenta tiene inicio en dos pasos y no se dio código.
    public func connectHomebridge(url: String, username: String, password: String, code: String?) async throws {
        try await homebridge.connect(url: url, username: username, password: password, code: code)
        stamp("homebridge")
    }

    /// Pide a Roborock que envíe por correo un código de inicio de sesión; `connectRoborock` lo recibe.
    public func roborockRequestCode(email: String) async throws {
        try await roborock.requestCode(email: email)
    }

    /// Inicia sesión en Roborock con el código enviado por correo.
    public func connectRoborock(email: String, code: String) async throws {
        try await roborock.connect(email: email, code: code)
        stamp("roborock")
    }

    /// Los mensajes de televisor del editor: «tv.discover» (televisores en esta red), «tv.pair»
    /// (`kind`, `host`, `port`, `name`, `model`, `maker`, `castHost`), «tv.code» (`code`, el de la
    /// pantalla del televisor), «tv.cancel» y «tv.remove» (`id`). Responde la info de los servicios
    /// (o `found`); nil para un mensaje que no va de televisores.
    public func handleTV(_ name: String, _ m: [String: Any]) async throws -> [String: Any]? {
        let text = { (key: String) -> String? in (m[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        switch name {
        case "tv.discover":
            return ["found": await tvs.discover()]
        case "tv.pair":
            _ = try await tvs.pair(kind: text("kind") ?? "", host: text("host") ?? "", port: (m["port"] as? NSNumber)?.intValue,
                                   name: text("name"), model: text("model"), maker: text("maker"), castHost: text("castHost"))
            if !tvs.isPairing { stamp("tv") }
        case "tv.code":
            _ = try await tvs.finishPairing(code: text("code") ?? "")
            stamp("tv")
        case "tv.cancel":
            tvs.cancelPairing()
        case "tv.remove":
            tvs.remove(text("id") ?? "")
            stamp("tv")
        default:
            return nil
        }
        return servicesInfo
    }

    /// Desconecta una plataforma; con Home Assistant, Hue y Homebridge los dispositivos emparejados la siguen.
    public func disconnect(service id: String) {
        services.first { $0.id == id }?.disconnect()
        if Self.shareablePlatforms.contains(id) { stamp(id) }
    }

    private func stamp(_ id: String) {
        var all = stamps
        all[id] = max(Date().timeIntervalSince1970, (all[id] ?? 0) + 0.001)
        stamps = all
    }

    /// Las conexiones de Home Assistant, Hue y Homebridge de este dispositivo para sus
    /// dispositivos emparejados: la dirección y el token / clave del bridge / inicio de sesión más cuándo se pusieron, o `removed` tras una desconexión.
    public var shareableConnections: [String: Any] {
        let known = stamps
        var out: [String: Any] = [:]
        for id in Self.shareablePlatforms {
            let updated = known[id] ?? 0
            if var config = shareable(id) {
                config["updated"] = updated
                out[id] = config
            } else if updated > 0 {
                out[id] = ["removed": true, "updated": updated]
            }
        }
        return out
    }

    /// Toma lo que compartió otro dispositivo, plataforma a plataforma, donde es más nuevo que lo
    /// que tiene este. Una plataforma ausente de `shared` se deja en paz. Devuelve verdadero cuando
    /// una conexión cambió aquí.
    @discardableResult
    public func adoptConnections(_ shared: [String: Any]) -> Bool {
        var known = stamps
        var changed = false
        for id in Self.shareablePlatforms {
            guard let incoming = shared[id] as? [String: Any] else { continue }
            let theirs = (incoming["updated"] as? NSNumber)?.doubleValue ?? 0
            let ours = known[id]
            // Un par sin marcas (una versión antigua) solo rellena lo que nunca se puso aquí.
            let newer = theirs > 0 ? theirs > (ours ?? 0) : (ours ?? 0) == 0
            guard newer else { continue }
            let before = shareable(id).map { NSDictionary(dictionary: $0) }
            if incoming["removed"] as? Bool == true {
                services.first { $0.id == id }?.disconnect()
            } else if id == "homeassistant" {
                homeAssistant.adopt(incoming)
            } else if id == "homebridge" {
                homebridge.adopt(incoming)
            } else if id == "roborock" {
                roborock.adopt(incoming)
            } else if id == "tv" {
                tvs.adopt(incoming)
            } else {
                hue.adopt(incoming)
            }
            known[id] = theirs
            if shareable(id).map({ NSDictionary(dictionary: $0) }) != before { changed = true }
        }
        stamps = known
        return changed
    }
}

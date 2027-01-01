import CryptoKit
import Foundation

/// Un Philips Hue Bridge en la red local, por su propia API (CLIP v2). Sin nube y sin cuenta:
/// el bridge entrega una clave cuando se pulsa su botón redondo. Las lámparas Hue se vuelven
/// las lámparas del plano; la temperatura que informan los sensores de movimiento Hue puede
/// hacer de lectura de habitación de un aire. El stream de eventos del bridge avisa al concentrador al momento cuando una lámpara cambia en otro sitio.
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
    /// El rango de blanco que cada lámpara declara (`mirek_schema`), recordado al listar o leer:
    /// al escribir hay que limitar el mirek a ese rango, y el envío solo trae el id y el cambio.
    private var mirekRanges: [String: (min: Double, max: Double)] = [:]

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
        // Movimiento y batería de los sensores: si un bridge viejo no los da, el listado sigue.
        async let motions = try? get("/clip/v2/resource/motion")
        async let powers = try? get("/clip/v2/resource/device_power")
        let (lightList, roomList, sensorList, deviceList, linkList) = try await (lights, rooms, sensors, hardware, links)
        let motionList = await motions ?? []
        let powerList = await powers ?? []

        let roomOf = Self.roomIndex(roomList)
        let deviceName = Dictionary(deviceList.compactMap { d -> (String, String)? in
            guard let id = d["id"] as? String, let name = (d["metadata"] as? [String: Any])?["name"] as? String else { return nil }
            return (id, name)
        }, uniquingKeysWith: { a, _ in a })
        let offline = Set(linkList.compactMap { l -> String? in
            (l["status"] as? String) == "connected" ? nil : (l["owner"] as? [String: Any])?["rid"] as? String
        })

        var out: [ServiceDevice] = []
        for light in lightList {
            guard var device = Self.device(fromLight: light) else { continue }
            if let range = Self.mirekRange(light) { mirekRanges[device.id] = range }
            let owner = (light["owner"] as? [String: Any])?["rid"] as? String ?? ""
            device.room = roomOf[owner]
            device.online = !offline.contains(owner)
            out.append(device)
        }
        // El mismo sensor físico informa temperatura, movimiento y batería en recursos
        // distintos del bridge, unidos por el dueño (`owner.rid`).
        let motionOf = Dictionary(motionList.compactMap { m -> (String, Bool)? in
            guard let owner = (m["owner"] as? [String: Any])?["rid"] as? String,
                  let moving = ((m["motion"] as? [String: Any])?["motion_report"] as? [String: Any])?["motion"] as? Bool
            else { return nil }
            return (owner, moving)
        }, uniquingKeysWith: { a, _ in a })
        let batteryOf = Dictionary(powerList.compactMap { p -> (String, Int)? in
            guard let owner = (p["owner"] as? [String: Any])?["rid"] as? String,
                  let level = ((p["power_state"] as? [String: Any])?["battery_level"] as? NSNumber)?.intValue
            else { return nil }
            return (owner, level)
        }, uniquingKeysWith: { a, _ in a })
        for sensor in sensorList {
            guard let id = sensor["id"] as? String else { continue }
            let owner = (sensor["owner"] as? [String: Any])?["rid"] as? String ?? ""
            var device = ServiceDevice(id: id, name: deviceName[owner] ?? "Sensor Hue", kind: .sensor, room: roomOf[owner])
            var parts = ["sensor de temperatura"]
            if let moving = motionOf[owner] { parts.append(moving ? "movimiento ahora" : "sin movimiento") }
            if let battery = batteryOf[owner] { parts.append("batería \(battery) %") }
            device.detail = parts.joined(separator: " · ")
            device.online = !offline.contains(owner)
            out.append(device)
        }
        return out.sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) }
    }

    public func read(_ ids: Set<String>) async throws -> [String: DeviceReading] {
        guard !ids.isEmpty else { return [:] }
        async let lights = get("/clip/v2/resource/light")
        async let sensors = get("/clip/v2/resource/temperature")
        let (lightList, sensorList) = try await (lights, sensors)
        var out: [String: DeviceReading] = [:]
        for light in lightList {
            guard let id = light["id"] as? String, ids.contains(id) else { continue }
            var features: [String: Any]?
            if let range = Self.mirekRange(light) {
                mirekRanges[id] = range
                let kelvin = Self.kelvinRange(mirek: range)
                features = ["tempMin": kelvin.min, "tempMax": kelvin.max]
            }
            out[id] = DeviceReading(light: Self.lightState(light), lightFeatures: features)
        }
        for sensor in sensorList {
            guard let id = sensor["id"] as? String, ids.contains(id) else { continue }
            out[id] = DeviceReading(temperature: Self.temperature(sensor))
        }
        return out
    }

    public func send(kind: DeviceKind, id: String, patch: [String: Any], state: [String: Any]) async throws {
        guard kind == .light else { throw ServiceFailure("Hue no tiene aires acondicionados") }
        let body = Self.lightBody(patch: DeviceKind.withPower(patch, state: state), mirekRange: mirekRanges[id])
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
        guard let id = light["id"] as? String else { return nil }
        let name = (light["metadata"] as? [String: Any])?["name"] as? String ?? "Luz Hue"
        var device = ServiceDevice(id: id, name: name, kind: .light)
        var caps: [String] = []
        if light["dimming"] != nil { caps.append("brightness") }
        if light["color_temperature"] != nil { caps.append("temp") }
        if light["color"] != nil { caps.append("color") }
        device.capabilities = caps
        let archetype = (light["metadata"] as? [String: Any])?["archetype"] as? String ?? "light"
        // El enchufe inteligente Hue entra como recurso de luz, pero el bridge lo declara:
        // con arquetipo «plug» es un enchufe del plano (solo encendido/apagado, sin
        // deslizador ni color), se llame como se llame; sin esa declaración no se adivina.
        device.outlet = archetype == "plug"
        device.detail = device.outlet
            ? "enchufe · encendido/apagado"
            : "\(archetype.replacingOccurrences(of: "_", with: " ")) · " + (caps.isEmpty ? "encendido/apagado" : caps.joined(separator: ", "))
        // El blanco real de esta lámpara, si lo declara: viaja como funciones para que el
        // editor y la hoja de luz limiten el deslizador a él en vez del 2200–6500 fijo.
        if let range = mirekRange(light) {
            let kelvin = kelvinRange(mirek: range)
            device.features = ["tempMin": kelvin.min, "tempMax": kelvin.max]
            device.detail += " · blanco \(kelvin.min)–\(kelvin.max) K"
        }
        return device
    }

    static func lightState(_ light: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        if let on = (light["on"] as? [String: Any])?["on"] as? Bool { out["on"] = on }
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

    static func temperature(_ sensor: [String: Any]) -> Double? {
        let t = sensor["temperature"] as? [String: Any]
        return (t?["temperature_report"] as? [String: Any])?.double("temperature") ?? t?.double("temperature")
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
        try await call("GET", path)["data"] as? [[String: Any]] ?? []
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
                        if self.watched.contains(where: { line.contains($0) }) { self.onChange?() }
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

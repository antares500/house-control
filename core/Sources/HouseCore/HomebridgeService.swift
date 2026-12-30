import Foundation

/// Un servidor Homebridge en la red local, por la API REST de su interfaz web
/// (homebridge-config-ui-x, puerto 8581 por defecto). Homebridge trae cientos de marcas a
/// HomeKit por sus plugins; sus accesorios son servicios HomeKit, así que lámparas, enchufes,
/// interruptores, heater-coolers, termostatos, termómetros y televisores (un servicio
/// Television con su altavoz y entradas, como hacen los plugins de LG, Samsung, Sony y Android TV)
/// mapean exactamente como los de Apple Home.
///
/// La interfaz entrega un token de sesión por un usuario y contraseña, válido ocho horas por
/// defecto, así que las credenciales se guardan para volver a entrar cuando caduca. Controlar
/// accesorios necesita el «accessory control» de Homebridge (modo inseguro, `-I`), que
/// hb-service enciende por defecto. El canal socket.io de la interfaz avisa al concentrador al momento cuando algo cambia.
@MainActor
public final class HomebridgeService: DeviceService {
    public let id = "homebridge"
    public let title = "Homebridge"
    public var onChange: (() -> Void)?

    struct Config: Codable {
        /// "http://homebridge.local:8581": la dirección de la interfaz.
        var url: String
        /// Nil cuando la interfaz no tiene inicio de sesión (auth: none).
        var username: String?
        var password: String?
        var token: String?
        var name: String?
        var version: String?
        /// SHA-256 del certificado de la interfaz cuando se sirve por HTTPS (autofirmado por regla):
        /// se confía en el primer uso y se comprueba desde entonces.
        var certificate: String?
        /// La cuenta tiene inicio en dos pasos: una sesión caducada necesita al dueño otra vez.
        var twoFactor: Bool?
    }

    /// La interfaz pidió el código de una app autenticadora.
    public struct CodeRequired: LocalizedError {
        public var errorDescription: String? { "Introduce el código de seis dígitos de tu app autenticadora." }
    }

    /// La interfaz rechazó el usuario y la contraseña guardados.
    public struct WrongCredentials: LocalizedError {
        public var errorDescription: String? { "Homebridge no aceptó este usuario y contraseña (o el código)." }
    }

    private let vault: SecretStore
    private var config: Config?
    private let trust = BridgeTrust()
    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var socketRetry: Task<Void, Never>?
    private var watched: Set<String> = []
    private var changePending = false
    /// Los servicios de la última lista, por uniqueId: lo que cada uno puede hacer y sus últimos valores.
    private var catalog: [String: Entry] = [:]
    /// Lámparas puestas por última vez en una temperatura de blanco (true) o en un color (false) desde esta app.
    private var whiteMode: [String: Bool] = [:]
    /// El inicio de sesión en curso, compartido por cada petición que encontró la sesión caducada.
    private var signingIn: Task<String, Error>?
    /// Se pone cuando la sesión caducó y no se pudo renovar sin el dueño.
    public private(set) var needsSignIn = false

    public init(vault: SecretStore) {
        self.vault = vault
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        session = URLSession(configuration: configuration, delegate: trust, delegateQueue: nil)
        config = vault.read().flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
        if let config {
            pinCertificate(config)
            listen()
        }
    }

    public var isConnected: Bool { config != nil }

    public var info: [String: Any] {
        guard let config else { return ["connected": false] }
        var out: [String: Any] = ["connected": true, "url": config.url, "name": config.name ?? "Homebridge",
                                  "version": config.version ?? "", "user": config.username ?? ""]
        if needsSignIn { out["expired"] = true }
        return out
    }

    /// Para los dispositivos emparejados: el Mac y sus iPhones comparten la conexión por su enlace cifrado.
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
        guard incoming.url != config?.url || incoming.username != config?.username || incoming.password != config?.password
                || incoming.token != config?.token || incoming.name != config?.name else { return }
        config = incoming
        needsSignIn = false
        vault.write(data)
        pinCertificate(incoming)
        catalog = [:]
        listen()
    }

    public func disconnect() {
        config = nil
        vault.write(nil)
        catalog = [:]
        needsSignIn = false
        socketRetry?.cancel()
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    public func watch(_ ids: Set<String>) { watched = ids }

    // MARK: - Conectar

    /// Comprueba la dirección, inicia sesión (o toma la sesión abierta de una interfaz sin
    /// inicio), comprueba que los accesorios se pueden controlar y lo guarda todo.
    /// Lanza `CodeRequired` cuando la cuenta tiene inicio en dos pasos y `code` está vacío.
    public func connect(url raw: String, username: String, password: String, code: String? = nil) async throws {
        let url = try Self.normalize(raw)
        var candidate = Config(url: url)
        if url.hasPrefix("https://"), let host = URL(string: url)?.host { trust.pin(host: host, fingerprint: nil) }
        let settings: [String: Any]
        do {
            settings = try await call("GET", "/api/auth/settings", config: candidate, signIn: false) as? [String: Any] ?? [:]
        } catch let failure as ServiceFailure where failure.message.contains("respondió 404") {
            throw ServiceFailure("\(url) no es la interfaz de Homebridge. Usa la dirección con la que abres la página web de Homebridge (puerto 8581 por defecto).")
        }
        let env = settings["env"] as? [String: Any] ?? [:]
        guard env["homebridgeVersion"] != nil || env["packageName"] as? String == "homebridge-config-ui-x" else {
            throw ServiceFailure("\(url) respondió, pero no como la interfaz de Homebridge.")
        }
        candidate.name = (env["homebridgeInstanceName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        candidate.version = env["homebridgeVersion"] as? String
        if let host = URL(string: url)?.host { candidate.certificate = trust.fingerprint(for: host) }

        let formAuth = settings["formAuth"] as? Bool ?? true
        if formAuth {
            let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !user.isEmpty, !password.isEmpty else { throw ServiceFailure("Introduce el usuario y la contraseña con los que entras en Homebridge.") }
            candidate.username = user
            candidate.password = password
            let otp = code?.filter(\.isNumber)
            candidate.twoFactor = otp?.isEmpty == false
            candidate.token = try await signIn(candidate, code: otp)
        } else {
            candidate.token = try await signIn(candidate, code: nil)
        }

        // Sin control de accesorios la lista se rechaza: decir cómo encenderlo.
        let list = try await call("GET", "/api/accessories", config: candidate, signIn: false) as? [[String: Any]] ?? []
        config = candidate
        needsSignIn = false
        vault.write(try? JSONEncoder().encode(candidate))
        remember(list)
        listen()
    }

    /// "homebridge.local" → "http://homebridge.local:8581".
    static func normalize(_ raw: String) throws -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { throw ServiceFailure("Introduce la dirección de tu Homebridge, por ejemplo homebridge.local:8581") }
        if !s.contains("://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), url.host != nil, ["http", "https"].contains(url.scheme ?? "") else {
            throw ServiceFailure("«\(raw)» no es una dirección web")
        }
        if url.port == nil, url.scheme == "http" { s += ":8581" } // el puerto por defecto de la interfaz, que la gente omite
        return s
    }

    private func pinCertificate(_ config: Config) {
        guard config.url.hasPrefix("https://"), let host = URL(string: config.url)?.host else { return }
        trust.pin(host: host, fingerprint: config.certificate)
    }

    /// Un token de sesión nuevo: el inicio del usuario, o la sesión abierta de una interfaz sin él.
    private func signIn(_ config: Config, code: String?) async throws -> String {
        let answer: [String: Any]
        if let username = config.username {
            var body: [String: Any] = ["username": username, "password": config.password ?? ""]
            if let code, !code.isEmpty { body["otp"] = code }
            answer = try await call("POST", "/api/auth/login", body: body, config: config, signIn: false) as? [String: Any] ?? [:]
        } else {
            answer = try await call("POST", "/api/auth/noauth", config: config, signIn: false) as? [String: Any] ?? [:]
        }
        guard let token = answer["access_token"] as? String, !token.isEmpty else {
            throw ServiceFailure("Homebridge no entregó una sesión.")
        }
        return token
    }

    /// La sesión caducó: volver a entrar con las credenciales guardadas, una vez para cada
    /// petición que lo notó. Las cuentas con dos pasos no se pueden renovar sin el dueño.
    private func renewSession() async throws -> String {
        if let signingIn { return try await signingIn.value }
        guard let config else { throw ServiceFailure("Conecta Homebridge primero") }
        let task = Task { @MainActor () throws -> String in
            if config.twoFactor == true { throw CodeRequired() }
            return try await signIn(config, code: nil)
        }
        signingIn = task
        defer { signingIn = nil }
        do {
            let token = try await task.value
            self.config?.token = token
            if let current = self.config { vault.write(try? JSONEncoder().encode(current)) }
            needsSignIn = false
            return token
        } catch {
            // Solo un rechazo necesita al dueño; un Homebridge inalcanzable simplemente reintenta después.
            if error is CodeRequired || error is WrongCredentials { needsSignIn = true }
            if error is CodeRequired {
                throw ServiceFailure("Homebridge pide un código de dos pasos para volver a entrar. Conéctalo otra vez en Conexiones → Homebridge.")
            }
            throw error
        }
    }

    // MARK: - Dispositivos

    public func devices() async throws -> [ServiceDevice] {
        let list = try await call("GET", "/api/accessories") as? [[String: Any]] ?? []
        remember(list)
        return list.compactMap(Self.device(from:)).sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) }
    }

    public func read(_ ids: Set<String>) async throws -> [String: DeviceReading] {
        guard !ids.isEmpty else { return [:] }
        let list = try await call("GET", "/api/accessories") as? [[String: Any]] ?? []
        remember(list)
        var out: [String: DeviceReading] = [:]
        for id in ids {
            guard let entry = catalog[id] else { continue }
            out[id] = Self.reading(entry, whiteMode: whiteMode[id])
        }
        return out
    }

    public func send(kind: DeviceKind, id: String, patch: [String: Any], state: [String: Any]) async throws {
        if catalog[id] == nil { remember(try await call("GET", "/api/accessories") as? [[String: Any]] ?? []) }
        guard let entry = catalog[id] else { throw ServiceFailure("Este dispositivo ya no está en Homebridge") }
        if entry.kind == .television { return try await sendTV(id: id, entry: entry, patch: patch, state: state) }
        let has = Set(entry.types.keys)
        let writes = kind == .light
            ? HomeKitMapper.lightWrites(DeviceKind.withPower(patch, state: state), kind: entry.kind, has: has, limits: entry.limits)
            : HomeKitMapper.acWrites(patch, state: state, kind: entry.kind, has: has, limits: entry.limits)
        if patch["temp"] != nil { whiteMode[id] = true }
        if patch["color"] is String { whiteMode[id] = false }
        for (name, value) in writes {
            guard let type = entry.types[name] else { continue }
            let path = "/api/accessories/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)"
            let updated = try await call("PUT", path, body: ["characteristicType": type, "value": value])
            if let service = updated as? [String: Any], let fresh = Self.entry(from: service) { catalog[id] = fresh }
        }
    }

    /// Las escrituras de un televisor van a su servicio Television o a su altavoz, cada uno su propio servicio en la API de la interfaz.
    private func sendTV(id: String, entry: Entry, patch: [String: Any], state: [String: Any]) async throws {
        let writes = HomeKitMapper.tvWrites(patch, state: state, has: Set(entry.types.keys),
                                            speakerHas: entry.speaker.map { Set($0.types.keys) }, inputs: Self.inputs(of: entry))
        for (part, name, value) in writes {
            let target = part == .speaker ? entry.speaker : Linked(id: id, types: entry.types, values: entry.values)
            guard let target, let type = target.types[name] else { continue }
            let path = "/api/accessories/\(target.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? target.id)"
            let updated = try await call("PUT", path, body: ["characteristicType": type, "value": value])
            guard let service = updated as? [String: Any], var current = catalog[id] else { continue }
            if part == .speaker, let fresh = Self.linked(from: service) {
                current.speaker = fresh
            } else if let fresh = Self.entry(from: service) {
                current.types = fresh.types
                current.values = fresh.values
            }
            catalog[id] = current
        }
    }

    // MARK: - Mapeo

    /// Un servicio HomeKit tal como lo lista la interfaz de Homebridge, en los términos de `HomeKitMapper`.
    struct Entry {
        var kind: HomeKitMapper.Kind
        /// Nombre corto ("on", "brightness"…) → el nombre de tipo HomeKit de la característica ("On").
        var types: [String: String]
        var values: [String: Any]
        var limits: [String: (Double, Double)]
        /// Los valores de estado objetivo que acepta un aire, cuando lo dice.
        var validModes: [Int]?
        /// El Television Speaker y los Input Sources de un televisor: servicios propios, encontrados por `entries`.
        var speaker: Linked?
        var inputs: [Linked] = []
    }

    /// Un servicio que pertenece a un televisor (su altavoz, una entrada): su uniqueId y características.
    struct Linked {
        var id: String
        var types: [String: String]
        var values: [String: Any]
        var name: String?
    }

    static func entry(from service: [String: Any]) -> Entry? {
        guard let uuid = service["uuid"] as? String, let kind = HomeKitMapper.kind(ofService: uuid) else { return nil }
        var entry = Entry(kind: kind, types: [:], values: [:], limits: [:])
        for c in service["serviceCharacteristics"] as? [[String: Any]] ?? [] {
            guard let uuid = c["uuid"] as? String, let name = HomeKitMapper.name(ofCharacteristic: uuid),
                  let type = c["type"] as? String else { continue }
            entry.types[name] = type
            if let value = c["value"], !(value is NSNull) { entry.values[name] = value }
            if let lo = c.double("minValue"), let hi = c.double("maxValue") { entry.limits[name] = (lo, hi) }
            if name == "targetState" || name == "targetHeatingCooling" {
                entry.validModes = (c["validValues"] as? [NSNumber])?.map(\.intValue)
            }
        }
        return entry
    }

    static func linked(from service: [String: Any]) -> Linked? {
        guard let id = service["uniqueId"] as? String else { return nil }
        var part = Linked(id: id, types: [:], values: [:], name: (service["serviceName"] as? String).flatMap { $0.isEmpty ? nil : $0 })
        for c in service["serviceCharacteristics"] as? [[String: Any]] ?? [] {
            guard let uuid = c["uuid"] as? String, let name = HomeKitMapper.name(ofCharacteristic: uuid),
                  let type = c["type"] as? String else { continue }
            part.types[name] = type
            if let value = c["value"], !(value is NSNull) { part.values[name] = value }
        }
        return part
    }

    /// Cada servicio que el panel puede usar, por uniqueId, con el altavoz y entradas de cada
    /// Television adjuntos: los servicios del mismo accesorio que enlaza, o (los plugins suelen
    /// dejar el altavoz sin enlazar) los únicos del accesorio.
    static func entries(from list: [[String: Any]]) -> [String: Entry] {
        func accessory(_ s: [String: Any]) -> String {
            let instance = s["instance"] as? [String: Any]
            return "\(instance?["username"] as? String ?? "")|\((s["aid"] as? NSNumber)?.intValue ?? -1)"
        }
        func uuid(_ s: [String: Any]) -> String { (s["uuid"] as? String ?? "").uppercased() }
        var out: [String: Entry] = [:]
        for service in list {
            guard let id = service["uniqueId"] as? String, var entry = entry(from: service) else { continue }
            if entry.kind == .television {
                let key = accessory(service)
                let siblings = list.filter { accessory($0) == key }
                let links = Set((service["linked"] as? [NSNumber] ?? []).map(\.intValue))
                func pick(_ type: String) -> [[String: Any]] {
                    let all = siblings.filter { uuid($0) == type }
                    let linked = all.filter { links.contains(($0["iid"] as? NSNumber)?.intValue ?? -1) }
                    return linked.isEmpty ? all : linked
                }
                entry.speaker = pick(HomeKitMapper.televisionSpeaker).first.flatMap(linked(from:))
                entry.inputs = pick(HomeKitMapper.inputSource).compactMap(linked(from:))
            }
            out[id] = entry
        }
        return out
    }

    /// Las entradas de un televisor tal como las lista el panel: las configuradas que el usuario no ocultó.
    static func inputs(of entry: Entry) -> [[String: String]] {
        entry.inputs.compactMap { HomeKitMapper.tvInput($0.values, name: $0.name) }
    }

    static func device(from service: [String: Any]) -> ServiceDevice? {
        guard let id = service["uniqueId"] as? String, let entry = entry(from: service) else { return nil }
        let information = service["accessoryInformation"] as? [String: Any] ?? [:]
        let name = (service["serviceName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? information["Name"] as? String ?? "Dispositivo Homebridge"
        // El nombre de un televisor en la app Casa es su ConfiguredName.
        let configured = entry.kind == .television ? (entry.values["configuredName"] as? String).flatMap { $0.isEmpty ? nil : $0 } : nil
        var device = ServiceDevice(id: id, name: configured ?? name, kind: entry.kind.device)
        if entry.kind == .light { device.capabilities = HomeKitMapper.capabilities(Set(entry.types.keys)) }
        if entry.kind.device == .ac {
            let key = entry.kind == .thermostat ? "targetTemperature" : "coolingThreshold"
            if let range = entry.limits[key] { device.range = range }
        }
        let maker = (information["Manufacturer"] as? String).flatMap { $0.isEmpty ? nil : "\($0) · " } ?? ""
        let what = service["humanType"] as? String ?? service["type"] as? String ?? entry.kind.rawValue
        device.detail = maker + what.lowercased()
        return device
    }

    static func reading(_ entry: Entry, whiteMode: Bool? = nil) -> DeviceReading {
        switch entry.kind {
        case .light, .outlet:
            return DeviceReading(light: HomeKitMapper.lightState(entry.values, whiteMode: whiteMode))
        case .heaterCooler, .thermostat:
            return DeviceReading(ac: HomeKitMapper.acState(entry.values, kind: entry.kind),
                                 features: HomeKitMapper.acFeatures(kind: entry.kind, has: Set(entry.types.keys), validModes: entry.validModes))
        case .sensor:
            return DeviceReading(temperature: entry.values.double("currentTemperature"))
        case .television:
            let speakerHas = entry.speaker.map { Set($0.types.keys) }
            return DeviceReading(tv: HomeKitMapper.tvState(entry.values, speaker: entry.speaker?.values),
                                 tvFeatures: HomeKitMapper.tvFeatures(has: Set(entry.types.keys), speakerHas: speakerHas,
                                                                      speaker: entry.speaker?.values ?? [:], inputs: inputs(of: entry)))
        }
    }

    private func remember(_ list: [[String: Any]]) {
        let fresh = Self.entries(from: list)
        if !fresh.isEmpty || list.isEmpty { catalog = fresh }
    }

    /// Los servicios vigilados, con el altavoz y entradas de cada televisor vigilado: un cambio
    /// de volumen o entrada llega como un cambio de esos.
    private var watchedServices: Set<String> {
        var out = watched
        for id in watched {
            guard let entry = catalog[id], entry.kind == .television else { continue }
            if let speaker = entry.speaker { out.insert(speaker.id) }
            out.formUnion(entry.inputs.map(\.id))
        }
        return out
    }

    // MARK: - HTTP

    /// `signIn`: con una sesión caducada, volver a entrar y repetir la petición una vez.
    private func call(_ method: String, _ path: String, body: [String: Any]? = nil,
                      config given: Config? = nil, signIn: Bool = true) async throws -> Any? {
        guard let config = given ?? self.config, let url = URL(string: config.url + path) else {
            throw ServiceFailure("Conecta Homebridge primero")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let token = config.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ServiceFailure("Homebridge en \(config.url) no respondió: \(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = data.isEmpty ? nil : try? JSONSerialization.jsonObject(with: data)
        let message = ((json as? [String: Any])?["message"] as? String) ?? ""
        switch status {
        case 200..<300:
            return json
        case 401 where signIn && given == nil:
            _ = try await renewSession()
            return try await call(method, path, body: body, signIn: false)
        case 401:
            throw ServiceFailure("Homebridge terminó la sesión. Conéctalo otra vez en Conexiones → Homebridge.")
        case 412 where path == "/api/auth/login":
            throw CodeRequired()
        case 403 where path == "/api/auth/login":
            throw WrongCredentials()
        case 403 where path == "/api/auth/noauth":
            throw ServiceFailure("Este Homebridge pide iniciar sesión. Introduce tu usuario y contraseña.")
        case 429:
            throw ServiceFailure("Homebridge rechaza inicios de sesión un rato tras varios intentos fallidos. Espera unos minutos e inténtalo otra vez.")
        case 400 where message.localizedCaseInsensitiveContains("insecure"):
            throw ServiceFailure("Homebridge aún no permite controlar accesorios. En su página web abre Settings → Startup & Environment, activa «Enable UI Accessory Control (-I)» y reinicia Homebridge.")
        case 404:
            throw ServiceFailure("Homebridge no conoce \(path). Actualiza el plugin de la interfaz de Homebridge.")
        default:
            let text = message.isEmpty ? String(data: data, encoding: .utf8)?.prefix(200).description ?? "" : message
            throw ServiceFailure("Homebridge respondió \(status) \(text)")
        }
    }

    // MARK: - Actualizaciones en directo

    /// El canal socket.io de la interfaz (Engine.IO 4 sobre un WebSocket): `get-accessories`
    /// arranca su monitor de características, después cada cambio llega como `accessories-data`
    /// con los servicios que tocó. Solo los cambios a los servicios vigilados llegan a `onChange`.
    private func listen() {
        socketRetry?.cancel()
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        guard let config, let token = config.token, var parts = URLComponents(string: config.url + "/socket.io/") else { return }
        parts.scheme = parts.scheme == "https" ? "wss" : "ws"
        parts.queryItems = [.init(name: "EIO", value: "4"), .init(name: "transport", value: "websocket"), .init(name: "token", value: token)]
        guard let url = parts.url else { return }
        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = 32 << 20 // el primer mensaje lista cada accesorio
        socket = task
        task.resume()
        Task { @MainActor [weak self] in await self?.run(task) }
    }

    private func run(_ task: URLSessionWebSocketTask) async {
        var quietUntil = Date.distantFuture // las listas completas enviadas justo después de unirse no son cambios
        var refused = false
        do {
            while task === socket {
                guard case .string(let frame) = try await task.receive() else { continue }
                if frame == "2" { try await task.send(.string("3")); continue }              // ping → pong
                if frame.hasPrefix("0{") { try await task.send(.string("40/accessories,")); continue }
                if frame.hasPrefix("40/accessories") {
                    try await task.send(.string("42/accessories,[\"get-accessories\"]"))
                    quietUntil = Date().addingTimeInterval(5)
                    continue
                }
                if frame.hasPrefix("44/accessories") || frame.hasPrefix("41/accessories") { refused = true; break }
                guard frame.hasPrefix("42/accessories,[\"accessories-data\""), Date() > quietUntil,
                      !changePending, watchedServices.contains(where: { frame.contains($0) }) else { continue }
                // Una ráfaga de cambios (una escena) se vuelve una lectura.
                changePending = true
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    self?.changePending = false
                    self?.onChange?()
                }
            }
        } catch {}
        guard task === socket, config != nil else { return }
        socket = nil
        socketRetry = Task { @MainActor [weak self] in
            // Rechazado: lo más probable es que la sesión caducara. Si no, Homebridge se reinició o se cayó el Wi-Fi.
            if refused { _ = try? await self?.renewSession() }
            try? await Task.sleep(nanoseconds: refused ? 2_000_000_000 : 10_000_000_000)
            guard !Task.isCancelled, self?.needsSignIn == false else { return }
            self?.listen()
        }
    }
}

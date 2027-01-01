import Foundation

/// Aspiradoras robot Roborock, por la nube de Roborock: la misma cuenta y el mismo broker
/// MQTT que usa la app de Roborock. Iniciar sesión lleva un código que Roborock envía por
/// correo al dueño; la sesión que entrega no caduca por sí sola, así que se guarda y se
/// comparte con los iPhones emparejados como las conexiones de las demás plataformas.
///
/// La API de cuenta lista los robots y habitaciones de la casa (con la clave de cifrado
/// propia de cada robot); todo lo demás va al robot como RPC cifrado sobre MQTT. La conexión
/// al broker se abre cuando el panel pide un robot por primera vez y se suelta tras dos
/// minutos de silencio, para que una app oculta no mantenga ninguna conexión abierta. Solo se
/// admiten robots que hablan el protocolo "1.0" (las líneas S, Q y Qrevo); los nuevos "A01"/"B01" se listan pero aún no se pueden controlar.
@MainActor
public final class RoborockService: DeviceService {
    public let id = "roborock"
    public let title = "Roborock"
    public var onChange: (() -> Void)?

    // MARK: - Lo que se guarda

    /// El bloque `rriot` del inicio de sesión: las claves de la API IoT y MQTT.
    struct RRiot: Codable, Equatable {
        var u: String
        var s: String
        var h: String
        var k: String
        var r: Reference

        struct Reference: Codable, Equatable {
            var r: String?
            /// La API IoT ("https://api-eu.roborock.com").
            var a: String
            /// El broker MQTT ("ssl://mqtt-eu-3.roborock.com:8883").
            var m: String
            var l: String?
        }
    }

    /// La sesión de la cuenta, tal como la respondió el login.
    struct UserData: Codable, Equatable {
        var uid: Int?
        var token: String
        var rruid: String?
        var region: String?
        var countryCode: String?
        var country: String?
        var nickname: String?
        var rriot: RRiot
    }

    struct Config: Codable {
        /// Hecho una vez por instalación (ver `RoborockProtocol.newDeviceIdentifier`).
        var deviceIdentifier: String
        var email: String?
        /// La API regional de la cuenta ("https://euiot.roborock.com").
        var baseURL: String?
        /// Nil hasta iniciar sesión, y otra vez tras una desconexión.
        var user: UserData?
    }

    /// Dónde vive la cuenta de un correo, encontrado antes de pedir un código.
    struct Region {
        var url: String
        var country: String?
        var countryCode: String?
    }

    /// Un robot de los datos de casa.
    struct Robot: Equatable {
        var duid: String
        var name: String
        var localKey: String
        var protocolVersion: String
        var online: Bool
        var model: String
        var productName: String
        var category: String

        var isVacuum: Bool { category == "robot.vacuum.cleaner" }
        var supported: Bool { isVacuum && protocolVersion == "1.0" && !localKey.isEmpty }
    }

    struct Home: Equatable {
        var robots: [String: Robot]
        /// Los ids de habitación de la cuenta (en texto) → sus nombres.
        var rooms: [String: String]
    }

    private let vault: SecretStore
    private var config: Config
    private let session: URLSession
    /// Se pone cuando Roborock terminó la sesión: solo un inicio nuevo la trae de vuelta.
    public private(set) var needsSignIn = false
    /// La región encontrada por `requestCode`, para el `connect` que sigue.
    private var pending: (email: String, region: Region)?

    // Datos de casa: Roborock permite solo unas pocas lecturas por hora.
    private var home: Home?
    private var homeFetched = Date.distantPast
    private var homeLoading: Task<Home, Error>?
    private var homeFailedAt = Date.distantPast
    private var homeError: Error?
    private var rrHomeId: Int?

    // Las últimas respuestas de los robots.
    private var statuses: [String: [String: Any]] = [:]
    private var roomMaps: [String: (rooms: [[String: String]], fetched: Date)] = [:]
    /// Mapas ya pedidos desde la hoja de cada aspirador, para enseñarlos sin volver a pedirlos en cada lectura.
    private var mapasPanel: [String: [String: Any]] = [:]
    private var watched: Set<String> = []
    private var changePending = false

    // MQTT, mientras se usa.
    private var mqtt: RoborockMQTT?
    private var opening: Task<RoborockMQTT, Error>?
    private var subscribed: Set<String> = []
    private var lastUsed = Date()
    private var idleWatch: Task<Void, Never>?
    private var retryAt = Date.distantPast
    private var retryDelay: TimeInterval = 10
    private var brokerError: Error?
    private var replies: [Int: CheckedContinuation<Any, Error>] = [:]
    /// Peticiones de mapa en curso: el nonce de cada una es la clave con la que el
    /// robot cifra la respuesta (protocolo 301), así que se retiene hasta que llega.
    private var mapaReplies: [Int: (nonce: Data, continuation: CheckedContinuation<Data, Error>)] = [:]

    static let bases = ["https://usiot.roborock.com", "https://euiot.roborock.com",
                        "https://cniot.roborock.com", "https://ruiot.roborock.com"]
    static let homeLifetime: TimeInterval = 30 * 60
    static let idleTimeout: TimeInterval = 120
    static let replyTimeout: TimeInterval = 10

    public init(vault: SecretStore) {
        self.vault = vault
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        session = URLSession(configuration: configuration)
        config = vault.read().flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
            ?? Config(deviceIdentifier: RoborockProtocol.newDeviceIdentifier())
    }

    public var isConnected: Bool { config.user != nil }

    public var info: [String: Any] {
        guard let user = config.user else { return ["connected": false] }
        var out: [String: Any] = ["connected": true, "email": config.email ?? "", "nickname": user.nickname ?? "",
                                  "region": (user.region ?? user.country ?? "").uppercased()]
        if needsSignIn { out["needsSignIn"] = true }
        if let brokerError, retryAt > Date() { out["error"] = brokerError.localizedDescription }
        return out
    }

    /// Para los dispositivos emparejados: la sesión, el correo y el identificador de esta
    /// instalación, que la API de cuenta espera que vayan juntos.
    public var shareable: [String: Any]? {
        guard config.user != nil, let data = try? JSONEncoder().encode(config) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    public func adopt(_ shared: [String: Any]?) {
        guard let shared, let data = try? JSONSerialization.data(withJSONObject: shared),
              let incoming = try? JSONDecoder().decode(Config.self, from: data), incoming.user != nil else {
            if isConnected { disconnect() }
            return
        }
        guard incoming.user != config.user || incoming.email != config.email else { return }
        dropBroker()
        forgetCaches()
        config = incoming
        needsSignIn = false
        vault.write(try? JSONEncoder().encode(config))
    }

    public func disconnect() {
        dropBroker()
        forgetCaches()
        config = Config(deviceIdentifier: config.deviceIdentifier)
        pending = nil
        needsSignIn = false
        vault.write(try? JSONEncoder().encode(config))
    }

    public func watch(_ ids: Set<String>) { watched = ids }

    private func forgetCaches() {
        home = nil
        homeFetched = .distantPast
        homeFailedAt = .distantPast
        homeError = nil
        homeLoading?.cancel()
        homeLoading = nil
        rrHomeId = nil
        statuses = [:]
        roomMaps = [:]
        mapasPanel = [:]
        retryAt = .distantPast
        retryDelay = 10
        brokerError = nil
    }

    // MARK: - Inicio de sesión

    /// Pide a Roborock que envíe por correo un código de inicio de sesión a `email`.
    public func requestCode(email raw: String) async throws {
        let email = try Self.checkEmail(raw)
        let clientId = RoborockProtocol.clientId(email: email, deviceIdentifier: config.deviceIdentifier)
        var lastError: Error?
        for base in Self.bases {
            let region: Region
            do {
                region = try await discover(email: email, base: base)
            } catch let failure as ServiceFailure where failure.message.contains("not a valid") {
                throw failure
            } catch {
                lastError = error
                continue
            }
            let answer: Answer
            if region.country != nil {
                answer = try await api("POST", region.url + "/api/v4/email/code/send",
                                       form: [("email", email), ("type", "login"), ("platform", "")],
                                       headers: ["header_clientlang": "en", "header_clientid": clientId])
            } else {
                answer = try await api("POST", region.url + "/api/v1/sendEmailCode",
                                       query: [("username", email), ("type", "auth")],
                                       headers: ["header_clientid": clientId])
            }
            if answer.code == 3030 { lastError = Self.failure(answer); continue }
            guard answer.code == 200 else { throw Self.failure(answer) }
            pending = (email, region)
            return
        }
        throw lastError ?? ServiceFailure("No se pudo llegar a Roborock. Comprueba la conexión a internet e inténtalo otra vez.")
    }

    /// Inicia sesión con el código enviado por correo y guarda la sesión.
    public func connect(email raw: String, code rawCode: String) async throws {
        let email = try Self.checkEmail(raw)
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { throw ServiceFailure("Introduce el código que Roborock te envió por correo.") }
        let region: Region
        if let pending, pending.email == email {
            region = pending.region
        } else {
            region = try await firstRegion(email: email)
        }
        let clientId = RoborockProtocol.clientId(email: email, deviceIdentifier: config.deviceIdentifier)
        let answer: Answer
        if let country = region.country {
            let ks = RoborockProtocol.randomAlphanumeric(16)
            let sign = try await api("POST", region.url + "/api/v3/key/sign", query: [("s", ks)],
                                     headers: ["header_clientid": clientId])
            guard sign.code == 200, let k = (sign.data as? [String: Any])?["k"] as? String else { throw Self.failure(sign) }
            let agreement = try? await api("GET", region.url + "/api/v3/app/agreement/latest", query: [("country", country)],
                                           headers: ["header_clientlang": "en", "header_clientid": clientId])
            let versions = agreement?.data as? [String: Any] ?? [:]
            let major = (versions["majorVersion"] as? NSNumber)?.intValue ?? 14
            let minor = (versions["minorVersion"] as? NSNumber)?.intValue ?? 0
            answer = try await api("POST", region.url + "/api/v4/auth/email/login/code",
                                   form: [("country", country), ("countryCode", region.countryCode ?? ""), ("email", email),
                                          ("code", code), ("majorVersion", String(major)), ("minorVersion", String(minor))],
                                   headers: ["x-mercy-ks": ks, "x-mercy-k": k, "header_clientlang": "en",
                                             "header_appversion": "4.54.02", "header_phonesystem": "iOS",
                                             "header_phonemodel": "iPhone16,1", "header_clientid": clientId])
        } else {
            answer = try await api("POST", region.url + "/api/v1/loginWithCode",
                                   query: [("username", email), ("verifycode", code), ("verifycodetype", "AUTH_EMAIL_CODE")],
                                   headers: ["header_clientid": clientId])
        }
        guard answer.code == 200 else { throw Self.failure(answer) }
        guard let data = answer.data as? [String: Any], let user = Self.userData(data) else {
            throw ServiceFailure("Roborock inició sesión, pero su respuesta no traía sesión.")
        }
        dropBroker()
        forgetCaches()
        config.email = email
        config.baseURL = region.url
        config.user = user
        needsSignIn = false
        pending = nil
        vault.write(try? JSONEncoder().encode(config))
        // Los robots se listan ahora, para que el editor los tenga al momento; un fallo aquí no es del inicio de sesión.
        _ = try? await loadHome(force: true)
    }

    private static func checkEmail(_ raw: String) throws -> String {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.contains("@"), email.count > 3 else {
            throw ServiceFailure("Introduce el correo de tu cuenta Roborock.")
        }
        return email
    }

    /// Pregunta a uno de los servidores de Roborock qué servidor regional guarda la cuenta de este correo.
    private func discover(email: String, base: String) async throws -> Region {
        let answer = try await api("POST", base + "/api/v1/getUrlByEmail", query: [("email", email), ("needtwostepauth", "false")])
        guard answer.code == 200, let data = answer.data as? [String: Any], let url = data["url"] as? String, !url.isEmpty else {
            throw Self.failure(answer)
        }
        return Region(url: url, country: Self.text(data["country"]), countryCode: Self.text(data["countrycode"]))
    }

    private func firstRegion(email: String) async throws -> Region {
        var lastError: Error?
        for base in Self.bases {
            do { return try await discover(email: email, base: base) } catch { lastError = error }
        }
        throw lastError ?? ServiceFailure("No se pudo llegar a Roborock.")
    }

    /// La respuesta del login, guardada con los nombres bajo los que la guarda esta app.
    static func userData(_ data: [String: Any]) -> UserData? {
        guard let token = text(data["token"]), let r = data["rriot"] as? [String: Any],
              let u = text(r["u"]), let s = text(r["s"]), let h = text(r["h"]), let k = text(r["k"]),
              let ref = r["r"] as? [String: Any], let a = text(ref["a"]), let m = text(ref["m"]) else { return nil }
        return UserData(uid: (data["uid"] as? NSNumber)?.intValue ?? text(data["uid"]).flatMap { Int($0) },
                        token: token, rruid: text(data["rruid"]), region: text(data["region"]),
                        countryCode: text(data["countrycode"]), country: text(data["country"]), nickname: text(data["nickname"]),
                        rriot: RRiot(u: u, s: s, h: h, k: k, r: .init(r: text(ref["r"]), a: a, m: m, l: text(ref["l"]))))
    }

    private static func text(_ value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    /// Los códigos de error de la API de cuenta, en palabras sobre las que el dueño puede actuar.
    static func failure(_ answer: Answer) -> ServiceFailure {
        switch answer.code {
        case 2003: return ServiceFailure("Roborock dice que este correo no es válido.")
        case 2008: return ServiceFailure("No hay cuenta Roborock con este correo. Compruébalo, o crea primero la cuenta en la app de Roborock.")
        case 9002: return ServiceFailure("Roborock ha enviado demasiados códigos a este correo. Espera una hora y pide uno nuevo.")
        case 2018: return ServiceFailure("Ese código no es correcto o ha caducado. Pide uno nuevo.")
        case 3009: return ServiceFailure("Abre la app de Roborock y acepta su acuerdo de usuario más reciente, después inicia sesión aquí otra vez.")
        case 3006: return ServiceFailure("Abre la app de Roborock y acepta su acuerdo de usuario otra vez. (Las cuentas hechas en Mi Home no pueden iniciar sesión aquí.)")
        case 3039: return ServiceFailure("Roborock dice que esta cuenta pertenece a otra región. Inicia sesión una vez en la app de Roborock y después inténtalo otra vez.")
        case 3030: return ServiceFailure("Roborock no encontró esta cuenta en sus regiones.")
        case 2010: return ServiceFailure("Roborock terminó la sesión. Inicia sesión otra vez en Conexiones → Roborock.")
        default:
            let text = answer.message.isEmpty ? "" : " (\(answer.message))"
            return ServiceFailure("Roborock respondió \(answer.code)\(text).")
        }
    }

    // MARK: - HTTP

    struct Answer {
        var code: Int
        var message: String
        var data: Any?
    }

    /// Los caracteres que un valor de query o formulario conserva tal cual; "+" y "@" se escapan.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ pairs: [(String, String)]) -> String {
        pairs.map { "\($0.0.addingPercentEncoding(withAllowedCharacters: unreserved) ?? $0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: unreserved) ?? $0.1)" }
            .joined(separator: "&")
    }

    /// La API de cuenta: `{"code": 200, "msg": "success", "data": …}`.
    private func api(_ method: String, _ address: String, query: [(String, String)] = [], form: [(String, String)]? = nil,
                     headers: [String: String] = [:]) async throws -> Answer {
        let full = query.isEmpty ? address : address + "?" + Self.encode(query)
        guard let url = URL(string: full) else { throw ServiceFailure("Roborock dio una dirección que esta app no puede usar.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let form {
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(Self.encode(form).utf8)
        }
        let data: Data
        do {
            (data, _) = try await session.data(for: request)
        } catch {
            throw ServiceFailure("Roborock no respondió: \(error.localizedDescription)")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ServiceFailure("Roborock respondió con algo que esta app no entiende.")
        }
        let code = (json["code"] as? NSNumber)?.intValue ?? Int(Self.text(json["code"]) ?? "") ?? 0
        let payload = json["data"].flatMap { $0 is NSNull ? nil : $0 }
        return Answer(code: code, message: Self.text(json["msg"]) ?? "", data: payload)
    }

    /// La API IoT, firmada con Hawk: `{"success": true, "result": …}`.
    private func iot(_ path: String, user: UserData) async throws -> Any? {
        guard let url = URL(string: user.rriot.r.a + path) else { throw ServiceFailure("Roborock dio una dirección que esta app no puede usar.") }
        var request = URLRequest(url: url)
        request.setValue(RoborockProtocol.hawk(id: user.rriot.u, session: user.rriot.s, key: user.rriot.h, path: path,
                                               timestamp: Int(Date().timeIntervalSince1970), nonce: RoborockProtocol.hawkNonce()),
                         forHTTPHeaderField: "Authorization")
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ServiceFailure("Roborock no respondió: \(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            needsSignIn = true
            throw Self.failure(Answer(code: 2010, message: ""))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], json["success"] as? Bool == true else {
            throw ServiceFailure("Roborock no pudo listar tu casa (HTTP \(status)).")
        }
        return json["result"]
    }

    // MARK: - Datos de casa

    /// Los robots y habitaciones de la casa, leídos como mucho cada media hora (`force`: como mucho cada minuto).
    private func loadHome(force: Bool = false) async throws -> Home {
        let age = Date().timeIntervalSince(homeFetched)
        if let home, age < (force ? 60 : Self.homeLifetime) { return home }
        if let homeLoading { return try await homeLoading.value }
        // Tras un fallo, esperar un minuto antes de preguntar otra vez: los límites de ritmo son estrechos.
        if Date().timeIntervalSince(homeFailedAt) < 60 {
            if let home { return home }
            throw homeError ?? ServiceFailure("Roborock no pudo listar tu casa.")
        }
        let task = Task { @MainActor () throws -> Home in try await self.fetchHome() }
        homeLoading = task
        defer { homeLoading = nil }
        do {
            let fresh = try await task.value
            home = fresh
            homeFetched = Date()
            return fresh
        } catch {
            homeFailedAt = Date()
            homeError = error
            if let home, !needsSignIn { return home }
            throw error
        }
    }

    private func fetchHome() async throws -> Home {
        guard let user = config.user, let base = config.baseURL else { throw ServiceFailure("Inicia sesión en Roborock primero.") }
        if needsSignIn { throw Self.failure(Answer(code: 2010, message: "")) }
        if rrHomeId == nil {
            let clientId = RoborockProtocol.clientId(email: config.email ?? "", deviceIdentifier: config.deviceIdentifier)
            let answer = try await api("GET", base + "/api/v1/getHomeDetail",
                                       headers: ["Authorization": user.token, "header_clientid": clientId])
            if answer.code == 2010 { needsSignIn = true }
            guard answer.code == 200, let id = ((answer.data as? [String: Any])?["rrHomeId"] as? NSNumber)?.intValue else {
                throw answer.code == 200 ? ServiceFailure("Esta cuenta Roborock aún no tiene casa. Añade primero el robot en la app de Roborock.")
                                         : Self.failure(answer)
            }
            rrHomeId = id
        }
        let result = try await iot("/v3/user/homes/\(rrHomeId!)", user: user)
        return Self.home(from: result as? [String: Any] ?? [:])
    }

    static func home(from result: [String: Any]) -> Home {
        var products: [String: [String: Any]] = [:]
        for product in result["products"] as? [[String: Any]] ?? [] {
            if let id = text(product["id"]) { products[id] = product }
        }
        var robots: [String: Robot] = [:]
        let all = (result["devices"] as? [[String: Any]] ?? []) + (result["receivedDevices"] as? [[String: Any]] ?? [])
        for device in all {
            guard let duid = text(device["duid"]) else { continue }
            let product = text(device["productId"]).flatMap { products[$0] } ?? [:]
            robots[duid] = Robot(duid: duid, name: text(device["name"]) ?? "Roborock", localKey: text(device["localKey"]) ?? "",
                                 protocolVersion: text(device["pv"]) ?? "", online: device["online"] as? Bool ?? true,
                                 model: text(product["model"]) ?? "", productName: text(product["name"]) ?? "",
                                 category: text(product["category"]) ?? "")
        }
        var rooms: [String: String] = [:]
        for room in result["rooms"] as? [[String: Any]] ?? [] {
            if let id = text(room["id"]), let name = text(room["name"]) { rooms[id] = name }
        }
        return Home(robots: robots, rooms: rooms)
    }

    // MARK: - Dispositivos

    /// Las aspiradoras robot de la cuenta. Otros electrodomésticos Roborock (aspiradoras en
    /// seco y húmedo, lavadoras) se quedan fuera: el panel no tiene como qué mostrarlos. Las
    /// aspiradoras de protocolos nuevos se listan, sin conexión, para que el dueño vea por qué no se pueden enlazar.
    public func devices() async throws -> [ServiceDevice] {
        let home = try await loadHome(force: true)
        // Las habitaciones de la cuenta viajan con cada aspiradora (`features.rooms`): son
        // las que la propuesta de habitaciones ofrece al crear la casa, aunque todavía no
        // tengan ningún dispositivo. Los segmentos del mapa siguen siendo cosa de `read`.
        let habitaciones = home.rooms
            .map { ["id": $0.key, "name": $0.value] }
            .sorted { ($0["name"] ?? "") < ($1["name"] ?? "") }
        return home.robots.values.filter(\.isVacuum).sorted { $0.name < $1.name }.map { robot in
            var device = ServiceDevice(id: robot.duid, name: robot.name, kind: .vacuum)
            if !habitaciones.isEmpty { device.features = ["rooms": habitaciones] }
            device.online = robot.supported && robot.online
            let product = robot.productName.isEmpty ? "Roborock" : robot.productName
            let what = [product, robot.model].filter { !$0.isEmpty }.joined(separator: " · ")
            device.detail = robot.supported ? what : what + " · aún no admitido"
            return device
        }
    }

    public func read(_ ids: Set<String>) async throws -> [String: DeviceReading] {
        guard !ids.isEmpty else { return [:] }
        if needsSignIn { throw Self.failure(Answer(code: 2010, message: "")) }
        let home = try await loadHome()
        var out: [String: DeviceReading] = [:]
        var live: [String] = []
        for id in ids {
            guard let robot = home.robots[id] else { continue }
            if robot.supported && robot.online { live.append(id) } else { out[id] = DeviceReading(online: false) }
        }
        guard !live.isEmpty else { return out }
        _ = try await broker()
        // Una petición por robot, todas a la vez sobre la única conexión.
        let asks = live.map { duid in Task { @MainActor in await self.refresh(duid) } }
        for (duid, ask) in zip(live, asks) {
            switch await ask.value {
            case .answered:
                guard let status = statuses[duid] else { continue }
                let (state, online) = RoborockStatus.reading(status)
                out[duid] = DeviceReading(vacuum: state, vacuumFeatures: RoborockStatus.features(status, rooms: roomMaps[duid]?.rooms ?? [], mapa: mapasPanel[duid]),
                                          online: online)
            case .silent:
                out[duid] = DeviceReading(online: false)
            case .failed:
                continue
            }
        }
        return out
    }

    private enum Outcome { case answered, silent, failed }

    /// Lee el estado de un robot, y sus habitaciones cuando no se conocen o son viejas.
    private func refresh(_ duid: String) async -> Outcome {
        do {
            let result = try await call(duid, "get_status")
            guard let status = (result as? [[String: Any]])?.first ?? result as? [String: Any] else { return .failed }
            statuses[duid] = status
        } catch is NoReply {
            return .silent
        } catch {
            return .failed
        }
        if Date().timeIntervalSince(roomMaps[duid]?.fetched ?? .distantPast) > Self.homeLifetime {
            if let mapping = try? await call(duid, "get_room_mapping") {
                roomMaps[duid] = (Self.rooms(mapping, names: home?.rooms ?? [:]), Date())
            } else {
                roomMaps[duid] = (roomMaps[duid]?.rooms ?? [], Date().addingTimeInterval(60 - Self.homeLifetime)) // reintentar en un minuto
            }
        }
        return .answered
    }

    /// El `[[segmento, "iot room id", …], …]` de `get_room_mapping` con los nombres de las habitaciones.
    static func rooms(_ mapping: Any, names: [String: String]) -> [[String: String]] {
        (mapping as? [[Any]] ?? []).compactMap { entry in
            guard let segment = entry.first.flatMap({ text($0) }) else { return nil }
            let room = entry.count > 1 ? text(entry[1]) : nil
            return ["id": segment, "name": room.flatMap { names[$0] } ?? "Habitación \(segment)"]
        }
    }

    /// El mapa actual de una aspiradora, con los nombres de sus segmentos: lo que la
    /// pantalla de importar el plano enseña para crear la casa con su disposición real.
    public struct MapaImportado {
        /// La aspiradora de la que salió el mapa.
        public var duid: String
        public var nombreRobot: String
        public var mapa: RoborockMapa
        /// Nombre de cada segmento según `get_room_mapping`; un segmento sin entrada
        /// no tiene nombre en la cuenta y no se le inventa uno aquí.
        public var nombres: [Int: String]
    }

    /// Pide el mapa actual a la primera aspiradora compatible (solo bajo demanda, al
    /// pulsar «Importar plano de Roborock»: nunca en el sondeo periódico) y lo cruza
    /// con los nombres de `get_room_mapping`. Si el mapa no está segmentado, vuelve
    /// con `segmentos` vacío y la interfaz lo dice tal cual, sin inventar estancias.
    public func importarMapa() async throws -> MapaImportado {
        guard isConnected else {
            throw ServiceFailure("Conecta primero tu cuenta de Roborock para importar su plano.")
        }
        if needsSignIn {
            throw ServiceFailure("La sesión de Roborock caducó: inicia sesión otra vez para importar el plano.")
        }
        let home = try await loadHome()
        let robots = home.robots.values.filter(\.isVacuum).sorted { $0.name < $1.name }
        guard let robot = robots.first(where: { $0.supported && $0.online })
                ?? robots.first(where: \.supported) else {
            throw ServiceFailure(robots.isEmpty
                ? "Esta cuenta de Roborock no tiene ninguna aspiradora de la que importar el plano."
                : "Ninguna aspiradora de esta cuenta usa el protocolo 1.0, así que su plano no se puede importar todavía.")
        }
        // Los nombres de los segmentos; si el robot no contesta a esto, el mapa sigue
        // valiendo y las estancias se enseñan sin nombre de la cuenta.
        var nombres: [Int: String] = [:]
        if let mapping = try? await call(robot.duid, "get_room_mapping") {
            for habitacion in Self.rooms(mapping, names: home.rooms) {
                if let segmento = habitacion["id"].flatMap({ Int($0) }),
                   let nombre = habitacion["name"], !nombre.hasPrefix("Room ") {
                    nombres[segmento] = nombre
                }
            }
            roomMaps[robot.duid] = (Self.rooms(mapping, names: home.rooms), Date())
        }
        let datos = try await callMapa(robot.duid)
        let mapa: RoborockMapa
        do {
            mapa = try RoborockMapa.analizar(datos)
        } catch let error as RoborockMapa.ErrorMapa {
            throw ServiceFailure(error.localizedDescription)
        }
        return MapaImportado(duid: robot.duid, nombreRobot: robot.name, mapa: mapa, nombres: nombres)
    }

    public func send(kind: DeviceKind, id: String, patch: [String: Any], state: [String: Any]) async throws {
        guard kind == .vacuum else { return }
        let home = try await loadHome()
        guard let robot = home.robots[id] else { throw ServiceFailure("Este robot ya no está en la cuenta Roborock.") }
        guard robot.supported else { throw ServiceFailure("\(robot.name) usa un protocolo que esta app aún no admite.") }
        if patch["map"] as? Bool == true {
            // Solo lectura y solo bajo demanda: el mismo `get_map_v1` de importar el
            // plano, reducido para la hoja. No se sondea el mapa en cada lectura.
            let datos = try await callMapa(id)
            do {
                mapasPanel[id] = try RoborockMapa.analizar(datos).paraPanel()
            } catch let error as RoborockMapa.ErrorMapa {
                throw ServiceFailure(error.localizedDescription)
            }
        }
        if let fan = patch["fan"] as? String {
            let percent = (statuses[id]?.double("fan_power")).map { RoborockStatus.isPercentFan(Int($0)) } ?? false
            guard let value = RoborockStatus.fanValue(fan, percent: percent) else { throw ServiceFailure("Potencia de aspiración desconocida «\(fan)».") }
            try Self.check(try await call(id, "set_custom_mode", [value]), what: "potencia de aspiración")
            statuses[id]?["fan_power"] = value
        }
        if let mop = patch["mop"] as? String {
            guard let value = RoborockStatus.mopValue(mop) else { throw ServiceFailure("Nivel de agua desconocido «\(mop)».") }
            try Self.check(try await call(id, "set_water_box_custom_mode", [value]), what: "nivel de agua")
            statuses[id]?["water_box_mode"] = value
        }
        if let action = patch["action"] as? String {
            let rooms = (patch["rooms"] as? [Any] ?? []).compactMap { Self.text($0).flatMap { Int($0) } }
            let (method, params) = try Self.command(action, rooms: rooms, status: statuses[id])
            try Self.check(try await call(id, method, params), what: action)
        }
        // El robot sigue desde aquí: leerlo otra vez en breve en vez de en el siguiente sondeo.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            self?.onChange?()
        }
    }

    /// El RPC para una acción del panel. "clean" continúa una limpieza de habitación o zona en
    /// pausa, como hace el botón de inicio de la app de Roborock, en vez de empezar toda la casa de nuevo.
    static func command(_ action: String, rooms: [Int], status: [String: Any]?) throws -> (String, Any) {
        switch action {
        case "clean":
            if !rooms.isEmpty { return ("app_segment_clean", [["segments": rooms]]) }
            let paused = status?.double("state").map(Int.init) == 10
            switch status?.double("in_cleaning").map(Int.init) {
            case 3 where paused: return ("resume_segment_clean", [] as [Any])
            case 2 where paused: return ("resume_zoned_clean", [] as [Any])
            default: return ("app_start", [] as [Any])
            }
        case "pause": return ("app_pause", [] as [Any])
        case "stop": return ("app_stop", [] as [Any])
        case "dock": return ("app_charge", [] as [Any])
        case "locate": return ("find_me", [] as [Any])
        default: throw ServiceFailure("Las aspiradoras Roborock no pueden «\(action)».")
        }
    }

    /// "ok" o ["ok"] es hecho; "unknown_method" significa que este modelo no tiene ese comando.
    static func check(_ result: Any, what: String) throws {
        let value = (result as? [Any])?.first ?? result
        if value as? String == "unknown_method" { throw ServiceFailure("Este Roborock no admite eso (\(what)).") }
    }

    // MARK: - RPC sobre MQTT

    /// El robot no respondió a tiempo: lo más probable es que esté sin conexión.
    struct NoReply: LocalizedError {
        var errorDescription: String? { "El robot no respondió." }
    }

    /// Envía un RPC a un robot y espera el `result` de su respuesta.
    private func call(_ duid: String, _ method: String, _ params: Any = [] as [Any]) async throws -> Any {
        guard let robot = home?.robots[duid], let user = config.user else { throw ServiceFailure("Este robot no está en la cuenta Roborock.") }
        let client = try await broker()
        let topics = try topics(duid)
        if !subscribed.contains(duid) {
            try await client.subscribe(topics.replies)
            subscribed.insert(duid)
        }
        lastUsed = Date()
        var requestId = Int.random(in: 10000...32767)
        while replies[requestId] != nil { requestId = Int.random(in: 10000...32767) }
        let timestamp = UInt32(Date().timeIntervalSince1970)
        let payload = RoborockProtocol.requestPayload(id: requestId, method: method, params: params, timestamp: timestamp,
                                                      security: (RoborockProtocol.endpoint(k: user.rriot.k),
                                                                 RoborockProtocol.hex(RoborockProtocol.randomBytes(16))))
        let frame = RoborockProtocol.Frame(seq: UInt32.random(in: 100_000...999_999), random: UInt32.random(in: 10000...99999),
                                           timestamp: timestamp, proto: 101, payload: payload)
        let data = try RoborockProtocol.encode(frame, localKey: robot.localKey)
        let timer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.replyTimeout * 1_000_000_000))
            guard !Task.isCancelled, let waiting = self?.replies.removeValue(forKey: requestId) else { return }
            waiting.resume(throwing: NoReply())
        }
        defer { timer.cancel() }
        let answer: Any = try await withCheckedThrowingContinuation { continuation in
            replies[requestId] = continuation
            Task { @MainActor [weak self] in
                do {
                    try await client.publish(topics.requests, data)
                } catch {
                    self?.replies.removeValue(forKey: requestId)?.resume(throwing: error)
                }
            }
        }
        lastUsed = Date()
        return answer
    }

    /// Pide el mapa actual (`get_map_v1`) y espera su respuesta del protocolo 301 ya
    /// descifrada y descomprimida (los bloques «rr»). El nonce que viaja en `security`
    /// es la clave AES-CBC del cuerpo, así que queda retenido por identificador de
    /// petición hasta que la respuesta llega o vence el plazo (más largo que el de un
    /// RPC normal: el mapa es grande y el robot tarda en prepararlo).
    private func callMapa(_ duid: String) async throws -> Data {
        guard let robot = home?.robots[duid], let user = config.user else {
            throw ServiceFailure("Esta aspiradora ya no está en la cuenta de Roborock.")
        }
        let client = try await broker()
        let topics = try topics(duid)
        if !subscribed.contains(duid) {
            try await client.subscribe(topics.replies)
            subscribed.insert(duid)
        }
        lastUsed = Date()
        var requestId = Int.random(in: 10000...32767)
        while replies[requestId] != nil || mapaReplies[requestId] != nil {
            requestId = Int.random(in: 10000...32767)
        }
        let nonce = RoborockProtocol.randomBytes(16)
        let timestamp = UInt32(Date().timeIntervalSince1970)
        let payload = RoborockProtocol.requestPayload(
            id: requestId, method: "get_map_v1", params: [] as [Any], timestamp: timestamp,
            security: (RoborockProtocol.endpoint(k: user.rriot.k), RoborockProtocol.hex(nonce)))
        let frame = RoborockProtocol.Frame(seq: UInt32.random(in: 100_000...999_999),
                                           random: UInt32.random(in: 10000...99999),
                                           timestamp: timestamp, proto: 101, payload: payload)
        let data = try RoborockProtocol.encode(frame, localKey: robot.localKey)
        let timer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled, let esperando = self?.mapaReplies.removeValue(forKey: requestId)
            else { return }
            esperando.continuation.resume(throwing: ServiceFailure(
                "La aspiradora no envió su plano a tiempo. Comprueba que está encendida y en su base, y vuelve a intentarlo."))
        }
        defer { timer.cancel() }
        let datos: Data = try await withCheckedThrowingContinuation { continuation in
            mapaReplies[requestId] = (nonce, continuation)
            Task { @MainActor [weak self] in
                do {
                    try await client.publish(topics.requests, data)
                } catch {
                    self?.mapaReplies.removeValue(forKey: requestId)?.continuation.resume(throwing: error)
                }
            }
        }
        lastUsed = Date()
        return datos
    }

    private func topics(_ duid: String) throws -> (requests: String, replies: String) {
        guard let user = config.user else { throw ServiceFailure("Inicia sesión en Roborock primero.") }
        let name = RoborockProtocol.mqttCredentials(u: user.rriot.u, s: user.rriot.s, k: user.rriot.k).username
        return ("rr/m/i/\(user.rriot.u)/\(name)/\(duid)", "rr/m/o/\(user.rriot.u)/\(name)/\(duid)")
    }

    /// Una trama de un robot: una respuesta a una petición, o un cambio que empujó por su cuenta.
    private func received(topic: String, data: Data) {
        guard let duid = topic.split(separator: "/").last.map(String.init), let robot = home?.robots[duid],
              let frame = try? RoborockProtocol.decode(data, localKey: robot.localKey) else { return }
        // El plano pedido con `get_map_v1` llega aparte, por el protocolo 301, cifrado
        // con el nonce de su petición; sin petición en curso se descarta, como antes.
        if frame.proto == 301 {
            recibidoMapa(frame.payload)
            return
        }
        guard frame.proto == 102,
              let json = try? JSONSerialization.jsonObject(with: frame.payload) as? [String: Any],
              let dps = json["dps"] as? [String: Any] else { return }
        if let text = dps["102"] as? String, let reply = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
           let id = (reply["id"] as? NSNumber)?.intValue, let waiting = replies.removeValue(forKey: id) {
            if let error = reply["error"] {
                waiting.resume(throwing: Self.rpcFailure(error))
            } else {
                waiting.resume(returning: reply["result"] ?? NSNull())
            }
        }
        // Cambios empujados: estado, batería, aspiración, agua, error.
        let pushed = ["121": "state", "122": "battery", "123": "fan_power", "124": "water_box_mode", "120": "error_code"]
        var changed = false
        for (dp, key) in pushed {
            guard let value = dps[dp] as? NSNumber, statuses[duid] != nil else { continue }
            statuses[duid]?[key] = value.intValue
            changed = true
        }
        guard changed, watched.contains(duid), !changePending else { return }
        changePending = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            self?.changePending = false
            self?.onChange?()
        }
    }

    /// Una respuesta de mapa (protocolo 301): se casa con su petición por el
    /// identificador de la cabecera de transporte y se descifra con su nonce. Si el
    /// identificador no casa con ninguna petición pero solo hay una en curso, es esa:
    /// el plano solo se pide bajo demanda y de uno en uno.
    private func recibidoMapa(_ carga: Data) {
        let identificado = RoborockMapa.identificadorPeticion(carga301: carga)
            .flatMap { mapaReplies[$0] != nil ? $0 : nil }
        let requestId = identificado ?? (mapaReplies.count == 1 ? mapaReplies.keys.first : nil)
        guard let requestId, let esperando = mapaReplies.removeValue(forKey: requestId) else { return }
        do {
            esperando.continuation.resume(returning: try RoborockMapa.datosRR(carga301: carga, nonce: esperando.nonce))
        } catch let error as RoborockMapa.ErrorMapa {
            esperando.continuation.resume(throwing: ServiceFailure(error.localizedDescription))
        } catch {
            esperando.continuation.resume(throwing: ServiceFailure("No se pudo leer el plano de Roborock."))
        }
    }

    static func rpcFailure(_ error: Any) -> ServiceFailure {
        let info = error as? [String: Any] ?? [:]
        let code = (info["code"] as? NSNumber)?.intValue
        if code == -10007 { return ServiceFailure("La aspiradora no puede hacer eso ahora mismo.") }
        let message = text(info["message"]) ?? text(error) ?? "error desconocido"
        return ServiceFailure("La aspiradora lo rechazó: \(message)")
    }

    // MARK: - Conexión al broker

    /// La conexión MQTT, abierta en el primer uso y conservada mientras se pregunta a los robots.
    private func broker() async throws -> RoborockMQTT {
        lastUsed = Date()
        if let mqtt, mqtt.isOpen { return mqtt }
        if let opening { return try await opening.value }
        if Date() < retryAt { throw brokerError ?? ServiceFailure("El servidor de Roborock no es alcanzable ahora mismo.") }
        guard let user = config.user else { throw ServiceFailure("Inicia sesión en Roborock primero.") }
        let task = Task { @MainActor () throws -> RoborockMQTT in try await self.open(user) }
        opening = task
        defer { opening = nil }
        do {
            let client = try await task.value
            retryDelay = 10
            brokerError = nil
            return client
        } catch let refused as RoborockMQTT.Refused {
            // 135: no autorizado, que Roborock también responde a un cliente que se conecta demasiado
            // a menudo. Reintentar pronto solo alarga la prohibición.
            retryAt = Date().addingTimeInterval(refused.reason == 135 ? 3 * 3600 : 3600)
            brokerError = ServiceFailure(refused.reason == 135
                ? "El servidor de Roborock rechazó la conexión (no autorizado). La app lo intentará otra vez en unas horas; volver a iniciar sesión puede ayudar."
                : "El servidor de Roborock rechazó la conexión (código \(refused.reason)). Inicia sesión otra vez en Conexiones → Roborock.")
            throw brokerError!
        } catch {
            retryAt = Date().addingTimeInterval(retryDelay)
            retryDelay = min(retryDelay * 1.5, 600)
            brokerError = ServiceFailure("No se pudo llegar al servidor de Roborock: \(error.localizedDescription)")
            throw brokerError!
        }
    }

    private func open(_ user: UserData) async throws -> RoborockMQTT {
        guard let parts = URLComponents(string: user.rriot.r.m), let host = parts.host else {
            throw ServiceFailure("Roborock dio una dirección de servidor que esta app no puede usar.")
        }
        let tls = ["ssl", "tls", "mqtts"].contains(parts.scheme ?? "ssl")
        let credentials = RoborockProtocol.mqttCredentials(u: user.rriot.u, s: user.rriot.s, k: user.rriot.k)
        let client = RoborockMQTT(host: host, port: UInt16(parts.port ?? (tls ? 8883 : 1883)), tls: tls,
                                  clientId: RoborockProtocol.hex(RoborockProtocol.randomBytes(8)),
                                  username: credentials.username, password: credentials.password)
        client.onMessage = { [weak self] topic, data in self?.received(topic: topic, data: data) }
        client.onClose = { [weak self, weak client] in
            guard let self, self.mqtt === client else { return }
            self.brokerLost()
        }
        try await client.connect()
        // Sesión cerrada (u otra sesión adoptada) mientras se conectaba: esta ya no se quiere.
        guard config.user == user, !Task.isCancelled else {
            client.close()
            throw RoborockMQTT.Closed()
        }
        mqtt = client
        subscribed = []
        watchIdle()
        return client
    }

    /// Suelta la conexión tras dos minutos sin una petición: la app sondea cada pocos segundos
    /// mientras está en pantalla, así que una conexión en silencio significa que nadie mira.
    private func watchIdle() {
        idleWatch?.cancel()
        idleWatch = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if Date().timeIntervalSince(self.lastUsed) > Self.idleTimeout, self.replies.isEmpty, self.mapaReplies.isEmpty {
                    self.dropBroker()
                    return
                }
            }
        }
    }

    private func brokerLost() {
        mqtt = nil
        subscribed = []
        idleWatch?.cancel()
        failReplies(RoborockMQTT.Closed())
        // Reconectar enseguida es lo que hace que prohíban a un cliente: esperar un poco.
        retryAt = max(retryAt, Date().addingTimeInterval(retryDelay))
        retryDelay = min(retryDelay * 1.5, 600)
    }

    private func dropBroker() {
        opening?.cancel()
        mqtt?.close()
        mqtt = nil
        subscribed = []
        idleWatch?.cancel()
        idleWatch = nil
        failReplies(RoborockMQTT.Closed())
    }

    private func failReplies(_ error: Error) {
        let waiting = replies
        replies = [:]
        for (_, continuation) in waiting { continuation.resume(throwing: error) }
        let esperandoMapa = mapaReplies
        mapaReplies = [:]
        for (_, esperando) in esperandoMapa { esperando.continuation.resume(throwing: error) }
    }
}

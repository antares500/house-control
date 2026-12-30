import Foundation
import CryptoKit
import HouseCore
import HouseProviders

/// Lo que la app necesita de un backend de dispositivos, sea como sea que esté conectada la cuenta.
@MainActor
protocol DeviceCloud: AnyObject {
    var isConfigured: Bool { get }
    var knownCodes: [String: Set<String>] { get }
    /// Rangos numéricos de los puntos de datos de cada dispositivo (las escalas de brillo difieren por modelo).
    var knownRanges: [String: TuyaMapper.Ranges] { get }
    /// Valores de los puntos de datos enum de cada dispositivo (las potencias de aspiración de una aspiradora difieren por modelo).
    var knownEnums: [String: TuyaMapper.Enums] { get }
    /// Descriptores completos de la especificación, cuando la ruta los lee:
    /// tipo, rango, escala, unidad, valores y si cada punto se puede escribir.
    var descriptoresConocidos: [String: [ProviderFunctionDescriptor]] { get }
    func listDevices() async throws -> [[String: Any]]
    func status(of ids: [String]) async throws -> [String: [[String: Any]]]
    func send(_ commands: [[String: Any]], to deviceId: String) async throws
    /// Asegura que las funciones del dispositivo se conocen antes de construir el primer comando.
    func prepare(_ deviceId: String) async
    /// La dirección de emisión en directo de una cámara del tipo dado ("hls"), o nil.
    func streamURL(_ deviceId: String, type: String) async throws -> String?
}

extension TuyaService: DeviceCloud {
    func prepare(_ deviceId: String) async {}
}

/// El código de error de Tuya tras una petición fallida, lo haya lanzado el backend que sea.
func tuyaCode(of error: Error) -> String {
    if let movil = error as? ErrorTuyaMovil, case .fallo(_, let codigo) = movil {
        return codigo
    }
    return (error as? SmartLifeService.Failure)?.code
        ?? (error as? TuyaService.Failure)?.code ?? ""
}

/// Acceso a la cuenta Smart Life sin un proyecto de desarrollador Tuya: el usuario aprueba un
/// inicio por QR en la app Smart Life y la app habla con la pasarela «device sharing» de Tuya.
/// Esto es un puerto Swift del `tuya-device-sharing-sdk` de código abierto sobre el que está
/// construida la integración Tuya de Home Assistant, y se identifica del mismo modo.
@MainActor
final class SmartLifeService: DeviceCloud {
    private static let clientId = "HA_3y9q4ak7g4ephrvke"
    private static let schema = "haauthorize"
    private static let loginHost = "https://apigw.iotbing.com"

    struct Session: Codable {
        var userCode: String
        var accessToken: String
        var refreshToken: String
        var expiresAt: Double   // ms desde 1970
        var uid: String
        var endpoint: String
        var username: String
        /// Se pone cuando la pasarela dejó de aceptar esta sesión incluso tras una lectura nueva y un
        /// refresco: solo entrar otra vez (usuario y contraseña, o el QR secundario) la trae de vuelta.
        var expired: Bool?
    }

    /// Códigos con los que la pasarela rechaza la sesión y no la petición:
    /// "sign invalid" (la firma se clavea en un token de refresco que ya no conoce) y
    /// "token invalid".
    static let sessionCodes: Set<String> = ["-9999999", "1010"]
    static let expiredMessage = "La sesión de Smart Life caducó. Vuelve a entrar con usuario y contraseña."

    struct Failure: LocalizedError {
        let message: String
        /// El código de error de Tuya cuando la nube respondió con uno ("2008", "1109", …).
        var code = ""
        var errorDescription: String? { message }
    }

    private let vault: SecretStore
    private(set) var session: Session?
    private var sessionStamp: Date?
    private var loaded = false
    private(set) var knownCodes: [String: Set<String>] = [:]
    private(set) var knownRanges: [String: TuyaMapper.Ranges] = [:]
    private(set) var knownEnums: [String: TuyaMapper.Enums] = [:]
    /// Descriptores de especificación por dispositivo, para el modelo común.
    private(set) var descriptoresConocidos: [String: [ProviderFunctionDescriptor]] = [:]
    /// El refresco en curso; cada petición que necesita uno espera a este mismo.
    private var refreshTask: Task<Void, Never>?
    /// Se llama con true cuando la sesión murió (hace falta un inicio QR nuevo), false cuando vuelve a funcionar.
    var onExpiredChange: ((Bool) -> Void)?
    /// Envía una petición y lee su JSON; las pruebas ponen aquí una pasarela falsa.
    var fetch: (URLRequest) async throws -> [String: Any] = { try await SmartLifeService.json(for: $0) }

    /// La sesión vive en `smartlife.json` dentro de `directory`.
    convenience init(directory: URL) {
        self.init(vault: FileSecretStore(url: directory.appendingPathComponent("smartlife.json")))
    }

    init(vault: SecretStore) {
        self.vault = vault
        reloadSession()
    }

    /// Refrescar rota el token de refresco, así que un segundo proceso (`--diagnose` junto a la
    /// app en marcha) debe recoger lo que guardó el otro en vez de seguir con un token que ya
    /// no funciona.
    private func reloadSession(force: Bool = false) {
        let stamp = vault.stamp
        guard force || !loaded || stamp != sessionStamp else { return }
        loaded = true
        sessionStamp = stamp
        session = vault.read().flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
    }

    var isConfigured: Bool { session != nil }
    var isExpired: Bool { session?.expired == true }

    var publicInfo: [String: Any] {
        ["connected": isConfigured, "expired": isExpired, "userCode": session?.userCode ?? "", "account": session?.username ?? ""]
    }

    private func store(_ new: Session?) {
        session = new
        vault.write(new.flatMap { try? JSONEncoder().encode($0) })
        sessionStamp = vault.stamp
    }

    func signOut() {
        store(nil)
        knownCodes = [:]
        knownRanges = [:]
        knownEnums = [:]
        descriptoresConocidos = [:]
    }

    // MARK: - Inicio QR

    /// Pide a Tuya un ticket de inicio; la cadena devuelta es lo que debe contener el código QR.
    func beginLogin(userCode: String) async throws -> (token: String, qrContent: String) {
        let code = userCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, let encoded = code.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
            throw Failure(message: "Introduce primero el User Code de la app Smart Life.")
        }
        let url = URL(string: "\(Self.loginHost)/v1.0/m/life/home-assistant/qrcode/tokens?clientid=\(Self.clientId)&usercode=\(encoded)&schema=\(Self.schema)")!
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        let json = try await fetch(request)
        guard json["success"] as? Bool == true, let result = json["result"] as? [String: Any],
              let token = result["qrcode"] as? String else {
            throw Failure(message: Self.explain(json, fallback: "Tuya no aceptó este User Code."))
        }
        return (token, "tuyaSmart--qrLogin?token=\(token)")
    }

    /// Verdadero cuando el usuario ha confirmado el inicio en la app Smart Life.
    func finishLogin(token: String, userCode: String) async throws -> Bool {
        let code = userCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let encoded = code.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? code
        let url = URL(string: "\(Self.loginHost)/v1.0/m/life/home-assistant/qrcode/tokens/\(token)?clientid=\(Self.clientId)&usercode=\(encoded)")!
        let json = try await fetch(URLRequest(url: url, timeoutInterval: 12))
        guard json["success"] as? Bool == true, let r = json["result"] as? [String: Any],
              let access = r["access_token"] as? String, let refresh = r["refresh_token"] as? String,
              let endpoint = r["endpoint"] as? String else { return false }
        let now = (json["t"] as? Double) ?? Date().timeIntervalSince1970 * 1000
        store(Session(userCode: code, accessToken: access, refreshToken: refresh,
                      expiresAt: now + ((r["expire_time"] as? Double) ?? 7200) * 1000,
                      uid: r["uid"] as? String ?? "", endpoint: endpoint,
                      username: r["username"] as? String ?? ""))
        onExpiredChange?(false)
        return true
    }

    static func qrImageDataURL(for text: String) -> String? {
        QRCode.png(for: text).map { "data:image/png;base64,\($0.base64EncodedString())" }
    }

    // MARK: - Dispositivos

    func listDevices() async throws -> [[String: Any]] {
        var devices: [[String: Any]] = []
        let homes = try await request("GET", "/v1.0/m/life/users/homes") as? [[String: Any]] ?? []
        for home in homes {
            // ownerId llega como número o como cadena según la cuenta.
            guard let homeId = (home["ownerId"] as? String) ?? (home["ownerId"] as? NSNumber)?.stringValue else { continue }
            let list = try await request("GET", "/v1.0/m/life/ha/home/devices", query: ["homeId": homeId]) as? [[String: Any]] ?? []
            for d in list {
                guard let id = d["id"] as? String else { continue }
                let status = d["status"] as? [[String: Any]] ?? []
                let codes = status.compactMap { $0["code"] as? String }
                knownCodes[id] = Set(codes)
                var dispositivo: [String: Any] = [
                    "id": id,
                    "name": d["name"] as? String ?? id,
                    "category": d["category"] as? String ?? "",
                    "product": d["product_name"] as? String ?? "",
                    "online": d["online"] as? Bool ?? false,
                    "codes": codes,
                    "home": home["name"] as? String ?? "",
                    // Estado crudo y parentesco para el modelo común de
                    // proveedores: canales, hijos de pasarela y sensores
                    // no se pueden reconstruir solo con los códigos.
                    "status": status,
                ]
                if let habitacion = (d["room_name"] as? String)
                    ?? (d["roomName"] as? String) ?? (d["room"] as? String),
                   !habitacion.isEmpty {
                    dispositivo["room"] = habitacion
                }
                if let padre = (d["parent_id"] as? String)
                    ?? (d["parentId"] as? String)
                    ?? (d["parent_device_id"] as? String),
                   !padre.isEmpty {
                    dispositivo["parentId"] = padre
                }
                if let sub = d["sub"] { dispositivo["sub"] = sub }
                devices.append(dispositivo)
            }
        }
        return devices
    }

    func status(of ids: [String]) async throws -> [String: [[String: Any]]] {
        var out: [String: [[String: Any]]] = [:]
        for chunk in stride(from: 0, to: ids.count, by: 20).map({ Array(ids[$0..<min($0 + 20, ids.count)]) }) {
            let list = try await request("GET", "/v1.0/m/life/ha/devices/detail", query: ["devIds": chunk.joined(separator: ",")]) as? [[String: Any]] ?? []
            for d in list {
                guard let id = d["id"] as? String, let status = d["status"] as? [[String: Any]] else { continue }
                out[id] = status
                knownCodes[id, default: []].formUnion(status.compactMap { $0["code"] as? String })
            }
        }
        for id in ids where knownRanges[id] == nil { await loadSpecification(of: id) }
        return out
    }

    func send(_ commands: [[String: Any]], to deviceId: String) async throws {
        guard !commands.isEmpty else { return }
        _ = try await request("POST", "/v1.1/m/thing/\(deviceId)/commands", body: ["commands": commands])
    }

    /// La dirección de emisión en directo de una cámara, tal como la pide el SDK device-sharing
    /// (`get_device_stream_allocate`).
    func streamURL(_ deviceId: String, type: String) async throws -> String? {
        let result = try await request("POST", "/v1.0/m/ipc/\(deviceId)/stream/actions/allocate", body: ["type": type])
        return (result as? [String: Any])?["url"] as? String ?? (result as? String)
    }

    /// Las teclas IR DIY no son puntos de datos estándar de dispositivo. Tap-to-Run de Smart Life
    /// envuelve la tecla aprendida y se expone por la misma sesión device-sharing.
    func triggerScene(homeId: String, sceneId: String) async throws {
        let result = try await request("POST", "/v1.0/m/scene/ha/trigger",
                                       body: ["homeId": homeId, "sceneId": sceneId])
        guard result as? Bool == true else { throw Failure(message: "Smart Life no ejecutó el comando IR enlazado") }
    }

    /// Las escenas Tap-to-Run de la cuenta (`id`, `name`, `homeId`), que pueden envolver teclas IR aprendidas.
    func scenes() async throws -> [[String: Any]] {
        var out: [[String: Any]] = []
        let homes = try await request("GET", "/v1.0/m/life/users/homes") as? [[String: Any]] ?? []
        for home in homes {
            guard let homeId = (home["ownerId"] as? String) ?? (home["ownerId"] as? NSNumber)?.stringValue else { continue }
            let list = try await request("GET", "/v1.0/m/scene/ha/home/scenes", query: ["homeId": homeId]) as? [[String: Any]] ?? []
            for s in list {
                guard let id = (s["scene_id"] as? String) ?? (s["id"] as? String) else { continue }
                // Los dispositivos que mueven sus acciones, para listar primero las escenas propias de un mando.
                let targets = (s["actions"] as? [[String: Any]] ?? []).compactMap { $0["entity_id"] as? String }
                out.append(["id": id, "name": s["name"] as? String ?? id, "homeId": homeId, "devices": targets,
                            "enabled": (s["enabled"] as? NSNumber)?.boolValue ?? true])
            }
        }
        return out
    }

    /// Instantánea de solo lectura para diagnóstico: estado y especificación en bruto de los dispositivos dados.
    func diagnostics(for ids: [String]) async -> [String: Any] {
        var out: [String: Any] = [:]
        let details = (try? await request("GET", "/v1.0/m/life/ha/devices/detail", query: ["devIds": ids.joined(separator: ",")])) as? [[String: Any]] ?? []
        for d in details {
            guard let id = d["id"] as? String else { continue }
            var entry: [String: Any] = [:]
            for key in ["name", "category", "product_name", "online", "status", "sub"] { entry[key] = d[key] ?? NSNull() }
            do { entry["specification"] = try await request("GET", "/v1.1/m/life/\(id)/specifications") }
            catch { entry["specification_error"] = error.localizedDescription }
            // Cómo la nube mapea puntos de datos en bruto a códigos de estado; también muestra lo último que supo.
            do { entry["strategy"] = try await request("GET", "/v1.0/m/life/devices/\(id)/status") }
            catch { entry["strategy_error"] = error.localizedDescription }
            out[id] = entry
        }
        return out
    }

    func prepare(_ deviceId: String) async {
        if knownRanges[deviceId] == nil { await loadSpecification(of: deviceId) }
    }

    /// Funciones y rangos de valores de un dispositivo; traídos una vez. Algunos dispositivos
    /// (bombillas Zigbee, mandos infrarrojos) no informan estado alguno, así que la especificación
    /// es el único sitio que dice qué comandos entienden.
    private func loadSpecification(of id: String) async {
        knownRanges[id] = [:] // recordado incluso en fallo para no reintentarlo en cada sondeo
        guard let spec = try? await request("GET", "/v1.1/m/life/\(id)/specifications") as? [String: Any] else { return }
        var ranges: TuyaMapper.Ranges = [:]
        var enums: TuyaMapper.Enums = [:]
        var codes = knownCodes[id] ?? []
        // Descriptores completos para el modelo común: «functions» es lo
        // escribible y «status» lo legible; si un código está en ambos,
        // gana escribible.
        var descriptores: [String: ProviderFunctionDescriptor] = [:]
        for key in ["status", "functions"] {
            for item in spec[key] as? [[String: Any]] ?? [] {
                guard let code = item["code"] as? String else { continue }
                codes.insert(code)
                let values = (item["values"] as? String).flatMap {
                    try? JSONSerialization.jsonObject(
                        with: Data($0.utf8)) as? [String: Any]
                } ?? [:]
                if let lo = values["min"] as? Double, let hi = values["max"] as? Double { ranges[code] = (lo, hi) }
                // Un enum lista sus valores bajo "range", un bitmap nombra sus bits bajo "label".
                if let list = (values["range"] ?? values["label"]) as? [String] { enums[code] = list }
                let tipoTexto = (item["type"] as? String ?? "").lowercased()
                let tipo: FunctionValueType
                switch tipoTexto {
                case "boolean", "bool": tipo = .boolean
                case "integer", "int", "value": tipo = .integer
                case "enum": tipo = .enumeration
                case "string", "text": tipo = .string
                case "fault", "bitmap": tipo = .fault
                case "raw": tipo = .raw
                default:
                    // Sin tipo declarado se infiere de lo que trae values,
                    // sin inventar escritura fuera de «functions».
                    if enums[code] != nil { tipo = .enumeration }
                    else if ranges[code] != nil { tipo = .integer }
                    else { tipo = .string }
                }
                var descriptor = ProviderFunctionDescriptor(
                    code: code, type: tipo, writable: key == "functions")
                if let lo = values["min"] as? Double,
                   let hi = values["max"] as? Double, hi >= lo {
                    descriptor.range = lo...hi
                }
                descriptor.step = values["step"] as? Double
                descriptor.scale = (values["scale"] as? NSNumber)?.intValue ?? 0
                descriptor.unit = values["unit"] as? String
                descriptor.values = enums[code] ?? []
                if let anterior = descriptores[code] {
                    descriptor.writable = descriptor.writable || anterior.writable
                }
                descriptores[code] = descriptor
            }
        }
        knownCodes[id] = codes
        knownRanges[id] = ranges
        knownEnums[id] = enums
        descriptoresConocidos[id] = descriptores.values
            .sorted { $0.code < $1.code }
    }

    // MARK: - Transporte cifrado y firmado

    private func needsRefresh(_ s: Session) -> Bool {
        s.expiresAt - 60_000 < Date().timeIntervalSince1970 * 1000
    }

    /// Refresca el token de acceso cuando está a punto de caducar (o cuando se fuerza con
    /// `force` tras rechazarlo la pasarela). Refrescar rota el token de refresco, así que ocurre
    /// una vez cada vez: dentro de este proceso cada llamante espera al mismo refresco, y entre la
    /// app y sus widgets un bloqueo de archivo hace que el segundo recoja lo que guardó el primero.
    private func refreshIfNeeded(force: Bool = false) async {
        if let running = refreshTask {
            await running.value
            return
        }
        guard let s = session, force || needsRefresh(s) else { return }
        let task = Task { @MainActor in await self.performRefresh(force: force, from: s.refreshToken) }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func performRefresh(force: Bool, from used: String) async {
        let lock: FileLock?
        if let url = vault.lockURL { lock = await FileLock.acquire(url) } else { lock = nil }
        defer { lock?.release() }
        // Otro proceso puede haber refrescado mientras este esperaba el bloqueo.
        reloadSession(force: true)
        guard let s = session else { return }
        if s.refreshToken != used || !(force || needsRefresh(s)) { return }
        guard let result = try? await send("GET", "/v1.0/m/token/\(s.refreshToken)", session: s) as? [String: Any],
              let access = result["accessToken"] as? String, let refresh = result["refreshToken"] as? String else { return }
        var next = s
        next.accessToken = access
        next.refreshToken = refresh
        next.expiresAt = Date().timeIntervalSince1970 * 1000 + ((result["expireTime"] as? Double) ?? 7200) * 1000
        if let uid = result["uid"] as? String { next.uid = uid }
        store(next)
    }

    /// Una petición a la pasarela. Cuando rechaza la sesión, la petición se prueba una vez más
    /// con lo que guarda ahora el llavero (un widget puede haber rotado el token) o, si nada
    /// cambió ahí, tras un refresco. Si eso también falla la sesión se marca caducada y el error
    /// dice escanear el código QR otra vez, en vez de fallar cada comando con "sign invalid"
    /// hasta que el usuario adivine qué pasó.
    private func request(_ method: String, _ path: String, query: [String: Any] = [:],
                         body: [String: Any] = [:]) async throws -> Any {
        reloadSession()
        await refreshIfNeeded()
        guard let first = session else { throw Failure(message: "Sin sesión iniciada en Smart Life") }
        do {
            let result = try await send(method, path, query: query, body: body, session: first)
            markExpired(false)
            return result
        } catch let failure as Failure where Self.sessionCodes.contains(failure.code) {
            reloadSession(force: true)
            if session?.refreshToken == first.refreshToken { await refreshIfNeeded(force: true) }
            guard let second = session else { throw failure }
            do {
                let result = try await send(method, path, query: query, body: body, session: second)
                markExpired(false)
                return result
            } catch let again as Failure where Self.sessionCodes.contains(again.code) {
                markExpired(true)
                throw Failure(message: Self.expiredMessage, code: again.code)
            }
        }
    }

    private func markExpired(_ expired: Bool) {
        guard var s = session, (s.expired == true) != expired else { return }
        s.expired = expired ? true : nil
        store(s)
        onExpiredChange?(expired)
    }

    /// El sobre cifrado y firmado alrededor de una llamada, con los tokens de la sesión dada.
    private func send(_ method: String, _ path: String, query: [String: Any] = [:],
                      body: [String: Any] = [:], session s: Session) async throws -> Any {
        let rid = UUID().uuidString.lowercased()
        let hashKey = Transport.md5Hex(rid + s.refreshToken)
        let secret = Transport.secret(requestId: rid, hashKey: hashKey)

        var queryEnc = ""
        var urlString = s.endpoint + path
        if !query.isEmpty {
            queryEnc = try Transport.encrypt(Transport.compactJSON(query), secret: secret)
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            urlString += "?encdata=" + (queryEnc.addingPercentEncoding(withAllowedCharacters: allowed) ?? queryEnc)
        }
        var bodyEnc = ""
        if !body.isEmpty { bodyEnc = try Transport.encrypt(Transport.compactJSON(body), secret: secret) }
        guard let url = URL(string: urlString) else { throw Failure(message: "URL de petición no válida") }

        let t = String(Int(Date().timeIntervalSince1970 * 1000))
        let headers = [("X-appKey", Self.clientId), ("X-requestId", rid), ("X-sid", ""), ("X-time", t), ("X-token", s.accessToken)]

        var req = URLRequest(url: url, timeoutInterval: 12)
        req.httpMethod = method
        for (name, value) in headers { req.setValue(value, forHTTPHeaderField: name) }
        req.setValue(Transport.sign(hashKey: hashKey, headers: headers, query: queryEnc, body: bodyEnc), forHTTPHeaderField: "X-sign")
        if !bodyEnc.isEmpty {
            req.httpBody = try JSONSerialization.data(withJSONObject: ["encdata": bodyEnc])
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let json = try await fetch(req)
        guard json["success"] as? Bool == true else {
            throw Failure(message: Self.explain(json, fallback: "La petición a Smart Life falló"), code: Self.code(of: json))
        }
        guard let cipher = json["result"] as? String else { return json["result"] ?? NSNull() }
        let plain = try Transport.decrypt(cipher, secret: secret)
        return (try? JSONSerialization.jsonObject(with: Data(plain.utf8), options: [.fragmentsAllowed])) ?? plain
    }

    private static func json(for request: URLRequest) async throws -> [String: Any] {
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(message: "Respuesta inesperada de Tuya")
        }
        return json
    }

    private static func code(of json: [String: Any]) -> String {
        (json["code"] as? String) ?? (json["code"] as? NSNumber)?.stringValue ?? ""
    }

    private static func explain(_ json: [String: Any], fallback: String) -> String {
        let code = code(of: json)
        // 2001: la nube no puede llegar al dispositivo (desenchufado, o emparejado solo por Bluetooth).
        if code == "2001" { return "el dispositivo está sin conexión: Smart Life no puede llegar a él por Wi-Fi (código 2001)" }
        let msg = json["msg"] as? String ?? fallback
        return code.isEmpty ? msg : "\(msg) (código \(code))"
    }

    /// El sobre de petición de la pasarela: clave AES-GCM por petición derivada del id de
    /// petición y el token de refresco, cargas enviadas como `encdata`, HMAC sobre cabeceras + cargas.
    enum Transport {
        private static let alphabet = Array("ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678")

        static func md5Hex(_ text: String) -> String {
            Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }

        static func secret(requestId: String, hashKey: String) -> String {
            let mac = HMAC<SHA256>.authenticationCode(for: Data(hashKey.utf8), using: SymmetricKey(data: Data(requestId.utf8)))
            return String(mac.map { String(format: "%02x", $0) }.joined().prefix(16))
        }

        static func sign(hashKey: String, headers: [(String, String)], query: String, body: String) -> String {
            let text = headers.filter { !$0.1.isEmpty }.map { "\($0.0)=\($0.1)" }.joined(separator: "||") + query + body
            let mac = HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: SymmetricKey(data: Data(hashKey.utf8)))
            return mac.map { String(format: "%02x", $0) }.joined()
        }

        static func compactJSON(_ object: [String: Any]) throws -> String {
            let data = try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
            return String(data: data, encoding: .utf8) ?? "{}"
        }

        static func encrypt(_ plain: String, secret: String, nonce fixed: String? = nil) throws -> String {
            let nonceText = fixed ?? String((0..<12).map { _ in alphabet.randomElement()! })
            let nonce = try AES.GCM.Nonce(data: Data(nonceText.utf8))
            let box = try AES.GCM.seal(Data(plain.utf8), using: SymmetricKey(data: Data(secret.utf8)), nonce: nonce)
            return Data(nonceText.utf8).base64EncodedString() + (box.ciphertext + box.tag).base64EncodedString()
        }

        static func decrypt(_ cipher: String, secret: String) throws -> String {
            guard let data = Data(base64Encoded: cipher), data.count > 28 else {
                throw Failure(message: "No se pudo decodificar la respuesta de Smart Life")
            }
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: data.prefix(12)),
                                            ciphertext: data.dropFirst(12).dropLast(16), tag: data.suffix(16))
            let plain = try AES.GCM.open(box, using: SymmetricKey(data: Data(secret.utf8)))
            return String(data: plain, encoding: .utf8) ?? ""
        }
    }
}

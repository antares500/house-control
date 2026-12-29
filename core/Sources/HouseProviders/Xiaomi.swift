import Foundation
import CryptoKit

// Xiaomi Mi Home en la nube, sin vías locales.
//
// Todo ocurre dentro de las aplicaciones hablando HTTPS con la cuenta Xiaomi:
// sesión por QR primero, listado completo por región y catálogo MIoT-Spec en
// tiempo de ejecución, de modo que un modelo nuevo queda soportado sin
// actualizar la app. Es compatibilidad no oficial: la identidad de cliente
// va aislada en la configuración inyectada, sin constantes reales en el
// repositorio, y la interfaz debe decirlo claramente. La identidad oficial
// de la integración de Home Assistant es de Xiaomi y no se reutiliza.

/// Región de la cuenta Xiaomi. España usa normalmente Europa.
public enum XiaomiRegion: String, Codable, CaseIterable, Equatable, Sendable {
    case china = "cn"
    case europa = "de"
    case eeuu = "us"
    case rusia = "ru"
    case taiwan = "tw"
    case singapur = "sg"
    case india = "in"
    case internacional = "i2"

    /// Host de la nube de dispositivos de la región.
    public var apiHost: String {
        switch self {
        case .china: return "api.io.mi.com"
        case .europa: return "de.api.io.mi.com"
        case .eeuu: return "us.api.io.mi.com"
        case .rusia: return "ru.api.io.mi.com"
        case .taiwan: return "tw.api.io.mi.com"
        case .singapur: return "sg.api.io.mi.com"
        case .india: return "in.api.io.mi.com"
        case .internacional: return "i2.api.io.mi.com"
        }
    }
}

/// Identidad de cliente inyectada por la app. Sin valores reales en el
/// repositorio: si Xiaomi concede identidad propia, solo cambia esto.
public struct XiaomiClientIdentity: Sendable {
    public var clientID: String
    public var appName: String
    public var userAgent: String
    public var serviceID: String

    public init(
        clientID: String = "",
        appName: String = "House Control",
        userAgent: String = "HouseControl",
        serviceID: String = "xiaomiio"
    ) {
        self.clientID = clientID
        self.appName = appName
        self.userAgent = userAgent
        self.serviceID = serviceID
    }
}

/// Configuración de la cuenta Xiaomi.
public struct XiaomiConfiguration: Sendable {
    public var identity: XiaomiClientIdentity
    /// Regiones a consultar; Europa preseleccionada.
    public var regions: [XiaomiRegion]
    /// Buscar en todas las regiones y unir, deduplicando por identificador.
    public var searchAllRegions: Bool
    public var accountBaseURL: URL
    /// Base del catálogo público de especificaciones MIoT.
    public var specBaseURL: URL
    /// Intervalo mínimo de sondeo de estado, en segundos.
    public var pollingInterval: TimeInterval
    /// Presupuesto de peticiones por hora para no agotar límites de cuenta.
    public var hourlyRequestBudget: Int

    public init(
        identity: XiaomiClientIdentity = XiaomiClientIdentity(),
        regions: [XiaomiRegion] = [.europa],
        searchAllRegions: Bool = false,
        accountBaseURL: URL = URL(string: "https://account.xiaomi.com")!,
        specBaseURL: URL = URL(string: "https://miot-spec.org/miot-spec-v2")!,
        pollingInterval: TimeInterval = 30,
        hourlyRequestBudget: Int = 600
    ) {
        self.identity = identity
        self.regions = regions
        self.searchAllRegions = searchAllRegions
        self.accountBaseURL = accountBaseURL
        self.specBaseURL = specBaseURL
        self.pollingInterval = pollingInterval
        self.hourlyRequestBudget = hourlyRequestBudget
    }
}

/// Sesión de la cuenta. La app la persiste en el llavero vía callback; la
/// contraseña nunca se guarda.
public struct XiaomiSession: Codable, Equatable, Sendable {
    public var userID: String
    public var serviceToken: String
    public var ssecurity: String
    public var region: XiaomiRegion

    public init(
        userID: String,
        serviceToken: String,
        ssecurity: String,
        region: XiaomiRegion = .europa
    ) {
        self.userID = userID
        self.serviceToken = serviceToken
        self.ssecurity = ssecurity
        self.region = region
    }
}

/// Estado de conexión que la interfaz debe reflejar.
public enum XiaomiConnectionState: Equatable, Sendable {
    case desconectado
    /// QR mostrado, esperando escaneo con Mi Home.
    case esperandoQR(url: String)
    case necesitaCaptcha
    case necesitaCodigo
    case conectado
    case necesitaLogin
}

public enum XiaomiError: Error, Equatable, Sendable {
    case necesitaLogin
    case necesitaCaptcha
    case necesitaCodigo
    case sesionCaducada
    case accionNoDisponible(String)
    case fueraDeRango(String)
    /// El vídeo de cámaras Xiaomi usa P2P cifrado: módulo final pendiente.
    case videoPendienteP2P
    case presupuestoAgotado
    case api(codigo: Int, mensaje: String)
    case respuestaInvalida(String)
}

extension XiaomiError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .necesitaLogin:
            return "Conecta tu cuenta Xiaomi escaneando el código QR con Mi Home."
        case .necesitaCaptcha:
            return "Xiaomi pide resolver un captcha para entrar con contraseña."
        case .necesitaCodigo:
            return "Xiaomi envió un código de verificación a tu cuenta."
        case .sesionCaducada:
            return "La sesión Xiaomi caducó; vuelve a conectar con el código QR."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en este dispositivo Xiaomi: \(detalle)."
        case .fueraDeRango(let detalle):
            return "Valor fuera del rango que declara el dispositivo: \(detalle)."
        case .videoPendienteP2P:
            return "El vídeo en directo de Xiaomi usa P2P cifrado y aún está pendiente; sí puedes usar los controles de la cámara."
        case .presupuestoAgotado:
            return "Se alcanzó el presupuesto de peticiones a Xiaomi por ahora; se reanudará solo."
        case .api(let codigo, let mensaje):
            return "Xiaomi respondió con error \(codigo): \(mensaje)."
        case .respuestaInvalida(let detalle):
            return "Respuesta de Xiaomi no reconocida: \(detalle)."
        }
    }
}

/// Transporte HTTP inyectable para probar sin red ni credenciales reales.
public protocol XiaomiHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Transporte real con URLSession.
public struct XiaomiURLSessionTransport: XiaomiHTTPTransport {
    public init() {}
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw XiaomiError.respuestaInvalida("respuesta sin HTTP")
        }
        return (data, http)
    }
}

/// Reloj inyectable para sondeo y presupuesto de peticiones.
public protocol XiaomiClock: Sendable {
    func now() -> Date
}

public struct XiaomiSystemClock: XiaomiClock {
    public init() {}
    public func now() -> Date { Date() }
}

/// Propiedad MIoT declarada por la especificación del modelo.
struct XiaomiProperty: Equatable, Sendable {
    var siid: Int
    var piid: Int
    var name: String
    var format: String
    var readable: Bool
    var writable: Bool
    var unit: String?
    var minValue: Double?
    var maxValue: Double?
    var valueList: [String] = []
    var value: JSONValue?

    var code: String { "\(siid):\(piid):\(name)" }
}

/// Acción MIoT declarada por la especificación del modelo.
struct XiaomiAction: Equatable, Sendable {
    var siid: Int
    var aiid: Int
    var name: String
    var code: String { "action:\(siid):\(aiid):\(name)" }
}

/// Especificación MIoT de un modelo, cacheada por URN.
struct XiaomiSpec: Sendable {
    var urn: String
    var properties: [XiaomiProperty] = []
    var actions: [XiaomiAction] = []
}

/// Dispositivo crudo de la cuenta, antes de mapear a capacidades.
struct XiaomiRawDevice: Sendable {
    var did: String
    var name: String
    var model: String
    var region: XiaomiRegion
    var homeName: String?
    var roomName: String?
    var isOnline: Bool?
    var specURN: String?
    var spec: XiaomiSpec?
    var raw: [String: JSONValue] = [:]
}

public actor XiaomiProvider: DeviceProvider {
    public let providerID: ProviderID = .xiaomi

    private let configuration: XiaomiConfiguration
    private let transport: XiaomiHTTPTransport
    private let clock: XiaomiClock
    private let onSessionUpdated: @Sendable (XiaomiSession?) -> Void

    public private(set) var state: XiaomiConnectionState = .desconectado
    private var session: XiaomiSession?
    private var devices: [String: XiaomiRawDevice] = [:]
    private var deviceOrder: [String] = []
    /// Especificaciones cacheadas por URN y por modelo.
    private var specCache: [String: XiaomiSpec] = [:]
    private var urnByModel: [String: String] = [:]
    private var requestTimestamps: [Date] = []
    private var lastRefreshAt: Date?

    public init(
        configuration: XiaomiConfiguration = XiaomiConfiguration(),
        session: XiaomiSession? = nil,
        transport: XiaomiHTTPTransport = XiaomiURLSessionTransport(),
        clock: XiaomiClock = XiaomiSystemClock(),
        onSessionUpdated: @escaping @Sendable (XiaomiSession?) -> Void = { _ in }
    ) {
        self.configuration = configuration
        self.session = session
        self.transport = transport
        self.clock = clock
        self.onSessionUpdated = onSessionUpdated
        if session != nil { state = .conectado }
    }

    // MARK: - Sesión por QR y contraseña

    /// Reanuda la sesión guardada; sin sesión pide conectar por QR.
    public func connect() async throws {
        guard session != nil else {
            state = .necesitaLogin
            throw XiaomiError.necesitaLogin
        }
        state = .conectado
    }

    /// Empieza el login por QR: devuelve la URL a mostrar para escanear con
    /// Mi Home. Sin contraseña, sin captcha y sin gastar códigos.
    @discardableResult
    public func beginQRLogin() async throws -> String {
        var components = URLComponents(
            url: configuration.accountBaseURL.appendingPathComponent("longPolling/loginUrl"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "sid", value: configuration.identity.serviceID),
            URLQueryItem(name: "_qrsize", value: "240"),
        ]
        guard let url = components?.url else {
            throw XiaomiError.respuestaInvalida("URL de QR no válida")
        }
        let json = try await sendJSON(request(url: url))
        guard let qr = json["qr"]?.stringValue ?? json["loginUrl"]?.stringValue else {
            throw XiaomiError.respuestaInvalida("login QR sin URL")
        }
        state = .esperandoQR(url: qr)
        return qr
    }

    /// Completa el login cuando Mi Home confirma el QR. La respuesta trae la
    /// sesión; se persiste vía callback y nunca se guarda contraseña alguna.
    public func completeQRLogin(pollURL: String) async throws {
        guard let url = URL(string: pollURL) else {
            throw XiaomiError.respuestaInvalida("URL de confirmación QR no válida")
        }
        let json = try await sendJSON(request(url: url))
        try adoptSession(from: json)
    }

    /// Alternativa guiada con contraseña. Nunca reintenta en bucle: captcha y
    /// código se comunican como estados para que la interfaz los pida una vez.
    public func login(
        username: String,
        password: String,
        captcha: String? = nil,
        code: String? = nil
    ) async throws {
        var components = URLComponents(
            url: configuration.accountBaseURL.appendingPathComponent("pass/serviceLoginAuth2"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "sid", value: configuration.identity.serviceID)]
        guard let url = components?.url else {
            throw XiaomiError.respuestaInvalida("URL de login no válida")
        }
        var request = request(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // La contraseña viaja como MD5 en mayúsculas sobre TLS, nunca en claro,
        // y no se conserva tras el login.
        let digest = Insecure.MD5.hash(data: Data(password.utf8))
        let hash = digest.map { String(format: "%02X", $0) }.joined()
        var fields = [
            "user=\(Self.formEncode(username))",
            "hash=\(hash)",
            "sid=\(Self.formEncode(configuration.identity.serviceID))",
        ]
        if let captcha { fields.append("captCode=\(Self.formEncode(captcha))") }
        if let code { fields.append("ticket=\(Self.formEncode(code))") }
        request.httpBody = Data(fields.joined(separator: "&").utf8)
        let json = try await sendJSON(request)
        if json["captchaUrl"] != nil || json["code"]?.numberValue == 87001 {
            state = .necesitaCaptcha
            throw XiaomiError.necesitaCaptcha
        }
        if json["notificationUrl"] != nil || json["code"]?.numberValue == 70016 {
            state = .necesitaCodigo
            throw XiaomiError.necesitaCodigo
        }
        try adoptSession(from: json)
    }

    private func adoptSession(from json: [String: JSONValue]) throws {
        guard let userID = json["userId"]?.stringValue
                ?? json["userId"]?.numberValue.map({ String(Int($0)) }),
              let token = json["serviceToken"]?.stringValue,
              let ssecurity = json["ssecurity"]?.stringValue else {
            state = .necesitaLogin
            throw XiaomiError.respuestaInvalida("login sin sesión completa")
        }
        let region = json["region"]?.stringValue
            .flatMap(XiaomiRegion.init(rawValue:)) ?? configuration.regions.first ?? .europa
        let newSession = XiaomiSession(
            userID: userID, serviceToken: token, ssecurity: ssecurity, region: region
        )
        session = newSession
        state = .conectado
        onSessionUpdated(newSession)
    }

    public func disconnect() async {
        session = nil
        state = .desconectado
    }

    // MARK: - Descubrimiento multirregión

    /// Lista completa de la cuenta en las regiones elegidas —o en todas—,
    /// deduplicada por identificador. El token de dispositivo que devuelve
    /// la nube se descarta al entrar: todo va por nube y no se necesita.
    public func discoverDevices() async throws -> [ProviderDevice] {
        try await connect()
        let regions = configuration.searchAllRegions
            ? XiaomiRegion.allCases : configuration.regions
        var found: [String: XiaomiRawDevice] = [:]
        var order: [String] = []
        for region in regions {
            let list = try await deviceList(region: region)
            for device in list where found[device.did] == nil {
                found[device.did] = device
                order.append(device.did)
            }
        }
        devices = found
        deviceOrder = order
        for id in order {
            guard var device = devices[id] else { continue }
            device.spec = await loadSpec(for: device)
            devices[id] = device
        }
        return try await refresh(deviceIDs: order)
    }

    private func deviceList(region: XiaomiRegion) async throws -> [XiaomiRawDevice] {
        let json = try await cloud(
            region: region,
            path: "app/home/device_list",
            body: ["getVirtualModel": .bool(true), "getHuamiDevices": .number(1)]
        )
        let list = array(json["result"]?.objectValue?["list"])
            ?? array(json["list"]) ?? []
        return list.compactMap { item in
            guard case .object(let object) = item,
                  let did = object["did"]?.stringValue else { return nil }
            return XiaomiRawDevice(
                did: did,
                name: object["name"]?.stringValue ?? object["model"]?.stringValue ?? did,
                model: object["model"]?.stringValue ?? "",
                region: region,
                homeName: object["home_name"]?.stringValue ?? object["homeName"]?.stringValue,
                roomName: object["room_name"]?.stringValue ?? object["roomName"]?.stringValue,
                isOnline: object["isOnline"]?.boolValue ?? object["online"]?.boolValue,
                specURN: object["spec_urn"]?.stringValue ?? object["urn"]?.stringValue,
                raw: Self.sanitized(object)
            )
        }
    }

    // MARK: - Catálogo MIoT en tiempo de ejecución

    /// Resuelve modelo → URN → especificación, con caché. Sin especificación,
    /// el dispositivo entra genérico de solo lectura.
    private func loadSpec(for device: XiaomiRawDevice) async -> XiaomiSpec? {
        var urn = device.specURN ?? urnByModel[device.model]
        if urn == nil, !device.model.isEmpty {
            var components = URLComponents(
                url: configuration.specBaseURL.appendingPathComponent("instance"),
                resolvingAgainstBaseURL: false
            )
            components?.queryItems = [URLQueryItem(name: "model", value: device.model)]
            if let url = components?.url,
               let json = try? await sendJSON(request(url: url)) {
                urn = json["type"]?.stringValue ?? json["urn"]?.stringValue
            }
        }
        guard let urn else { return nil }
        urnByModel[device.model] = urn
        if let cached = specCache[urn] { return cached }
        var components = URLComponents(
            url: configuration.specBaseURL.appendingPathComponent("instance"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "type", value: urn)]
        guard let url = components?.url,
              let json = try? await sendJSON(request(url: url)),
              let spec = Self.parseSpec(json, urn: urn) else { return nil }
        specCache[urn] = spec
        return spec
    }

    /// Interpreta la especificación MIoT: servicios con propiedades y acciones.
    static func parseSpec(_ json: [String: JSONValue], urn: String) -> XiaomiSpec? {
        var spec = XiaomiSpec(urn: urn)
        for serviceValue in array(json["services"]) ?? [] {
            guard case .object(let service) = serviceValue,
                  let siid = service["iid"]?.numberValue.map(Int.init) else { continue }
            for propertyValue in array(service["properties"]) ?? [] {
                guard case .object(let property) = propertyValue,
                      let piid = property["iid"]?.numberValue.map(Int.init) else { continue }
                let access = array(property["access"])?.compactMap(\.stringValue) ?? []
                let range = property["value-range"]?.objectValue
                spec.properties.append(XiaomiProperty(
                    siid: siid,
                    piid: piid,
                    name: property["type"]?.stringValue.map(Self.shortName)
                        ?? property["name"]?.stringValue ?? "propiedad",
                    format: property["format"]?.stringValue ?? "string",
                    readable: access.contains("read"),
                    writable: access.contains("write"),
                    unit: property["unit"]?.stringValue,
                    minValue: range?["min"]?.numberValue,
                    maxValue: range?["max"]?.numberValue,
                    valueList: (array(property["value-list"]) ?? []).compactMap {
                        $0.objectValue?["description"]?.stringValue
                            ?? $0.objectValue?["value"]?.numberValue.map { String(Int($0)) }
                    }
                ))
            }
            for actionValue in array(service["actions"]) ?? [] {
                guard case .object(let action) = actionValue,
                      let aiid = action["iid"]?.numberValue.map(Int.init) else { continue }
                spec.actions.append(XiaomiAction(
                    siid: siid,
                    aiid: aiid,
                    name: action["type"]?.stringValue.map(Self.shortName)
                        ?? action["name"]?.stringValue ?? "acción"
                ))
            }
        }
        return spec.properties.isEmpty && spec.actions.isEmpty ? nil : spec
    }

    /// Nombre corto de un URN MIoT: el segmento anterior al valor.
    static func shortName(_ urn: String) -> String {
        let parts = urn.split(separator: ":").map(String.init)
        return parts.count >= 4 ? parts[3] : urn
    }

    // MARK: - Estado y control por nube

    /// Lee en lote las propiedades legibles y devuelve el estado mapeado.
    /// Respeta el intervalo de sondeo y el presupuesto de peticiones.
    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        try await connect()
        let ids = deviceIDs.isEmpty ? deviceOrder : deviceIDs
        for id in ids {
            guard var device = devices[id], var spec = device.spec else { continue }
            let readable = spec.properties.filter(\.readable)
            guard !readable.isEmpty else { continue }
            let params: [JSONValue] = readable.map {
                .object([
                    "did": .string(id),
                    "siid": .number(Double($0.siid)),
                    "piid": .number(Double($0.piid)),
                ])
            }
            let json = try await cloud(
                region: device.region,
                path: "app/miotspec/prop/get",
                body: ["params": .array(params)]
            )
            for item in array(json["result"]) ?? [] {
                guard case .object(let object) = item,
                      let siid = object["siid"]?.numberValue.map(Int.init),
                      let piid = object["piid"]?.numberValue.map(Int.init),
                      let index = spec.properties.firstIndex(where: {
                          $0.siid == siid && $0.piid == piid
                      }) else { continue }
                spec.properties[index].value = object["value"]
            }
            device.spec = spec
            devices[id] = device
        }
        lastRefreshAt = clock.now()
        return ids.compactMap { devices[$0].map(providerDevice) }
    }

    /// Segundos recomendados hasta el próximo sondeo según presupuesto.
    public func nextPollDelay() -> TimeInterval {
        let hourAgo = clock.now().addingTimeInterval(-3600)
        let recent = requestTimestamps.filter { $0 > hourAgo }.count
        if recent >= configuration.hourlyRequestBudget { return 3600 }
        if recent > configuration.hourlyRequestBudget / 2 {
            return configuration.pollingInterval * 4
        }
        return configuration.pollingInterval
    }

    /// Ejecuta una acción validada contra la especificación: nada fuera de
    /// rango ni propiedades no escribibles.
    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        guard let device = devices[deviceID], let spec = device.spec else {
            throw XiaomiError.accionNoDisponible("sin especificación MIoT")
        }
        switch action {
        case .setPower(_, let isOn):
            try await write(device: device, spec: spec, name: "on", value: .bool(isOn))
        case .setBrightness(let value):
            try await write(device: device, spec: spec, name: "brightness", value: .number(value))
        case .setColorTemperature(let value):
            try await write(
                device: device, spec: spec, name: "color-temperature", value: .number(value)
            )
        case .setCameraPrivacy(let isOn):
            try await write(device: device, spec: spec, name: "privacy", value: .bool(isOn))
        case .genericBool(let code, let value):
            try await write(device: device, spec: spec, code: code, value: .bool(value))
        case .genericNumber(let code, let value):
            try await write(device: device, spec: spec, code: code, value: .number(value))
        case .genericEnum(let code, let value):
            try await write(device: device, spec: spec, code: code, value: .string(value))
        case .genericText(let code, let value):
            if code.hasPrefix("action:") {
                try await runAction(device: device, spec: spec, code: code)
            } else {
                try await write(device: device, spec: spec, code: code, value: .string(value))
            }
        default:
            throw XiaomiError.accionNoDisponible("acción no mapeada en MIoT")
        }
    }

    private func write(
        device: XiaomiRawDevice,
        spec: XiaomiSpec,
        name: String? = nil,
        code: String? = nil,
        value: JSONValue
    ) async throws {
        guard let property = spec.properties.first(where: {
            $0.writable && ($0.name == name || $0.code == code)
        }) else {
            throw XiaomiError.accionNoDisponible(name ?? code ?? "propiedad")
        }
        if let number = value.numberValue {
            if let min = property.minValue, number < min {
                throw XiaomiError.fueraDeRango("\(property.name): mínimo \(min)")
            }
            if let max = property.maxValue, number > max {
                throw XiaomiError.fueraDeRango("\(property.name): máximo \(max)")
            }
        }
        _ = try await cloud(
            region: device.region,
            path: "app/miotspec/prop/set",
            body: ["params": .array([.object([
                "did": .string(device.did),
                "siid": .number(Double(property.siid)),
                "piid": .number(Double(property.piid)),
                "value": value,
            ])])]
        )
    }

    private func runAction(
        device: XiaomiRawDevice,
        spec: XiaomiSpec,
        code: String
    ) async throws {
        guard let action = spec.actions.first(where: { $0.code == code }) else {
            throw XiaomiError.accionNoDisponible(code)
        }
        _ = try await cloud(
            region: device.region,
            path: "app/miotspec/action",
            body: ["params": .object([
                "did": .string(device.did),
                "siid": .number(Double(action.siid)),
                "aiid": .number(Double(action.aiid)),
                "in": .array([]),
            ])]
        )
    }

    /// Vídeo P2P cifrado: módulo final, error explícito en vez de fingirlo.
    public func videoURL(for deviceID: String) async throws -> URL? {
        throw XiaomiError.videoPendienteP2P
    }

    // MARK: - Transporte de nube

    /// Llamada a la nube de dispositivos de una región con la sesión guardada.
    private func cloud(
        region: XiaomiRegion,
        path: String,
        body: [String: JSONValue]
    ) async throws -> [String: JSONValue] {
        guard let session else { throw XiaomiError.necesitaLogin }
        try consumeBudget()
        guard let url = URL(string: "https://\(region.apiHost)/\(path)") else {
            throw XiaomiError.respuestaInvalida("host regional no válido")
        }
        var request = request(url: url)
        request.httpMethod = "POST"
        request.setValue(
            "userId=\(session.userID); serviceToken=\(session.serviceToken)",
            forHTTPHeaderField: "Cookie"
        )
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let data = try JSONEncoder().encode(body)
        let payload = String(data: data, encoding: .utf8) ?? "{}"
        // Firma con el secreto de sesión; la identidad va en configuración.
        let signature = Self.sign(payload: payload, ssecurity: session.ssecurity)
        request.httpBody = Data(
            "data=\(Self.formEncode(payload))&signature=\(signature)".utf8
        )
        let json = try await sendJSON(request)
        if json["code"]?.numberValue == 3 || json["message"]?.stringValue == "auth error" {
            state = .necesitaLogin
            throw XiaomiError.sesionCaducada
        }
        return json
    }

    /// Firma HMAC-SHA256 del cuerpo con el secreto de sesión, en base64.
    static func sign(payload: String, ssecurity: String) -> String {
        let key = SymmetricKey(data: Data(ssecurity.utf8))
        let mac = HMAC<SHA256>.authenticationCode(
            for: Data(payload.utf8), using: key
        )
        return Data(mac).base64EncodedString()
    }

    private func consumeBudget() throws {
        let hourAgo = clock.now().addingTimeInterval(-3600)
        requestTimestamps = requestTimestamps.filter { $0 > hourAgo }
        guard requestTimestamps.count < configuration.hourlyRequestBudget else {
            throw XiaomiError.presupuestoAgotado
        }
        requestTimestamps.append(clock.now())
    }

    private func request(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(configuration.identity.userAgent, forHTTPHeaderField: "User-Agent")
        if !configuration.identity.clientID.isEmpty {
            request.setValue(configuration.identity.clientID, forHTTPHeaderField: "X-Client-Id")
        }
        return request
    }

    /// Envía y decodifica JSON, tolerando el prefijo anti-JSON de Xiaomi.
    private func sendJSON(_ request: URLRequest) async throws -> [String: JSONValue] {
        let (data, http) = try await transport.send(request)
        guard (200..<300).contains(http.statusCode) else {
            throw XiaomiError.api(codigo: http.statusCode, mensaje: request.url?.path ?? "")
        }
        var text = String(data: data, encoding: .utf8) ?? ""
        if text.hasPrefix("&&&START&&&") {
            text = String(text.dropFirst("&&&START&&&".count))
        }
        guard let clean = text.data(using: .utf8) else {
            throw XiaomiError.respuestaInvalida("cuerpo no UTF-8")
        }
        let value = try JSONDecoder().decode(JSONValue.self, from: clean)
        guard case .object(let object) = value else {
            throw XiaomiError.respuestaInvalida("se esperaba un objeto JSON")
        }
        return object
    }

    // MARK: - Mapeo a capacidades

    private func providerDevice(_ device: XiaomiRawDevice) -> ProviderDevice {
        var capabilities: [Capability] = []
        if let spec = device.spec {
            for property in spec.properties {
                capabilities.append(capability(for: property))
            }
            for action in spec.actions {
                capabilities.append(.genericText(
                    code: action.code, value: action.name, writable: true
                ))
            }
        } else {
            capabilities.append(.unknown(code: device.model, type: "sin especificación", value: nil))
        }
        return ProviderDevice(
            provider: .xiaomi,
            id: device.did,
            name: device.name,
            homeName: device.homeName,
            roomName: device.roomName,
            category: device.region.rawValue,
            productName: device.model,
            isOnline: device.isOnline,
            capabilities: capabilities,
            raw: device.raw
        )
    }

    /// Mapeo semántico por nombre MIoT y genérico para todo lo demás.
    private func capability(for property: XiaomiProperty) -> Capability {
        let number = property.value?.numberValue
        switch property.name {
        case "on":
            return .power(
                code: property.code, channel: nil,
                isOn: property.value?.boolValue ?? number.map { $0 != 0 }
            )
        case "brightness":
            return .brightness(
                code: property.code,
                range: (property.minValue ?? 0)...(property.maxValue ?? 100),
                value: number
            )
        case "color-temperature":
            return .colorTemperature(
                code: property.code,
                range: (property.minValue ?? 1700)...(property.maxValue ?? 6500),
                value: number
            )
        case "temperature":
            return .temperature(code: property.code, value: number, unit: property.unit ?? "°C")
        case "relative-humidity", "humidity":
            return .humidity(code: property.code, value: number)
        case "battery-level", "battery":
            return .battery(code: property.code, percentage: number)
        case "electric-power", "power-consumption":
            return .energy(code: property.code, kind: .power, value: number, unit: property.unit)
        default:
            if !property.valueList.isEmpty {
                return .genericEnum(
                    code: property.code,
                    value: property.value?.stringValue ?? number.map { String(Int($0)) },
                    values: property.valueList,
                    writable: property.writable
                )
            }
            switch property.format {
            case "bool":
                return .genericBool(
                    code: property.code,
                    value: property.value?.boolValue,
                    writable: property.writable
                )
            case "string":
                return .genericText(
                    code: property.code,
                    value: property.value?.stringValue,
                    writable: property.writable
                )
            default:
                let range: ClosedRange<Double>? = if let min = property.minValue,
                                                     let max = property.maxValue {
                    min...max
                } else { nil }
                return .genericNumber(
                    code: property.code,
                    value: number,
                    range: range,
                    unit: property.unit,
                    writable: property.writable
                )
            }
        }
    }

    // MARK: - Utilidades

    /// Retira secretos —incluido el token de dispositivo— del payload.
    static func sanitized(_ object: [String: JSONValue]) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for (key, value) in object {
            let lowered = key.lowercased()
            if lowered.contains("token") || lowered.contains("password")
                || lowered.contains("ssecurity") {
                continue
            }
            if case .object(let nested) = value {
                result[key] = .object(sanitized(nested))
            } else {
                result[key] = value
            }
        }
        return result
    }

    static func formEncode(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

/// Lista JSON si el valor lo era; en caso contrario, `nil`.
private func array(_ value: JSONValue?) -> [JSONValue]? {
    if case .array(let array) = value { return array }
    return nil
}

extension JSONValue {
    fileprivate var objectValue: [String: JSONValue]? {
        if case .object(let object) = self { return object }
        return nil
    }
}

import Foundation
import CryptoKit

// Aqara en la nube (Open API oficial), sin backend y sin vías locales.
//
// La aplicación usa las claves de desarrollador propias de la persona usuaria
// (appId, keyId y appKey de su proyecto en la plataforma de Aqara), que se
// inyectan en la configuración y nunca se guardan en el repositorio. La cuenta
// se autoriza con un código de verificación enviado por correo o SMS; no se
// pide la contraseña de Aqara Home.
//
// Hechos de protocolo según la documentación oficial de Aqara: intents
// config.auth.*, query.device.info, spec.query.specdevice.config (máx. 10 did),
// spec.query.qlinkmodel.config (máx. 5 modelos), spec.query.trait (máx. 50) y
// spec.write.trait; firma MD5 de las cabeceras ordenadas más la appKey, todo
// en minúsculas.

/// Identidad de aplicación inyectada desde fuera del repositorio, como en
/// Tapo y Xiaomi: puede ser el proyecto propio de la persona usuaria o, si
/// algún día hay acuerdo con Aqara, la identidad de House Control invisible
/// para quien conecta. Sin valores reales en el código: la firma de cada
/// petición depende de esta identidad y sin ella la nube rechaza el login.
public struct AqaraAppIdentity: Equatable, Sendable {
    public var appId: String
    public var keyId: String
    public var appKey: String
    public var baseURL: URL

    public init(
        appId: String, keyId: String, appKey: String,
        baseURL: URL = URL(string: "https://open-ger.aqara.com/v3.0/open/api")!
    ) {
        self.appId = appId
        self.keyId = keyId
        self.appKey = appKey
        self.baseURL = baseURL
    }

    public var estaCompleta: Bool {
        !appId.isEmpty && !keyId.isEmpty && !appKey.isEmpty
    }
}

/// Configuración de la cuenta Aqara. Las claves son del proyecto propio de la
/// persona usuaria; la app las guarda en el llavero y las inyecta aquí.
public struct AqaraConfiguration: Sendable {
    public var appId: String
    public var keyId: String
    public var appKey: String
    /// Cuenta Aqara (correo o teléfono) que recibirá el código.
    public var account: String
    /// Base de la Open API. Europa por defecto.
    public var baseURL: URL
    public var pageSize: Int
    /// Cuota mensual de llamadas del plan (100.000 en el plan ordinario).
    public var quotaLimit: Int
    /// Llamadas ya consumidas este mes, si la app las persiste entre arranques.
    public var quotaUsedInitially: Int
    /// Pausa del sondeo de estado, configurable desde ajustes.
    public var pollingPaused: Bool
    /// Espera mínima entre reenvíos del código de verificación, en segundos.
    public var codeResendInterval: TimeInterval

    public init(
        appId: String,
        keyId: String,
        appKey: String,
        account: String,
        baseURL: URL = URL(string: "https://open-ger.aqara.com/v3.0/open/api")!,
        pageSize: Int = 50,
        quotaLimit: Int = 100_000,
        quotaUsedInitially: Int = 0,
        pollingPaused: Bool = false,
        codeResendInterval: TimeInterval = 60
    ) {
        self.appId = appId
        self.keyId = keyId
        self.appKey = appKey
        self.account = account
        self.baseURL = baseURL
        self.pageSize = pageSize
        self.quotaLimit = quotaLimit
        self.quotaUsedInitially = quotaUsedInitially
        self.pollingPaused = pollingPaused
        self.codeResendInterval = codeResendInterval
    }

    /// Con identidad inyectada: quien conecta solo aporta su cuenta.
    public init(identity: AqaraAppIdentity, account: String) {
        self.init(
            appId: identity.appId, keyId: identity.keyId,
            appKey: identity.appKey, account: account,
            baseURL: identity.baseURL)
    }

    public var identity: AqaraAppIdentity {
        AqaraAppIdentity(
            appId: appId, keyId: keyId, appKey: appKey, baseURL: baseURL)
    }
}

/// Sesión autorizada. La app la persiste en el llavero mediante el callback.
public struct AqaraSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var openId: String?
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String, openId: String?, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.openId = openId
        self.expiresAt = expiresAt
    }
}

/// Estado de conexión que la interfaz debe reflejar.
public enum AqaraConnectionState: Equatable, Sendable {
    case desconectado
    /// Se ha pedido (o hace falta pedir) el código de verificación.
    case necesitaCodigo
    case conectado
}

/// Consumo de cuota mensual, expuesto para ajustes.
public struct AqaraQuota: Equatable, Sendable {
    public var used: Int
    public var limit: Int
    /// Mes al que pertenece el contador, en formato «2026-12».
    public var month: String

    public var remaining: Int { max(0, limit - used) }
    public var fractionUsed: Double {
        limit > 0 ? Double(used) / Double(limit) : 1
    }
}

public enum AqaraError: Error, Equatable, Sendable {
    /// Hace falta el código de verificación para autorizar la cuenta.
    case necesitaCodigo
    /// Reenvío demasiado pronto; segundos que faltan.
    case esperaReenvio(segundos: Int)
    case sinSesion
    case accionNoDisponible(String)
    /// Acción sensible (cerradura, cámara) sin confirmación explícita.
    case accionSensibleSinConfirmar(String)
    /// La Open API oficial no ofrece vídeo en directo de cámaras Aqara.
    case videoNoDisponible
    case cuotaAgotada
    case api(codigo: Int, mensaje: String)
    case respuestaInvalida(String)
}

extension AqaraError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .necesitaCodigo:
            return "Aqara necesita el código de verificación enviado a tu cuenta."
        case .esperaReenvio(let segundos):
            return "Espera \(textoCantidadSegundos(segundos)) antes de pedir otro código."
        case .sinSesion:
            return "La cuenta Aqara no está autorizada todavía."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en este dispositivo Aqara: \(detalle)."
        case .accionSensibleSinConfirmar(let detalle):
            return "Confirma expresamente antes de \(detalle)."
        case .videoNoDisponible:
            return "La API oficial de Aqara no ofrece vídeo en directo; solo estado y controles de la cámara."
        case .cuotaAgotada:
            return "Se ha agotado la cuota mensual de llamadas de Aqara."
        case .api(let codigo, let mensaje):
            return "Aqara respondió con error \(codigo): \(mensaje)."
        case .respuestaInvalida(let detalle):
            return "Respuesta de Aqara no reconocida: \(detalle)."
        }
    }
}

/// Transporte HTTP inyectable para probar sin red ni credenciales reales.
public protocol AqaraHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Transporte real con URLSession.
public struct AqaraURLSessionTransport: AqaraHTTPTransport {
    public init() {}
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AqaraError.respuestaInvalida("respuesta sin HTTP")
        }
        return (data, http)
    }
}

/// Reloj inyectable para caducidades, reenvíos y cuota mensual.
public protocol AqaraClock: Sendable {
    func now() -> Date
}

public struct AqaraSystemClock: AqaraClock {
    public init() {}
    public func now() -> Date { Date() }
}

/// Trait de un dispositivo, tal como lo declara la configuración de Aqara.
struct AqaraTrait: Equatable, Sendable {
    var endpointId: Int
    var functionCode: String
    var traitCode: String
    var type: String
    var readable: Bool
    var writable: Bool
    var unit: String?
    var minValue: Double?
    var maxValue: Double?
    var supportedValues: [String]
    var value: JSONValue?

    /// Código único de la capacidad en el modelo común.
    var code: String { "\(endpointId):\(functionCode):\(traitCode)" }

    /// Traits cuya escritura exige confirmación explícita de la persona.
    var isSensitive: Bool {
        ["RemoteUnlock", "LockState", "CameraActiveStatus", "P2PCaptureEnabled"]
            .contains(traitCode)
    }
}

/// Dispositivo crudo de la cuenta, antes de mapear a capacidades.
struct AqaraRawDevice: Sendable {
    var did: String
    var parentDid: String?
    var positionId: String?
    var model: String
    var modelType: Int?
    var firmware: String?
    var name: String
    var isOnline: Bool?
    var deviceTypes: [String] = []
    var traits: [AqaraTrait] = []
    var raw: [String: JSONValue] = [:]
}

public actor AqaraProvider: DeviceProvider {
    public let providerID: ProviderID = .aqara

    private var configuration: AqaraConfiguration
    private let transport: AqaraHTTPTransport
    private let clock: AqaraClock
    private let makeNonce: @Sendable () -> String
    private let onSessionUpdated: @Sendable (AqaraSession?) -> Void

    public private(set) var state: AqaraConnectionState = .desconectado
    private var session: AqaraSession?
    private var lastCodeRequestAt: Date?
    private var quotaUsed: Int
    private var quotaMonth: String
    private var devices: [String: AqaraRawDevice] = [:]
    private var deviceOrder: [String] = []
    /// Configuración de traits cacheada por modelo y firmware.
    private var configCache: [String: (types: [String], traits: [AqaraTrait])] = [:]

    public init(
        configuration: AqaraConfiguration,
        session: AqaraSession? = nil,
        transport: AqaraHTTPTransport = AqaraURLSessionTransport(),
        clock: AqaraClock = AqaraSystemClock(),
        makeNonce: @escaping @Sendable () -> String = { UUID().uuidString },
        onSessionUpdated: @escaping @Sendable (AqaraSession?) -> Void = { _ in }
    ) {
        self.configuration = configuration
        self.session = session
        self.transport = transport
        self.clock = clock
        self.makeNonce = makeNonce
        self.onSessionUpdated = onSessionUpdated
        self.quotaUsed = configuration.quotaUsedInitially
        self.quotaMonth = Self.monthKey(clock.now())
        if session != nil { state = .conectado }
    }

    // MARK: - Firma

    /// Firma oficial: cabeceras ordenadas, appKey al final, todo en minúsculas
    /// y MD5 de 32 caracteres. Sin token, Accesstoken no participa.
    public static func signature(
        accessToken: String?,
        appId: String,
        keyId: String,
        nonce: String,
        time: String,
        appKey: String
    ) -> String {
        var parts: [String] = []
        if let accessToken, !accessToken.isEmpty {
            parts.append("Accesstoken=\(accessToken)")
        }
        parts.append("Appid=\(appId)")
        parts.append("Keyid=\(keyId)")
        parts.append("Nonce=\(nonce)")
        let joined = parts.joined(separator: "&") + "&Time=\(time)" + appKey
        let digest = Insecure.MD5.hash(data: Data(joined.lowercased().utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Conexión por código

    /// Reanuda la sesión guardada; renueva por anticipado si está a punto de
    /// caducar. Sin sesión, pasa a «necesita código» y lanza ese error.
    public func connect() async throws {
        guard let current = session else {
            // Sin sesión se pide el código directamente y se deja el estado
            // esperando código, para que la interfaz solo tenga que pedirlo.
            // Sin cuenta (entrar con la cuenta por OAuth) no hay a dónde
            // enviarlo: se deja el estado y no se gasta cuota a ciegas.
            if !configuration.account.trimmingCharacters(in: .whitespaces).isEmpty {
                try await solicitarCodigo()
            } else {
                state = .necesitaCodigo
            }
            throw AqaraError.necesitaCodigo
        }
        if current.expiresAt.timeIntervalSince(clock.now()) < 86_400 {
            try await refreshSession()
        }
        state = .conectado
    }

    /// Pide el código de verificación a la cuenta (válido 10 minutos) y solicita
    /// un token de 30 días, el máximo que acepta la API.
    public func solicitarCodigo() async throws {
        if let last = lastCodeRequestAt {
            let elapsed = clock.now().timeIntervalSince(last)
            if elapsed < configuration.codeResendInterval {
                throw AqaraError.esperaReenvio(
                    segundos: Int(ceil(configuration.codeResendInterval - elapsed))
                )
            }
        }
        _ = try await intent(
            "config.auth.getAuthCode",
            data: [
                "account": .string(configuration.account),
                "accountType": .number(0),
                "accessTokenValidity": .string("30d"),
            ],
            authenticated: false
        )
        lastCodeRequestAt = clock.now()
        state = .necesitaCodigo
    }

    /// Cambia el código recibido por la sesión autorizada.
    public func confirmarCodigo(_ codigo: String) async throws {
        let result = try await intent(
            "config.auth.getToken",
            data: [
                "authCode": .string(codigo),
                "account": .string(configuration.account),
                "accountType": .number(0),
            ],
            authenticated: false
        )
        try storeSession(from: result)
        state = .conectado
    }

    // MARK: - Entrar con la cuenta (usuario y contraseña)

    /// URL de la página oficial de Aqara donde la persona entra con su
    /// usuario y contraseña y autoriza la cuenta (OAuth 2.0 documentado).
    /// La contraseña nunca pasa por House Control. Al volver, la redirección
    /// trae un `code` válido 10 minutos para `completarAutorizacionCuenta`.
    public func urlAutorizacionCuenta(
        redirectURI: String, state: String
    ) -> URL {
        var componentes = URLComponents(
            url: configuration.baseURL, resolvingAgainstBaseURL: false)!
        componentes.path = "/v3.0/open/authorize"
        componentes.queryItems = [
            URLQueryItem(name: "client_id", value: configuration.appId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "state", value: state),
        ]
        return componentes.url!
    }

    /// Cambia el `code` de la autorización por la sesión, reutilizando el
    /// mismo listado y control por traits de siempre. El secreto que firma
    /// el cambio es la identidad inyectada, nunca un valor del repositorio.
    public func completarAutorizacionCuenta(
        codigo: String, redirectURI: String
    ) async throws {
        var componentes = URLComponents(
            url: configuration.baseURL, resolvingAgainstBaseURL: false)!
        componentes.path = "/v3.0/open/access_token"
        var peticion = URLRequest(url: componentes.url!)
        peticion.httpMethod = "POST"
        peticion.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type")
        let campos: [(String, String)] = [
            ("client_id", configuration.appId),
            ("client_secret", configuration.appKey),
            ("redirect_uri", redirectURI),
            ("grant_type", "authorization_code"),
            ("code", codigo),
        ]
        peticion.httpBody = Data(campos.map {
            "\(Self.formEncode($0.0))=\(Self.formEncode($0.1))"
        }.joined(separator: "&").utf8)
        let (datos, respuesta) = try await transport.send(peticion)
        guard (200..<300).contains(respuesta.statusCode),
              let camposJSON = try? JSONDecoder().decode(
                [String: JSONValue].self, from: datos),
              let acceso = camposJSON["access_token"]?.stringValue,
              let refresco = camposJSON["refresh_token"]?.stringValue
        else {
            throw AqaraError.respuestaInvalida(
                "autorización de cuenta sin access_token o refresh_token")
        }
        guard let expiresIn = camposJSON["expires_in"]?.numberValue
            ?? camposJSON["expires_in"]?.stringValue.flatMap(Double.init)
        else {
            throw AqaraError.respuestaInvalida(
                "autorización de cuenta sin caducidad declarada")
        }
        let nueva = AqaraSession(
            accessToken: acceso, refreshToken: refresco,
            openId: camposJSON["openId"]?.stringValue,
            expiresAt: clock.now().addingTimeInterval(expiresIn))
        session = nueva
        onSessionUpdated(nueva)
        state = .conectado
    }

    static func formEncode(_ texto: String) -> String {
        var permitidos = CharacterSet.alphanumerics
        permitidos.insert(charactersIn: "-._~")
        return texto.addingPercentEncoding(withAllowedCharacters: permitidos)
            ?? texto
    }

    /// Renueva la sesión con el refresh token; la app recibe la nueva por callback.
    public func renovarSesion() async throws {
        try await refreshSession()
        state = .conectado
    }

    private func refreshSession() async throws {
        guard let current = session else {
            state = .necesitaCodigo
            throw AqaraError.necesitaCodigo
        }
        let result = try await intent(
            "config.auth.refreshToken",
            data: ["refreshToken": .string(current.refreshToken)],
            authenticated: false
        )
        try storeSession(from: result)
    }

    private func storeSession(from result: JSONValue) throws {
        guard case .object(let fields) = result,
              let access = fields["accessToken"]?.stringValue,
              let refresh = fields["refreshToken"]?.stringValue
        else {
            throw AqaraError.respuestaInvalida("token sin accessToken o refreshToken")
        }
        guard let expiresIn = fields["expiresIn"]?.numberValue
            ?? fields["expiresIn"]?.stringValue.flatMap(Double.init)
        else {
            throw AqaraError.respuestaInvalida(
                "token sin caducidad declarada")
        }
        let newSession = AqaraSession(
            accessToken: access,
            refreshToken: refresh,
            openId: fields["openId"]?.stringValue,
            expiresAt: clock.now().addingTimeInterval(expiresIn)
        )
        session = newSession
        onSessionUpdated(newSession)
    }

    public func disconnect() async {
        state = .desconectado
    }

    // MARK: - Cuota y sondeo

    public func cuotaActual() -> AqaraQuota {
        rollQuotaMonthIfNeeded()
        return AqaraQuota(used: quotaUsed, limit: configuration.quotaLimit, month: quotaMonth)
    }

    /// Intervalo de sondeo recomendado según la cuota consumida: a más consumo,
    /// sondeo más espaciado. `nil` si el sondeo está en pausa.
    public func intervaloSondeoRecomendado() -> TimeInterval? {
        if configuration.pollingPaused { return nil }
        let fraction = cuotaActual().fractionUsed
        switch fraction {
        case ..<0.5: return 60
        case ..<0.8: return 300
        case ..<0.95: return 900
        default: return 3_600
        }
    }

    public func setPollingPaused(_ paused: Bool) {
        configuration.pollingPaused = paused
    }

    private func rollQuotaMonthIfNeeded() {
        let month = Self.monthKey(clock.now())
        if month != quotaMonth {
            quotaMonth = month
            quotaUsed = 0
        }
    }

    private static func monthKey(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian)
            .dateComponents(in: TimeZone(secondsFromGMT: 0)!, from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    // MARK: - Descubrimiento

    public func discoverDevices() async throws -> [ProviderDevice] {
        try await ensureSession()
        var found: [AqaraRawDevice] = []
        var page = 1
        var total = Int.max
        while found.count < total {
            let result = try await intent(
                "query.device.info",
                data: [
                    "positionId": .string(""),
                    "pageNum": .number(Double(page)),
                    "pageSize": .number(Double(configuration.pageSize)),
                ],
                authenticated: true
            )
            guard case .object(let fields) = result,
                  case .array(let items)? = fields["data"]
            else {
                throw AqaraError.respuestaInvalida("query.device.info sin data")
            }
            total = fields["totalCount"]?.numberValue.map(Int.init) ?? items.count
            if items.isEmpty { break }
            found.append(contentsOf: items.compactMap(Self.parseDevice))
            page += 1
        }

        try await loadConfigurations(for: &found)
        try await loadValues(for: &found, limpiarSinRespuesta: false)

        // Un did repetido en el listado no debe tumbar la app: gana el último.
        devices = Dictionary(found.map { ($0.did, $0) }, uniquingKeysWith: { _, nuevo in nuevo })
        deviceOrder = found.map(\.did)
        return found.map(mapDevice)
    }

    private static func parseDevice(_ value: JSONValue) -> AqaraRawDevice? {
        guard case .object(let fields) = value,
              let did = fields["did"]?.stringValue
        else { return nil }
        let parent = fields["parentDid"]?.stringValue
        return AqaraRawDevice(
            did: did,
            parentDid: (parent?.isEmpty == false) ? parent : nil,
            positionId: fields["positionId"]?.stringValue,
            model: fields["model"]?.stringValue ?? "",
            modelType: fields["modelType"]?.numberValue.map(Int.init),
            firmware: fields["firmwareVersion"]?.stringValue,
            name: fields["deviceName"]?.stringValue ?? did,
            isOnline: fields["state"]?.numberValue.flatMap {
                $0 == 1 ? true : ($0 == 0 ? false : nil)
            },
            raw: fields
        )
    }

    /// Configuración de traits: Matter por did (lotes de 10), resto por modelo
    /// (lotes de 5), con caché por modelo y firmware.
    private func loadConfigurations(for found: inout [AqaraRawDevice]) async throws {
        // Matter: la configuración es por dispositivo y trae valores.
        let matterIndexes = found.indices.filter {
            found[$0].model.hasPrefix("aqara.matter")
        }
        for batch in matterIndexes.chunked(into: 10) {
            let result = try await intent(
                "spec.query.specdevice.config",
                data: ["dids": .array(batch.map { .string(found[$0].did) })],
                authenticated: true
            )
            guard case .object(let fields) = result,
                  case .array(let items)? = fields["data"]
            else { continue }
            for item in items {
                guard case .object(let config) = item,
                      let did = config["deviceId"]?.stringValue,
                      let index = found.firstIndex(where: { $0.did == did })
                else { continue }
                let parsed = Self.parseConfiguration(config)
                found[index].deviceTypes = parsed.types
                found[index].traits = parsed.traits
            }
        }

        // No Matter: configuración por modelo, reutilizable entre dispositivos.
        var pendingModels: [String] = []
        for device in found where !device.model.hasPrefix("aqara.matter") {
            let key = cacheKey(device)
            if configCache[key] == nil, !pendingModels.contains(device.model) {
                pendingModels.append(device.model)
            }
        }
        for batch in pendingModels.chunked(into: 5) {
            let result = try await intent(
                "spec.query.qlinkmodel.config",
                data: ["models": .array(batch.map(JSONValue.string))],
                authenticated: true
            )
            guard case .object(let fields) = result,
                  case .object(let byModel)? = fields["data"]
            else { continue }
            for (model, configValue) in byModel {
                guard case .object(let config) = configValue else { continue }
                let parsed = Self.parseConfiguration(config)
                // La caché se guarda por modelo y firmware de cada dispositivo
                // que lo use; aquí se registra para los presentes.
                for device in found where device.model == model {
                    configCache[cacheKey(device)] = parsed
                }
            }
        }
        for index in found.indices where found[index].traits.isEmpty {
            if let cached = configCache[cacheKey(found[index])] {
                found[index].deviceTypes = cached.types
                found[index].traits = cached.traits
            }
        }
    }

    private func cacheKey(_ device: AqaraRawDevice) -> String {
        "\(device.model)|\(device.firmware ?? "")"
    }

    private static func parseConfiguration(
        _ config: [String: JSONValue]
    ) -> (types: [String], traits: [AqaraTrait]) {
        var types: [String] = []
        if case .array(let list)? = config["deviceTypesList"] {
            types = list.compactMap(\.stringValue)
        }
        var traits: [AqaraTrait] = []
        guard case .array(let endpoints)? = config["endpoints"] else {
            return (types, traits)
        }
        for endpointValue in endpoints {
            guard case .object(let endpoint) = endpointValue,
                  let endpointId = endpoint["endpointId"]?.numberValue.map(Int.init),
                  case .array(let functions)? = endpoint["functions"]
            else { continue }
            for functionValue in functions {
                guard case .object(let function) = functionValue,
                      let functionCode = function["functionCode"]?.stringValue,
                      case .array(let traitValues)? = function["traits"]
                else { continue }
                for traitValue in traitValues {
                    guard case .object(let trait) = traitValue,
                          let traitCode = trait["traitCode"]?.stringValue
                    else { continue }
                    var parameter: [String: JSONValue] = [:]
                    if case .object(let parsed)? = trait["parameter"] {
                        parameter = parsed
                    }
                    var supported: [String] = []
                    if case .array(let values)? = parameter["supportedValues"] {
                        supported = values.compactMap { entry in
                            if case .object(let fields) = entry {
                                return fields["key"]?.stringValue
                                    ?? fields["value"]?.stringValue
                            }
                            return entry.stringValue
                        }
                    }
                    traits.append(AqaraTrait(
                        endpointId: endpointId,
                        functionCode: functionCode,
                        traitCode: traitCode,
                        type: parameter["type"]?.stringValue ?? "",
                        readable: parameter["readable"]?.boolValue ?? false,
                        writable: parameter["writable"]?.boolValue ?? false,
                        unit: parameter["unit"]?.stringValue,
                        minValue: parameter["min"]?.numberValue,
                        maxValue: parameter["max"]?.numberValue,
                        supportedValues: supported,
                        value: trait["value"]
                    ))
                }
            }
        }
        return (types, traits)
    }

    /// Estado en lote: traits legibles de 50 en 50. Al refrescar, un
    /// trait que la respuesta no trae queda «sin dato»: enseñar el
    /// valor anterior como actual sería un dato falso. En el listado
    /// inicial se conserva el valor que traiga la configuración, que
    /// acaba de llegar de la cuenta en esa misma pasada.
    private func loadValues(
        for found: inout [AqaraRawDevice], limpiarSinRespuesta: Bool
    ) async throws {
        struct Ref { var device: Int; var trait: Int }
        var refs: [Ref] = []
        for (deviceIndex, device) in found.enumerated() {
            for (traitIndex, trait) in device.traits.enumerated() where trait.readable {
                refs.append(Ref(device: deviceIndex, trait: traitIndex))
            }
        }
        if limpiarSinRespuesta {
            for ref in refs {
                found[ref.device].traits[ref.trait].value = nil
            }
        }
        for batch in refs.chunked(into: 50) {
            let requested = batch.map { ref -> JSONValue in
                let trait = found[ref.device].traits[ref.trait]
                return .object([
                    "deviceId": .string(found[ref.device].did),
                    "endpointId": .number(Double(trait.endpointId)),
                    "functionCode": .string(trait.functionCode),
                    "traitCode": .string(trait.traitCode),
                ])
            }
            let result = try await intent(
                "spec.query.trait",
                data: ["traits": .array(requested)],
                authenticated: true
            )
            guard case .object(let fields) = result,
                  case .array(let items)? = fields["data"]
            else { continue }
            for item in items {
                guard case .object(let entry) = item,
                      let did = entry["deviceId"]?.stringValue,
                      let endpointId = entry["endpointId"]?.numberValue.map(Int.init),
                      let functionCode = entry["functionCode"]?.stringValue,
                      let traitCode = entry["traitCode"]?.stringValue,
                      let deviceIndex = found.firstIndex(where: { $0.did == did }),
                      let traitIndex = found[deviceIndex].traits.firstIndex(where: {
                          $0.endpointId == endpointId
                              && $0.functionCode == functionCode
                              && $0.traitCode == traitCode
                      })
                else { continue }
                found[deviceIndex].traits[traitIndex].value = entry["value"]
            }
        }
    }

    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        if devices.isEmpty {
            let all = try await discoverDevices()
            return deviceIDs.isEmpty ? all : all.filter { deviceIDs.contains($0.id) }
        }
        try await ensureSession()
        let ids = deviceIDs.isEmpty ? deviceOrder : deviceIDs
        var subset = ids.compactMap { devices[$0] }
        try await loadValues(for: &subset, limpiarSinRespuesta: true)
        for device in subset { devices[device.did] = device }
        return subset.map(mapDevice)
    }

    // MARK: - Acciones

    /// Acción del protocolo común. Las sensibles exigen la variante confirmada.
    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        try await perform(action, on: deviceID, confirmada: false)
    }

    /// Acción con confirmación explícita, necesaria para cerraduras y cámaras.
    public func perform(
        _ action: DeviceAction,
        on deviceID: String,
        confirmada: Bool
    ) async throws {
        try await ensureSession()
        guard var device = devices[deviceID] else {
            throw AqaraError.accionNoDisponible("dispositivo no descubierto")
        }
        // Casi toda acción escribe un trait; el color escribe dos
        // (tono y saturación) en la misma llamada, que ya viaja como
        // lista de traits. Ningún formato nuevo: los mismos campos
        // que la escritura genérica ya enviaba por separado.
        let escrituras = try resolve(action, in: device)
        for (trait, _) in escrituras {
            guard trait.writable else {
                throw AqaraError.accionNoDisponible("\(trait.traitCode) no es escribible")
            }
            if trait.isSensitive, !confirmada {
                throw AqaraError.accionSensibleSinConfirmar("actuar sobre \(trait.traitCode)")
            }
        }
        let result = try await intent(
            "spec.write.trait",
            data: ["traits": .array(escrituras.map { trait, value in
                .object([
                    "deviceId": .string(deviceID),
                    "endpointId": .number(Double(trait.endpointId)),
                    "functionCode": .string(trait.functionCode),
                    "traitCode": .string(trait.traitCode),
                    "value": value,
                ])
            })],
            authenticated: true
        )
        if case .object(let fields) = result,
           case .array(let items)? = fields["data"] {
            for item in items {
                if case .object(let entry) = item,
                   let code = entry["code"]?.numberValue, code != 0 {
                    throw AqaraError.api(codigo: Int(code), mensaje: "escritura rechazada")
                }
            }
        }
        for (trait, value) in escrituras {
            if let index = device.traits.firstIndex(where: { $0.code == trait.code }) {
                device.traits[index].value = value
            }
        }
        devices[deviceID] = device
    }

    private func resolve(
        _ action: DeviceAction,
        in device: AqaraRawDevice
    ) throws -> [(AqaraTrait, JSONValue)] {
        func trait(_ code: String, endpoint: Int? = nil) throws -> AqaraTrait {
            let matches = device.traits.filter {
                $0.traitCode == code && (endpoint == nil || $0.endpointId == endpoint)
            }
            guard let found = matches.first else {
                throw AqaraError.accionNoDisponible("sin trait \(code)")
            }
            return found
        }
        func clamped(_ value: Double, _ trait: AqaraTrait) -> Double {
            var result = value
            if let minValue = trait.minValue { result = max(minValue, result) }
            if let maxValue = trait.maxValue { result = min(maxValue, result) }
            return result
        }
        switch action {
        case .setPower(let channel, let isOn):
            return [(try trait("OnOff", endpoint: channel), .bool(isOn))]
        case .setBrightness(let value):
            let found = try trait("CurrentLevel")
            return [(found, .number(clamped(value, found)))]
        case .setColorTemperature(let value):
            let found = try trait("ColorTemperature")
            return [(found, .number(clamped(value, found)))]
        case .setColor(let hex):
            // Color común #RRGGBB a tono/saturación en la escala que
            // declare cada trait: se normaliza por su rango declarado
            // (0–360, 0–254, 0–100…), sin asumir ninguna escala. Sin
            // par completo con rango no se inventa el color.
            guard let par = Self.parColor(device.traits),
                  let tonoSaturacion = Self.tonoSaturacion(desdeHex: hex)
            else {
                throw AqaraError.accionNoDisponible(
                    "sin Hue/Saturation escribibles con rango declarado")
            }
            return [
                (par.tono, .number(Self.valorEnRango(
                    fraccion: tonoSaturacion.tono / 360, trait: par.tono))),
                (par.saturacion, .number(Self.valorEnRango(
                    fraccion: tonoSaturacion.saturacion,
                    trait: par.saturacion))),
            ]
        case .setThermostatTarget(let value):
            let found = try trait("TargetTemperature")
            return [(found, .number(clamped(value, found)))]
        case .setThermostatMode(let mode):
            return [(try trait("ThermostatMode"), .string(mode))]
        case .setLock(let isLocked):
            // Abrir exige RemoteUnlock; cerrar, LockState si es escribible.
            if !isLocked, let unlock = device.traits.first(where: {
                $0.traitCode == "RemoteUnlock"
            }) {
                return [(unlock, .bool(true))]
            }
            return [(try trait("LockState"), .bool(isLocked))]
        case .setCoverPosition(let value):
            let found = try trait("TargetPositionPercentage")
            return [(found, .number(clamped(value, found)))]
        case .setFanPower(let isOn):
            return [(try trait("OnOff"), .bool(isOn))]
        case .setFanSpeed(let value):
            let found = try trait("FanSpeed")
            return [(found, .number(clamped(value, found)))]
        case .setCameraPrivacy(let privacy):
            return [(try trait("CameraActiveStatus"), .bool(!privacy))]
        case .setCameraNightVision, .setCameraMotionDetection:
            throw AqaraError.accionNoDisponible("sin trait de cámara equivalente")
        case .genericBool(let code, let value):
            return [(try traitByCode(code, in: device), .bool(value))]
        case .genericNumber(let code, let value):
            let found = try traitByCode(code, in: device)
            return [(found, .number(clamped(value, found)))]
        case .genericEnum(let code, let value):
            let found = try traitByCode(code, in: device)
            if !found.supportedValues.isEmpty,
               !found.supportedValues.contains(value) {
                throw AqaraError.accionNoDisponible("valor fuera de la lista")
            }
            return [(found, .string(value))]
        case .genericText(let code, let value):
            return [(try traitByCode(code, in: device), .string(value))]
        default:
            throw AqaraError.accionNoDisponible("acción no mapeada en traits")
        }
    }

    private func traitByCode(
        _ code: String,
        in device: AqaraRawDevice
    ) throws -> AqaraTrait {
        guard let found = device.traits.first(where: { $0.code == code }) else {
            throw AqaraError.accionNoDisponible("sin trait \(code)")
        }
        return found
    }

    // MARK: - Color por tono y saturación

    /// Par Hue/Saturation utilizable como color: mismo endpoint, tipo
    /// numérico, escribible y con rango declarado en los dos. Es el
    /// único caso con semántica de color; un trait suelto, de solo
    /// lectura o sin rango queda genérico en «Más controles», visible
    /// como capacidad extra y sin selector que luego falle.
    static func parColor(
        _ traits: [AqaraTrait]
    ) -> (tono: AqaraTrait, saturacion: AqaraTrait)? {
        func utilizable(_ trait: AqaraTrait) -> Bool {
            trait.writable
                && (trait.type == "Integer" || trait.type == "Float")
                && trait.minValue != nil && trait.maxValue != nil
                && trait.minValue! < trait.maxValue!
        }
        for tono in traits where tono.traitCode == "Hue" && utilizable(tono) {
            let candidatas = traits.filter {
                $0.traitCode == "Saturation" && utilizable($0)
                    && $0.endpointId == tono.endpointId
            }
            if let saturacion = candidatas.first(where: {
                $0.functionCode == tono.functionCode
            }) ?? candidatas.first {
                return (tono, saturacion)
            }
        }
        return nil
    }

    /// Fracción 0–1 de un valor dentro del rango declarado del trait.
    static func fraccion(valor: Double, trait: AqaraTrait) -> Double? {
        guard let minimo = trait.minValue, let maximo = trait.maxValue,
              minimo < maximo
        else { return nil }
        return min(max((valor - minimo) / (maximo - minimo), 0), 1)
    }

    /// Valor en la escala declarada para una fracción 0–1, redondeado
    /// si el trait es entero. Nunca fuera del rango declarado.
    static func valorEnRango(fraccion: Double, trait: AqaraTrait) -> Double {
        let minimo = trait.minValue ?? 0
        let maximo = trait.maxValue ?? minimo
        let valor = minimo + min(max(fraccion, 0), 1) * (maximo - minimo)
        return trait.type == "Integer" ? valor.rounded() : valor
    }

    /// Tono (0–360) y saturación (0–1) desde el #RRGGBB común. El
    /// brillo del color elegido no viaja: va en su propio control.
    static func tonoSaturacion(
        desdeHex hex: String
    ) -> (tono: Double, saturacion: Double)? {
        var texto = hex.trimmingCharacters(in: .whitespaces)
        if texto.hasPrefix("#") { texto.removeFirst() }
        guard texto.count == 6, let valor = UInt32(texto, radix: 16)
        else { return nil }
        let rojo = Double((valor >> 16) & 0xFF) / 255
        let verde = Double((valor >> 8) & 0xFF) / 255
        let azul = Double(valor & 0xFF) / 255
        let maximo = max(rojo, verde, azul)
        let minimo = min(rojo, verde, azul)
        let diferencia = maximo - minimo
        guard diferencia > 0, maximo > 0 else { return (0, 0) }
        var tono: Double
        switch maximo {
        case rojo: tono = 60 * ((verde - azul) / diferencia)
        case verde: tono = 60 * ((azul - rojo) / diferencia + 2)
        default: tono = 60 * ((rojo - verde) / diferencia + 4)
        }
        if tono < 0 { tono += 360 }
        return (tono, diferencia / maximo)
    }

    /// #RRGGBB desde tono (0–360) y saturación (0–1) a brillo pleno,
    /// como en el resto de marcas: el brillo real va aparte y no debe
    /// oscurecer el color que enseña el selector.
    static func hex(tono: Double, saturacion: Double) -> String {
        let tonoNormalizado = tono.truncatingRemainder(dividingBy: 360)
        let angulo = tonoNormalizado < 0 ? tonoNormalizado + 360 : tonoNormalizado
        let croma = min(max(saturacion, 0), 1)
        let x = croma * (1 - abs((angulo / 60).truncatingRemainder(dividingBy: 2) - 1))
        let base = 1 - croma
        let rgb: (Double, Double, Double)
        switch angulo {
        case ..<60: rgb = (croma, x, 0)
        case ..<120: rgb = (x, croma, 0)
        case ..<180: rgb = (0, croma, x)
        case ..<240: rgb = (0, x, croma)
        case ..<300: rgb = (x, 0, croma)
        default: rgb = (croma, 0, x)
        }
        func byte(_ componente: Double) -> Int {
            min(max(Int(((componente + base) * 255).rounded()), 0), 255)
        }
        return String(
            format: "#%02X%02X%02X", byte(rgb.0), byte(rgb.1), byte(rgb.2))
    }

    /// La Open API oficial no da vídeo: error explícito, nunca un falso directo.
    public func videoURL(for deviceID: String) async throws -> URL? {
        throw AqaraError.videoNoDisponible
    }

    // MARK: - Mapeo a capacidades

    private func mapDevice(_ device: AqaraRawDevice) -> ProviderDevice {
        var capabilities: [Capability] = []
        let onOffCount = device.traits.filter { $0.traitCode == "OnOff" }.count
        var cameraPrivacy: Bool?
        // Privacidad declarada aunque su valor no conste: la vista
        // enseña «sin dato» en vez de ocultar la fila.
        var privacidadCamaraDeclarada = false
        var hasCamera = device.deviceTypes.contains {
            $0.localizedCaseInsensitiveContains("camera")
        }
        var currentTemperature: Double?
        var targetTemperature: Double?
        var targetRange: ClosedRange<Double>?
        var thermostatMode: String?
        var thermostatModes: [String] = []
        var hayConsigna = false
        var hayModoTermostato = false
        // Desbloqueo remoto: si hay estado de cerradura, el interruptor
        // «Cerrada» ya lo ofrece con confirmación y no se duplica como
        // genérico; sin estado, el genérico sensible es la única vía.
        let hayEstadoCerradura = device.traits.contains {
            $0.traitCode == "LockState"
        }
        let desbloqueoRemotoEscribible = device.traits.contains {
            $0.traitCode == "RemoteUnlock" && $0.writable
        }
        // Color: solo el primer par Hue/Saturation completo (ver
        // `parColor`) entra como color de la sección Luz y no se
        // duplica como genérico; cualquier otro trait de color que
        // declare el modelo sigue visible en «Más controles».
        let parDeColor = Self.parColor(device.traits)
        let codigosDeColor = Set(parDeColor.map {
            [$0.tono.code, $0.saturacion.code]
        } ?? [])
        // Ocupación declarada: alimenta la capacidad de presencia que
        // la familia ya pinta como dato («hay alguien» / «sin nadie»),
        // conservando el código nativo completo del trait. Si un
        // modelo declara varios endpoints de ocupación, el primero va
        // a presencia y el resto queda genérico legible, sin perderlo.
        var hayPresencia = false
        // Persiana: objetivo y actual son dos traits del mismo tipo,
        // no dos persianas. Se recogen y se emite una sola capacidad
        // (posición actual si consta, objetivo si no; escribible solo
        // si el objetivo lo es). Un segundo par de otro endpoint
        // queda genérico legible, sin perderlo.
        var posicionObjetivo: (trait: AqaraTrait, valor: Double?,
                               rango: ClosedRange<Double>)?
        var posicionActual: (trait: AqaraTrait, valor: Double?,
                             rango: ClosedRange<Double>)?

        for trait in device.traits {
            if codigosDeColor.contains(trait.code) { continue }
            let number = trait.value?.numberValue
                ?? trait.value?.stringValue.flatMap(Double.init)
            // Booleano estricto: solo true/false, «true»/«false» o
            // 1/0 constan como estado. Cualquier otro texto o número
            // es «sin dato», nunca un «apagado»/«sin contacto» falso.
            let bool = trait.value?.boolValue
                ?? trait.value?.stringValue.flatMap {
                    switch $0.lowercased() {
                    case "true", "1": return true
                    case "false", "0": return false
                    default: return nil
                    }
                }
                ?? trait.value?.numberValue.flatMap {
                    $0 == 1 ? true : ($0 == 0 ? false : nil)
                }
            // Un porcentaje fuera de 0–100 no es un porcentaje: sin dato.
            let porcentaje = number.flatMap {
                (0...100).contains($0) ? $0 : nil
            }
            switch trait.traitCode {
            case "OnOff" where trait.writable:
                capabilities.append(.power(
                    code: trait.code,
                    channel: onOffCount > 1 ? trait.endpointId : nil,
                    isOn: bool
                ))
            case "OnOff":
                // Solo lectura: dato legible, no interruptor. La
                // capacidad común de encendido no lleva «writable» y
                // la vista la pinta como interruptor que luego falla
                // al escribir; el estado real se conserva genérico.
                capabilities.append(.genericBool(
                    code: trait.code, value: bool, writable: false
                ))
            case "CurrentLevel":
                // Sin rango declarado no se inventa 0–100: dato
                // genérico legible, sin deslizador que prometa un
                // recorrido que la cuenta no ha declarado.
                if let rango = rangoDeclarado(trait) {
                    capabilities.append(.brightness(
                        code: trait.code, range: rango, value: number))
                } else {
                    capabilities.append(genericCapability(
                        trait, number: number, bool: bool))
                }
            case "ColorTemperature":
                if let rango = rangoDeclarado(trait) {
                    capabilities.append(.colorTemperature(
                        code: trait.code, range: rango, value: number))
                } else {
                    capabilities.append(genericCapability(
                        trait, number: number, bool: bool))
                }
            case "CurrentTemperature":
                // La actual del termostato es la primera con valor:
                // un segundo endpoint sin valor no borra la válida
                // ni uno con valor pisa la principal en silencio
                // (el perfil ya enseña las demás como medida).
                if currentTemperature == nil {
                    currentTemperature = number
                }
                // Unidad solo si el trait la declara: sin ella no se
                // inventa «°C» y la vista enseña el número a secas.
                capabilities.append(.temperature(
                    code: trait.code, value: number, unit: trait.unit
                ))
            case "TargetTemperature":
                hayConsigna = true
                targetTemperature = number
                targetRange = rangoDeclarado(trait)
            case "ThermostatMode":
                hayModoTermostato = true
                thermostatMode = trait.value?.stringValue
                thermostatModes = trait.supportedValues
            case "CurrentHumidity", "Humidity":
                // La capacidad común de humedad se pinta en %: solo
                // entra si la unidad declarada es esa o no consta.
                // Con otra unidad declarada queda como dato genérico
                // de solo lectura con su unidad, sin convertirla.
                if trait.unit == nil || trait.unit == "%" {
                    capabilities.append(.humidity(
                        code: trait.code, value: porcentaje))
                } else {
                    capabilities.append(medidaGenerica(trait, number: number))
                }
            case "BatteryPercentage", "RemainingBattery", "BatteryLevel":
                // Igual que la humedad: la batería común es porcentaje;
                // otra unidad declarada no se disfraza de %.
                if trait.unit == nil || trait.unit == "%" {
                    capabilities.append(.battery(
                        code: trait.code, percentage: porcentaje))
                } else {
                    capabilities.append(medidaGenerica(trait, number: number))
                }
            case "CurrentPower", "ActivePower":
                capabilities.append(.energy(
                    code: trait.code, kind: .power, value: number,
                    unit: trait.unit
                ))
            case "CurrentVoltage", "Voltage":
                capabilities.append(.energy(
                    code: trait.code, kind: .voltage, value: number,
                    unit: trait.unit
                ))
            case "CurrentCurrent", "Current":
                capabilities.append(.energy(
                    code: trait.code, kind: .current, value: number,
                    unit: trait.unit
                ))
            case "TotalEnergy", "EnergyConsumed":
                capabilities.append(.energy(
                    code: trait.code, kind: .totalConsumption, value: number,
                    unit: trait.unit
                ))
            case "LockState":
                // Escribible también si solo se puede desbloquear a
                // distancia: cerrar puede fallar y se dirá, pero abrir
                // no debe quedar deshabilitado teniendo la vía.
                capabilities.append(.lock(
                    code: trait.code, isLocked: bool,
                    writable: trait.writable || desbloqueoRemotoEscribible
                ))
            case "TargetPositionPercentage", "CurrentPositionPercentage":
                if let rango = rangoDeclarado(trait) {
                    if trait.traitCode == "TargetPositionPercentage",
                       posicionObjetivo == nil {
                        posicionObjetivo = (trait, number, rango)
                    } else if trait.traitCode == "CurrentPositionPercentage",
                              posicionActual == nil {
                        posicionActual = (trait, number, rango)
                    } else {
                        capabilities.append(genericCapability(
                            trait, number: number, bool: bool))
                    }
                } else {
                    capabilities.append(genericCapability(
                        trait, number: number, bool: bool))
                }
            case "CameraActiveStatus":
                // Solo como privacidad de la sección Cámara, con su
                // confirmación; no duplicar como genérico.
                hasCamera = true
                privacidadCamaraDeclarada = true
                cameraPrivacy = bool.map { !$0 }
            case "RemoteUnlock" where hayEstadoCerradura:
                // Ya está en el interruptor «Cerrada» (setLock usa este
                // trait para abrir); no duplicar como genérico.
                break
            case "P2PCaptureEnabled":
                hasCamera = true
                capabilities.append(.genericBool(
                    code: trait.code, value: bool, writable: trait.writable
                ))
            case "Occupancy" where !hayPresencia:
                hayPresencia = true
                capabilities.append(.presence(PresenceState(
                    code: trait.code, occupied: bool
                )))
            case "ContactSensorState", "Occupancy", "MotionDetected",
                 "LeakState", "SmokeDetected", "CODetected", "Reachable":
                // Solo lectura siempre: un sensor no se escribe aunque
                // la configuración lo declare escribible por error.
                // La vista lo pinta como dato legible, no como
                // interruptor deshabilitado.
                capabilities.append(.genericBool(
                    code: trait.code, value: bool, writable: false
                ))
            default:
                capabilities.append(genericCapability(trait, number: number, bool: bool))
            }
        }

        if let parDeColor {
            // Valor actual solo si constan tono y saturación: sin los
            // dos no se inventa un color, pero la capacidad existe y
            // el selector de la sección Luz se ofrece igual. La
            // escala es la declarada por cada trait, normalizada.
            func numeroDe(_ trait: AqaraTrait) -> Double? {
                trait.value?.numberValue
                    ?? trait.value?.stringValue.flatMap(Double.init)
            }
            var actual: String?
            if let valorTono = numeroDe(parDeColor.tono),
               let valorSaturacion = numeroDe(parDeColor.saturacion),
               let fraccionTono = Self.fraccion(
                   valor: valorTono, trait: parDeColor.tono),
               let fraccionSaturacion = Self.fraccion(
                   valor: valorSaturacion, trait: parDeColor.saturacion) {
                actual = Self.hex(
                    tono: fraccionTono * 360,
                    saturacion: fraccionSaturacion)
            }
            capabilities.append(.color(
                code: parDeColor.tono.code, value: actual))
        }
        if posicionObjetivo != nil || posicionActual != nil {
            let principal = posicionObjetivo ?? posicionActual!
            capabilities.append(.cover(
                code: principal.trait.code,
                position: posicionActual?.valor ?? posicionObjetivo?.valor,
                range: principal.rango,
                writable: posicionObjetivo?.trait.writable ?? false))
        }
        if hayConsigna || hayModoTermostato {
            capabilities.append(.thermostat(
                currentTemperature: currentTemperature,
                targetTemperature: targetTemperature,
                targetRange: targetRange,
                mode: thermostatMode,
                availableModes: thermostatModes
            ))
        }
        if hasCamera {
            capabilities.append(.camera(
                privacy: cameraPrivacy,
                nightVision: nil,
                motionDetection: nil,
                recording: nil,
                panTilt: false
            ))
        }

        var raw = device.raw
        // Firmware ya leído del listado (`firmwareVersion` en
        // `parseDevice`): se conserva normalizado para enseñarlo en
        // Datos del supercomponente. Vacío o ausente no se enseña;
        // actualizarlo no consta vía y no se promete.
        if let firmware = device.firmware?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !firmware.isEmpty {
            raw["firmwareVersion"] = .string(firmware)
        }
        if privacidadCamaraDeclarada {
            raw["privacidadCamaraDeclarada"] = .bool(true)
        }
        raw["positionId"] = device.positionId.map(JSONValue.string) ?? .null
        raw["deviceTypes"] = .array(device.deviceTypes.map(JSONValue.string))
        raw["accionesSensibles"] = .array(
            device.traits.filter { $0.isSensitive && $0.writable }
                .map { .string($0.code) }
        )

        return ProviderDevice(
            provider: .aqara,
            id: device.did,
            parentID: device.parentDid,
            name: device.name,
            homeName: nil,
            roomName: nil,
            category: device.deviceTypes.isEmpty
                ? device.model
                : device.deviceTypes.joined(separator: ", "),
            productName: device.model,
            isOnline: device.isOnline,
            capabilities: capabilities,
            raw: raw
        )
    }

    /// Rango solo si el trait lo declara entero y coherente; sin
    /// declaración no hay rango de reserva que enseñar ni deslizar.
    private func rangoDeclarado(
        _ trait: AqaraTrait
    ) -> ClosedRange<Double>? {
        guard let minValue = trait.minValue, let maxValue = trait.maxValue,
              minValue < maxValue
        else { return nil }
        return minValue...maxValue
    }

    /// Medida conocida con unidad declarada distinta de la de su
    /// capacidad común: dato genérico de solo lectura con la unidad
    /// y el rango que declara el trait, sin convertir ni escribir.
    private func medidaGenerica(
        _ trait: AqaraTrait, number: Double?
    ) -> Capability {
        let bounds: ClosedRange<Double>? =
            if let minValue = trait.minValue, let maxValue = trait.maxValue,
               minValue < maxValue {
                minValue...maxValue
            } else { nil }
        return .genericNumber(
            code: trait.code, value: number, range: bounds,
            unit: trait.unit, writable: false
        )
    }

    private func genericCapability(
        _ trait: AqaraTrait,
        number: Double?,
        bool: Bool?
    ) -> Capability {
        switch trait.type {
        case "Bool":
            return .genericBool(code: trait.code, value: bool, writable: trait.writable)
        case "Integer", "Float":
            let bounds: ClosedRange<Double>? =
                if let minValue = trait.minValue, let maxValue = trait.maxValue,
                   minValue < maxValue {
                    minValue...maxValue
                } else { nil }
            return .genericNumber(
                code: trait.code, value: number, range: bounds,
                unit: trait.unit, writable: trait.writable
            )
        case "Enum":
            return .genericEnum(
                code: trait.code, value: trait.value?.stringValue,
                values: trait.supportedValues, writable: trait.writable
            )
        case "String":
            return .genericText(
                code: trait.code, value: trait.value?.stringValue,
                writable: trait.writable
            )
        default:
            // Struct, List y Data: se conservan en solo lectura.
            return .unknown(code: trait.code, type: trait.type, value: trait.value)
        }
    }

    // MARK: - Transporte de intents

    private func ensureSession() async throws {
        guard session != nil else {
            try await solicitarCodigo()
            throw AqaraError.necesitaCodigo
        }
        if let current = session,
           current.expiresAt.timeIntervalSince(clock.now()) < 86_400 {
            try await refreshSession()
        }
        state = .conectado
    }

    private func intent(
        _ name: String,
        data: [String: JSONValue],
        authenticated: Bool
    ) async throws -> JSONValue {
        do {
            return try await intentOnce(name, data: data, authenticated: authenticated)
        } catch let error as AqaraError where authenticated {
            // Token rechazado: renovar una vez y reintentar una vez. Solo en
            // lecturas y escrituras de trait ya validadas por la interfaz;
            // nunca en bucle.
            guard case .api(let codigo, _) = error,
                  [401, 403].contains(codigo) || codigo == 108
            else { throw error }
            try await refreshSession()
            return try await intentOnce(name, data: data, authenticated: authenticated)
        }
    }

    private func intentOnce(
        _ name: String,
        data: [String: JSONValue],
        authenticated: Bool
    ) async throws -> JSONValue {
        rollQuotaMonthIfNeeded()
        if quotaUsed >= configuration.quotaLimit {
            throw AqaraError.cuotaAgotada
        }
        quotaUsed += 1

        var request = URLRequest(url: configuration.baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let nonce = makeNonce()
        let time = String(Int64(clock.now().timeIntervalSince1970 * 1_000))
        let token = authenticated ? session?.accessToken : nil
        if authenticated, token == nil { throw AqaraError.sinSesion }
        request.setValue(configuration.appId, forHTTPHeaderField: "Appid")
        request.setValue(configuration.keyId, forHTTPHeaderField: "Keyid")
        request.setValue(nonce, forHTTPHeaderField: "Nonce")
        request.setValue(time, forHTTPHeaderField: "Time")
        if let token {
            request.setValue(token, forHTTPHeaderField: "Accesstoken")
        }
        request.setValue(
            Self.signature(
                accessToken: token,
                appId: configuration.appId,
                keyId: configuration.keyId,
                nonce: nonce,
                time: time,
                appKey: configuration.appKey
            ),
            forHTTPHeaderField: "Sign"
        )
        let body: [String: JSONValue] = [
            "intent": .string(name),
            "data": .object(data),
        ]
        request.httpBody = try JSONEncoder().encode(body)

        let (responseData, http) = try await transport.send(request)
        guard (200..<300).contains(http.statusCode) else {
            throw AqaraError.api(
                codigo: http.statusCode,
                mensaje: String(data: responseData, encoding: .utf8) ?? "sin detalle"
            )
        }
        let envelope = try JSONDecoder().decode(
            [String: JSONValue].self, from: responseData
        )
        let code = envelope["code"]?.numberValue.map(Int.init) ?? -1
        guard code == 0 else {
            throw AqaraError.api(
                codigo: code,
                mensaje: envelope["message"]?.stringValue ?? "sin mensaje"
            )
        }
        return envelope["result"] ?? .null
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}

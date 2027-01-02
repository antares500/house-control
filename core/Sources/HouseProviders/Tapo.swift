import CryptoKit
import Foundation

// Cliente Tapo / TP-Link EN LA NUBE para HouseProviders. Sin red local: todo
// pasa por las nubes Kasa y Tapo de TP-Link, como hace la app oficial.
//
// Hechos de protocolo documentados en proyectos abiertos (sin copiar código
// GPL; solo hechos):
// - La API v2 firma cada petición: Content-MD5 = Base64(MD5(cuerpo)) y
//   X-Authorization con HMAC-SHA1 de
//   "<contentMD5>\n9999999999\n<nonce>\n<ruta>" y la clave secreta de la
//   identidad de aplicación. Sin una identidad válida no hay login.
// - Login: POST api/v2/account/login con appType, appVersion, cloudUserName,
//   cloudPassword, platform, refreshTokenNeeded y terminalUUID estable.
//   Si la cuenta exige MFA responde -20677 con MFAProcessId; el código por
//   correo se pide en api/v2/account/getEmailVC4TerminalMFA y se confirma en
//   api/v2/account/checkMFACodeAndLogin.
// - Token caducado: -20651 (renovar una vez y reintentar una vez). Llamadas
//   demasiado frecuentes bloquean la cuenta con -20004.
// - Listado Kasa: método getDeviceList sobre la raíz; cada dispositivo trae
//   appServerUrl regional. Listado Tapo: api/v2/common/getDeviceListByPage.
//   El alias de los dispositivos SMART/Tapo viene en base64.
// - Control: método passthrough al appServerUrl del dispositivo, con
//   requestData como cadena JSON del comando interno: dialecto IOT
//   (system.get_sysinfo, set_relay_state, emeter) o SMART (get_device_info,
//   set_device_info, get_energy_usage, hijos de regleta).
//
// Esto es compatibilidad NO oficial: TP-Link no publica esta API para cuentas
// de usuario y puede cambiarla o bloquearla sin aviso. La identidad de
// aplicación (clave de acceso, clave secreta y cadena de identidad) NO va en
// el repositorio: se inyecta en TapoAppIdentity desde fuera del código.

/// Nube de TP-Link a la que pertenece una sesión o un dispositivo.
public enum TapoCloud: String, Codable, Equatable, Sendable, CaseIterable {
    case kasa
    case tapo

    public var displayName: String {
        switch self {
        case .kasa: return "Kasa"
        case .tapo: return "Tapo"
        }
    }
}

/// Identidad de aplicación inyectada para firmar las peticiones v2.
///
/// Sin una identidad válida TP-Link rechaza el login: es compatibilidad no
/// oficial y las constantes reales de la app oficial no deben vivir en el
/// repositorio. La app las aporta desde su configuración privada; las
/// pruebas usan valores de ejemplo.
public struct TapoAppIdentity: Equatable, Sendable {
    /// Clave de acceso que viaja en X-Authorization como AccessKey.
    public var accessKey: String
    /// Clave secreta con la que se calcula el HMAC-SHA1. Nunca se registra.
    public var secretKey: String
    /// Cadena de identidad de la aplicación (appType), p. ej. la de Kasa o Tapo.
    public var appType: String
    public var appVersion: String
    public var platform: String
    /// Host base de la nube, antes de resolver el regional.
    public var baseURL: URL
    /// Parámetros de identidad que acompañan a cada petición en la URL.
    public var queryIdentity: [String: String]
    /// Ruta de renovación de token; configurable porque no es API pública.
    public var refreshPath: String
    /// Base opcional del app-server NBU para casas y habitaciones.
    public var nbuBaseURL: URL?

    public init(
        accessKey: String,
        secretKey: String,
        appType: String,
        appVersion: String,
        platform: String,
        baseURL: URL,
        queryIdentity: [String: String] = [:],
        refreshPath: String = "api/v2/account/refreshToken",
        nbuBaseURL: URL? = nil
    ) {
        self.accessKey = accessKey
        self.secretKey = secretKey
        self.appType = appType
        self.appVersion = appVersion
        self.platform = platform
        self.baseURL = baseURL
        self.queryIdentity = queryIdentity
        self.refreshPath = refreshPath
        self.nbuBaseURL = nbuBaseURL
    }
}

/// Respuesta HTTP mínima que necesita el cliente Tapo.
public struct TapoHTTPResponse: Sendable {
    public var statusCode: Int
    public var headers: [String: String]
    public var body: Data

    public init(statusCode: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

/// Transporte HTTP inyectable: la app usa URLSession y las pruebas, un falso.
public protocol TapoHTTPTransport: Sendable {
    func send(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?
    ) async throws -> TapoHTTPResponse
}

/// Transporte real con URLSession.
public struct TapoURLSessionTransport: TapoHTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?
    ) async throws -> TapoHTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TapoError.respuestaInvalida
        }
        var responseHeaders: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String {
                responseHeaders[name] = value
            }
        }
        return TapoHTTPResponse(
            statusCode: http.statusCode,
            headers: responseHeaders,
            body: data
        )
    }
}

/// Reloj inyectable para caducidades, presupuesto y backoff sin esperar.
public protocol TapoClock: Sendable {
    func now() -> Date
    func sleep(seconds: TimeInterval) async
}

/// Reloj real del sistema.
public struct TapoSystemClock: TapoClock {
    public init() {}
    public func now() -> Date { Date() }
    public func sleep(seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// Errores del cliente Tapo, con mensaje listo para la interfaz.
public enum TapoError: Error, Equatable, LocalizedError, Sendable {
    /// La cuenta exige código MFA por correo en esa nube: pedirlo y reintentar
    /// con `completeMFA(cloud:code:)`. Es un estado, no un fallo.
    case necesitaCodigoMFA(cloud: TapoCloud)
    case credencialesRechazadas
    case codigoMFARechazado
    case faltaConexion
    case sesionCaducada(cloud: TapoCloud)
    /// TP-Link bloquea por exceso de llamadas (-20004): esperar, no reintentar.
    case bloqueado(segundos: Int)
    case http(Int)
    /// Error de la nube con su código, ya sin reintentos posibles.
    case nube(codigo: Int, mensaje: String?)
    /// Error interno del dispositivo en el passthrough (segundo nivel).
    case dispositivo(codigo: Int, mensaje: String?)
    case respuestaInvalida
    /// URL recibida que no es HTTPS de un dominio TP-Link: no se envía token.
    case urlNoConfiable(String)
    case dispositivoNoEncontrado(String)
    case accionNoDisponible(String)
    case videoPendiente(String)

    public var errorDescription: String? {
        switch self {
        case .necesitaCodigoMFA(let cloud):
            return "TP-Link pide un código de verificación por correo para la nube \(cloud.displayName); introdúcelo para terminar de conectar."
        case .credencialesRechazadas:
            return "TP-Link ha rechazado el correo o la contraseña. Revisa también las mayúsculas del correo."
        case .codigoMFARechazado:
            return "El código de verificación no es válido o ha caducado; pide uno nuevo."
        case .faltaConexion:
            return "La cuenta de Tapo aún no está conectada."
        case .sesionCaducada(let cloud):
            return "La sesión de la nube \(cloud.displayName) ha caducado; vuelve a conectar la cuenta."
        case .bloqueado(let segundos):
            return "TP-Link bloquea las peticiones durante \(textoCantidadSegundos(segundos)) por exceso de llamadas; espera antes de reintentar."
        case .http(let codigo):
            return "TP-Link ha respondido con un error HTTP \(codigo)."
        case .nube(let codigo, let mensaje):
            return "La nube de TP-Link ha devuelto el error \(codigo)\(mensaje.map { ": \($0)" } ?? "")."
        case .dispositivo(let codigo, let mensaje):
            return "El dispositivo ha devuelto el error \(codigo)\(mensaje.map { ": \($0)" } ?? "")."
        case .respuestaInvalida:
            return "TP-Link ha devuelto una respuesta que no se entiende."
        case .urlNoConfiable(let url):
            return "Se ha rechazado una dirección no confiable recibida de la nube: \(url)."
        case .dispositivoNoEncontrado(let id):
            return "No se encuentra el dispositivo \(id) en la cuenta de TP-Link."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en este dispositivo Tapo: \(detalle)."
        case .videoPendiente(let detalle):
            return "El vídeo de cámaras Tapo está pendiente de implementar (\(detalle)); no se finge ninguna reproducción."
        }
    }
}

/// Interfaz de vídeo de cámaras Tapo para la fase siguiente.
///
/// Tapo Care (grabaciones en la nube, HLS) y el directo por relay exigen
/// flujos propios aún no implementados. El contrato queda preparado y la
/// implementación actual responde con error explícito, nunca con una URL
/// inventada.
public protocol TapoCameraVideo: Sendable {
    /// URL HLS temporal de una grabación de Tapo Care.
    func tapoCareHLSURL(for deviceID: String) async throws -> URL
    /// URL temporal de directo por relay de la nube.
    func relayLiveURL(for deviceID: String) async throws -> URL
}

/// Sesión de una nube, tal como la persiste la app en el llavero.
public struct TapoSession: Codable, Equatable, Sendable {
    public var cloud: TapoCloud
    public var token: String
    public var refreshToken: String?
    /// Host regional resuelto para esta cuenta, si la nube lo dio.
    public var regionalBaseURL: URL?
    /// Caducidad del token, para renovar por anticipado al arrancar.
    public var expiresAt: Date?

    public init(
        cloud: TapoCloud,
        token: String,
        refreshToken: String? = nil,
        regionalBaseURL: URL? = nil,
        expiresAt: Date? = nil
    ) {
        self.cloud = cloud
        self.token = token
        self.refreshToken = refreshToken
        self.regionalBaseURL = regionalBaseURL
        self.expiresAt = expiresAt
    }
}

/// Dispositivo ya leído, con su nube, familia y payload para las acciones.
struct TapoDeviceRecord: Sendable {
    var id: String
    var clouds: Set<TapoCloud>
    /// Dialecto interno: IOT (Kasa clásico) o SMART (Tapo y Kasa nuevo).
    var isSmart: Bool
    var deviceType: String?
    var appServerURL: URL?
    var raw: [String: JSONValue]
    /// Último estado interno conocido (sysinfo o device_info).
    var state: [String: JSONValue] = [:]
    /// Hijo de regleta o pasarela: id del padre y su id de hijo.
    var parentID: String?
    var childID: String?
}

/// Cliente Tapo/TP-Link en la nube: sesión dual Kasa y Tapo, listado
/// unificado y control por passthrough, sin tocar la red local.
public actor TapoProvider: DeviceProvider, TapoCameraVideo {
    public let providerID: ProviderID = .tapo

    private let email: String
    private let password: String
    /// Identificador de terminal estable: generarlo una vez y guardarlo.
    /// Cambiarlo en cada arranque dispara MFA y bloqueos.
    private let terminalUUID: String
    private let identities: [TapoCloud: TapoAppIdentity]
    private let transport: TapoHTTPTransport
    private let clock: TapoClock
    private let nonceProvider: @Sendable () -> String
    /// Aviso para que la app persista cada sesión nueva o renovada.
    private let onSessionUpdated: @Sendable (TapoSession) -> Void

    private var sessions: [TapoCloud: TapoSession] = [:]
    private var regionalBaseURLs: [TapoCloud: URL] = [:]
    /// Proceso MFA pendiente por nube, esperando el código del correo.
    private var pendingMFA: [TapoCloud: String] = [:]
    private var records: [String: TapoDeviceRecord] = [:]
    private var cachedList: [ProviderDevice] = []
    private var cachedListAt: Date?
    /// Renovación en vuelo por nube: una sola aunque pidan varias a la vez.
    private var refreshTasks: [TapoCloud: Task<TapoSession, Error>] = [:]
    /// Presupuesto: pausa mínima entre peticiones y bloqueo tras -20004.
    private var lastRequestAt: Date?
    private var blockedUntil: Date?
    private var consecutiveBlocks = 0

    /// El listado se reutiliza este tiempo: TP-Link bloquea cuentas que
    /// llaman demasiado (-20004); media hora es el ritmo prudente conocido.
    private let listCacheSeconds: TimeInterval = 1800
    private let minimumRequestInterval: TimeInterval = 0.5

    public init(
        email: String,
        password: String,
        terminalUUID: String,
        identities: [TapoCloud: TapoAppIdentity],
        transport: TapoHTTPTransport = TapoURLSessionTransport(),
        clock: TapoClock = TapoSystemClock(),
        nonceProvider: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() },
        initialSessions: [TapoSession] = [],
        onSessionUpdated: @escaping @Sendable (TapoSession) -> Void = { _ in }
    ) {
        self.email = email
        self.password = password
        self.terminalUUID = terminalUUID
        self.identities = identities
        self.transport = transport
        self.clock = clock
        self.nonceProvider = nonceProvider
        self.onSessionUpdated = onSessionUpdated
        for session in initialSessions {
            sessions[session.cloud] = session
        }
    }

    // MARK: - Conexión

    /// Conecta ambas nubes. Si una pide MFA, lanza `necesitaCodigoMFA` con
    /// esa nube y la otra queda conectada; la app pide el código y llama a
    /// `completeMFA(cloud:code:)`.
    public func connect() async throws {
        var firstMFA: TapoCloud?
        var lastError: Error?
        for cloud in TapoCloud.allCases where identities[cloud] != nil {
            if let existing = sessions[cloud] {
                // Renovar por anticipado si el token guardado caduca pronto;
                // si el refresh muere, un único re-login con las
                // credenciales guardadas, pidiendo MFA solo si TP-Link lo exige.
                if let expiresAt = existing.expiresAt,
                   expiresAt.timeIntervalSince(clock.now()) < 3600 {
                    do {
                        _ = try await refreshSession(cloud: cloud)
                    } catch TapoError.sesionCaducada {
                        do {
                            try await login(cloud: cloud)
                        } catch TapoError.necesitaCodigoMFA {
                            if firstMFA == nil { firstMFA = cloud }
                        } catch {
                            lastError = error
                        }
                    } catch {
                        lastError = error
                    }
                }
                continue
            }
            do {
                try await login(cloud: cloud)
            } catch TapoError.necesitaCodigoMFA {
                if firstMFA == nil { firstMFA = cloud }
            } catch {
                lastError = error
            }
        }
        if let firstMFA {
            throw TapoError.necesitaCodigoMFA(cloud: firstMFA)
        }
        if sessions.isEmpty, let lastError {
            throw lastError
        }
        if sessions.isEmpty {
            throw TapoError.faltaConexion
        }
    }

    /// Completa el MFA de una nube con el código recibido por correo.
    public func completeMFA(cloud: TapoCloud, code: String) async throws {
        guard let identity = identities[cloud] else { throw TapoError.faltaConexion }
        guard let processID = pendingMFA[cloud] else {
            throw TapoError.codigoMFARechazado
        }
        let body: [String: JSONValue] = [
            "cloudUserName": .string(email),
            "MFAProcessId": .string(processID),
            "mfaProcessId": .string(processID),
            "appType": .string(identity.appType),
            "MFAType": .number(2),
            "code": .string(code),
            "terminalUUID": .string(terminalUUID),
            "terminalBindEnabled": .bool(true),
            "refreshTokenNeeded": .bool(true),
        ]
        let result = try await signedRequest(
            cloud: cloud,
            path: "api/v2/account/checkMFACodeAndLogin",
            body: body,
            useToken: false
        )
        pendingMFA[cloud] = nil
        try storeSession(cloud: cloud, result: result)
    }

    public func disconnect() async {
        sessions = [:]
        pendingMFA = [:]
        records = [:]
        cachedList = []
        cachedListAt = nil
    }

    private func login(cloud: TapoCloud) async throws {
        guard let identity = identities[cloud] else { throw TapoError.faltaConexion }
        await resolveRegionalHost(cloud: cloud, identity: identity)
        let body: [String: JSONValue] = [
            "appType": .string(identity.appType),
            "appVersion": .string(identity.appVersion),
            "cloudUserName": .string(email),
            "cloudPassword": .string(password),
            "platform": .string(identity.platform),
            "refreshTokenNeeded": .bool(true),
            "supportBindAccount": .bool(false),
            "terminalUUID": .string(terminalUUID),
            "terminalName": .string("House Control"),
            "terminalMeta": .string("3"),
        ]
        do {
            let result = try await signedRequest(
                cloud: cloud,
                path: "api/v2/account/login",
                body: body,
                useToken: false
            )
            try storeSession(cloud: cloud, result: result)
        } catch let error as TapoError {
            if case .nube(let codigo, _) = error, codigo == -20677 {
                // El proceso MFA viaja en el resultado del error; se guarda
                // en signedRequest antes de lanzar. Aquí solo se pide el
                // código por correo y se comunica el estado.
                try await requestEmailCode(cloud: cloud)
                throw TapoError.necesitaCodigoMFA(cloud: cloud)
            }
            throw error
        }
    }

    private func requestEmailCode(cloud: TapoCloud) async throws {
        guard let identity = identities[cloud] else { throw TapoError.faltaConexion }
        let body: [String: JSONValue] = [
            "cloudUserName": .string(email),
            "cloudPassword": .string(password),
            "appType": .string(identity.appType),
            "terminalUUID": .string(terminalUUID),
            "MFAProcessId": .string(pendingMFA[cloud] ?? ""),
            "mfaProcessId": .string(pendingMFA[cloud] ?? ""),
        ]
        _ = try await signedRequest(
            cloud: cloud,
            path: "api/v2/account/getEmailVC4TerminalMFA",
            body: body,
            useToken: false
        )
    }

    /// Resuelve el host regional de la cuenta; si la nube no lo da o la URL
    /// no es confiable, se sigue con el host base de la identidad.
    private func resolveRegionalHost(cloud: TapoCloud, identity: TapoAppIdentity) async {
        if regionalBaseURLs[cloud] != nil { return }
        let body: [String: JSONValue] = [
            "cloudUserName": .string(email),
            "appType": .string(identity.appType),
            "terminalUUID": .string(terminalUUID),
        ]
        guard let result = try? await signedRequest(
            cloud: cloud,
            path: "api/v2/account/getAccountStatusAndUrl",
            body: body,
            useToken: false
        ) else { return }
        for key in ["url", "appServerUrl", "regionalUrl", "wapUrl"] {
            if let text = result[key]?.stringValue,
               let url = URL(string: text),
               Self.isTrustedTPLinkURL(url) {
                regionalBaseURLs[cloud] = url
                return
            }
        }
    }

    private func storeSession(cloud: TapoCloud, result: [String: JSONValue]) throws {
        guard let token = result["token"]?.stringValue, !token.isEmpty else {
            throw TapoError.respuestaInvalida
        }
        var session = sessions[cloud] ?? TapoSession(cloud: cloud, token: token)
        session.token = token
        if session.regionalBaseURL == nil {
            session.regionalBaseURL = regionalBaseURLs[cloud]
        }
        if let refresh = result["refreshToken"]?.stringValue, !refresh.isEmpty {
            session.refreshToken = refresh
        }
        if let expiresIn = result["expiresIn"]?.numberValue
            ?? result["tokenExpireTime"]?.numberValue {
            session.expiresAt = clock.now().addingTimeInterval(expiresIn)
        }
        sessions[cloud] = session
        onSessionUpdated(session)
    }

    /// Renueva la sesión de una nube, una sola vez aunque haya varias
    /// peticiones esperando (single-flight).
    private func refreshSession(cloud: TapoCloud) async throws -> TapoSession {
        if let task = refreshTasks[cloud] {
            return try await task.value
        }
        let task = Task<TapoSession, Error> { [self] in
            try await performRefresh(cloud: cloud)
        }
        refreshTasks[cloud] = task
        defer { refreshTasks[cloud] = nil }
        return try await task.value
    }

    private func performRefresh(cloud: TapoCloud) async throws -> TapoSession {
        guard let identity = identities[cloud],
              let session = sessions[cloud],
              let refreshToken = session.refreshToken, !refreshToken.isEmpty
        else {
            throw TapoError.sesionCaducada(cloud: cloud)
        }
        let body: [String: JSONValue] = [
            "refreshToken": .string(refreshToken),
            "terminalUUID": .string(terminalUUID),
            "appType": .string(identity.appType),
        ]
        do {
            let result = try await signedRequest(
                cloud: cloud,
                path: identity.refreshPath,
                body: body,
                useToken: false
            )
            try storeSession(cloud: cloud, result: result)
        } catch let error as TapoError {
            // Refresh rechazado (-20655/-20675 y afines): no insistir.
            // signedRequest lo clasifica como codigoMFARechazado al ir
            // sin token; aquí significa sesión caducada y toca re-login.
            if case .nube = error {
                sessions[cloud] = nil
                throw TapoError.sesionCaducada(cloud: cloud)
            }
            if case .codigoMFARechazado = error {
                sessions[cloud] = nil
                throw TapoError.sesionCaducada(cloud: cloud)
            }
            throw error
        }
        guard let updated = sessions[cloud] else {
            throw TapoError.sesionCaducada(cloud: cloud)
        }
        return updated
    }

    // MARK: - Listado

    public func discoverDevices() async throws -> [ProviderDevice] {
        if let cachedListAt,
           clock.now().timeIntervalSince(cachedListAt) < listCacheSeconds,
           !cachedList.isEmpty {
            return cachedList
        }
        if sessions.isEmpty {
            try await connect()
        }
        var merged: [String: TapoDeviceRecord] = [:]
        var lastError: Error?
        var nubesFallidas: [TapoCloud] = []
        for cloud in TapoCloud.allCases where sessions[cloud] != nil {
            do {
                let devices = try await listDevices(cloud: cloud)
                for device in devices {
                    if var existing = merged[device.id] {
                        existing.clouds.formUnion(device.clouds)
                        // El registro SMART trae más campos; gana como base.
                        if device.isSmart && !existing.isSmart {
                            var winner = device
                            winner.clouds = existing.clouds
                            merged[device.id] = winner
                        } else {
                            merged[device.id] = existing
                        }
                    } else {
                        merged[device.id] = device
                    }
                }
            } catch {
                lastError = error
                nubesFallidas.append(cloud)
            }
        }
        // Una nube caída o ilegible no tumba la otra ni borra sus
        // dispositivos conocidos: se conservan los de esa nube y el
        // listado parcial no se cachea como completo, para reintentar
        // en la siguiente petición en vez de darlo por bueno media hora.
        for cloud in nubesFallidas {
            for (id, conocido) in records where conocido.clouds.contains(cloud) {
                if var existente = merged[id] {
                    existente.clouds.formUnion(conocido.clouds)
                    merged[id] = existente
                } else {
                    merged[id] = conocido
                }
            }
        }
        if merged.isEmpty, let lastError {
            throw lastError
        }
        await applyHomesAndRooms(to: &merged)
        records = merged
        let devices = merged.values
            .sorted { $0.id < $1.id }
            .map { providerDevice(from: $0) }
        cachedList = devices
        cachedListAt = nubesFallidas.isEmpty ? clock.now() : nil
        return devices
    }

    private func listDevices(cloud: TapoCloud) async throws -> [TapoDeviceRecord] {
        switch cloud {
        case .kasa:
            let result = try await cloudMethod(
                cloud: cloud,
                method: "getDeviceList",
                params: [:]
            )
            return try parseDeviceList(result, cloud: cloud)
        case .tapo:
            var all: [TapoDeviceRecord] = []
            var vistos: Set<String> = []
            var page = 1
            var totalDeclarado: Int?
            while page <= 20 {
                let result = try await signedRequest(
                    cloud: cloud,
                    path: "api/v2/common/getDeviceListByPage",
                    body: [
                        "page": .number(Double(page)),
                        "pageSize": .number(50),
                    ],
                    useToken: true
                )
                let batch = try parseDeviceList(result, cloud: cloud)
                // Solo los identificadores nuevos cuentan hacia el
                // total: una página solapada o repetida no puede dar
                // el listado por completo dejando dispositivos fuera
                // y cacheándolo como bueno.
                var nuevos = 0
                for device in batch where vistos.insert(device.id).inserted {
                    all.append(device)
                    nuevos += 1
                }
                // Solo un total entero no negativo manda; otro valor se
                // ignora y se pagina hasta la página vacía, sin fingir
                // un total que la nube no declaró bien.
                if let total = result["total"]?.numberValue
                    ?? result["totalCount"]?.numberValue,
                   total >= 0, total == total.rounded(),
                   total <= Double(Int.max) {
                    totalDeclarado = Int(total)
                }
                if batch.isEmpty {
                    // Página vacía debiendo dispositivos según el total
                    // declarado: falta una página, no es el final.
                    if let totalDeclarado, all.count < totalDeclarado {
                        throw TapoError.respuestaInvalida
                    }
                    break
                }
                if let totalDeclarado, all.count >= totalDeclarado {
                    break
                }
                // Página sin ningún dispositivo nuevo y sin total que
                // deba: la nube repite página o ya no hay más que
                // leer; con total debido se sigue paginando y, si
                // nunca llegan, el control final lo declara parcial.
                if nuevos == 0, totalDeclarado == nil {
                    break
                }
                page += 1
            }
            // Agotadas las páginas debiendo dispositivos: listado
            // parcial, no completo.
            if let totalDeclarado, all.count < totalDeclarado {
                throw TapoError.respuestaInvalida
            }
            return all
        }
    }

    private func parseDeviceList(
        _ result: [String: JSONValue],
        cloud: TapoCloud
    ) throws -> [TapoDeviceRecord] {
        // Sin ninguna clave con array no hay listado que leer: un 200
        // con objeto de error o claves no-array no es «sin
        // dispositivos». Un array vacío sí es cuenta sin dispositivos.
        var list: [JSONValue]?
        for key in ["deviceList", "list", "devices"] {
            if case .array(let array) = result[key] ?? .null {
                list = array
                break
            }
        }
        guard let list else { throw TapoError.respuestaInvalida }
        let records = list.compactMap { item -> TapoDeviceRecord? in
            guard case .object(let raw) = item,
                  let id = raw["deviceId"]?.stringValue
                    ?? raw["device_id"]?.stringValue,
                  !id.isEmpty
            else { return nil }
            let type = raw["deviceType"]?.stringValue
                ?? raw["device_type"]?.stringValue
                ?? raw["type"]?.stringValue
            let isSmart = (type?.uppercased().hasPrefix("SMART") ?? false)
                || cloud == .tapo
            var appServerURL: URL?
            if let text = raw["appServerUrl"]?.stringValue {
                appServerURL = URL(string: text)
            }
            return TapoDeviceRecord(
                id: id,
                clouds: [cloud],
                isSmart: isSmart,
                deviceType: type,
                appServerURL: appServerURL,
                raw: raw
            )
        }
        // Array con entradas y ninguna legible tampoco es cuenta
        // vacía: algo vino y no se supo leer.
        if !list.isEmpty, records.isEmpty {
            throw TapoError.respuestaInvalida
        }
        return records
    }

    /// Casas y habitaciones del app-server NBU, si la identidad lo trae.
    /// Es opcional y de mejor esfuerzo: si falla, el listado sigue sin ellas.
    private func applyHomesAndRooms(to merged: inout [String: TapoDeviceRecord]) async {
        for cloud in TapoCloud.allCases {
            guard let identity = identities[cloud],
                  let nbu = identity.nbuBaseURL,
                  Self.isTrustedTPLinkURL(nbu),
                  sessions[cloud] != nil
            else { continue }
            guard let result = try? await signedRequest(
                cloud: cloud,
                baseURL: nbu,
                path: "api/v2/nbu/homes",
                body: [:],
                useToken: true
            ) else { continue }
            // Formato esperado: homes[] con rooms[] y deviceIds por habitación.
            guard case .array(let homes) = result["homes"] ?? .null else { continue }
            for homeValue in homes {
                guard case .object(let home) = homeValue else { continue }
                let homeName = home["name"]?.stringValue
                guard case .array(let rooms) = home["rooms"] ?? .null else { continue }
                for roomValue in rooms {
                    guard case .object(let room) = roomValue else { continue }
                    let roomName = room["name"]?.stringValue
                    guard case .array(let ids) = room["deviceIds"] ?? .null else { continue }
                    for idValue in ids {
                        guard let id = idValue.stringValue,
                              var record = merged[id]
                        else { continue }
                        if let homeName { record.raw["homeName"] = .string(homeName) }
                        if let roomName { record.raw["roomName"] = .string(roomName) }
                        merged[id] = record
                    }
                }
            }
        }
    }

    private func providerDevice(from record: TapoDeviceRecord) -> ProviderDevice {
        ProviderDevice(
            provider: .tapo,
            id: record.id,
            parentID: record.parentID,
            name: displayName(of: record),
            homeName: record.raw["homeName"]?.stringValue,
            roomName: record.raw["roomName"]?.stringValue,
            category: record.deviceType,
            productName: record.raw["deviceModel"]?.stringValue
                ?? record.raw["model"]?.stringValue
                ?? record.state["model"]?.stringValue,
            isOnline: onlineValue(of: record),
            capabilities: capabilities(of: record),
            raw: record.raw
        )
    }

    /// Alias visible: en SMART/Tapo viene en base64 y se decodifica una vez.
    private func displayName(of record: TapoDeviceRecord) -> String {
        let alias = record.state["nickname"]?.stringValue
            ?? record.raw["alias"]?.stringValue
            ?? record.raw["deviceName"]?.stringValue
            ?? record.raw["nickname"]?.stringValue
        guard let alias, !alias.isEmpty else {
            return record.deviceType ?? "Dispositivo TP-Link"
        }
        if record.isSmart, let decoded = Self.decodeBase64Once(alias) {
            return decoded
        }
        return alias
    }

    /// Decodifica base64 una sola vez y solo si el resultado es texto
    /// plausible; un alias que ya es texto se devuelve tal cual (nil aquí).
    static func decodeBase64Once(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 4, trimmed.count % 4 == 0,
              trimmed.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" || $0 == "=" }),
              let data = Data(base64Encoded: trimmed),
              let decoded = String(data: data, encoding: .utf8),
              !decoded.isEmpty,
              decoded.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
              data.base64EncodedString() == trimmed
        else { return nil }
        return decoded
    }

    private func onlineValue(of record: TapoDeviceRecord) -> Bool? {
        if let status = record.raw["status"]?.numberValue {
            return status != 0
        }
        if let online = record.raw["online"]?.boolValue {
            return online
        }
        return nil
    }

    // MARK: - Estado y capacidades

    /// Cámara solo si el tipo lo dice o `camera_id` trae un
    /// identificador de verdad. La clave presente sin valor
    /// (nulo, falso, cero o texto vacío) no convierte un enchufe
    /// en cámara: antes bastaba que la clave existiera para
    /// perder la medición de energía y enseñar controles de
    /// cámara en un aparato que no lo es.
    private func esCamaraDeclarada(
        deviceType: String?,
        state: [String: JSONValue]
    ) -> Bool {
        let tipo = (deviceType ?? "").uppercased()
        if tipo.contains("CAMERA") || tipo.contains("IPC") {
            return true
        }
        switch state["camera_id"] {
        case .some(.string(let id)):
            return !id.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
        case .some(.number(let id)):
            return id != 0 && id.isFinite
        default:
            return false
        }
    }

    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        if records.isEmpty {
            _ = try await discoverDevices()
        }
        let targets = deviceIDs.isEmpty
            ? Array(records.values.filter { $0.parentID == nil })
            : deviceIDs.compactMap { records[$0] }
        var refreshed: [ProviderDevice] = []
        for target in targets {
            let devices = try await refreshRecord(target)
            refreshed.append(contentsOf: devices)
        }
        // La caché del listado refleja el estado recién leído.
        // Un id repetido al refrescar no debe tumbar la app: gana el último.
        let byID = Dictionary(refreshed.map { ($0.id, $0) }, uniquingKeysWith: { _, nuevo in nuevo })
        cachedList = cachedList.map { byID[$0.id] ?? $0 }
        for device in refreshed where !cachedList.contains(where: { $0.id == device.id }) {
            cachedList.append(device)
        }
        return refreshed
    }

    /// Lee el estado de un dispositivo y devuelve él y sus hijos, si los hay.
    private func refreshRecord(_ record: TapoDeviceRecord) async throws -> [ProviderDevice] {
        var record = record
        if record.isSmart {
            let info = try await passthrough(
                record: record,
                inner: ["method": .string("get_device_info"), "params": .object([:])]
            )
            record.state = info
            records[record.id] = record
            var devices = [providerDevice(from: record)]
            // Hijos de regleta/pasarela, si el dispositivo los declara.
            if let children = try? await passthrough(
                record: record,
                inner: ["method": .string("get_child_device_list"), "params": .object([:])]
            ), case .array(let list) = children["child_device_list"] ?? .null {
                // Id vacío o repetido: dos tomas con el mismo id
                // comparten registro y tocar una accionaría la
                // otra (`control_child` resuelve por id). Gana la
                // primera declarada; la vacía o duplicada no entra.
                var childIDsVistos: Set<String> = []
                var hijosVigentes: Set<String> = []
                for childValue in list {
                    guard case .object(let child) = childValue,
                          let childID = child["device_id"]?.stringValue,
                          !childID.trimmingCharacters(
                              in: .whitespacesAndNewlines).isEmpty,
                          childIDsVistos.insert(childID).inserted
                    else { continue }
                    var childRecord = TapoDeviceRecord(
                        id: "\(record.id)#\(childID)",
                        clouds: record.clouds,
                        isSmart: true,
                        // La categoría declarada del hijo manda
                        // (subg.trigger.contact-sensor y similares):
                        // heredar el tipo del padre convertía un
                        // sensor de hub en «concentrador». Sin
                        // categoría propia se hereda, como antes
                        // en los hijos de regleta.
                        deviceType: child["category"]?.stringValue
                            ?? child["type"]?.stringValue
                            ?? record.deviceType,
                        appServerURL: record.appServerURL,
                        raw: child,
                        state: child,
                        parentID: record.id,
                        childID: childID
                    )
                    childRecord.raw["alias"] = child["nickname"] ?? .null
                    records[childRecord.id] = childRecord
                    hijosVigentes.insert(childRecord.id)
                    devices.append(providerDevice(from: childRecord))
                }
                // Lista legible: el hijo que ya no declara la
                // regleta/pasarela se retira; si quedara en
                // `records` seguiría visible en la caché y
                // accionable por id aunque ya no exista. Si la
                // llamada falla o no trae array no se sabe y no
                // se retira nada.
                retirarHijosNoDeclarados(
                    padreID: record.id, vigentes: hijosVigentes)
            }
            // Medición completa del enchufe: get_energy_usage se pide
            // también cuando ya consta la potencia pero falta tensión,
            // corriente o consumo de hoy/del mes (antes solo se pedía
            // sin potencia y esas magnitudes nunca llegaban en un
            // enchufe que sí declaraba current_power). Solo se rellenan
            // las claves ausentes; lo que el aparato no declare sigue
            // sin aparecer, sin inventar valores.
            // Una cámara no es un enchufe con medición: no se le
            // pide get_energy_usage en cada refresco (llamadas de
            // más contra el presupuesto anti-bloqueo).
            let esCamara = esCamaraDeclarada(
                deviceType: record.deviceType, state: record.state)
            // Declarada sin número (null o texto) también es
            // incompleta: antes la clave presente bloqueaba pedir
            // get_energy_usage y la magnitud desaparecía, porque
            // está en «consumidos» y solo se rellena lo ausente.
            let medicionIncompleta = !esCamara && [
                "current_power", "voltage_mv", "current_ma",
                "today_energy", "month_energy",
            ].contains { record.state[$0]?.numberValue == nil }
            if medicionIncompleta,
               let energy = try? await passthrough(
                   record: record,
                   inner: ["method": .string("get_energy_usage"), "params": .object([:])]
               ) {
                for (key, value) in energy
                where record.state[key] == nil
                    || (record.state[key]?.numberValue == nil
                        && value.numberValue != nil) {
                    record.state[key] = value
                }
                records[record.id] = record
                devices[0] = providerDevice(from: record)
            }
            return devices
        } else {
            let sysinfo = try await passthrough(
                record: record,
                inner: ["system": .object(["get_sysinfo": .object([:])])]
            )
            var state = sysinfo
            if let emeter = try? await passthrough(
                record: record,
                inner: ["emeter": .object(["get_realtime": .object([:])])]
            ) {
                for (key, value) in emeter where state[key] == nil {
                    state[key] = value
                }
            }
            record.state = state
            records[record.id] = record
            var devices = [providerDevice(from: record)]
            if case .array(let children) = state["children"] ?? .null {
                // Igual que en SMART: id declarado vacío no cae al
                // índice y un duplicado (declarado «1» y el
                // siguiente sin id en el índice 1) no comparte
                // registro con otra toma; gana el primero.
                var childIDsVistos: Set<String> = []
                var hijosVigentes: Set<String> = []
                for (index, childValue) in children.enumerated() {
                    guard case .object(let child) = childValue else { continue }
                    if let declarado = child["id"]?.stringValue,
                       declarado.trimmingCharacters(
                           in: .whitespacesAndNewlines).isEmpty {
                        continue
                    }
                    let childID = child["id"]?.stringValue ?? "\(index)"
                    guard childIDsVistos.insert(childID).inserted
                    else { continue }
                    let childRecord = TapoDeviceRecord(
                        id: "\(record.id)#\(childID)",
                        clouds: record.clouds,
                        isSmart: false,
                        deviceType: record.deviceType,
                        appServerURL: record.appServerURL,
                        raw: child,
                        state: child,
                        parentID: record.id,
                        childID: childID
                    )
                    records[childRecord.id] = childRecord
                    hijosVigentes.insert(childRecord.id)
                    devices.append(providerDevice(from: childRecord))
                }
                // Igual que en SMART: `children` legible manda y
                // la toma que ya no declara se retira de
                // registros y caché, no queda accionable.
                retirarHijosNoDeclarados(
                    padreID: record.id, vigentes: hijosVigentes)
            }
            return devices
        }
    }

    /// Retira los hijos conocidos de un padre que su lista legible
    /// ya no declara: ni en `records` (accionables por id en
    /// `perform`) ni en la caché del listado. Solo se llama con
    /// lista legible; un fallo de lectura no borra conocidos.
    private func retirarHijosNoDeclarados(
        padreID: String,
        vigentes: Set<String>
    ) {
        records = records.filter {
            $0.value.parentID != padreID || vigentes.contains($0.key)
        }
        cachedList.removeAll {
            $0.parentID == padreID && !vigentes.contains($0.id)
        }
    }

    /// Capacidades deducidas de los campos presentes, sin lista de modelos.
    private func capabilities(of record: TapoDeviceRecord) -> [Capability] {
        let state = record.state
        var capabilities: [Capability] = []
        let isCamera = esCamaraDeclarada(
            deviceType: record.deviceType, state: state)

        if isCamera {
            // Solo se enseña el interruptor que este cliente sabe
            // escribir: privacidad y detección viajan como campo
            // booleano en set_device_info (dialecto SMART) con el
            // mismo nombre que declara el estado. En dialecto IOT
            // no consta esa escritura y el control no aparece, en
            // vez de aparecer y fallar al tocarlo. lens_mask no
            // basta para privacidad: no consta que sea el campo
            // que se escribe, así que sin privacy_mode declarado
            // no hay interruptor.
            capabilities.append(.camera(
                privacy: record.isSmart
                    ? state["privacy_mode"]?.boolValue : nil,
                nightVision: nil,
                motionDetection: record.isSmart
                    ? state["motion_detection"]?.boolValue : nil,
                recording: nil,
                // Sin escritura PTZ constatada ni ejes declarados:
                // un campo ptz presente no dice qué ejes mueve y
                // no se inventan botones que el proveedor rechaza.
                panTilt: false
            ))
            // Declarado pero sin valor booleano: no desaparece en
            // silencio ni se convierte en interruptor; queda «sin
            // dato» en solo lectura en su sección, como en
            // Ring/Aqara. En SMART vale para todo no booleano
            // (null, número o texto), porque el campo está en
            // «consumidos» y no saldría por el volcado. En IOT el
            // booleano, el número y el texto ya salen por el
            // volcado genérico agrupados por su papel; solo el
            // null y el texto vacío se perdían ahí (el volcado
            // los salta), así que solo esos dos se rescatan aquí
            // sin duplicar lo que ya se enseña.
            for campo in ["privacy_mode", "motion_detection"] {
                guard let valor = state[campo],
                      valor.boolValue == nil else { continue }
                let sinValorEnVolcado: Bool
                switch valor {
                case .null:
                    sinValorEnVolcado = true
                case .string(let texto):
                    sinValorEnVolcado = texto.isEmpty
                default:
                    sinValorEnVolcado = false
                }
                if record.isSmart || sinValorEnVolcado {
                    capabilities.append(.genericBool(
                        code: campo, value: nil, writable: false))
                }
            }
            if state["ptz"] != nil {
                // Capacidad extra declarada sin control aquí: se
                // avisa en solo lectura, no se pierde en silencio.
                capabilities.append(.genericText(
                    code: "ptz",
                    value: "Sin control aquí",
                    writable: false
                ))
            }
        }
        if let on = state["device_on"]?.boolValue {
            capabilities.append(.power(code: "device_on", channel: nil, isOn: on))
        } else if let relay = state["relay_state"]?.numberValue,
                  Self.esReleValido(relay) {
            capabilities.append(.power(code: "relay_state", channel: nil, isOn: relay == 1))
        } else if let stateValue = state["state"]?.numberValue, record.parentID != nil,
                  Self.esReleValido(stateValue) {
            capabilities.append(.power(code: "state", channel: nil, isOn: stateValue == 1))
        }
        // Encendido declarado sin valor válido (null, texto u otro
        // tipo): los tres campos están en «consumidos» y antes
        // desaparecían en silencio, sin fila ni «sin dato», aunque
        // setPower seguía escribiendo. Quedan en solo lectura,
        // como privacidad/detección de cámara; con valor válido
        // manda la capacidad tipada y no se duplica. «state» solo
        // es encendido en hijos, igual que arriba.
        if state["device_on"] != nil
            && state["device_on"]?.boolValue == nil {
            capabilities.append(.genericBool(
                code: "device_on", value: nil, writable: false))
        }
        // Un número fuera de {0, 1} tampoco es encendido válido:
        // antes cualquier distinto de cero se pintaba encendido.
        if state["relay_state"] != nil
            && !(state["relay_state"]?.numberValue.map(Self.esReleValido) ?? false) {
            capabilities.append(.genericBool(
                code: "relay_state", value: nil, writable: false))
        }
        if record.parentID != nil, state["state"] != nil,
           !(state["state"]?.numberValue.map(Self.esReleValido) ?? false) {
            capabilities.append(.genericBool(
                code: "state", value: nil, writable: false))
        }
        if let brightness = state["brightness"]?.numberValue {
            capabilities.append(.brightness(
                code: "brightness", range: 1...100, value: brightness
            ))
        }
        if let colorTemp = state["color_temp"]?.numberValue, colorTemp > 0 {
            // Deslizador solo con el rango que la cuenta declara en
            // color_temp_range: sin declaración no se impone el
            // 2500–6500 K de antes y el valor queda en solo lectura,
            // visible en «Más controles» con su unidad, sin fingir
            // un recorrido que la lámpara quizá no tiene.
            if case .array(let bounds) = state["color_temp_range"] ?? .null,
               bounds.count == 2,
               let low = bounds[0].numberValue, let high = bounds[1].numberValue,
               low < high {
                capabilities.append(.colorTemperature(
                    code: "color_temp", range: low...high, value: colorTemp
                ))
            } else {
                capabilities.append(.genericNumber(
                    code: "color_temp", value: colorTemp, range: nil,
                    unit: "K", writable: false
                ))
            }
        }
        if state["hue"] != nil || state["saturation"] != nil {
            // Valor actual solo si constan tono y saturación: sin los
            // dos no se inventa un color, pero la capacidad existe y
            // la interfaz ofrece elegirlo igual.
            let actual: String?
            if let hue = state["hue"]?.numberValue,
               let saturation = state["saturation"]?.numberValue {
                actual = Self.hex(hue: hue, saturation: saturation)
            } else {
                actual = nil
            }
            capabilities.append(.color(code: "hue", value: actual))
        }
        // Energía normalizada: potencia en W, tensión en V, corriente en A
        // y consumo en kWh. Unidad constatada en el propio nombre en
        // power_mw/voltage_mv/current_ma/total_wh; en current_power,
        // today_energy y month_energy es la convención de
        // get_energy_usage (mW y Wh), no verificada con cuenta real:
        // si el aparato no declara la clave, la magnitud no se inventa
        // y la pantalla Tapo la enseña como «sin dato». Sin payload de
        // historial por periodo constatado en este cliente, no se
        // construye ninguna serie ni fecha: hoy/mes/total son los
        // únicos consumos, y coste/tiempos sin unidad en el nombre
        // (electricity_charge, *_runtime) quedan en el volcado
        // genérico de solo lectura, sin unidad supuesta.
        if let mw = state["current_power"]?.numberValue {
            capabilities.append(.energy(
                code: "current_power", kind: .power, value: mw / 1000, unit: "W"
            ))
        } else if let mw = state["power_mw"]?.numberValue {
            capabilities.append(.energy(
                code: "power_mw", kind: .power, value: mw / 1000, unit: "W"
            ))
        }
        if let mv = state["voltage_mv"]?.numberValue {
            capabilities.append(.energy(
                code: "voltage_mv", kind: .voltage, value: mv / 1000, unit: "V"
            ))
        } else if state["voltage_mv"] != nil {
            // Declarada sin número: «sin dato» en su fila de
            // energía, no desaparece por estar en «consumidos».
            capabilities.append(.energy(
                code: "voltage_mv", kind: .voltage, value: nil, unit: "V"
            ))
        }
        if let ma = state["current_ma"]?.numberValue {
            capabilities.append(.energy(
                code: "current_ma", kind: .current, value: ma / 1000, unit: "A"
            ))
        } else if state["current_ma"] != nil {
            capabilities.append(.energy(
                code: "current_ma", kind: .current, value: nil, unit: "A"
            ))
        }
        // Hoy, mes y acumulado son magnitudes distintas con nombre
        // propio: antes today_energy se rotulaba como el total y, si
        // venían hoy y acumulado a la vez, el acumulado se perdía por
        // el else-if. Cada una aparece solo si el estado la declara;
        // month_energy sigue la misma convención Wh de today_energy.
        // Tiempos de funcionamiento o coste que declare el estado sin
        // unidad constatada quedan en el volcado genérico de abajo.
        if let wh = state["today_energy"]?.numberValue {
            capabilities.append(.energy(
                code: "today_energy", kind: .todayConsumption,
                value: wh / 1000, unit: "kWh"
            ))
        }
        if let wh = state["month_energy"]?.numberValue {
            capabilities.append(.energy(
                code: "month_energy", kind: .monthConsumption,
                value: wh / 1000, unit: "kWh"
            ))
        }
        if let wh = state["total_wh"]?.numberValue {
            capabilities.append(.energy(
                code: "total_wh", kind: .totalConsumption,
                value: wh / 1000, unit: "kWh"
            ))
        }
        if let battery = state["battery_percent"]?.numberValue
            ?? state["battery"]?.numberValue {
            capabilities.append(.battery(code: "battery", percentage: battery))
        }
        if let temperature = state["current_temp"]?.numberValue
            ?? state["temperature"]?.numberValue {
            capabilities.append(.temperature(
                code: "temperature", value: temperature, unit: "°C"
            ))
        }
        if let humidity = state["current_humidity"]?.numberValue
            ?? state["humidity"]?.numberValue {
            capabilities.append(.humidity(code: "humidity", value: humidity))
        }
        // Sensores hijos de hub (categoría subg.* declarada por el
        // propio hijo): su estado principal va tipado en solo
        // lectura, con el código nativo tras el prefijo de marca
        // para no chocar con campos homónimos de otras marcas.
        // Solo si el campo viene declarado y booleano; otro tipo
        // o categoría queda en el volcado genérico de abajo, sin
        // interpretar. Campos constatados en listados reales de
        // hub: contacto «open», movimiento «detected», fuga
        // «in_alarm» y el aviso común «at_low_battery» (sin
        // porcentaje: no se inventa una batería numérica).
        let categoriaHijo = (record.deviceType ?? "").lowercased()
        var camposSensorHub: Set<String> = []
        if categoriaHijo.hasPrefix("subg.") {
            let campos: [(campo: String, codigo: String)] = [
                ("open", "tapo:open"),
                ("detected", "tapo:detected"),
                ("in_alarm", "tapo:in_alarm"),
                ("at_low_battery", "tapo:at_low_battery"),
            ]
            for (campo, codigo) in campos {
                if let valor = state[campo]?.boolValue {
                    capabilities.append(.genericBool(
                        code: codigo, value: valor, writable: false))
                    camposSensorHub.insert(campo)
                }
            }
        }
        // ORM: todo campo declarado y no mapeado arriba se conserva en
        // solo lectura, también cuando algo ya mapeó (antes solo se
        // volcaba si no mapeaba nada y el resto se perdía en silencio:
        // sensores de hub, TRV, robot, cerradura y los extras de
        // cámara/enchufe). Escalar va a «Más controles» como dato y lo
        // compuesto a «Capacidades extra» como aviso; nada se ofrece
        // escribible sin escritura constatada para ese campo.
        var consumidos: Set<String> = [
            "device_on", "relay_state", "state", "brightness",
            "color_temp", "color_temp_range", "hue", "saturation",
            "current_power", "power_mw", "voltage_mv", "current_ma",
            "today_energy", "month_energy", "total_wh",
            "battery_percent", "battery",
            "current_temp", "temperature", "current_humidity",
            "humidity", "ptz",
        ]
        if record.isSmart {
            // En SMART ya son interruptores de cámara; en IOT no
            // consta la escritura y quedan como dato de solo lectura.
            consumidos.formUnion(["privacy_mode", "motion_detection"])
        }
        // Campos de sensor de hub ya tipados arriba: no se repiten
        // como genéricos crudos en «Más controles».
        consumidos.formUnion(camposSensorHub)
        // Identidad y metadatos ya enseñados en otra parte (nombre,
        // modelo, casa/habitación, en línea) o hijos ya listados
        // como dispositivos propios: no son capacidades extra.
        let metadatos: Set<String> = [
            "nickname", "alias", "deviceName", "model", "deviceModel",
            "deviceId", "device_id", "id", "mac", "camera_id",
            "deviceType", "device_type", "type", "category",
            "homeName", "roomName", "status", "online",
            "appServerUrl", "children", "child_device_list",
        ]
        // Sin estado leído aún se vuelca el registro del listado,
        // como antes; con estado, el estado manda.
        let fuente = state.isEmpty ? record.raw : state
        for (key, value) in fuente.sorted(by: { $0.key < $1.key })
        where !consumidos.contains(key) && !metadatos.contains(key) {
            switch value {
            case .bool(let bool):
                capabilities.append(.genericBool(
                    code: key, value: bool, writable: false))
            case .number(let number):
                capabilities.append(.genericNumber(
                    code: key, value: number, range: nil, unit: nil,
                    writable: false))
            case .string(let text) where !text.isEmpty:
                capabilities.append(.genericText(
                    code: key, value: text, writable: false))
            case .null, .string:
                break
            case .array, .object:
                capabilities.append(.unknown(
                    code: key, type: "json", value: value))
            }
        }
        return capabilities
    }

    // MARK: - Acciones

    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        if records.isEmpty {
            _ = try await discoverDevices()
        }
        guard let record = records[deviceID] else {
            throw TapoError.dispositivoNoEncontrado(deviceID)
        }
        let parent = record.parentID.flatMap { records[$0] } ?? record
        if parent.isSmart {
            try await performSmart(action, record: record, parent: parent)
        } else {
            try await performIOT(action, record: record, parent: parent)
        }
    }

    private func performSmart(
        _ action: DeviceAction,
        record: TapoDeviceRecord,
        parent: TapoDeviceRecord
    ) async throws {
        var params: [String: JSONValue] = [:]
        switch action {
        case .setPower(_, let isOn):
            // Declarado sin booleano consta «sin dato» en solo
            // lectura: no se escribe device_on por detrás. Sin
            // declarar (estado aún sin leer) se sigue como antes.
            if record.state["device_on"] != nil,
               record.state["device_on"]?.boolValue == nil {
                throw TapoError.accionNoDisponible(
                    "device_on no declarado como booleano")
            }
            params["device_on"] = .bool(isOn)
        case .setBrightness(let value):
            params["brightness"] = .number(min(max(value, 1), 100).rounded())
        case .setColorTemperature(let value):
            params["color_temp"] = .number(value.rounded())
        case .setColor(let hex):
            guard let hsv = Self.hsv(fromHex: hex) else {
                throw TapoError.accionNoDisponible("color no válido: \(hex)")
            }
            params["hue"] = .number(Double(hsv.hue))
            params["saturation"] = .number(Double(hsv.saturation))
            params["color_temp"] = .number(0)
        case .setCameraPrivacy(let on):
            // Solo se escribe el campo que el estado declara como
            // booleano: declarado sin booleano consta «sin dato»
            // en solo lectura (capabilities) y sin declarar no
            // hay interruptor; la acción tipada no lo escribe
            // igual por detrás.
            guard record.state["privacy_mode"]?.boolValue != nil else {
                throw TapoError.accionNoDisponible(
                    "privacy_mode no declarado como booleano")
            }
            params["privacy_mode"] = .bool(on)
        case .setCameraMotionDetection(let on):
            // Mismo campo booleano que declara el estado, por la
            // escritura set_device_info ya existente: no se
            // inventa método ni forma de payload nuevos. Sin
            // booleano declarado se rechaza sin enviar nada,
            // igual que privacidad.
            guard record.state["motion_detection"]?.boolValue != nil else {
                throw TapoError.accionNoDisponible(
                    "motion_detection no declarado como booleano")
            }
            params["motion_detection"] = .bool(on)
        case .genericBool, .genericNumber, .genericEnum, .genericText:
            // Todo genérico Tapo nace en solo lectura (capabilities
            // nunca lo declara escribible: no consta la escritura de
            // ningún campo no mapeado). El proveedor no escribe un
            // código arbitrario en set_device_info aunque una
            // pantalla vieja o un llamante lo pida; lo escribible
            // entra mapeado por campo, como device_on o
            // privacy_mode arriba.
            throw TapoError.accionNoDisponible(
                "campo genérico de solo lectura en dispositivos SMART")
        default:
            throw TapoError.accionNoDisponible("acción no soportada en dispositivos SMART")
        }
        let inner: [String: JSONValue]
        if let childID = record.childID {
            inner = [
                "method": .string("control_child"),
                "params": .object([
                    "device_id": .string(childID),
                    "requestData": .object([
                        "method": .string("set_device_info"),
                        "params": .object(params),
                    ]),
                ]),
            ]
        } else {
            inner = [
                "method": .string("set_device_info"),
                "params": .object(params),
            ]
        }
        _ = try await passthrough(record: parent, inner: inner)
    }

    private func performIOT(
        _ action: DeviceAction,
        record: TapoDeviceRecord,
        parent: TapoDeviceRecord
    ) async throws {
        let inner: [String: JSONValue]
        switch action {
        case .setPower(_, let isOn):
            // Igual que en SMART: relé declarado sin 0/1 válido (o
            // «state» de hijo sin 0/1 válido) consta «sin dato» en
            // solo lectura y no se escribe set_relay_state.
            if record.state["relay_state"] != nil,
               !(record.state["relay_state"]?.numberValue.map(Self.esReleValido) ?? false) {
                throw TapoError.accionNoDisponible(
                    "relay_state no declarado como 0 o 1")
            }
            if record.parentID != nil,
               record.state["state"] != nil,
               !(record.state["state"]?.numberValue.map(Self.esReleValido) ?? false) {
                throw TapoError.accionNoDisponible(
                    "state no declarado como 0 o 1")
            }
            var relay: [String: JSONValue] = ["state": .number(isOn ? 1 : 0)]
            if let childID = record.childID {
                relay["child_ids"] = .array([.string(childID)])
            }
            inner = ["system": .object(["set_relay_state": .object(relay)])]
        case .setBrightness(let value):
            inner = ["smartlife.iot.smartbulb.lightingservice": .object([
                "transition_light_state": .object([
                    "on_off": .number(1),
                    "brightness": .number(min(max(value, 1), 100).rounded()),
                ]),
            ])]
        case .setColorTemperature(let value):
            inner = ["smartlife.iot.smartbulb.lightingservice": .object([
                "transition_light_state": .object([
                    "on_off": .number(1),
                    "color_temp": .number(value.rounded()),
                    "hue": .number(0),
                    "saturation": .number(0),
                ]),
            ])]
        case .setColor(let hex):
            guard let hsv = Self.hsv(fromHex: hex) else {
                throw TapoError.accionNoDisponible("color no válido: \(hex)")
            }
            inner = ["smartlife.iot.smartbulb.lightingservice": .object([
                "transition_light_state": .object([
                    "on_off": .number(1),
                    "hue": .number(Double(hsv.hue)),
                    "saturation": .number(Double(hsv.saturation)),
                    "color_temp": .number(0),
                ]),
            ])]
        default:
            throw TapoError.accionNoDisponible("acción no soportada en dispositivos IOT")
        }
        _ = try await passthrough(record: parent, inner: inner)
    }

    /// El relé IOT solo declara dos estados: 0 apagado y 1
    /// encendido. Cualquier otro número (2, -1, 0,5) no es un
    /// encendido que se pueda enseñar ni escribir encima.
    static func esReleValido(_ valor: Double) -> Bool {
        valor == 0 || valor == 1
    }

    /// Color #RRGGBB desde el tono (0-360) y la saturación (0-100)
    /// que declara el dispositivo, a brillo pleno: el brillo va en su
    /// propio control y no debe oscurecer el color enseñado. Es la
    /// inversa de `hsv(fromHex:)` para enseñar el color actual.
    static func hex(hue: Double, saturation: Double) -> String {
        let h = hue.truncatingRemainder(dividingBy: 360)
        let tono = h < 0 ? h + 360 : h
        let s = min(max(saturation, 0), 100) / 100
        let c = s
        let x = c * (1 - abs((tono / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = 1 - c
        let rgb: (Double, Double, Double)
        switch tono {
        case ..<60: rgb = (c, x, 0)
        case ..<120: rgb = (x, c, 0)
        case ..<180: rgb = (0, c, x)
        case ..<240: rgb = (0, x, c)
        case ..<300: rgb = (x, 0, c)
        default: rgb = (c, 0, x)
        }
        func byte(_ v: Double) -> Int {
            min(max(Int(((v + m) * 255).rounded()), 0), 255)
        }
        return String(format: "#%02X%02X%02X",
                      byte(rgb.0), byte(rgb.1), byte(rgb.2))
    }

    /// Convierte un color #RRGGBB a tono/saturación que entiende TP-Link.
    static func hsv(fromHex hex: String) -> (hue: Int, saturation: Int)? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        let maxValue = max(red, green, blue)
        let minValue = min(red, green, blue)
        let delta = maxValue - minValue
        var hue: Double = 0
        if delta > 0 {
            if maxValue == red {
                hue = 60 * ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxValue == green {
                hue = 60 * ((blue - red) / delta + 2)
            } else {
                hue = 60 * ((red - green) / delta + 4)
            }
        }
        if hue < 0 { hue += 360 }
        let saturation = maxValue == 0 ? 0 : delta / maxValue * 100
        return (Int(hue.rounded()) % 360, Int(saturation.rounded()))
    }

    // MARK: - Vídeo (fase siguiente, sin fingir)

    public func videoURL(for deviceID: String) async throws -> URL? {
        throw TapoError.videoPendiente(
            "directo por relay y Tapo Care HLS quedan para la fase siguiente"
        )
    }

    public func tapoCareHLSURL(for deviceID: String) async throws -> URL {
        throw TapoError.videoPendiente("Tapo Care HLS aún no implementado")
    }

    public func relayLiveURL(for deviceID: String) async throws -> URL {
        throw TapoError.videoPendiente("directo por relay aún no implementado")
    }

    // MARK: - Passthrough y métodos de nube

    /// Envía un comando interno al dispositivo por su appServerUrl y devuelve
    /// el resultado interno ya desempaquetado. Doble nivel de error: el de
    /// la nube y el del propio dispositivo.
    private func passthrough(
        record: TapoDeviceRecord,
        inner: [String: JSONValue]
    ) async throws -> [String: JSONValue] {
        guard let appServerURL = record.appServerURL else {
            throw TapoError.accionNoDisponible(
                "el listado no trajo servidor regional para este dispositivo"
            )
        }
        guard Self.isTrustedTPLinkURL(appServerURL) else {
            throw TapoError.urlNoConfiable(appServerURL.absoluteString)
        }
        // La nube que conoce el dispositivo; si está en ambas, la suya.
        let cloud = record.clouds.contains(.tapo) && record.isSmart
            ? TapoCloud.tapo
            : (record.clouds.first ?? .kasa)
        let innerData = try JSONSerialization.data(
            withJSONObject: Self.foundationObject(from: .object(inner)),
            options: [.sortedKeys]
        )
        let requestData = String(decoding: innerData, as: UTF8.self)
        let result = try await cloudMethod(
            cloud: cloud,
            baseURL: appServerURL,
            method: "passthrough",
            params: [
                "deviceId": .string(record.parentID ?? record.id),
                "requestData": .string(requestData),
            ]
        )
        guard let responseText = result["responseData"]?.stringValue,
              let responseData = responseText.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: responseData),
              let object = Self.jsonValue(from: parsed),
              case .object(let innerResult) = object
        else {
            throw TapoError.respuestaInvalida
        }
        return try unwrapInner(innerResult, isSmart: record.isSmart)
    }

    /// Código de error declarado: ausente es `nil`; presente debe
    /// ser un entero exacto. Un texto, un fraccionario o un número
    /// enorme no es éxito (antes el texto caía a 0, el fraccionario
    /// se truncaba a 0 y el enorme tumbaba la app en `Int(...)`):
    /// es una respuesta ilegible.
    private static func codigoErrorDeclarado(
        _ value: JSONValue?
    ) throws -> Int? {
        guard let value else { return nil }
        guard let numero = value.numberValue,
              let codigo = Int(exactly: numero)
        else { throw TapoError.respuestaInvalida }
        return codigo
    }

    /// Desempaqueta el resultado interno y convierte su error, si lo hay.
    private func unwrapInner(
        _ inner: [String: JSONValue],
        isSmart: Bool
    ) throws -> [String: JSONValue] {
        if isSmart {
            if let code = try Self.codigoErrorDeclarado(
                inner["error_code"]), code != 0 {
                throw TapoError.dispositivo(
                    codigo: code,
                    mensaje: inner["msg"]?.stringValue
                )
            }
            if case .object(let result) = inner["result"] ?? .null {
                return result
            }
            return inner
        }
        // IOT: {"system":{"get_sysinfo":{...,"err_code":0}}}
        for (_, value) in inner {
            guard case .object(let module) = value else { continue }
            for (_, commandValue) in module {
                guard case .object(let command) = commandValue else { continue }
                if let code = try Self.codigoErrorDeclarado(
                    command["err_code"]), code != 0 {
                    throw TapoError.dispositivo(
                        codigo: code,
                        mensaje: command["err_msg"]?.stringValue
                    )
                }
                return command
            }
        }
        return inner
    }

    /// Método clásico de nube sobre la raíz: {method, params} con token.
    private func cloudMethod(
        cloud: TapoCloud,
        baseURL: URL? = nil,
        method: String,
        params: [String: JSONValue]
    ) async throws -> [String: JSONValue] {
        try await signedRequest(
            cloud: cloud,
            baseURL: baseURL,
            path: "",
            body: [
                "method": .string(method),
                "params": .object(params),
            ],
            useToken: true
        )
    }

    // MARK: - Petición firmada v2

    /// Petición firmada con presupuesto, backoff y renovación única ante
    /// token caducado. Los errores conocidos no entran en bucle.
    private func signedRequest(
        cloud: TapoCloud,
        baseURL: URL? = nil,
        path: String,
        body: [String: JSONValue],
        useToken: Bool,
        isRetryAfterRefresh: Bool = false
    ) async throws -> [String: JSONValue] {
        guard let identity = identities[cloud] else {
            throw TapoError.faltaConexion
        }
        try await respectBudget()
        let base = baseURL
            ?? sessions[cloud]?.regionalBaseURL
            ?? regionalBaseURLs[cloud]
            ?? identity.baseURL
        guard Self.isTrustedTPLinkURL(base) else {
            throw TapoError.urlNoConfiable(base.absoluteString)
        }
        var components = URLComponents(
            url: base.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )
        var query: [URLQueryItem] = identity.queryIdentity
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        query.append(URLQueryItem(name: "termID", value: terminalUUID))
        if useToken {
            guard let token = sessions[cloud]?.token, !token.isEmpty else {
                throw TapoError.faltaConexion
            }
            query.append(URLQueryItem(name: "token", value: token))
        }
        components?.queryItems = query
        guard let url = components?.url else {
            throw TapoError.respuestaInvalida
        }
        let bodyData = try JSONSerialization.data(
            withJSONObject: Self.foundationObject(from: .object(body)),
            options: [.sortedKeys]
        )
        let headers = Self.signedHeaders(
            identity: identity,
            path: "/" + path,
            body: bodyData,
            nonce: nonceProvider()
        )
        lastRequestAt = clock.now()
        let response = try await transport.send(
            method: "POST",
            url: url,
            headers: headers,
            body: bodyData
        )
        if response.statusCode == 429 {
            let seconds = Self.blockSeconds(from: response) ?? 900
            registerBlock(seconds: seconds)
            throw TapoError.bloqueado(segundos: seconds)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw TapoError.http(response.statusCode)
        }
        guard let parsed = try? JSONSerialization.jsonObject(with: response.body),
              let value = Self.jsonValue(from: parsed),
              case .object(let envelope) = value
        else {
            throw TapoError.respuestaInvalida
        }
        // Sin código entero declarado no hay éxito que dar por
        // hecho: un sobre ilegible no confirma la acción.
        guard let errorCode = try Self.codigoErrorDeclarado(
            envelope["error_code"])
        else { throw TapoError.respuestaInvalida }
        var result: [String: JSONValue] = [:]
        if case .object(let resultObject) = envelope["result"] ?? .null {
            result = resultObject
        }
        if errorCode == 0 {
            consecutiveBlocks = 0
            return result
        }
        let message = envelope["msg"]?.stringValue
            ?? result["msg"]?.stringValue
        switch errorCode {
        case -20677:
            // MFA: guardar el proceso para completeMFA y comunicar estado.
            if let processID = result["MFAProcessId"]?.stringValue
                ?? result["mfaProcessId"]?.stringValue {
                pendingMFA[cloud] = processID
            }
            throw TapoError.nube(codigo: errorCode, mensaje: message)
        case -20651 where useToken && !isRetryAfterRefresh:
            // Token caducado: renovar una vez y reintentar una vez.
            _ = try await refreshSession(cloud: cloud)
            return try await signedRequest(
                cloud: cloud,
                baseURL: baseURL,
                path: path,
                body: body,
                useToken: useToken,
                isRetryAfterRefresh: true
            )
        case -20655, -20675:
            // Sesión o código rechazados: no insistir en bucle.
            if useToken {
                sessions[cloud] = nil
                throw TapoError.sesionCaducada(cloud: cloud)
            }
            throw TapoError.codigoMFARechazado
        case -20004:
            let seconds = Self.blockSeconds(fromMessage: message)
                ?? min(900 * (consecutiveBlocks + 1), 3600)
            registerBlock(seconds: seconds)
            throw TapoError.bloqueado(segundos: seconds)
        case -20601, -20602, -20603:
            throw TapoError.credencialesRechazadas
        default:
            throw TapoError.nube(codigo: errorCode, mensaje: message)
        }
    }

    /// Firma v2: Content-MD5 y X-Authorization HMAC-SHA1.
    static func signedHeaders(
        identity: TapoAppIdentity,
        path: String,
        body: Data,
        nonce: String
    ) -> [String: String] {
        let contentMD5 = Data(Insecure.MD5.hash(data: body)).base64EncodedString()
        let signatureText = "\(contentMD5)\n9999999999\n\(nonce)\n\(path)"
        let key = SymmetricKey(data: Data(identity.secretKey.utf8))
        let mac = HMAC<Insecure.SHA1>.authenticationCode(
            for: Data(signatureText.utf8),
            using: key
        )
        let signature = mac.map { String(format: "%02x", $0) }.joined()
        return [
            "Content-Type": "application/json",
            "Content-MD5": contentMD5,
            "X-Authorization":
                "Timestamp=9999999999, Nonce=\(nonce), AccessKey=\(identity.accessKey), Signature=\(signature)",
        ]
    }

    /// Presupuesto de peticiones: pausa mínima y respeto al bloqueo.
    private func respectBudget() async throws {
        if let blockedUntil, clock.now() < blockedUntil {
            throw TapoError.bloqueado(
                segundos: Int(blockedUntil.timeIntervalSince(clock.now()).rounded())
            )
        }
        if let lastRequestAt {
            let elapsed = clock.now().timeIntervalSince(lastRequestAt)
            if elapsed < minimumRequestInterval {
                await clock.sleep(seconds: minimumRequestInterval - elapsed)
            }
        }
    }

    private func registerBlock(seconds: Int) {
        consecutiveBlocks += 1
        blockedUntil = clock.now().addingTimeInterval(TimeInterval(seconds))
    }

    private static func blockSeconds(from response: TapoHTTPResponse) -> Int? {
        for (name, value) in response.headers
        where name.lowercased() == "retry-after" {
            return Int(value)
        }
        return nil
    }

    private static func blockSeconds(fromMessage message: String?) -> Int? {
        guard let message else { return nil }
        let digits = message.split { !$0.isNumber }
        for part in digits {
            if let seconds = Int(part), seconds > 0 {
                return seconds
            }
        }
        return nil
    }

    /// Solo HTTPS y dominios TP-Link: antes de enviar token a una URL
    /// recibida de la nube se comprueba a dónde va.
    static func isTrustedTPLinkURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else { return false }
        let suffixes = [
            "tplinkcloud.com",
            "tp-link.com",
            "tapo.com",
            "tplink.com",
        ]
        return suffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // MARK: - Conversión JSON

    static func foundationObject(from value: JSONValue) -> Any {
        switch value {
        case .null: return NSNull()
        case .bool(let bool): return bool
        case .number(let number):
            if number == number.rounded(), abs(number) < 9_007_199_254_740_992 {
                return Int(number)
            }
            return number
        case .string(let text): return text
        case .array(let array): return array.map { foundationObject(from: $0) }
        case .object(let object):
            return object.mapValues { foundationObject(from: $0) }
        }
    }

    static func jsonValue(from object: Any) -> JSONValue? {
        switch object {
        case is NSNull:
            return .null
        case let number as NSNumber:
            // JSONSerialization entrega NSNumber; el booleano se distingue
            // por su tipo CoreFoundation para no convertir 1 en true.
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(number.doubleValue)
        case let text as String:
            return .string(text)
        case let array as [Any]:
            var values: [JSONValue] = []
            for item in array {
                guard let value = jsonValue(from: item) else { return nil }
                values.append(value)
            }
            return .array(values)
        case let dictionary as [String: Any]:
            var values: [String: JSONValue] = [:]
            for (key, item) in dictionary {
                guard let value = jsonValue(from: item) else { return nil }
                values[key] = value
            }
            return .object(values)
        default:
            return nil
        }
    }
}

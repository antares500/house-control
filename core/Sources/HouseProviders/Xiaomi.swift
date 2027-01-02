import Foundation
import CryptoKit

// Xiaomi Mi Home en la nube, sin vías locales.
//
// Todo ocurre dentro de las aplicaciones hablando HTTPS con la cuenta Xiaomi:
// sesión con usuario y contraseña en la propia aplicación (QR solo como
// alternativa en Mac), sesiones simultáneas por región de una misma cuenta
// (p. ej. Singapur, China y Europa a la vez, cada una con su token guardado),
// listado completo por región y catálogo MIoT-Spec en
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
    /// Intentos máximos de sondeo interno al confirmar el QR.
    public var qrPollAttempts: Int
    /// Espera entre sondeos de confirmación del QR, en segundos.
    public var qrPollInterval: TimeInterval
    /// Espera base del backoff por región tras un bloqueo, en segundos.
    public var backoffBase: TimeInterval

    public init(
        identity: XiaomiClientIdentity = XiaomiClientIdentity(),
        regions: [XiaomiRegion] = [.europa],
        searchAllRegions: Bool = false,
        accountBaseURL: URL = URL(string: "https://account.xiaomi.com")!,
        specBaseURL: URL = URL(string: "https://miot-spec.org/miot-spec-v2")!,
        pollingInterval: TimeInterval = 30,
        hourlyRequestBudget: Int = 600,
        qrPollAttempts: Int = 30,
        qrPollInterval: TimeInterval = 2,
        backoffBase: TimeInterval = 1
    ) {
        self.identity = identity
        self.regions = regions
        self.searchAllRegions = searchAllRegions
        self.accountBaseURL = accountBaseURL
        self.specBaseURL = specBaseURL
        self.pollingInterval = pollingInterval
        self.hourlyRequestBudget = hourlyRequestBudget
        self.qrPollAttempts = qrPollAttempts
        self.qrPollInterval = qrPollInterval
        self.backoffBase = backoffBase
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
    /// Región en espera por bloqueo; las demás regiones siguen funcionando.
    case regionEnEspera(region: XiaomiRegion, segundos: Int)
    case api(codigo: Int, mensaje: String)
    case respuestaInvalida(String)
}

extension XiaomiError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .necesitaLogin:
            return "Conecta tu cuenta Xiaomi con tu usuario y contraseña."
        case .necesitaCaptcha:
            return "Xiaomi pide resolver un captcha para entrar con contraseña."
        case .necesitaCodigo:
            return "Xiaomi envió un código de verificación a tu cuenta."
        case .sesionCaducada:
            return "La sesión Xiaomi caducó; vuelve a conectar con tu usuario y contraseña."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en este dispositivo Xiaomi: \(detalle)."
        case .fueraDeRango(let detalle):
            return "Valor fuera del rango que declara el dispositivo: \(detalle)."
        case .videoPendienteP2P:
            return "El vídeo en directo de Xiaomi usa P2P cifrado y aún está pendiente; sí puedes usar los controles de la cámara."
        case .presupuestoAgotado:
            return "Se alcanzó el presupuesto de peticiones a Xiaomi por ahora; se reanudará solo."
        case .regionEnEspera(let region, let segundos):
            return "La región \(region.rawValue) de Xiaomi está en espera \(textoCantidadSegundos(segundos)) por un bloqueo; las demás regiones siguen funcionando."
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

/// Opción de un modo enumerado MIoT tal como la declara la
/// especificación del modelo: el valor que hay que escribir en la nube
/// (normalmente numérico) y su descripción para enseñarla. Guardar solo
/// la descripción hacía que el selector no casara con el valor actual
/// y que al elegir se escribiera texto donde MIoT espera el valor.
struct OpcionEnumeradaMIoT: Equatable, Sendable {
    var valor: JSONValue
    var descripcion: String?
    /// Texto que ve la interfaz en el selector genérico: la descripción
    /// si es única en la lista, y desambiguada con el valor entre
    /// paréntesis si otra opción comparte descripción o no hay
    /// descripción. La etiqueta nunca se escribe en la nube: al elegir
    /// se resuelve contra esta lista y se escribe `valor`.
    var etiqueta: String
}

/// Propiedad MIoT declarada por la especificación del modelo.
struct XiaomiProperty: Equatable, Sendable {
    var siid: Int
    var piid: Int
    /// Nombre corto del servicio MIoT que declara la propiedad
    /// (p. ej. `magnet-sensor`): el mismo nombre de propiedad puede
    /// significar otra cosa en otro servicio (`contact-state` de una
    /// aspiradora no es una puerta), así que la semántica se decide
    /// por servicio y propiedad, nunca solo por propiedad.
    var servicio: String = ""
    var name: String
    var format: String
    var readable: Bool
    var writable: Bool
    /// La especificación declara `notify`: el dispositivo reporta
    /// cambios a la nube, que es lo que puede alimentar un historial.
    var notifiable: Bool = false
    /// Fecha de la última lectura si `prop/get` la devuelve
    /// (`updateTime`); sin ella no se inventa ninguna.
    var updatedAt: Date?
    var unit: String?
    var minValue: Double?
    var maxValue: Double?
    var valueList: [OpcionEnumeradaMIoT] = []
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

    /// Clave única en House Control: el mismo did puede existir en varias
    /// regiones y son dispositivos distintos a efectos de control.
    var key: String { "\(region.rawValue)|\(did)" }
}

public actor XiaomiProvider: DeviceProvider {
    public let providerID: ProviderID = .xiaomi

    private let configuration: XiaomiConfiguration
    private let transport: XiaomiHTTPTransport
    private let clock: XiaomiClock
    private let onSessionUpdated: @Sendable (XiaomiSession?) -> Void
    private let onSessionsUpdated: @Sendable ([XiaomiSession]) -> Void
    private let sleep: @Sendable (TimeInterval) async -> Void

    public private(set) var state: XiaomiConnectionState = .desconectado
    /// Estado por región: una región caducada o esperando código no tumba
    /// las demás regiones de la misma cuenta.
    public private(set) var regionStates: [XiaomiRegion: XiaomiConnectionState] = [:]
    /// Una sesión (token) por región, todas de la misma cuenta.
    private var sessions: [XiaomiRegion: XiaomiSession] = [:]
    private var regionBackoffUntil: [XiaomiRegion: Date] = [:]
    private var regionBackoffLevel: [XiaomiRegion: Int] = [:]
    private var devices: [String: XiaomiRawDevice] = [:]
    private var deviceOrder: [String] = []
    /// Especificaciones cacheadas por URN y por modelo.
    private var specCache: [String: XiaomiSpec] = [:]
    private var urnByModel: [String: String] = [:]
    private var requestTimestamps: [Date] = []
    private var lastRefreshAt: Date?
    /// URL de confirmación del QR en curso («lp» de la respuesta): la
    /// interfaz solo ve el QR a escanear, nunca esta URL con su token.
    private var urlConfirmacionQR: String?

    public init(
        configuration: XiaomiConfiguration = XiaomiConfiguration(),
        session: XiaomiSession? = nil,
        sessions: [XiaomiSession] = [],
        transport: XiaomiHTTPTransport = XiaomiURLSessionTransport(),
        clock: XiaomiClock = XiaomiSystemClock(),
        onSessionUpdated: @escaping @Sendable (XiaomiSession?) -> Void = { _ in },
        onSessionsUpdated: @escaping @Sendable ([XiaomiSession]) -> Void = { _ in },
        sleep: @escaping @Sendable (TimeInterval) async -> Void = { seconds in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.configuration = configuration
        self.transport = transport
        self.clock = clock
        self.onSessionUpdated = onSessionUpdated
        self.onSessionsUpdated = onSessionsUpdated
        self.sleep = sleep
        if let session {
            self.sessions[session.region] = session
        }
        for regional in sessions {
            self.sessions[regional.region] = regional
        }
        for (region, _) in self.sessions {
            regionStates[region] = .conectado
        }
        if !self.sessions.isEmpty { state = .conectado }
    }

    /// Regiones con sesión guardada ahora mismo.
    public var connectedRegions: [XiaomiRegion] {
        sessions.keys.sorted { $0.rawValue < $1.rawValue }
    }

    private var accountSession: XiaomiSession? {
        // Cualquier sesión de la cuenta sirve para pedir otra región.
        for region in configuration.regions {
            if let found = sessions[region] { return found }
        }
        return sessions.values.first
    }

    private func notifySessions(primary: XiaomiSession?) {
        onSessionUpdated(primary)
        onSessionsUpdated(
            sessions.values.sorted { $0.region.rawValue < $1.region.rawValue }
        )
    }

    private func refreshGlobalState() {
        state = sessions.isEmpty ? .necesitaLogin : .conectado
    }

    // MARK: - Sesión por QR y contraseña

    /// Reanuda la sesión guardada; sin sesión toca entrar con usuario
    /// y contraseña (o, en Mac, con el QR como alternativa).
    public func connect() async throws {
        guard !sessions.isEmpty else {
            state = .necesitaLogin
            throw XiaomiError.necesitaLogin
        }
        state = .conectado
    }

    /// Da de alta una región adicional con la misma cuenta, sin reintroducir
    /// contraseña si la sesión existente lo permite. Si Xiaomi pide código o
    /// captcha para esa región, queda en su estado regional y las demás
    /// regiones siguen conectadas.
    public func anadirRegion(_ region: XiaomiRegion) async throws {
        if sessions[region] != nil {
            regionStates[region] = .conectado
            return
        }
        guard let account = accountSession else {
            regionStates[region] = .necesitaLogin
            throw XiaomiError.necesitaLogin
        }
        var components = URLComponents(
            url: configuration.accountBaseURL
                .appendingPathComponent("pass/serviceLogin"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "sid", value: configuration.identity.serviceID),
            URLQueryItem(name: "region", value: region.rawValue),
        ]
        guard let url = components?.url else {
            throw XiaomiError.respuestaInvalida("URL regional no válida")
        }
        var request = request(url: url)
        request.setValue(
            "userId=\(account.userID); serviceToken=\(account.serviceToken)",
            forHTTPHeaderField: "Cookie"
        )
        let json = try await sendJSON(request)
        if json["captchaUrl"] != nil || json["code"]?.numberValue == 87001 {
            regionStates[region] = .necesitaCaptcha
            throw XiaomiError.necesitaCaptcha
        }
        if json["notificationUrl"] != nil || json["code"]?.numberValue == 70016 {
            regionStates[region] = .necesitaCodigo
            throw XiaomiError.necesitaCodigo
        }
        // Si la respuesta no trae token regional nuevo pero confirma la
        // cuenta, se guarda una sesión para la región con el token obtenido.
        if json["serviceToken"]?.stringValue == nil,
           json["userId"] != nil || json["code"]?.numberValue == 0 {
            var regional = account
            regional.region = region
            sessions[region] = regional
            regionStates[region] = .conectado
            refreshGlobalState()
            notifySessions(primary: regional)
            return
        }
        try adoptSession(from: json, regionHint: region)
    }

    /// Alternativa secundaria: empieza el login por QR y devuelve la URL
    /// a mostrar para escanear con Mi Home desde otro dispositivo. En el
    /// mismo móvil no sirve: ahí la vía es usuario y contraseña.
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
        urlConfirmacionQR = json["lp"]?.stringValue
            ?? json["pollUrl"]?.stringValue
        state = .esperandoQR(url: qr)
        return qr
    }

    /// Completa el login por QR empezado con `beginQRLogin()`, usando la
    /// URL de confirmación guardada de esa misma respuesta. Sin ella no se
    /// finge: toca pedir un QR nuevo.
    public func completarLoginQR(region: XiaomiRegion? = nil) async throws {
        guard let urlConfirmacionQR else {
            throw XiaomiError.respuestaInvalida(
                "login QR sin URL de confirmación; pide un código nuevo")
        }
        try await completeQRLogin(pollURL: urlConfirmacionQR, region: region)
        self.urlConfirmacionQR = nil
    }

    /// Completa el login cuando Mi Home confirma el QR. La respuesta trae la
    /// sesión; se persiste vía callback y nunca se guarda contraseña alguna.
    public func completeQRLogin(
        pollURL: String,
        region: XiaomiRegion? = nil
    ) async throws {
        guard let url = URL(string: pollURL) else {
            throw XiaomiError.respuestaInvalida("URL de confirmación QR no válida")
        }
        // Sondeo interno acotado: la interfaz no tiene que llamar en bucle.
        let attempts = max(1, configuration.qrPollAttempts)
        for attempt in 0..<attempts {
            let json = try await sendJSON(request(url: url))
            if json["serviceToken"]?.stringValue != nil {
                try adoptSession(from: json, regionHint: region)
                return
            }
            if attempt + 1 < attempts {
                await sleep(configuration.qrPollInterval)
            }
        }
        state = .esperandoQR(url: pollURL)
        throw XiaomiError.necesitaLogin
    }

    /// Vía principal: usuario y contraseña de la cuenta Xiaomi en la
    /// propia aplicación. Nunca reintenta en bucle: captcha y código se
    /// comunican como estados para que la interfaz los pida una vez, solo
    /// si Xiaomi los exige en este flujo.
    public func login(
        username: String,
        password: String,
        captcha: String? = nil,
        code: String? = nil,
        region: XiaomiRegion? = nil
    ) async throws {
        // Paso 1, imprescindible: sin pedir antes la página de login,
        // Xiaomi rechaza el POST con «sid inválido» aunque el sid sea
        // xiaomiio. La respuesta trae _sign, qs y callback firmados
        // para este intento, y hay que devolverlos tal cual.
        let deviceID = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let cookieLogin = "deviceId=\(deviceID); sdkVersion=3.9"
        var previos = URLComponents(
            url: configuration.accountBaseURL
                .appendingPathComponent("pass/serviceLogin"),
            resolvingAgainstBaseURL: false
        )
        previos?.queryItems = [
            URLQueryItem(name: "sid", value: configuration.identity.serviceID),
            URLQueryItem(name: "_json", value: "true"),
        ]
        guard let urlPrevia = previos?.url else {
            throw XiaomiError.respuestaInvalida("URL de login no válida")
        }
        var peticionPrevia = request(url: urlPrevia)
        peticionPrevia.setValue(cookieLogin, forHTTPHeaderField: "Cookie")
        let pagina = try await sendJSON(peticionPrevia)
        var components = URLComponents(
            url: configuration.accountBaseURL.appendingPathComponent("pass/serviceLoginAuth2"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "sid", value: configuration.identity.serviceID)]
        guard let url = components?.url else {
            throw XiaomiError.respuestaInvalida("URL de login no válida")
        }
        var request = request(url: url)
        request.setValue(cookieLogin, forHTTPHeaderField: "Cookie")
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // La contraseña viaja como MD5 en mayúsculas sobre TLS, nunca en claro,
        // y no se conserva tras el login.
        let digest = Insecure.MD5.hash(data: Data(password.utf8))
        let hash = digest.map { String(format: "%02X", $0) }.joined()
        var fields = [
            "user=\(Self.formEncode(Self.normalizarUsuario(username)))",
            "hash=\(hash)",
            "_json=true",
            "sid=\(Self.formEncode(configuration.identity.serviceID))",
        ]
        if let callback = pagina["callback"]?.stringValue {
            fields.append("callback=\(Self.formEncode(callback))")
        }
        if let sign = pagina["_sign"]?.stringValue {
            fields.append("_sign=\(Self.formEncode(sign))")
        }
        if let qs = pagina["qs"]?.stringValue {
            fields.append("qs=\(Self.formEncode(qs))")
        }
        if let captcha { fields.append("captCode=\(Self.formEncode(captcha))") }
        if let code { fields.append("ticket=\(Self.formEncode(code))") }
        request.httpBody = Data(fields.joined(separator: "&").utf8)
        let json = try await sendJSON(request)
        if json["captchaUrl"] != nil || json["code"]?.numberValue == 87001 {
            if let region { regionStates[region] = .necesitaCaptcha }
            if sessions.isEmpty { state = .necesitaCaptcha }
            throw XiaomiError.necesitaCaptcha
        }
        if json["notificationUrl"] != nil || json["code"]?.numberValue == 70016 {
            if let region { regionStates[region] = .necesitaCodigo }
            if sessions.isEmpty { state = .necesitaCodigo }
            throw XiaomiError.necesitaCodigo
        }
        // La respuesta real de serviceLoginAuth2 no trae serviceToken en
        // el JSON: trae ssecurity, userId y una `location` que, al
        // visitarla, deja el serviceToken en una cookie. Sin seguirla, el
        // login «sin sesión completa» era el fallo de siempre.
        if json["serviceToken"]?.stringValue == nil,
           let location = json["location"]?.stringValue,
           let urlLocation = URL(string: location) {
            var peticion = URLRequest(url: urlLocation)
            if let passToken = json["passToken"]?.stringValue {
                peticion.setValue(
                    "passToken=\(passToken); userId=\(json["userId"]?.stringValue ?? "")",
                    forHTTPHeaderField: "Cookie")
            }
            let (_, http) = try await transport.send(peticion)
            if let token = Self.serviceToken(de: http) {
                var completo = json
                completo["serviceToken"] = .string(token)
                try adoptSession(from: completo, regionHint: region)
                return
            }
        }
        if let codigo = json["code"]?.numberValue, codigo != 0,
           json["serviceToken"]?.stringValue == nil {
            let detalle = json["desc"]?.stringValue
                ?? json["description"]?.stringValue ?? "código \(Int(codigo))"
            throw XiaomiError.respuestaInvalida(
                "Xiaomi no aceptó el inicio (\(detalle)). Comprueba la "
                + "región de tu cuenta Mi Home —en España, Europa— y que "
                + "el teléfono lleve prefijo +34, y reinténtalo")
        }
        try adoptSession(from: json, regionHint: region)
    }

    /// Teléfono español sin prefijo → +34; el resto, tal cual sin espacios.
    public static func normalizarUsuario(_ usuario: String) -> String {
        let limpio = usuario.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: " ", with: "")
        if limpio.hasPrefix("0034") { return "+34" + limpio.dropFirst(4) }
        if limpio.count == 9, limpio.allSatisfy(\.isNumber),
           let primero = limpio.first, "6789".contains(primero) {
            return "+34" + limpio
        }
        return limpio
    }

    /// El serviceToken que la `location` del login deja en Set-Cookie.
    static func serviceToken(de http: HTTPURLResponse) -> String? {
        let cabeceras = http.allHeaderFields
        let crudo = (cabeceras["Set-Cookie"] as? String)
            ?? (cabeceras["set-cookie"] as? String) ?? ""
        for parte in crudo.split(separator: ";") {
            let trozo = parte.trimmingCharacters(in: .whitespaces)
            if trozo.hasPrefix("serviceToken=") {
                let valor = String(trozo.dropFirst("serviceToken=".count))
                if !valor.isEmpty { return valor }
            }
        }
        return nil
    }

    private func adoptSession(
        from json: [String: JSONValue],
        regionHint: XiaomiRegion? = nil
    ) throws {
        guard let userID = json["userId"]?.stringValue
                ?? json["userId"]?.numberValue.map({ String(Int($0)) }),
              let token = json["serviceToken"]?.stringValue,
              let ssecurity = json["ssecurity"]?.stringValue else {
            if sessions.isEmpty { state = .necesitaLogin }
            throw XiaomiError.respuestaInvalida("login sin sesión completa")
        }
        let region = regionHint
            ?? json["region"]?.stringValue.flatMap(XiaomiRegion.init(rawValue:))
            ?? configuration.regions.first ?? .europa
        let newSession = XiaomiSession(
            userID: userID, serviceToken: token, ssecurity: ssecurity, region: region
        )
        // Solo se sustituye la sesión de esta región; las demás quedan.
        sessions[region] = newSession
        regionStates[region] = .conectado
        regionBackoffUntil[region] = nil
        regionBackoffLevel[region] = 0
        state = .conectado
        notifySessions(primary: newSession)
    }

    public func disconnect() async {
        sessions = [:]
        regionStates = [:]
        state = .desconectado
        notifySessions(primary: nil)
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
        var firstError: Error?
        var anyRegionOK = false
        for region in regions {
            do {
                if sessions[region] == nil {
                    // Alta de la región con la misma cuenta, sin contraseña.
                    try await anadirRegion(region)
                }
                let list = try await deviceList(region: region)
                anyRegionOK = true
                regionStates[region] = .conectado
                for device in list where found[device.key] == nil {
                    found[device.key] = device
                    order.append(device.key)
                }
            } catch {
                // Una región caída o esperando código no tumba las demás.
                if regionStates[region] == nil
                    || regionStates[region] == .conectado {
                    regionStates[region] = .necesitaLogin
                }
                if firstError == nil { firstError = error }
            }
        }
        if !anyRegionOK, let firstError {
            throw firstError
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
            body: ["getVirtualModel": .bool(true), "getHuamiDevices": .number(1)],
            isWrite: false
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
                    servicio: service["type"]?.stringValue
                        .map(Self.shortName) ?? "",
                    name: property["type"]?.stringValue.map(Self.shortName)
                        ?? property["name"]?.stringValue ?? "propiedad",
                    format: property["format"]?.stringValue ?? "string",
                    readable: access.contains("read"),
                    writable: access.contains("write"),
                    notifiable: access.contains("notify"),
                    unit: property["unit"]?.stringValue,
                    minValue: range?["min"]?.numberValue,
                    maxValue: range?["max"]?.numberValue,
                    valueList: Self.opcionesEnumeradas(
                        de: array(property["value-list"]) ?? []
                    )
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

    /// Opciones enumeradas de la `value-list` de una propiedad,
    /// conservando valor y descripción de cada entrada declarada.
    /// Una entrada sin valor escalar no es escribible y se descarta
    /// (si no queda ninguna, la propiedad entra por su formato, sin
    /// fingir un selector); las repetidas exactas se quedan en una.
    /// Pura para poder probarla sin cuenta ni red.
    static func opcionesEnumeradas(
        de lista: [JSONValue]
    ) -> [OpcionEnumeradaMIoT] {
        var opciones: [OpcionEnumeradaMIoT] = []
        for entrada in lista {
            guard let objeto = entrada.objectValue,
                  let valor = objeto["value"] else { continue }
            switch valor {
            case .number, .string, .bool:
                break
            case .null, .array, .object:
                continue
            }
            let descripcionCruda = objeto["description"]?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let descripcion = (descripcionCruda?.isEmpty ?? true)
                ? nil : descripcionCruda
            if opciones.contains(where: {
                $0.valor == valor && $0.descripcion == descripcion
            }) { continue }
            opciones.append(OpcionEnumeradaMIoT(
                valor: valor, descripcion: descripcion, etiqueta: ""
            ))
        }
        // Etiquetas únicas para el selector: descripción a secas si es
        // única; si se repite o falta, se añade el valor declarado.
        let descripciones = opciones.compactMap(\.descripcion)
        var usadas: Set<String> = []
        for indice in opciones.indices {
            let opcion = opciones[indice]
            var etiqueta: String
            if let descripcion = opcion.descripcion,
               descripciones.filter({ $0 == descripcion }).count == 1 {
                etiqueta = descripcion
            } else if let descripcion = opcion.descripcion {
                etiqueta = "\(descripcion) (\(textoValorEnumerado(opcion.valor)))"
            } else {
                etiqueta = textoValorEnumerado(opcion.valor)
            }
            while usadas.contains(etiqueta) {
                etiqueta += " (\(textoValorEnumerado(opcion.valor)))"
            }
            usadas.insert(etiqueta)
            opciones[indice].etiqueta = etiqueta
        }
        return opciones
    }

    /// Texto de un valor enumerado declarado: entero sin decimales
    /// cuando lo es, sin truncar un valor con decimales.
    static func textoValorEnumerado(_ valor: JSONValue) -> String {
        switch valor {
        case .number(let numero):
            if numero == numero.rounded(),
               abs(numero) < 9_007_199_254_740_992 {
                return String(Int64(numero))
            }
            return String(numero)
        case .string(let texto):
            return texto
        case .bool(let activo):
            return activo ? "sí" : "no"
        case .null, .array, .object:
            return "sin declarar"
        }
    }

    /// Si dos valores enumerados son el mismo aunque la nube devuelva
    /// el actual con otro tipo escalar que el declarado (p. ej. el
    /// número como texto, o un booleano para un 0/1). Solo sirve para
    /// reconocer el valor actual y validar: al escribir se envía
    /// siempre el valor tal como lo declara la especificación.
    static func coincideValorEnumerado(
        _ declarado: JSONValue, _ actual: JSONValue
    ) -> Bool {
        if declarado == actual { return true }
        switch (declarado, actual) {
        case (.number(let numero), .string(let texto)),
             (.string(let texto), .number(let numero)):
            return Double(
                texto.trimmingCharacters(in: .whitespaces)
            ) == numero
        case (.bool(let activo), .number(let numero)),
             (.number(let numero), .bool(let activo)):
            return (activo ? 1.0 : 0.0) == numero
        case (.bool(let activo), .string(let texto)),
             (.string(let texto), .bool(let activo)):
            return texto.lowercased() == (activo ? "true" : "false")
        default:
            return false
        }
    }

    /// Valor declarado que corresponde a la etiqueta elegida en el
    /// selector. Acepta también la descripción a secas o el valor en
    /// texto cuando son inequívocos en la lista (estados guardados de
    /// antes de este arreglo); si no casa con ninguna opción
    /// declarada, o casa con varias, devuelve `nil` y no se escribe
    /// nada: nunca se manda la etiqueta como si fuera el valor.
    static func valorEnumerado(
        en propiedad: XiaomiProperty, etiqueta: String
    ) -> JSONValue? {
        let opciones = propiedad.valueList
        if let opcion = opciones.first(where: { $0.etiqueta == etiqueta }) {
            return opcion.valor
        }
        let porDescripcion = opciones.filter { $0.descripcion == etiqueta }
        if porDescripcion.count == 1 { return porDescripcion[0].valor }
        let porValor = opciones.filter {
            textoValorEnumerado($0.valor) == etiqueta
        }
        if porValor.count == 1 { return porValor[0].valor }
        return nil
    }

    /// Palabras de una descripción declarada, en minúsculas.
    static func palabrasDescripcion(_ descripcion: String?) -> [String] {
        (descripcion ?? "").lowercased()
            .split { !$0.isLetter }
            .map(String.init)
    }

    /// Si la descripción declarada de una opción de `night-shot`
    /// es la de apagado. Solo palabras enteras conocidas: una
    /// descripción en otro idioma no se adivina.
    static func descripcionNocturnaApagada(
        _ descripcion: String?
    ) -> Bool {
        let palabras = palabrasDescripcion(descripcion)
        return palabras.contains("off")
            || palabras.contains("apagado")
            || palabras.contains("apagada")
            || palabras.contains("desactivado")
            || palabras.contains("desactivada")
    }

    /// La visión nocturna solo se interpreta como interruptor si
    /// la especificación declara su lista de valores con una
    /// opción de apagado identificable y otra descrita distinta;
    /// si no, entra genérica con las opciones declaradas.
    static func nocturnaIdentificable(
        _ property: XiaomiProperty
    ) -> Bool {
        property.name == "night-shot"
            && property.valueList.contains {
                descripcionNocturnaApagada($0.descripcion)
            }
            && property.valueList.contains {
                $0.descripcion != nil
                    && !descripcionNocturnaApagada($0.descripcion)
            }
    }

    /// Estado del interruptor de visión nocturna según la opción
    /// declarada que casa con el valor actual: apagado solo si su
    /// descripción lo dice; cualquier otro modo descrito
    /// (encendido, auto, color…) es encendido. Valor sin opción
    /// declarada o sin descripción: sin dato, no un estado fingido.
    static func estadoNocturna(
        _ property: XiaomiProperty
    ) -> Bool? {
        guard nocturnaIdentificable(property),
              let valor = property.value,
              let opcion = property.valueList.first(where: {
                  coincideValorEnumerado($0.valor, valor)
              }), opcion.descripcion != nil else { return nil }
        return !descripcionNocturnaApagada(opcion.descripcion)
    }

    /// Valor declarado que se escribe al apagar o encender la
    /// visión nocturna: el de la opción descrita como apagado, y
    /// al encender el de «auto» si consta, si no el de
    /// «encendido» y si no la primera opción descrita que no sea
    /// apagado. Sin lista identificable, `nil`: no se escribe.
    static func valorNocturna(
        en property: XiaomiProperty, encendida: Bool
    ) -> JSONValue? {
        guard nocturnaIdentificable(property) else { return nil }
        if !encendida {
            return property.valueList.first {
                descripcionNocturnaApagada($0.descripcion)
            }?.valor
        }
        let candidatas = property.valueList.filter {
            $0.descripcion != nil
                && !descripcionNocturnaApagada($0.descripcion)
        }
        func conPalabra(_ palabras: [String]) -> JSONValue? {
            candidatas.first {
                !Set(palabrasDescripcion($0.descripcion))
                    .isDisjoint(with: palabras)
            }?.valor
        }
        return conPalabra(["auto", "automatico", "automático",
                           "intelligent", "inteligente"])
            ?? conPalabra(["on", "encendido", "encendida"])
            ?? candidatas.first?.valor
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
        // Redescubrimiento espaciado: si no hay dispositivos o el último
        // refresco es viejo, se vuelve a listar para recoger altas y bajas.
        let stale = lastRefreshAt.map {
            clock.now().timeIntervalSince($0) > configuration.pollingInterval * 10
        } ?? false
        if devices.isEmpty || (deviceIDs.isEmpty && stale) {
            // discoverDevices llama a refresh con ids concretos: sin bucle.
            return try await discoverDevices()
        }
        let ids = deviceIDs.isEmpty ? deviceOrder : deviceIDs.map(resolveKey)
        // Una petición por dispositivo gastaba el presupuesto de
        // 600/hora en cuanto la cuenta crece: cada parámetro ya
        // lleva su `did`, así que se agrupa por región y se trocea
        // en lotes de 50 parámetros, el tamaño que ya usa Aqara
        // para sus valores en lote. No consta que 50 sea un límite
        // de la API de Xiaomi; es un tamaño prudente ya probado en
        // el proyecto, a confirmar con cuenta real.
        struct Lectura {
            var did: String
            var siid: Int
            var piid: Int
        }
        var lecturasPorRegion: [XiaomiRegion: [Lectura]] = [:]
        var ordenRegiones: [XiaomiRegion] = []
        for id in ids {
            guard var device = devices[id], var spec = device.spec else { continue }
            let readable = spec.properties.filter(\.readable)
            guard !readable.isEmpty else { continue }
            // Sin respuesta no hay actual: lo legible queda «sin
            // dato» hasta que esta lectura lo confirme, igual que
            // en Aqara. Enseñar el valor anterior como actual tras
            // un refresco parcial o fallido sería un dato falso;
            // la fecha de lectura anterior tampoco se conserva. Se
            // limpia todo antes de pedir ningún lote, para que un
            // lote fallido no conserve valores viejos como actuales.
            for indice in spec.properties.indices
            where spec.properties[indice].readable {
                spec.properties[indice].value = nil
                spec.properties[indice].updatedAt = nil
            }
            device.spec = spec
            devices[id] = device
            if lecturasPorRegion[device.region] == nil {
                ordenRegiones.append(device.region)
            }
            lecturasPorRegion[device.region, default: []].append(
                contentsOf: readable.map {
                    Lectura(did: device.did, siid: $0.siid, piid: $0.piid)
                })
        }
        for region in ordenRegiones {
            let lecturas = lecturasPorRegion[region] ?? []
            for inicio in stride(from: 0, to: lecturas.count, by: 50) {
                let lote = Array(
                    lecturas[inicio..<min(inicio + 50, lecturas.count)])
                let didsLote = Set(lote.map(\.did))
                let params: [JSONValue] = lote.map {
                    .object([
                        "did": .string($0.did),
                        "siid": .number(Double($0.siid)),
                        "piid": .number(Double($0.piid)),
                    ])
                }
                do {
                    let json = try await cloud(
                        region: region,
                        path: "app/miotspec/prop/get",
                        body: ["params": .array(params)],
                        isWrite: false
                    )
                    for item in array(json["result"]) ?? [] {
                        guard case .object(let object) = item,
                              let siid = object["siid"]?.numberValue
                                  .map(Int.init),
                              let piid = object["piid"]?.numberValue
                                  .map(Int.init) else { continue }
                        // Solo lecturas pedidas en este lote: un
                        // siid/piid igual de otro dispositivo no es
                        // su dato. Una respuesta sin `did` solo se
                        // acepta si el lote era de un único
                        // dispositivo; en lote multi-dispositivo es
                        // ambigua y se ignora, no se reparte a ojo.
                        let did: String
                        if let didRespuesta = object["did"]?.stringValue {
                            did = didRespuesta
                        } else if didsLote.count == 1,
                                  let unico = didsLote.first {
                            did = unico
                        } else { continue }
                        guard lote.contains(where: {
                            $0.did == did && $0.siid == siid
                                && $0.piid == piid
                        }) else { continue }
                        let id = "\(region.rawValue)|\(did)"
                        guard var device = devices[id],
                              var spec = device.spec,
                              let index = spec.properties.firstIndex(where: {
                                  $0.siid == siid && $0.piid == piid
                              }) else { continue }
                        // Un código de error en la lectura es «sin
                        // dato», no un valor: no se conserva el
                        // anterior como si fuera actual.
                        if let codigo = object["code"]?.numberValue,
                           codigo != 0 {
                            spec.properties[index].value = nil
                            spec.properties[index].updatedAt = nil
                        } else {
                            spec.properties[index].value = object["value"]
                            spec.properties[index].updatedAt =
                                Self.fechaLectura(object["updateTime"])
                        }
                        device.spec = spec
                        devices[id] = device
                    }
                } catch {
                    // Lote o región caída: se marca, sus dispositivos
                    // quedan con lo legible en «sin dato» (limpiado
                    // arriba) y se sigue con los demás lotes y
                    // regiones.
                    if regionStates[region] == .conectado {
                        regionStates[region] = .necesitaLogin
                    }
                    continue
                }
            }
        }
        lastRefreshAt = clock.now()
        return ids.compactMap { devices[$0].map(providerDevice) }
    }

    /// Acepta la clave completa «región|did» o un did suelto si es único.
    private func resolveKey(_ id: String) -> String {
        if devices[id] != nil { return id }
        let matches = deviceOrder.filter { devices[$0]?.did == id }
        return matches.count == 1 ? matches[0] : id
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
        guard let device = devices[resolveKey(deviceID)], let spec = device.spec else {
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
            try await escribirInterruptorCamara(
                device: device, spec: spec, nombre: "privacy",
                encendido: isOn)
        case .setCameraNightVision(let isOn):
            // `night-shot` no significa lo mismo en todos los
            // modelos: la especificación de unas cámaras declara
            // 0 = encendido, 1 = apagado, 2 = auto y la de otras
            // 0 = apagado, 1 = encendido, 2 = auto (y más modos).
            // Se escribe el valor cuya descripción declarada es
            // «apagado» o, al encender, «auto» si consta y si no
            // «encendido»; sin lista declarada identificable no se
            // inventa ningún número y la propiedad queda genérica
            // con sus opciones tal como las declara el modelo.
            guard let property = spec.properties.first(where: {
                $0.name == "night-shot" && $0.writable
            }), let valor = Self.valorNocturna(
                en: property, encendida: isOn
            ) else {
                throw XiaomiError.accionNoDisponible(
                    "visión nocturna sin valores declarados "
                    + "en la especificación")
            }
            try await write(device: device, spec: spec,
                            code: property.code, value: valor)
        case .setCameraMotionDetection(let isOn):
            try await escribirInterruptorCamara(
                device: device, spec: spec, nombre: "motion-detection",
                encendido: isOn)
        case .setCameraTracking(let isOn):
            // human-tracking o motion-tracking según declare el modelo.
            if spec.properties.contains(where: {
                $0.name == "human-tracking" && $0.writable
                    && $0.format == "bool"
            }) {
                try await escribirInterruptorCamara(
                    device: device, spec: spec, nombre: "human-tracking",
                    encendido: isOn)
            } else {
                try await escribirInterruptorCamara(
                    device: device, spec: spec, nombre: "motion-tracking",
                    encendido: isOn)
            }
        case .ptzMove(let pan, let tilt, _):
            try await moverPTZ(device: device, spec: spec, pan: pan, tilt: tilt)
        case .ptzStop:
            // El paso MISS es discreto (un toque = un paso); parar no
            // necesita comando si no hay acción MIoT de parada.
            if let accion = spec.actions.first(where: { $0.name == "ptz-stop" }) {
                _ = try await runAction(device: device, spec: spec, code: accion.code)
            }
        case .ptzGoToPreset(let id):
            if id == "calibrar" {
                guard let accion = spec.actions.first(where: { $0.name == "ptz-calibrate" }) else {
                    throw XiaomiError.accionNoDisponible("ptz-calibrate")
                }
                _ = try await runAction(device: device, spec: spec, code: accion.code)
            } else {
                throw XiaomiError.accionNoDisponible("preset PTZ Xiaomi no declarado")
            }
        case .setThermostatTarget(let value):
            // Consigna de clima: la propiedad `target-temperature`
            // del servicio de clima que la especificación declare,
            // validada contra su rango declarado en `write`.
            guard let property = spec.properties.first(where: {
                $0.name == "target-temperature" && $0.writable
                    && Self.esServicioClima($0.servicio)
            }) else {
                throw XiaomiError.accionNoDisponible("target-temperature")
            }
            try await write(device: device, spec: spec,
                            code: property.code, value: .number(value))
        case .setThermostatMode(let mode):
            // Modo de clima: la interfaz elige por etiqueta
            // declarada y a la nube va el valor de esa opción,
            // nunca la etiqueta como texto.
            guard let property = spec.properties.first(where: {
                $0.name == "mode" && $0.writable
                    && Self.esServicioClima($0.servicio)
                    && !$0.valueList.isEmpty
            }), let declarado = Self.valorEnumerado(
                en: property, etiqueta: mode
            ) else {
                throw XiaomiError.accionNoDisponible(
                    "modo de clima no declarado en la especificación: \(mode)")
            }
            try await write(device: device, spec: spec,
                            code: property.code, value: declarado)
        case .setCoverPosition(let value):
            // Posición de persiana: al objetivo declarado si es
            // escribible y, si no, a la posición actual solo si
            // la especificación la declara escribible.
            guard let property = spec.properties.first(where: {
                $0.name == "target-position" && $0.writable
                    && Self.esServicioPersiana($0.servicio)
            }) ?? spec.properties.first(where: {
                $0.name == "current-position" && $0.writable
                    && Self.esServicioPersiana($0.servicio)
            }) else {
                throw XiaomiError.accionNoDisponible("target-position")
            }
            try await write(device: device, spec: spec,
                            code: property.code, value: .number(value))
        case .setFanPower(let isOn):
            guard let property = spec.properties.first(where: {
                $0.name == "on" && $0.writable
                    && Self.esServicioVentilador($0.servicio)
            }) else {
                throw XiaomiError.accionNoDisponible("on de ventilador")
            }
            try await write(device: device, spec: spec,
                            code: property.code, value: .bool(isOn))
        case .setFanSpeed(let value):
            // Solo velocidad numérica declarada con rango; un
            // `fan-level` enumerado se elige por su selector
            // genérico, no por un número inventado.
            guard let property = spec.properties.first(where: {
                $0.name == "fan-level" && $0.writable
                    && Self.esServicioVentilador($0.servicio)
                    && $0.valueList.isEmpty
            }) else {
                throw XiaomiError.accionNoDisponible("fan-level")
            }
            try await write(device: device, spec: spec,
                            code: property.code, value: .number(value))
        case .genericBool(let code, let value):
            try await write(device: device, spec: spec, code: code, value: .bool(value))
        case .genericNumber(let code, let value):
            try await write(device: device, spec: spec, code: code, value: .number(value))
        case .genericEnum(let code, let value):
            // La interfaz elige por etiqueta; a la nube va el valor
            // declarado de esa opción (numérico en los modos MIoT),
            // nunca la etiqueta como texto.
            guard let property = spec.properties.first(where: {
                $0.code == code
            }), let declarado = Self.valorEnumerado(
                en: property, etiqueta: value
            ) else {
                throw XiaomiError.accionNoDisponible(
                    "valor no declarado en la especificación: \(value)")
            }
            try await write(
                device: device, spec: spec, code: code, value: declarado
            )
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

    /// Interruptor de cámara declarado booleano y escribible; si
    /// la especificación lo declara de otro formato, no se le
    /// manda un booleano inventado: queda genérico en pantalla.
    private func escribirInterruptorCamara(
        device: XiaomiRawDevice, spec: XiaomiSpec,
        nombre: String, encendido: Bool
    ) async throws {
        guard let property = spec.properties.first(where: {
            $0.name == nombre && $0.writable && $0.format == "bool"
        }) else {
            throw XiaomiError.accionNoDisponible(nombre)
        }
        try await write(device: device, spec: spec,
                        code: property.code, value: .bool(encendido))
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
        // Enumerado declarado: solo se escribe un valor de su lista,
        // venga por el selector genérico o por una acción semántica.
        if !property.valueList.isEmpty,
           !property.valueList.contains(where: {
               Self.coincideValorEnumerado($0.valor, value)
           }) {
            throw XiaomiError.fueraDeRango(
                "\(property.name): valor no declarado en la especificación")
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

    @discardableResult
    private func runAction(
        device: XiaomiRawDevice,
        spec: XiaomiSpec,
        code: String,
        arguments: [JSONValue] = []
    ) async throws -> [String: JSONValue] {
        guard let action = spec.actions.first(where: { $0.code == code }) else {
            throw XiaomiError.accionNoDisponible(code)
        }
        return try await cloud(
            region: device.region,
            path: "app/miotspec/action",
            body: ["params": .object([
                "did": .string(device.did),
                "siid": .number(Double(action.siid)),
                "aiid": .number(Double(action.aiid)),
                "in": .array(arguments),
            ])]
        )
    }

    /// Operación MISS 0x112 de un paso PTZ: 1 izquierda, 2 derecha,
    /// 3 arriba, 4 abajo (verificado en comunidad sobre CS2/TUTK).
    /// Pura para poder probarla sin cámara.
    static func operacionPTZ(pan: Double, tilt: Double) -> Int? {
        if pan == 0 && tilt == 0 { return nil }
        if abs(pan) >= abs(tilt) { return pan > 0 ? 2 : 1 }
        return tilt > 0 ? 3 : 4
    }

    /// Mueve la cámara un paso. Si el modelo declara acción MIoT de
    /// movimiento se usa por la nube de su región; si no, el movimiento
    /// real va por la sesión MISS/P2P (opcode 0x112) junto al vídeo,
    /// que aún no está integrada: error explícito, no fingido.
    private func moverPTZ(device: XiaomiRawDevice, spec: XiaomiSpec,
                          pan: Double, tilt: Double) async throws {
        guard let operacion = Self.operacionPTZ(pan: pan, tilt: tilt) else { return }
        let nombres = ["ptz-move", "ptz-control", "camera-move", "move"]
        if let accion = spec.actions.first(where: { nombres.contains($0.name) }) {
            _ = try await runAction(device: device, spec: spec, code: accion.code,
                                    arguments: [.number(Double(operacion))])
            return
        }
        throw XiaomiError.accionNoDisponible(
            "PTZ Xiaomi va por la sesión de vídeo MISS (0x112 operación \(operacion)); "
            + "se activará con el directo P2P")
    }

    /// Directo: si el modelo declara acción HLS (Google Home/Alexa) se
    /// pide por la nube de su región y se devuelve la URL; si no, el
    /// vídeo es P2P cifrado (MISS/CS2/TUTK), módulo final explícito.
    public func videoURL(for deviceID: String) async throws -> URL? {
        guard let device = devices[resolveKey(deviceID)], let spec = device.spec,
              let accion = spec.actions.first(where: {
                  $0.name == "start-hls-stream"
              }) else {
            throw XiaomiError.videoPendienteP2P
        }
        let json = try await runAction(device: device, spec: spec, code: accion.code)
        // La URL HLS viene en result.out[] (string u objeto con url).
        if case .object(let result) = json["result"] ?? .null,
           case .array(let out) = result["out"] ?? .null {
            for valor in out {
                if let texto = valor.stringValue, texto.hasPrefix("http"),
                   let url = URL(string: texto) { return url }
                if case .object(let objeto) = valor,
                   let texto = objeto["url"]?.stringValue,
                   let url = URL(string: texto) { return url }
            }
        }
        throw XiaomiError.videoPendienteP2P
    }


    // MARK: - Historial real, sin series inventadas

    /// Serie histórica de una magnitud declarada, si la cuenta la
    /// guarda. Vía principal documentada por Xiaomi para
    /// estadísticas de dispositivo: `app/v2/user/statistics` con
    /// `did`, `key` en formato `siid.piid`, `data_type`
    /// `stat_hour_v3`/`stat_day_v3`/`stat_month_v3`, rango en
    /// segundos y `limit` menor que 300; la respuesta trae
    /// `result` con `time` y `value` como texto `"[valor]"` (o
    /// `"[mínimo,máximo]"`, que no se resume en un número fingido:
    /// esas entradas se descartan). La estadística solo existe si
    /// el fabricante configuró esa magnitud para ese modelo; si
    /// no, la nube devuelve vacío o error de parámetros y aquí
    /// eso es «sin dato» (`nil`), no una gráfica de relleno.
    ///
    /// Para sensores (temperatura, humedad, contacto de puerta),
    /// si la estadística no da serie se consulta el historial de
    /// propiedades reportadas `app/user/get_user_device_data`
    /// (`did`, `uid`, `key` `siid.piid`, `type` `prop`,
    /// `time_start`, `time_end`, `limit`), también documentado
    /// por Xiaomi para datos reportados con fecha. Solo entran
    /// muestras con fecha y valor legibles; cualquier otra forma
    /// de respuesta es «sin dato». Sin verificar con cuenta real.
    public func history(
        deviceID: String, code: String?, query: HistoryQuery
    ) async throws -> HistorySeries? {
        guard let code,
              let device = devices[resolveKey(deviceID)],
              let spec = device.spec,
              let property = spec.properties.first(where: {
                  $0.code == code && $0.readable
              }),
              Self.esMagnitudConHistorial(property) else {
            return nil
        }
        let unidad = Self.unidadVisible(property)
        // El contacto de puerta no pasa por estadísticas: un
        // conteo agregado no es una apertura ni un cierre.
        if query.resolution != .minute,
           property.name != "contact-state" {
            let tipo = switch query.resolution {
            case .hour: "stat_hour_v3"
            case .day: "stat_day_v3"
            case .month: "stat_month_v3"
            case .minute: ""
            }
            let json = try await cloud(
                region: device.region,
                path: "app/v2/user/statistics",
                body: [
                    "did": .string(device.did),
                    "key": .string("\(property.siid).\(property.piid)"),
                    "data_type": .string(tipo),
                    "time_start": .number(
                        Double(Int(query.from.timeIntervalSince1970))),
                    "time_end": .number(
                        Double(Int(query.to.timeIntervalSince1970))),
                    "limit": .number(299),
                ],
                isWrite: false
            )
            let muestras = Self.muestrasEstadisticas(json)
            if !muestras.isEmpty {
                return HistorySeries(
                    code: code, unit: unidad,
                    resolution: query.resolution, samples: muestras)
            }
        }
        // Energía sin estadística configurada: sin dato, no se
        // reconstruye consumo desde lecturas sueltas.
        guard property.name == "temperature"
            || property.name == "relative-humidity"
            || property.name == "humidity"
            || property.name == "contact-state" else {
            return nil
        }
        let muestras = try await serieReportada(
            device: device, property: property, query: query)
        guard !muestras.isEmpty else { return nil }
        return HistorySeries(
            code: code, unit: unidad,
            resolution: query.resolution, samples: muestras)
    }

    /// Muestras reportadas con fecha de una propiedad declarada,
    /// por la misma vía documentada que el contacto de puerta
    /// (`app/user/get_user_device_data`, clave `siid.piid`, tipo
    /// `prop`). Sin sesión de la región o sin muestras legibles,
    /// vacío: «sin dato», nunca una serie reconstruida.
    private func serieReportada(
        device: XiaomiRawDevice, property: XiaomiProperty,
        query: HistoryQuery
    ) async throws -> [HistorySample] {
        guard let sesion = sessions[device.region] else { return [] }
        let json = try await cloud(
            region: device.region,
            path: "app/user/get_user_device_data",
            body: [
                "did": .string(device.did),
                "uid": .string(sesion.userID),
                "key": .string("\(property.siid).\(property.piid)"),
                "type": .string("prop"),
                "time_start": .number(
                    Double(Int(query.from.timeIntervalSince1970))),
                "time_end": .number(
                    Double(Int(query.to.timeIntervalSince1970))),
                "limit": .number(1000),
            ],
            isWrite: false
        )
        return Self.muestrasReportadas(json)
    }

    /// Si la propiedad declara presencia con polaridad legible:
    /// nombre semántico conocido y formato booleano. Otro nombre
    /// o formato queda genérico, sin semántica de ocupación.
    static func esPresencia(_ property: XiaomiProperty) -> Bool {
        ["occupancy", "presence", "human-presence"]
            .contains(property.name) && property.format == "bool"
    }

    /// Eventos de presencia desde las muestras reportadas con
    /// fecha, solo si la especificación declara la propiedad
    /// legible, booleana y notificable (`notify`: el dispositivo
    /// reporta cambios a la nube, que es lo que esta vía lee).
    /// Sin esa declaración no se promete historial y se devuelve
    /// vacío. Solo 1/0 (o verdadero/falso) constan como estado;
    /// otro número no se reinterpreta como ocupación, y repetir
    /// el mismo estado no es un evento nuevo: se queda el
    /// primero de cada tramo. Sin verificar con cuenta real.
    public func presenceEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [PresenceEvent] {
        guard let device = devices[resolveKey(deviceID)],
              let spec = device.spec,
              let property = spec.properties.first(where: {
                  Self.esPresencia($0) && $0.readable && $0.notifiable
              }) else {
            return []
        }
        let muestras = try await serieReportada(
            device: device, property: property, query: query)
        var eventos: [PresenceEvent] = []
        for muestra in muestras
        where muestra.value == 0 || muestra.value == 1 {
            guard muestra.date >= query.from,
                  muestra.date <= query.to else { continue }
            let ocupado = muestra.value == 1
            if eventos.last?.occupied == ocupado { continue }
            eventos.append(PresenceEvent(
                date: muestra.date, occupied: ocupado))
        }
        return eventos
    }


    // MARK: - Eventos y clips de cámara

    /// Eventos de cámara desde el servicio de eventos de la nube
    /// Xiaomi (`/common/app/get/eventlist` en el host regional
    /// `*.business.smartcamera.api.io.mi.com`; China sin prefijo).
    /// La petición va como GET cifrado RC4 con nonce firmado por el
    /// secreto de sesión, igual que el resto de compatibilidad
    /// Xiaomi, y la respuesta llega cifrada en base64.
    ///
    /// Solo se pide en dispositivos que la especificación o el
    /// modelo declaran cámara. Cada evento exige `fileId` y
    /// `createTime` legibles en milisegundos; sin fecha real se
    /// descarta, no se coloca en el rango a ojo. `hasRecording`
    /// solo consta si viene `videoStoreId`; la instantánea por
    /// evento no consta en esta respuesta y no se afirma.
    /// Continuación acotada con `isContinue`/`nextTime`, sin
    /// duplicar eventos entre páginas. Sin verificar con cuenta
    /// ni cámara reales: región, modelo, tipo de evento y códec
    /// del clip quedan en la checklist de verificación.
    public func doorEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [DoorEvent] {
        guard let device = devices[resolveKey(deviceID)],
              Self.esCamaraDeclarada(device) else {
            return []
        }
        let begin = Int64(query.from.timeIntervalSince1970 * 1000)
        var end = Int64(query.to.timeIntervalSince1970 * 1000)
        guard end > begin else { return [] }
        var eventos: [DoorEvent] = []
        var vistos = Set<String>()
        var continuaciones = Set<Int64>()
        for _ in 0..<20 {
            let json = try await camaraCifrada(
                device: device,
                path: "/common/app/get/eventlist",
                body: [
                    "did": .string(device.did),
                    "model": .string(device.model),
                    "doorBell": .bool(
                        device.model.contains("cateye")
                            || device.model.contains("doorbell")),
                    "eventType": .string("Default"),
                    "needMerge": .bool(true),
                    "sortType": .string("DESC"),
                    "region": .string(device.region.rawValue.uppercased()),
                    "language": .string("en"),
                    "beginTime": .number(Double(begin)),
                    "endTime": .number(Double(end)),
                    "limit": .number(100),
                ])
            guard let payload = json["data"]?.objectValue,
                  let unidades = array(payload["thirdPartPlayUnits"])
            else {
                throw XiaomiError.respuestaInvalida(
                    "eventos de cámara sin unidades de reproducción")
            }
            for unidad in unidades {
                guard let objeto = unidad.objectValue,
                      let evento = Self.eventoCamara(objeto),
                      evento.date >= query.from,
                      evento.date <= query.to,
                      vistos.insert(evento.id).inserted
                else { continue }
                eventos.append(evento)
            }
            let continua = payload["isContinue"]?.boolValue
                ?? payload["isContinue"]?.numberValue.map { $0 != 0 }
                ?? false
            guard continua,
                  let siguiente = Self.milisegundos(payload["nextTime"]),
                  siguiente > begin, siguiente < end,
                  continuaciones.insert(siguiente).inserted
            else { break }
            end = siguiente
        }
        return eventos.sorted { $0.date > $1.date }
    }

    /// URL temporal del clip de un evento devuelto por
    /// `doorEvents`. El identificador es opaco y lleva dentro el
    /// `fileId` y si era alarma, que es lo que pide
    /// `/common/app/m3u8`; no se acepta un `fileId` suelto de otro
    /// dispositivo sin pasar por el historial. La URL firmada
    /// lleva el token de servicio, así que no se guarda ni se
    /// registra, y solo se devuelve si la lista HLS responde de
    /// verdad (`#EXTM3U`): sin respuesta reproducible, `nil`.
    public func recordingURL(
        deviceID: String, eventID: String
    ) async throws -> URL? {
        guard let device = devices[resolveKey(deviceID)],
              Self.esCamaraDeclarada(device),
              let referencia = Self.referenciaEvento(eventID)
        else {
            return nil
        }
        guard let session = sessions[device.region] else {
            regionStates[device.region] = .necesitaLogin
            throw XiaomiError.necesitaLogin
        }
        let url = try urlCamaraCifrada(
            device: device, session: session,
            path: "/common/app/m3u8",
            body: [
                "did": .string(device.did),
                "model": .string(device.model),
                "fileId": .string(referencia.fileID),
                "isAlarm": .bool(referencia.isAlarm),
                "videoCodec": .string("H265"),
            ],
            tokenServicio: true)
        try comprobarRegionDisponible(device.region)
        try consumeBudget()
        let (data, http) = try await transport.send(
            peticionCamara(url: url, session: session))
        if http.statusCode == 429 {
            registrarBloqueoRegion(device.region)
            throw XiaomiError.regionEnEspera(
                region: device.region,
                segundos: segundosEsperaRegion(device.region))
        }
        guard http.statusCode == 200,
              let texto = String(data: data, encoding: .utf8),
              texto.contains("#EXTM3U")
        else {
            return nil
        }
        return url
    }

    /// Último clip reproducible de los últimos 30 días, elegido
    /// por la fecha real del evento y solo entre eventos con
    /// `videoStoreId`. Sin eventos con vídeo, `nil`.
    public func lastRecordingURL(deviceID: String) async throws -> URL? {
        let ahora = clock.now()
        let eventos = try await doorEvents(
            deviceID: deviceID,
            query: HistoryQuery(
                from: ahora.addingTimeInterval(-30 * 24 * 3600),
                to: ahora, resolution: .day))
        guard let ultimo = eventos.first(where: \.hasRecording) else {
            return nil
        }
        return try await recordingURL(
            deviceID: deviceID, eventID: ultimo.id)
    }

    /// Cámara declarada por modelo o especificación, con el mismo
    /// criterio que el mapeo a capacidades: sin esa declaración no
    /// se pide el servicio de eventos a un dispositivo cualquiera.
    static func esCamaraDeclarada(_ device: XiaomiRawDevice) -> Bool {
        if device.model.contains(".camera.")
            || device.model.contains(".cateye.") {
            return true
        }
        guard let spec = device.spec else { return false }
        let nombres = Set(spec.properties.map(\.name))
        let acciones = Set(spec.actions.map(\.name))
        let servicios = Set(spec.properties.map(\.servicio))
        return servicios.contains("camera-control")
            || !nombres.intersection([
                "night-shot", "recording-mode", "human-tracking",
                "motion-tracking", "ptz-camera",
            ]).isEmpty
            || !acciones.intersection([
                "ptz-calibrate", "ptz-move", "start-hls-stream",
            ]).isEmpty
    }

    struct ReferenciaEventoCamara: Codable, Equatable, Sendable {
        var fileID: String
        var isAlarm: Bool
        var channel: String?
    }

    /// Evento de una unidad de reproducción, solo con `fileId` y
    /// fecha legibles. Pura para probarla sin red.
    static func eventoCamara(
        _ objeto: [String: JSONValue]
    ) -> DoorEvent? {
        guard let fileID = objeto["fileId"]?.stringValue,
              !fileID.isEmpty,
              let milisegundos = milisegundos(objeto["createTime"]),
              let fecha = fechaLectura(
                .number(Double(milisegundos) / 1000))
        else { return nil }
        let alarma = objeto["isAlarm"]?.boolValue
            ?? objeto["isAlarm"]?.numberValue.map { $0 != 0 }
            ?? false
        let referencia = ReferenciaEventoCamara(
            fileID: fileID, isAlarm: alarma,
            channel: objeto["channel"]?.stringValue
                ?? objeto["channel"]?.numberValue.map {
                    String(Int($0))
                })
        guard let id = identificadorEvento(referencia) else {
            return nil
        }
        let tipo = objeto["eventType"]?.stringValue
        return DoorEvent(
            id: id, date: fecha,
            kind: (tipo?.isEmpty == false) ? tipo! : "evento",
            hasSnapshot: false,
            hasRecording: !(objeto["videoStoreId"]?.stringValue
                ?? "").isEmpty)
    }

    static func identificadorEvento(
        _ referencia: ReferenciaEventoCamara
    ) -> String? {
        guard let datos = try? JSONEncoder().encode(referencia)
        else { return nil }
        return "xiaomi-evento:" + datos.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func referenciaEvento(
        _ id: String
    ) -> ReferenciaEventoCamara? {
        let prefijo = "xiaomi-evento:"
        guard id.hasPrefix(prefijo) else { return nil }
        var base64 = String(id.dropFirst(prefijo.count))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let datos = Data(base64Encoded: base64),
              let referencia = try? JSONDecoder().decode(
                ReferenciaEventoCamara.self, from: datos),
              !referencia.fileID.isEmpty
        else { return nil }
        return referencia
    }

    static func milisegundos(_ valor: JSONValue?) -> Int64? {
        guard let numero = valor?.numberValue
            ?? valor?.stringValue.flatMap(Double.init),
              numero > 946_684_800_000, numero < 4_102_444_800_000
        else { return nil }
        return Int64(numero)
    }

    /// GET cifrado al servicio de cámara de la región, con la
    /// misma sesión, presupuesto y backoff que la nube MIoT.
    private func camaraCifrada(
        device: XiaomiRawDevice, path: String,
        body: [String: JSONValue]
    ) async throws -> [String: JSONValue] {
        guard let session = sessions[device.region] else {
            regionStates[device.region] = .necesitaLogin
            throw XiaomiError.necesitaLogin
        }
        let url = try urlCamaraCifrada(
            device: device, session: session, path: path, body: body,
            tokenServicio: false)
        try comprobarRegionDisponible(device.region)
        try consumeBudget()
        let (data, http) = try await transport.send(
            peticionCamara(url: url, session: session))
        if http.statusCode == 429 {
            registrarBloqueoRegion(device.region)
            throw XiaomiError.regionEnEspera(
                region: device.region,
                segundos: segundosEsperaRegion(device.region))
        }
        guard http.statusCode == 200 else {
            throw XiaomiError.api(
                codigo: http.statusCode, mensaje: path)
        }
        guard let texto = String(data: data, encoding: .utf8),
              let cifrado = Data(base64Encoded: texto.trimmingCharacters(
                in: .whitespacesAndNewlines)),
              let nonce = Self.nonceDeURL(url)
        else {
            throw XiaomiError.respuestaInvalida(
                "eventos de cámara no cifrados o no reconocidos")
        }
        let firmado = Self.nonceFirmado(
            ssecurity: session.ssecurity, nonce: nonce)
        let plano = Self.rc4Xiaomi(key: firmado, data: cifrado)
        guard let valor = try? JSONDecoder().decode(
                JSONValue.self, from: plano),
              let objeto = valor.objectValue
        else {
            throw XiaomiError.respuestaInvalida(
                "eventos de cámara descifrados no reconocidos")
        }
        if let codigo = objeto["code"]?.numberValue, codigo != 0 {
            throw XiaomiError.api(
                codigo: Int(codigo),
                mensaje: objeto["message"]?.stringValue ?? path)
        }
        regionBackoffLevel[device.region] = 0
        return objeto
    }

    private func peticionCamara(
        url: URL, session: XiaomiSession
    ) -> URLRequest {
        var peticion = request(url: url)
        peticion.httpMethod = "GET"
        peticion.setValue(
            "userId=\(session.userID); "
                + "serviceToken=\(session.serviceToken)",
            forHTTPHeaderField: "Cookie")
        peticion.setValue(
            "ENCRYPT-RC4", forHTTPHeaderField: "MIOT-ENCRYPT-ALGORITHM")
        peticion.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        return peticion
    }

    /// URL GET con `data` y `rc4_hash__` cifrados RC4, firma
    /// SHA-1 sobre método, ruta, valores y nonce firmado, y el
    /// nonce en claro para que el servicio derive la misma clave.
    private func urlCamaraCifrada(
        device: XiaomiRawDevice, session: XiaomiSession,
        path: String, body: [String: JSONValue],
        tokenServicio: Bool
    ) throws -> URL {
        let host = device.region == .china
            ? "business.smartcamera.api.io.mi.com"
            : "\(device.region.rawValue).business.smartcamera.api.io.mi.com"
        let datos = try JSONEncoder().encode(body)
        guard let texto = String(data: datos, encoding: .utf8) else {
            throw XiaomiError.respuestaInvalida("cuerpo no UTF-8")
        }
        let nonce = Self.nonceCamara(ahora: clock.now())
        let firmado = Self.nonceFirmado(
            ssecurity: session.ssecurity, nonce: nonce)
        var valores = ["data": texto]
        valores["rc4_hash__"] = Self.firmaCamara(
            path: path, valores: valores, nonceFirmado: firmado)
        var cifrados: [String: String] = [:]
        for (clave, valor) in valores {
            cifrados[clave] = Self.rc4Xiaomi(
                key: firmado, data: Data(valor.utf8))
                .base64EncodedString()
        }
        cifrados["signature"] = Self.firmaCamara(
            path: path, valores: cifrados, nonceFirmado: firmado)
        cifrados["_nonce"] = nonce.base64EncodedString()
        if tokenServicio {
            cifrados["yetAnotherServiceToken"] = session.serviceToken
        }
        var componentes = URLComponents()
        componentes.scheme = "https"
        componentes.host = host
        componentes.path = path
        componentes.queryItems = cifrados.keys.sorted().map {
            URLQueryItem(name: $0, value: cifrados[$0])
        }
        guard let url = componentes.url else {
            throw XiaomiError.respuestaInvalida(
                "URL de cámara no válida")
        }
        return url
    }

    static func nonceDeURL(_ url: URL) -> Data? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first { $0.name == "_nonce" }?
            .value
            .flatMap { Data(base64Encoded: $0) }
    }

    /// Nonce de 12 bytes: 8 aleatorios y los minutos epoch en
    /// big-endian, que es la forma que espera el servicio.
    static func nonceCamara(ahora: Date) -> Data {
        var bytes: [UInt8] = []
        withUnsafeBytes(of: UUID().uuid) { bytes = Array($0.prefix(8)) }
        let minutos = UInt32(
            max(0, ahora.timeIntervalSince1970) / 60)
        bytes.append(UInt8((minutos >> 24) & 0xff))
        bytes.append(UInt8((minutos >> 16) & 0xff))
        bytes.append(UInt8((minutos >> 8) & 0xff))
        bytes.append(UInt8(minutos & 0xff))
        return Data(bytes)
    }

    static func datosSecreto(_ ssecurity: String) -> Data {
        Data(base64Encoded: ssecurity) ?? Data(ssecurity.utf8)
    }

    static func nonceFirmado(ssecurity: String, nonce: Data) -> Data {
        var hasher = SHA256()
        hasher.update(data: datosSecreto(ssecurity))
        hasher.update(data: nonce)
        return Data(hasher.finalize())
    }

    static func firmaCamara(
        path: String, valores: [String: String],
        nonceFirmado: Data
    ) -> String {
        var texto = "GET&\(path)&data=\(valores["data"] ?? "")"
        if let hash = valores["rc4_hash__"] {
            texto += "&rc4_hash__=\(hash)"
        }
        texto += "&\(nonceFirmado.base64EncodedString())"
        var hasher = Insecure.SHA1()
        hasher.update(data: Data(texto.utf8))
        return Data(hasher.finalize()).base64EncodedString()
    }

    /// RC4 con descarte de los primeros 1024 bytes, como exige
    /// el servicio. Solo para compatibilidad con Xiaomi; no es
    /// una elección criptográfica nueva.
    static func rc4Xiaomi(key: Data, data: Data) -> Data {
        var estado = (0..<256).map(UInt8.init)
        let clave = [UInt8](key)
        guard !clave.isEmpty else { return data }
        var j = 0
        for i in 0..<256 {
            j = (j + Int(estado[i]) + Int(clave[i % clave.count])) % 256
            estado.swapAt(i, j)
        }
        var i = 0
        j = 0
        func siguiente() -> UInt8 {
            i = (i + 1) % 256
            j = (j + Int(estado[i])) % 256
            estado.swapAt(i, j)
            return estado[(Int(estado[i]) + Int(estado[j])) % 256]
        }
        for _ in 0..<1024 { _ = siguiente() }
        return Data(data.map { $0 ^ siguiente() })
    }

    private func comprobarRegionDisponible(
        _ region: XiaomiRegion
    ) throws {
        if let until = regionBackoffUntil[region], until > clock.now() {
            throw XiaomiError.regionEnEspera(
                region: region,
                segundos: Int(until.timeIntervalSince(clock.now())
                    .rounded(.up)))
        }
    }

    private func registrarBloqueoRegion(_ region: XiaomiRegion) {
        let level = (regionBackoffLevel[region] ?? 0) + 1
        regionBackoffLevel[region] = level
        let wait = configuration.backoffBase * pow(2, Double(level - 1))
        regionBackoffUntil[region] = clock.now().addingTimeInterval(wait)
    }

    private func segundosEsperaRegion(_ region: XiaomiRegion) -> Int {
        guard let until = regionBackoffUntil[region] else { return 0 }
        return Int(max(0, until.timeIntervalSince(clock.now()))
            .rounded(.up))
    }

    /// Magnitudes cuya serie se sabe interpretar sin inventar.
    static func esMagnitudConHistorial(
        _ property: XiaomiProperty
    ) -> Bool {
        switch property.name {
        case "electric-power", "power-consumption", "voltage",
             "electric-current", "temperature",
             "relative-humidity", "humidity":
            return true
        case "contact-state":
            return property.servicio == "magnet-sensor"
                && property.format == "bool"
        default:
            return false
        }
    }

    /// Muestras de `app/v2/user/statistics`: `result` con `time`
    /// en segundos y `value` texto `"[valor]"`. Un valor con dos
    /// números es mínimo/máximo del periodo: no se convierte en
    /// media ni en un extremo, se descarta. Pura para probarla.
    static func muestrasEstadisticas(
        _ json: [String: JSONValue]
    ) -> [HistorySample] {
        if let codigo = json["code"]?.numberValue, codigo != 0 {
            return []
        }
        var muestras: [HistorySample] = []
        for item in array(json["result"]) ?? [] {
            guard case .object(let objeto) = item,
                  let fecha = fechaLectura(objeto["time"]),
                  let texto = objeto["value"]?.stringValue else {
                continue
            }
            let limpio = texto.trimmingCharacters(
                in: CharacterSet(charactersIn: "[] "))
            let partes = limpio.split(separator: ",")
            guard partes.count == 1,
                  let valor = Double(
                    partes[0].trimmingCharacters(in: .whitespaces))
            else { continue }
            muestras.append(HistorySample(date: fecha, value: valor))
        }
        return muestras.sorted { $0.date < $1.date }
    }

    /// Muestras de `app/user/get_user_device_data`: `result` con
    /// `time` en segundos y `value` numérico, booleano o texto
    /// numérico/booleano. Contacto de puerta: 1 cerrado, 0
    /// abierto, misma polaridad que el estado actual. Lo que no
    /// case con esa forma no se interpreta. Pura para probarla.
    static func muestrasReportadas(
        _ json: [String: JSONValue]
    ) -> [HistorySample] {
        if let codigo = json["code"]?.numberValue, codigo != 0 {
            return []
        }
        var muestras: [HistorySample] = []
        for item in array(json["result"]) ?? [] {
            guard case .object(let objeto) = item,
                  let fecha = fechaLectura(objeto["time"]),
                  let valor = valorNumerico(objeto["value"]) else {
                continue
            }
            muestras.append(HistorySample(date: fecha, value: valor))
        }
        return muestras.sorted { $0.date < $1.date }
    }

    static func valorNumerico(_ valor: JSONValue?) -> Double? {
        switch valor {
        case .number(let numero):
            return numero
        case .bool(let activo):
            return activo ? 1 : 0
        case .string(let texto):
            let limpio = texto.trimmingCharacters(
                in: CharacterSet(charactersIn: "[] "))
            if let numero = Double(limpio) { return numero }
            switch limpio.lowercased() {
            case "true": return 1
            case "false": return 0
            default: return nil
            }
        default:
            return nil
        }
    }

    /// Fecha en segundos desde 1970 si el valor es eso y cae en
    /// un rango plausible; milisegundos u otra cosa no se
    /// reinterpretan como fecha inventada.
    static func fechaLectura(_ valor: JSONValue?) -> Date? {
        guard let segundos = valor?.numberValue
            ?? valor?.stringValue.flatMap(Double.init),
              segundos > 946_684_800, segundos < 4_102_444_800
        else { return nil }
        return Date(timeIntervalSince1970: segundos)
    }

    /// Unidad visible: la declarada, con símbolo para grados y
    /// porcentaje; sin declaración, `nil`.
    static func unidadVisible(_ property: XiaomiProperty) -> String? {
        switch property.unit {
        case "celsius": return "°C"
        case "fahrenheit": return "°F"
        case "percentage": return "%"
        case let declarada?:
            return declarada.isEmpty ? nil : declarada
        case nil:
            return nil
        }
    }

    static func esPorcentaje(_ property: XiaomiProperty) -> Bool {
        property.unit == "percentage" || property.unit == "%"
    }

    // MARK: - Transporte de nube

    /// Llamada a la nube de dispositivos de una región con la sesión guardada.
    private func cloud(
        region: XiaomiRegion,
        path: String,
        body: [String: JSONValue],
        isWrite: Bool = true
    ) async throws -> [String: JSONValue] {
        guard let session = sessions[region] else {
            regionStates[region] = .necesitaLogin
            throw XiaomiError.necesitaLogin
        }
        if let until = regionBackoffUntil[region], until > clock.now() {
            throw XiaomiError.regionEnEspera(
                region: region,
                segundos: Int(until.timeIntervalSince(clock.now()).rounded(.up))
            )
        }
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
        // Firma con el secreto de sesión de esta región.
        let signature = Self.sign(payload: payload, ssecurity: session.ssecurity)
        request.httpBody = Data(
            "data=\(Self.formEncode(payload))&signature=\(signature)".utf8
        )
        do {
            let json = try await sendJSON(request)
            if json["code"]?.numberValue == 3
                || json["message"]?.stringValue == "auth error" {
                regionStates[region] = .necesitaLogin
                refreshGlobalState()
                throw XiaomiError.sesionCaducada
            }
            regionBackoffLevel[region] = 0
            return json
        } catch XiaomiError.api(let codigo, _) where codigo == 429 {
            // Backoff exponencial por región; las demás no se enteran.
            let level = (regionBackoffLevel[region] ?? 0) + 1
            regionBackoffLevel[region] = level
            let wait = configuration.backoffBase * pow(2, Double(level - 1))
            regionBackoffUntil[region] = clock.now().addingTimeInterval(wait)
            if !isWrite {
                // Lectura: un reintento acotado tras la espera indicada.
                await sleep(wait)
                regionBackoffUntil[region] = nil
                return try await cloud(
                    region: region, path: path, body: body, isWrite: true
                )
            }
            throw XiaomiError.regionEnEspera(
                region: region, segundos: Int(wait.rounded(.up))
            )
        }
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
            // Cámara según lo declarado, no según una lista de
            // modelos: servicio `camera-control` o propiedades y
            // acciones propias de cámara en la especificación
            // (una cámara fija de otra marca en Mi Home puede no
            // llevar «.camera.» en el modelo). El supercomponente
            // manda y esas propiedades no se duplican genéricas,
            // pero solo se consumen las que se saben interpretar:
            // interruptores booleanos declarados como tales y
            // `night-shot` con lista de valores identificable; lo
            // demás queda genérico con lo declarado, no desaparece.
            let nombres = Set(spec.properties.map(\.name))
            let acciones = Set(spec.actions.map(\.name))
            let servicios = Set(spec.properties.map(\.servicio))
            let esCamara = device.model.contains(".camera.")
                || servicios.contains("camera-control")
                || !nombres.intersection([
                    "night-shot", "recording-mode", "human-tracking",
                    "motion-tracking", "ptz-camera",
                ]).isEmpty
                || !acciones.intersection([
                    "ptz-calibrate", "ptz-move", "start-hls-stream",
                ]).isEmpty
            // `ptz-camera` en falso es una cámara fija que declara
            // la propiedad: sin motor no hay botones PTZ. Sin
            // lectura (valor desconocido) se conserva lo declarado.
            let ptzDeclarado = spec.properties
                .first { $0.name == "ptz-camera" }?.value?.boolValue
            let tienePTZ = ptzDeclarado != false
                && (nombres.contains("ptz-camera")
                    || acciones.contains("ptz-calibrate")
                    || acciones.contains("ptz-move"))
            var consumidas: Set<String> = []
            if esCamara {
                consumidas = ["ptz-camera", "ptz-status"]
                for nombre in ["privacy", "motion-detection",
                               "human-tracking", "motion-tracking"]
                where spec.properties.contains(where: {
                    $0.name == nombre && $0.format == "bool"
                }) {
                    consumidas.insert(nombre)
                }
                if let nocturna = spec.properties.first(where: {
                    $0.name == "night-shot"
                }), Self.nocturnaIdentificable(nocturna) {
                    consumidas.insert("night-shot")
                }
            }
            // Clima y persiana como tipo de familia desde lo
            // declarado: consigna/modo del servicio de clima y
            // posición del servicio de persiana salen de «Más
            // controles» y entran en su sección, con el rango y
            // las opciones que la especificación declare. Sin
            // rango declarado la persiana no gana un deslizador
            // 0–100 inventado: queda genérica, como hasta ahora.
            // El ventilador del aire (`fan-level` enumerado) no
            // se consume aquí: lo agrupa el perfil en Clima.
            var consumidasCodigo: Set<String> = []
            var capacidadClima: Capability?
            var capacidadPersiana: Capability?
            var capacidadVentilador: Capability?
            let consigna = spec.properties.first {
                $0.name == "target-temperature"
                    && Self.esServicioClima($0.servicio)
                    && $0.valueList.isEmpty
                    && $0.format != "bool" && $0.format != "string"
            }
            let modoClima = spec.properties.first {
                $0.name == "mode" && Self.esServicioClima($0.servicio)
                    && !$0.valueList.isEmpty
            }
            if consigna != nil || modoClima != nil {
                let actual = spec.properties.first {
                    $0.name == "temperature"
                        && Self.esServicioClima($0.servicio)
                }?.value?.numberValue
                let rango: ClosedRange<Double>? =
                    if let consigna, let minimo = consigna.minValue,
                       let maximo = consigna.maxValue, minimo < maximo {
                        minimo...maximo
                    } else { nil }
                let modoActual = modoClima.flatMap { propiedad in
                    propiedad.value.flatMap { valor in
                        propiedad.valueList.first {
                            Self.coincideValorEnumerado($0.valor, valor)
                        }?.etiqueta
                    }
                }
                capacidadClima = .thermostat(
                    currentTemperature: actual,
                    targetTemperature: consigna?.value?.numberValue,
                    targetRange: rango,
                    mode: modoActual,
                    availableModes: modoClima?.valueList
                        .map(\.etiqueta) ?? [])
                if let consigna { consumidasCodigo.insert(consigna.code) }
                if let modoClima { consumidasCodigo.insert(modoClima.code) }
            }
            let objetivoPersiana = spec.properties.first {
                $0.name == "target-position"
                    && Self.esServicioPersiana($0.servicio)
                    && $0.valueList.isEmpty
            }
            let actualPersiana = spec.properties.first {
                $0.name == "current-position"
                    && Self.esServicioPersiana($0.servicio)
                    && $0.valueList.isEmpty
            }
            if let principal = objetivoPersiana ?? actualPersiana,
               let minimo = principal.minValue,
               let maximo = principal.maxValue, minimo < maximo {
                capacidadPersiana = .cover(
                    code: principal.code,
                    position: actualPersiana?.value?.numberValue
                        ?? objetivoPersiana?.value?.numberValue,
                    range: minimo...maximo,
                    writable: objetivoPersiana?.writable
                        ?? actualPersiana?.writable ?? false)
                if let objetivoPersiana {
                    consumidasCodigo.insert(objetivoPersiana.code)
                }
                if let actualPersiana {
                    consumidasCodigo.insert(actualPersiana.code)
                }
            }
            // Ventilador suelto como tipo de familia: servicio
            // `fan` con `fan-level` numérico y rango declarado.
            // Si `fan-level` es enumerado (niveles con etiqueta,
            // como el del aire acondicionado) no se convierte en
            // velocidad numérica inventada: queda genérico con
            // sus opciones. Sin rango tampoco hay deslizador.
            if capacidadClima == nil,
               let nivel = spec.properties.first(where: {
                   $0.name == "fan-level"
                       && Self.esServicioVentilador($0.servicio)
                       && $0.valueList.isEmpty
                       && $0.format != "bool" && $0.format != "string"
               }), let minimo = nivel.minValue,
               let maximo = nivel.maxValue, minimo < maximo {
                let encendido = spec.properties.first {
                    $0.name == "on"
                        && Self.esServicioVentilador($0.servicio)
                }?.value?.boolValue
                capacidadVentilador = .fan(
                    isOn: encendido,
                    speed: nivel.value?.numberValue,
                    speedRange: minimo...maximo)
                consumidasCodigo.insert(nivel.code)
            }
            for property in spec.properties
            where !consumidas.contains(property.name)
                && !consumidasCodigo.contains(property.code) {
                capabilities.append(capability(for: property))
            }
            if let capacidadClima { capabilities.append(capacidadClima) }
            if let capacidadPersiana {
                capabilities.append(capacidadPersiana)
            }
            if let capacidadVentilador {
                capabilities.append(capacidadVentilador)
            }
            if esCamara {
                func boolProp(_ nombre: String) -> Bool? {
                    spec.properties.first {
                        $0.name == nombre && $0.format == "bool"
                    }?.value?.boolValue
                }
                // Encendida o apagada según la descripción
                // declarada de su valor actual, nunca por ser
                // distinto de cero: hay modelos con 0 = encendido.
                let nocturna = spec.properties
                    .first { $0.name == "night-shot" }
                    .flatMap(Self.estadoNocturna)
                capabilities.append(.camera(
                    privacy: boolProp("privacy"),
                    nightVision: nocturna,
                    motionDetection: boolProp("motion-detection"),
                    recording: nil,
                    panTilt: tienePTZ
                ))
                if tienePTZ
                    || spec.properties.contains(where: {
                        ($0.name == "human-tracking"
                            || $0.name == "motion-tracking")
                            && $0.format == "bool"
                    }) {
                    capabilities.append(.cameraControl(CameraControlState(
                        code: "xiaomi-camera",
                        ptz: tienePTZ ? PTZState(
                            presets: acciones.contains("ptz-calibrate")
                                ? [PTZPreset(id: "calibrar", name: "Calibrar")]
                                : []
                        ) : nil,
                        tracking: boolProp("human-tracking")
                            ?? boolProp("motion-tracking")
                    )))
                }
            }
            // Las acciones de cámara con control propio no se
            // duplican como botón genérico: calibrar y HLS ya
            // tienen su sitio, y mover/parar PTZ necesitan la
            // operación como argumento, que el botón genérico
            // enviaría vacío y la cámara rechazaría.
            let accionesCamaraPropias: Set<String> = [
                "ptz-calibrate", "start-hls-stream", "ptz-move",
                "ptz-control", "camera-move", "move", "ptz-stop",
            ]
            for action in spec.actions
            where !(esCamara
                && accionesCamaraPropias.contains(action.name)) {
                capabilities.append(.genericText(
                    code: action.code, value: action.name, writable: true
                ))
            }
        } else {
            capabilities.append(.unknown(code: device.model, type: "sin especificación", value: nil))
        }
        var raw = device.raw
        raw["did"] = .string(device.did)
        raw["region"] = .string(device.region.rawValue)
        // Historial de eventos consultable por el servicio de
        // cámara; pintarlo en la ficha de cámara (no solo en
        // mirilla) es zona compartida de Familias/vistas.
        if capabilities.contains(where: {
            if case .camera = $0 { return true }
            return false
        }) {
            raw["historialEventosCamara"] = .bool(true)
        }
        // Fecha de lectura más reciente que la nube haya dado para
        // alguna propiedad; si ninguna trae fecha, no hay fila.
        if let fecha = device.spec?.properties
            .compactMap(\.updatedAt).max() {
            raw["ultima_lectura"] =
                .number(fecha.timeIntervalSince1970)
        }
        // Historial consultable solo para magnitudes con serie
        // interpretable: energía del enchufe (potencia, consumo,
        // tensión y corriente, cada una con su magnitud y la
        // unidad declarada junto a su valor actual), temperatura,
        // humedad y contacto de puerta. Que se ofrezca no promete
        // datos: si la cuenta no guarda serie de ese modelo, la
        // respuesta es «sin dato», nunca una serie inventada.
        if let spec = device.spec {
            for property in spec.properties where property.readable {
                switch property.name {
                case "electric-power", "power-consumption",
                     "voltage", "electric-current":
                    let magnitud: EnergyKind = switch property.name {
                    case "electric-power": .power
                    case "power-consumption": .totalConsumption
                    case "voltage": .voltage
                    default: .current
                    }
                    capabilities.append(.energyHistory(
                        EnergyHistoryState(
                            code: property.code,
                            kinds: [magnitud],
                            resolutions: [.hour, .day, .month])))
                case "temperature", "relative-humidity", "humidity":
                    capabilities.append(.sensorHistory(
                        SensorHistoryState(
                            code: property.code,
                            kind: property.name,
                            unit: Self.unidadVisible(property),
                            resolutions: [.hour, .day, .month])))
                case "contact-state"
                    where property.servicio == "magnet-sensor"
                        && property.format == "bool":
                    capabilities.append(.sensorHistory(
                        SensorHistoryState(
                            code: property.code,
                            kind: property.name,
                            unit: nil,
                            resolutions: [.day])))
                default:
                    break
                }
            }
        }
        return ProviderDevice(
            provider: .xiaomi,
            id: device.key,
            name: device.name,
            homeName: device.homeName,
            roomName: device.roomName,
            // La región no es una categoría: va en `raw` y la clave
            // del dispositivo ya la lleva. Pintarla como categoría
            // («Categoría: de») era un dato falso.
            category: nil,
            productName: device.model,
            isOnline: device.isOnline,
            capabilities: capabilities,
            raw: raw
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
            // Sin rango declarado no se inventa 0–100: entra
            // genérico y la pantalla lo enseña en solo lectura.
            guard let minimo = property.minValue,
                  let maximo = property.maxValue else {
                return capacidadGenerica(for: property)
            }
            return .brightness(
                code: property.code,
                range: minimo...maximo,
                value: number
            )
        case "color-temperature":
            guard let minimo = property.minValue,
                  let maximo = property.maxValue else {
                return capacidadGenerica(for: property)
            }
            return .colorTemperature(
                code: property.code,
                range: minimo...maximo,
                value: number
            )
        case "temperature":
            // La especificación declara la unidad como `celsius` o
            // `fahrenheit`; en pantalla va el símbolo, no la palabra.
            // Sin unidad declarada no se supone °C: valor a secas.
            return .temperature(
                code: property.code, value: number,
                unit: Self.unidadVisible(property))
        case "relative-humidity":
            return .humidity(code: property.code, value: number)
        case "humidity":
            // «humidity» a secas solo es porcentaje si la
            // especificación declara esa unidad.
            guard Self.esPorcentaje(property) else {
                return capacidadGenerica(for: property)
            }
            return .humidity(code: property.code, value: number)
        case "battery-level", "battery":
            // No toda batería MIoT es un porcentaje: hay modelos que
            // la declaran enumerada (p. ej. 0 = llena, 1 = baja en el
            // sensor de puerta `xiaomi.magnet.03`). Pintar eso como
            // «batería 0 %» sería mentir; enumerada entra genérica
            // con su descripción declarada, en solo lectura si así
            // lo declara el acceso.
            if !property.valueList.isEmpty
                || !Self.esPorcentaje(property) {
                return capacidadGenerica(for: property)
            }
            return .battery(code: property.code, percentage: number)
        case "contact-state" where property.servicio == "magnet-sensor"
            && property.format == "bool":
            // Sensor de puerta/ventana: `contact-state` booleano del
            // servicio `magnet-sensor` (p. ej. `xiaomi.magnet.03`,
            // `lumi.sensor_magnet.aq2`). Verdadero = hay contacto =
            // cerrado; falso = abierto. Solo lectura siempre,
            // aunque la especificación lo declare escribible: un
            // sensor no se acciona. La polaridad sale del nombre
            // declarado; pendiente confirmarla con un sensor real.
            // Fuera de ese servicio el mismo nombre es otra cosa y
            // sigue genérico sin semántica de puerta.
            return .genericBool(
                code: property.code,
                value: property.value?.boolValue,
                writable: false
            )
        case "remaining-time", "left-time":
            // Solo se convierte si la unidad declarada lo dice;
            // suponer minutos sería inventar el tiempo restante.
            let segundos: Double? = switch property.unit {
            case "minutes", "minute", "min":
                number.map { $0 * 60 }
            case "seconds", "second", "s":
                number
            default:
                nil
            }
            guard segundos != nil || number == nil else {
                return capacidadGenerica(for: property)
            }
            return .appliance(ApplianceState(
                code: property.code,
                remainingSeconds: segundos,
                isRunning: number.map { $0 > 0 }
            ))
        case "door-state", "door-open":
            return .appliance(ApplianceState(
                code: property.code,
                doorOpen: property.value?.boolValue ?? number.map { $0 != 0 }
            ))
        case "occupancy", "presence", "human-presence":
            // Historial solo si la especificación declara la
            // propiedad legible, booleana y notificable: es lo
            // que `presenceEvents` sabe leer de las muestras
            // reportadas. Sin `notify` no se promete serie.
            return .presence(PresenceState(
                code: property.code,
                occupied: property.value?.boolValue ?? number.map { $0 != 0 },
                hasHistory: property.readable && property.notifiable
                    && property.format == "bool"
            ))
        case "electric-power":
            // Potencia instantánea que declara la especificación MIoT.
            return .energy(code: property.code, kind: .power, value: number, unit: property.unit)
        case "power-consumption":
            // Consumo acumulado, no potencia instantánea: en los enchufes
            // MIoT convive con `electric-power` como propiedad distinta
            // (p. ej. consumo en kWh frente a potencia en W). Se conserva
            // la unidad declarada, sin convertirla ni inventarla.
            return .energy(
                code: property.code, kind: .totalConsumption,
                value: number, unit: property.unit
            )
        case "voltage":
            return .energy(
                code: property.code, kind: .voltage,
                value: number, unit: property.unit
            )
        case "electric-current":
            return .energy(
                code: property.code, kind: .current,
                value: number, unit: property.unit
            )
        default:
            return capacidadGenerica(for: property)
        }
    }

    /// Servicio MIoT de clima: la semántica se decide por
    /// servicio y propiedad, nunca solo por propiedad (un
    /// `mode` de aspiradora no es modo de clima).
    static func esServicioClima(_ servicio: String) -> Bool {
        servicio.contains("air-conditioner")
            || servicio.contains("thermostat")
            || servicio.contains("climate")
    }

    /// Servicio MIoT de ventilador suelto. El `fan-level` del
    /// servicio de clima no entra: ese es el ventilador del aire
    /// y lo agrupa el perfil en Clima.
    static func esServicioVentilador(_ servicio: String) -> Bool {
        servicio.contains("fan") && !esServicioClima(servicio)
    }

    /// Servicio MIoT de persiana/cortina, con el mismo criterio.
    static func esServicioPersiana(_ servicio: String) -> Bool {
        servicio.contains("curtain") || servicio.contains("blind")
            || servicio.contains("shade") || servicio.contains("cover")
    }

    /// Capacidad genérica por tipo declarado (enumerado con su
    /// valor y descripción, booleano, texto o número con rango y
    /// unidad), sin semántica de familia: lo declarado que no se
    /// sabe interpretar se conserva y se enseña, no se descarta.
    private func capacidadGenerica(for property: XiaomiProperty) -> Capability {
        let number = property.value?.numberValue
        if !property.valueList.isEmpty {
            // El valor actual casa por el valor declarado, no por
            // la descripción: el selector enseña la etiqueta de
            // esa opción y al elegir se escribe su valor.
            var valores = property.valueList.map(\.etiqueta)
            var valorActual: String?
            if let valor = property.value {
                if let opcion = property.valueList.first(where: {
                    Self.coincideValorEnumerado($0.valor, valor)
                }) {
                    valorActual = opcion.etiqueta
                } else {
                    // El dispositivo devuelve un valor que la
                    // especificación no lista (modelo más nuevo
                    // que su especificación): se enseña como
                    // desconocido en vez de dejar el selector en
                    // blanco o fingir una opción. Elegirlo no
                    // escribe nada: `perform` lo rechaza por no
                    // estar declarado.
                    var desconocido = "Valor actual no declarado"
                        + " (\(Self.textoValorEnumerado(valor)))"
                    while valores.contains(desconocido) {
                        desconocido += " · actual"
                    }
                    valores.append(desconocido)
                    valorActual = desconocido
                }
            }
            return .genericEnum(
                code: property.code,
                value: valorActual,
                values: valores,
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

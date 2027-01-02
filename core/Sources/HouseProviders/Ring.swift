import Foundation

// Cliente de Ring (nube privada, sin vídeo en directo) para HouseProviders.
//
// Hechos de protocolo verificados en Home Assistant (Apache-2.0) y en
// python-ring-doorbell (LGPL-3.0: solo hechos de protocolo, sin copiar código):
// - Ring no ofrece API pública para cuentas de usuario; todo pasa por su nube
//   y puede cambiar sin aviso. No hay control local.
// - OAuth: POST https://oauth.ring.com/oauth/token con grant_type=password,
//   scope=client y el client_id público de la app oficial; si la cuenta exige
//   verificación, responde HTTP 412 y se reintenta con cabeceras 2fa-support
//   y 2fa-code. La renovación usa grant_type=refresh_token y el refresh token
//   rota: hay que persistir cada rotación o la sesión muere.
// - Cada petición lleva cabecera hardware_id estable: registrar un cliente
//   nuevo en cada arranque llena los dispositivos autorizados de la cuenta.
// - Sesión: POST /clients_api/session. Listado: GET /clients_api/ring_devices
//   con doorbots, authorized_doorbots, stickup_cams, chimes y other.
// - Acciones: floodlight_light_on/off, siren_on/off, play_sound del chime,
//   volumen por ajustes, motion_detection_enabled por PATCH de settings y
//   unlock_door del intercom por device_rpc. En ese mismo PATCH, dentro de
//   motion_settings, constan advanced_motion_detection_enabled y
//   advanced_motion_detection_human_only_mode (tipos públicos de
//   ring-client-api: CameraData.settings los declara en el listado y
//   CameraDeviceSettingsData.motion_settings los escribe); solo se ofrecen
//   si el listado los trae como booleanos en una familia de vídeo.
// - Instantánea: GET https://app-snaps.ring.com/snapshots/next/<id>.
//   Historial: GET /clients_api/doorbots/<id>/history; grabación de un
//   evento (también la más reciente): GET /clients_api/dings/<id>/share/play
//   con el identificador del evento tal como lo lista el historial.
//   El directo es WebRTC con señalización propia y queda fuera de esta tanda.

/// Respuesta HTTP mínima que necesita el cliente Ring.
public struct RingHTTPResponse: Sendable {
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
public protocol RingHTTPTransport: Sendable {
    func send(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?
    ) async throws -> RingHTTPResponse
}

/// Transporte real con URLSession.
public struct RingURLSessionTransport: RingHTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?
    ) async throws -> RingHTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw RingError.respuestaInvalida
        }
        var responseHeaders: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String {
                responseHeaders[name] = value
            }
        }
        return RingHTTPResponse(
            statusCode: http.statusCode,
            headers: responseHeaders,
            body: data
        )
    }
}

/// Reloj inyectable para caducidades, sondeo y backoff sin esperar en pruebas.
public protocol RingClock: Sendable {
    func now() -> Date
    func sleep(seconds: TimeInterval) async
}

/// Reloj real del sistema.
public struct RingSystemClock: RingClock {
    public init() {}
    public func now() -> Date { Date() }
    public func sleep(seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// Errores del cliente Ring, con mensaje listo para la interfaz.
public enum RingError: Error, Equatable, LocalizedError, Sendable {
    /// La cuenta exige código de verificación: reintentar el login con código.
    case necesitaCodigoVerificacion
    case credencialesRechazadas
    case faltaConexion
    case sesionCaducada
    case bloqueado(segundos: Int)
    case http(Int)
    case respuestaInvalida
    case dispositivoNoEncontrado(String)
    case accionNoDisponible(String)
    case videoEnDirectoPendiente

    public var errorDescription: String? {
        switch self {
        case .necesitaCodigoVerificacion:
            return "Ring pide un código de verificación; introdúcelo para terminar de conectar la cuenta."
        case .credencialesRechazadas:
            return "Ring ha rechazado el usuario, la contraseña o el código de verificación."
        case .faltaConexion:
            return "La cuenta de Ring aún no está conectada."
        case .sesionCaducada:
            return "La sesión de Ring ha caducado; vuelve a conectar la cuenta."
        case .bloqueado(let segundos):
            return "Ring bloquea las peticiones durante \(textoCantidadSegundos(segundos)); espera antes de reintentar."
        case .http(let codigo):
            return "Ring ha respondido con un error HTTP \(codigo)."
        case .respuestaInvalida:
            return "Ring ha devuelto una respuesta que no se entiende."
        case .dispositivoNoEncontrado(let id):
            return "No se encuentra el dispositivo \(id) en la cuenta de Ring."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en este dispositivo de Ring: \(detalle)."
        case .videoEnDirectoPendiente:
            return "El vídeo en directo de Ring está pendiente de implementar; de momento hay instantánea e historial."
        }
    }
}

/// Evento de timbre, movimiento o desbloqueo, venga de sondeo o de push.
public struct RingEvent: Identifiable, Equatable, Sendable {
    public var id: String
    public var deviceID: String?
    /// Tipo tal como lo declara Ring: ding, motion, intercom_unlock, etc.
    public var kind: String
    public var raw: [String: JSONValue]

    public init(
        id: String,
        deviceID: String? = nil,
        kind: String,
        raw: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.deviceID = deviceID
        self.kind = kind
        self.raw = raw
    }
}

/// Fuente futura de eventos push de Ring.
///
/// El push real exige registrar el cliente en el servicio de notificaciones
/// de Ring; queda preparado el contrato y la ingesta con deduplicación, pero
/// esta tanda solo sondea. Quien implemente push entregará eventos por aquí
/// y llamará a `ingestPushEvent` del proveedor.
public protocol RingPushEventSource: Sendable {
    func events() -> AsyncStream<RingEvent>
}

/// Dispositivo Ring ya leído, con su familia y payload para las acciones.
struct RingDeviceRecord: Sendable {
    var id: String
    /// Categoría del listado: doorbots, stickup_cams, chimes, other, etc.
    var family: String
    var kind: String?
    var raw: [String: JSONValue]
    var device: ProviderDevice
}

/// Sesión Ring persistible: refresh token y hardwareID juntos, para que el
/// identificador estable no se pierda entre arranques.
public struct RingSession: Codable, Equatable, Sendable {
    public var refreshToken: String
    public var hardwareID: String
    public init(refreshToken: String, hardwareID: String) {
        self.refreshToken = refreshToken
        self.hardwareID = hardwareID
    }
}

/// Cliente de la cuenta Ring, sin vídeo en directo.
///
/// La contraseña solo existe como parámetro de `login` y no se guarda: tras
/// conectar, lo único persistente es el refresh token (notificado por el
/// callback en cada rotación para que la app lo guarde en el llavero) y el
/// identificador de hardware estable que inyecta la app.
public actor RingProvider: DeviceProvider {
    public var providerID: ProviderID { .ring }

    private let transport: RingHTTPTransport
    private let clock: RingClock
    private let hardwareID: String
    private let onRefreshTokenUpdated: @Sendable (String) -> Void
    private let onSessionUpdated: @Sendable (RingSession?) -> Void
    private let minPollInterval: TimeInterval

    private var accessToken: String?
    private var accessTokenExpiresAt: Date?
    private var refreshToken: String?
    private var sessionCreated = false
    private var records: [String: RingDeviceRecord] = [:]
    private var lastDiscoveryAt: Date?
    private var lastEventPollAt: Date?
    private var lastEvents: [RingEvent] = []
    private var blockedUntil: Date?
    private var consecutiveRateLimits = 0

    private static let oauthURL = URL(string: "https://oauth.ring.com/oauth/token")!
    private static let apiBase = "https://api.ring.com"
    private static let snapshotBase = "https://app-snaps.ring.com"
    /// Identificador público de cliente de la app oficial; no es un secreto,
    /// pero usarlo no convierte a House Control en app oficial de Ring.
    private static let clientID = "ring_official_android"

    public init(
        refreshToken: String? = nil,
        hardwareID: String,
        transport: RingHTTPTransport = RingURLSessionTransport(),
        clock: RingClock = RingSystemClock(),
        minPollInterval: TimeInterval = 60,
        onRefreshTokenUpdated: @escaping @Sendable (String) -> Void = { _ in },
        onSessionUpdated: @escaping @Sendable (RingSession?) -> Void = { _ in }
    ) {
        // Un token guardado vacío o solo espacios no es una
        // sesión: tratarlo como ausente en vez de enviarlo en
        // la renovación y fingir que hay sesión que reanudar.
        self.refreshToken = refreshToken.flatMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : $0
        }
        self.hardwareID = hardwareID
        self.transport = transport
        self.clock = clock
        self.minPollInterval = minPollInterval
        self.onRefreshTokenUpdated = onRefreshTokenUpdated
        self.onSessionUpdated = onSessionUpdated
    }

    /// Sesión actual para persistir junto al hardwareID, si hay token.
    public var session: RingSession? {
        refreshToken.map { RingSession(refreshToken: $0, hardwareID: hardwareID) }
    }

    // MARK: - Conexión

    /// Conecta con usuario y contraseña; si Ring exige verificación, lanza
    /// `necesitaCodigoVerificacion` y la app reintenta pasando el código.
    /// La contraseña no se conserva tras la llamada.
    public func login(username: String, password: String, code: String? = nil) async throws {
        var headers = baseHeaders()
        if let code, !code.isEmpty {
            headers["2fa-support"] = "true"
            headers["2fa-code"] = code
        }
        let body = formBody([
            ("grant_type", "password"),
            ("username", username),
            ("password", password),
            ("scope", "client"),
            ("client_id", Self.clientID),
        ])
        let response = try await sendOAuth(body: body, headers: headers)
        if response.statusCode == 412 {
            throw RingError.necesitaCodigoVerificacion
        }
        try acceptTokenResponse(response, isLogin: true)
        try await createSession()
    }

    /// Reanuda la sesión guardada renovando el token; sin refresh token,
    /// la app debe llamar antes a `login`.
    public func connect() async throws {
        if accessToken != nil, sessionCreated { return }
        guard refreshToken != nil else { throw RingError.faltaConexion }
        try await refreshAccessToken()
        try await createSession()
    }

    public func disconnect() async {
        accessToken = nil
        accessTokenExpiresAt = nil
        sessionCreated = false
        records = [:]
        lastDiscoveryAt = nil
        lastEventPollAt = nil
        lastEvents = []
    }

    private func createSession() async throws {
        let payload: [String: JSONValue] = [
            "device": .object([
                "hardware_id": .string(hardwareID),
                "metadata": .object([
                    "api_version": .string("11"),
                    "device_model": .string("House Control"),
                ]),
                "os": .string("android"),
            ]),
        ]
        _ = try await query(method: "POST", path: "/clients_api/session", json: payload)
        sessionCreated = true
    }

    private func refreshAccessToken() async throws {
        guard let refreshToken else { throw RingError.sesionCaducada }
        let body = formBody([
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("scope", "client"),
            ("client_id", Self.clientID),
        ])
        let response = try await sendOAuth(body: body, headers: baseHeaders())
        try acceptTokenResponse(response, isLogin: false)
    }

    private func sendOAuth(body: Data, headers: [String: String]) async throws -> RingHTTPResponse {
        try checkBlocked()
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/x-www-form-urlencoded"
        let basic = Data("\(Self.clientID):".utf8).base64EncodedString()
        allHeaders["Authorization"] = "Basic \(basic)"
        let response = try await transport.send(
            method: "POST", url: Self.oauthURL, headers: allHeaders, body: body
        )
        if response.statusCode == 429 {
            throw registerRateLimit(response)
        }
        consecutiveRateLimits = 0
        return response
    }

    private func acceptTokenResponse(_ response: RingHTTPResponse, isLogin: Bool) throws {
        guard response.statusCode == 200 else {
            if response.statusCode == 400 || response.statusCode == 401 {
                throw isLogin ? RingError.credencialesRechazadas : RingError.sesionCaducada
            }
            throw RingError.http(response.statusCode)
        }
        let object = try jsonObject(response.body)
        guard let token = object["access_token"]?.stringValue,
              !token.trimmingCharacters(
                  in: .whitespacesAndNewlines).isEmpty else {
            throw RingError.respuestaInvalida
        }
        accessToken = token
        // Sin `expires_in` declarado no se inventa una caducidad:
        // queda sin fecha y el 401 de `query` renueva si hace falta.
        accessTokenExpiresAt = object["expires_in"]?.numberValue
            .map { clock.now().addingTimeInterval($0) }
        // Rotación vacía o solo espacios: se ignora como si la
        // clave no viniera. Aceptarla sobrescribía el token
        // bueno en memoria y lo mandaba a persistir, matando
        // la sesión guardada de cámaras y timbres y obligando
        // a entrar de nuevo con verificación.
        if let newRefresh = object["refresh_token"]?.stringValue,
           !newRefresh.trimmingCharacters(
               in: .whitespacesAndNewlines).isEmpty,
           newRefresh != refreshToken {
            refreshToken = newRefresh
            onRefreshTokenUpdated(newRefresh)
            onSessionUpdated(
                RingSession(refreshToken: newRefresh, hardwareID: hardwareID)
            )
        }
    }

    // MARK: - Descubrimiento

    public func discoverDevices() async throws -> [ProviderDevice] {
        try await ensureConnected()
        let response = try await query(method: "GET", path: "/clients_api/ring_devices")
        let root = try jsonObject(response.body)
        // Un 200 sin ninguna categoría array (objeto de error o
        // categorías no-array) no es «sin dispositivos»: lanzar
        // antes de tocar los conocidos ni el instante del
        // descubrimiento. Con al menos una categoría array, las
        // claves extra no-array se ignoran como metadatos; las
        // categorías presentes con arrays vacíos sí son una
        // cuenta sin dispositivos.
        let hayCategoria = root.values.contains { valor in
            if case .array = valor { return true }
            return false
        }
        if !root.isEmpty, !hayCategoria {
            throw RingError.respuestaInvalida
        }
        var found: [String: RingDeviceRecord] = [:]
        var entradas = 0
        // Familia por categoría del listado; cualquier categoría nueva entra
        // igual como genérica, sin lista cerrada.
        for (family, value) in root {
            guard case .array(let items) = value else { continue }
            entradas += items.count
            for item in items {
                guard case .object(let raw) = item,
                      let record = makeRecord(family: family, raw: raw)
                else { continue }
                found[record.id] = record
            }
        }
        // Categorías con entradas y ninguna legible (no-objetos o
        // sin identificador) tampoco son «sin dispositivos»:
        // lanzar antes de borrar los conocidos ni marcar el
        // descubrimiento como hecho. Si alguna entrada se lee,
        // el listado parcial legible se acepta como hasta ahora.
        if entradas > 0, found.isEmpty {
            throw RingError.respuestaInvalida
        }
        records = found
        lastDiscoveryAt = clock.now()
        return found.values.map(\.device).sorted { $0.name < $1.name }
    }

    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        if let lastDiscoveryAt,
           clock.now().timeIntervalSince(lastDiscoveryAt) < minPollInterval,
           !records.isEmpty {
            return filteredDevices(deviceIDs)
        }
        let devices = try await discoverDevices()
        _ = try? await pollEvents()
        if deviceIDs.isEmpty { return devices }
        return devices.filter { deviceIDs.contains($0.id) }
    }

    private func filteredDevices(_ deviceIDs: [String]) -> [ProviderDevice] {
        let devices = records.values.map(\.device).sorted { $0.name < $1.name }
        if deviceIDs.isEmpty { return devices }
        return devices.filter { deviceIDs.contains($0.id) }
    }

    /// Identificador tal como lo declara la cuenta: texto no vacío o
    /// entero exacto positivo. Un número fraccionario truncado con
    /// `Int(...)` apuntaría a otro dispositivo u evento, uno enorme
    /// tumbaría la app en la conversión y un texto vacío no
    /// identifica nada: ninguno de los tres es un identificador.
    static func identificador(_ valor: JSONValue?) -> String? {
        if let numero = valor?.numberValue {
            guard let entero = Int(exactly: numero), entero > 0
            else { return nil }
            return String(entero)
        }
        guard let texto = valor?.stringValue else { return nil }
        let limpio = texto.trimmingCharacters(in: .whitespaces)
        return limpio.isEmpty ? nil : limpio
    }

    private func makeRecord(family: String, raw: [String: JSONValue]) -> RingDeviceRecord? {
        guard let id = Self.identificador(raw["id"])
        else { return nil }
        let kind = raw["kind"]?.stringValue
        let name = raw["description"]?.stringValue
            ?? raw["name"]?.stringValue
            ?? kind
            ?? "Dispositivo Ring"
        let settings = objectValue(raw["settings"])
        let health = objectValue(raw["health"])
        var capabilities: [Capability] = []

        let isVideoFamily = ["doorbots", "authorized_doorbots", "stickup_cams"].contains(family)
        let isIntercom = esIntercom(kind: kind, settings: settings)
        if isVideoFamily || kind == "intercom_handset_video" {
            capabilities.append(.camera(
                privacy: nil,
                nightVision: nil,
                motionDetection: settings["motion_detection_enabled"]?.boolValue,
                // `features.show_recordings` no dice que esté
                // grabando ahora: declara que la cuenta muestra
                // grabaciones de este dispositivo. Como
                // `recording` se enseñaba «grabando» en presente,
                // un dato falso; va aparte, en solo lectura,
                // justo debajo.
                recording: nil,
                panTilt: false
            ))
            // Instantánea e historial ya los sabe pedir el cliente
            // (`snapshot`, `history`): se declaran para que la pantalla
            // única de cámara/mirilla los ofrezca. Sin intercomunicación
            // declarada: el directo WebRTC sigue pendiente y no se finge.
            // `canChime` queda a false porque el chime interior ya va
            // como genérico escribible, no por esta capacidad.
            capabilities.append(.doorViewer(DoorViewerState(
                hasEventHistory: true, hasSnapshot: true,
                hasActiveEvents: true
            )))
            // Grabaciones que la cuenta declara mostrar
            // (`features.show_recordings`): dato de solo lectura
            // con su papel en la sección Cámara; es lo que
            // habilita reproducir el vídeo de un evento, no un
            // estado de grabación actual. Campo presente sin
            // booleano entra «sin dato»; sin el campo, no hay
            // fila ni se ofrece reproducción por esta vía.
            let caracteristicas = objectValue(raw["features"])
            if caracteristicas["show_recordings"] != nil {
                capabilities.append(.genericBool(
                    code: "ring_show_recordings",
                    value: caracteristicas["show_recordings"]?.boolValue,
                    writable: false
                ))
            }
        }
        // Batería declarada aunque su valor no conste o no sea un
        // porcentaje válido: entra «sin dato» en vez de
        // desaparecer, igual que en Xiaomi y Aqara. Sin el campo
        // en el listado (cámara cableada) no hay fila que fingir.
        if raw["battery_life"] != nil || raw["battery_life_2"] != nil {
            capabilities.append(.battery(
                code: "battery_life",
                percentage: batteryPercentage(raw)))
        }
        // Señal wifi declarada aunque su valor no conste como
        // número: entra «sin dato» en vez de desaparecer, igual
        // que la batería. Sin el campo no hay fila que fingir.
        if health["latest_signal_strength"] != nil
            || raw["wifi_signal_strength"] != nil {
            capabilities.append(.sensor(
                code: "wifi_rssi",
                value: health["latest_signal_strength"]?.numberValue
                    ?? raw["wifi_signal_strength"]?.numberValue,
                unit: "dBm"))
        }
        // Solo «on»/«off» declaran estado escribible; cualquier
        // otro valor declarado es «sin dato» en solo lectura: no
        // se enseña como apagado, no desaparece y no se ofrece
        // un interruptor que `perform` luego escriba igual.
        if raw["led_status"] != nil {
            let led = raw["led_status"]?.stringValue
            if led == "on" || led == "off" {
                capabilities.append(.power(
                    code: "ring_light", channel: nil,
                    isOn: led == "on"))
            } else {
                capabilities.append(.genericBool(
                    code: "ring_light", value: nil, writable: false))
            }
        }
        if raw["siren_status"] != nil {
            let siren = objectValue(raw["siren_status"])["seconds_remaining"]?.numberValue
            // Capacidad de sirena tipada, la misma que emite el mapeador
            // común: la pantalla de familia la enseña en su sección
            // «Sirena» con confirmación previa, en vez de como genérico
            // «Ring siren» en «Más controles» y sin confirmar. El código
            // no cambia (`ring_siren`), así que la acción sigue siendo la
            // de siempre en `perform`. `seconds_remaining` solo prueba si
            // está sonando; no es la duración configurada, así que
            // `duracionSegundos` queda sin declarar y no se inventa.
            // Sirena declarada sin segundos que consten: «sin
            // dato» en solo lectura (sin código escribible), no
            // apagada fingida ni fila desaparecida; la vista la
            // enseña como dato y `perform` la rechaza. Un
            // `seconds_remaining` negativo tampoco es un estado
            // válido (0 sí: apagada): no se pinta apagada ni se
            // ofrece escribible.
            let segundos = siren.flatMap { $0 >= 0 ? $0 : nil }
            capabilities.append(.siren(SirenState(
                code: "ring_siren", encendida: segundos.map { $0 > 0 },
                codigo: segundos == nil ? nil : "ring_siren"
            )))
        }
        if settings["motion_detection_enabled"] != nil, !isVideoFamily {
            // Declarada sin booleano: «sin dato» en solo lectura,
            // no interruptor que luego se escriba igual.
            let deteccion = settings["motion_detection_enabled"]?.boolValue
            capabilities.append(.genericBool(
                code: "ring_motion_detection",
                value: deteccion,
                writable: deteccion != nil
            ))
        }
        // Detección base declarada en una cámara/timbre sin
        // booleano: la capacidad `.camera` la lleva sin valor y
        // la pantalla no pinta fila, así que el ajuste
        // desaparecía pese a constar en `settings`. Entra
        // «sin dato» en solo lectura en «Más controles» (título
        // ya legible) y escribirla se rechaza en `perform`.
        // Con booleano manda el interruptor de la sección
        // Cámara y no se duplica fila.
        if (isVideoFamily || kind == "intercom_handset_video"),
           settings["motion_detection_enabled"] != nil,
           settings["motion_detection_enabled"]?.boolValue == nil {
            capabilities.append(.genericBool(
                code: "ring_motion_detection",
                value: nil, writable: false
            ))
        }
        // Detección avanzada y «solo personas»: si la cuenta los
        // declara en `settings` de una cámara/timbre. Con
        // booleano son interruptores escribibles; declarados
        // sin booleano quedan «sin dato» en solo lectura en
        // vez de desaparecer, y sin el campo no hay fila. La
        // escritura va por el mismo PATCH de ajustes de movimiento
        // que ya usa `motion_detection_enabled` (ver `perform`).
        if isVideoFamily || kind == "intercom_handset_video" {
            let ajustesMovimiento: [(campo: String, codigo: String)] = [
                ("advanced_motion_detection_enabled",
                 "ring_advanced_motion_detection"),
                ("advanced_motion_detection_human_only_mode",
                 "ring_people_only_motion"),
            ]
            for ajuste in ajustesMovimiento
            where settings[ajuste.campo] != nil {
                let valor = settings[ajuste.campo]?.boolValue
                capabilities.append(.genericBool(
                    code: ajuste.codigo,
                    value: valor, writable: valor != nil
                ))
            }
            // Ajustes de cámara que la cuenta ya declara en
            // `settings` y hasta ahora se descartaban en silencio.
            // Constan en los tipos públicos de ring-client-api
            // (`settings.motion_zones.sensitivity`,
            // `enable_audio_recording`, `motion_announcement` y
            // `live_view_disabled`), la misma fuente ya citada para
            // la detección avanzada. Se enseñan en solo lectura en
            // «Más controles»: no consta en el cliente la escritura
            // de ninguno, así que no se ofrece interruptor ni
            // deslizador que la nube pudiera rechazar, y la
            // sensibilidad va sin rango porque la cuenta no lo
            // declara. Campo presente sin valor booleano/numérico
            // válido entra «sin dato», no desaparece ni se finge;
            // sin el campo no hay fila.
            let zonas = objectValue(settings["motion_zones"])
            if zonas["sensitivity"] != nil {
                capabilities.append(.genericNumber(
                    code: "ring_motion_sensitivity",
                    value: zonas["sensitivity"]?.numberValue,
                    range: nil, unit: nil, writable: false
                ))
            }
            let ajustesDeclarados: [(campo: String, codigo: String)] = [
                ("enable_audio_recording", "ring_audio_recording"),
                ("motion_announcement", "ring_motion_warning"),
                ("live_view_disabled", "ring_live_view_disabled"),
            ]
            for ajuste in ajustesDeclarados
            where settings[ajuste.campo] != nil {
                capabilities.append(.genericBool(
                    code: ajuste.codigo,
                    value: settings[ajuste.campo]?.boolValue,
                    writable: false
                ))
            }
        }
        if settings["doorbell_volume"] != nil {
            // La cuenta declara el valor pero no su rango: se enseña
            // en solo lectura y no se ofrece escritura con un
            // deslizador inventado (antes la interfaz caía a 0–100 y
            // podía mandar valores fuera de lo que Ring espera).
            // Cuando conste el rango real con cuenta real, se
            // declara aquí y vuelve a ser escribible. Campo
            // presente sin número válido entra «sin dato». El
            // volumen del Chime sí declara rango (0–11, abajo).
            capabilities.append(.genericNumber(
                code: "ring_volume",
                value: settings["doorbell_volume"]?.numberValue,
                range: nil, unit: nil, writable: false
            ))
        } else if settings["volume"] != nil {
            // El rango 0–11 consta para el Chime; un `volume` en
            // otra familia no hereda ese rango ni su escritura.
            let esChime = family == "chimes"
            let volume = settings["volume"]?.numberValue
            capabilities.append(.genericNumber(
                code: "ring_volume", value: volume,
                range: esChime ? 0...11 : nil, unit: nil,
                writable: esChime && volume != nil
            ))
        }
        let chimeSettings = objectValue(settings["chime_settings"])
        if let enabled = chimeSettings["enable"] {
            // Declarado sin booleano ni número válido consta
            // «sin dato» en solo lectura: no se ofrece un
            // interruptor sin estado que escribir a ciegas.
            let valor = enabled.boolValue
                ?? enabled.numberValue.map { $0 != 0 }
            capabilities.append(.genericBool(
                code: "ring_in_home_chime",
                value: valor,
                writable: valor != nil
            ))
        }
        if family == "chimes" {
            capabilities.append(.genericEnum(
                code: "ring_chime_sound", value: nil,
                values: ["ding", "motion"], writable: true
            ))
        }
        if isIntercom {
            capabilities.append(.lock(code: "ring_intercom_open", isLocked: nil, writable: true))
        }
        if raw["subscribed_motions"] != nil {
            capabilities.append(.genericBool(
                code: "ring_motion_events",
                value: raw["subscribed_motions"]?.boolValue,
                writable: false
            ))
        }
        if capabilities.isEmpty {
            capabilities.append(.unknown(
                code: kind ?? family, type: family,
                value: kind.map(JSONValue.string)
            ))
        }

        let device = ProviderDevice(
            provider: .ring,
            id: id,
            name: name,
            // `location_id` es un identificador, no el nombre de la
            // casa: no se enseña como casa. Queda en `raw` hasta que
            // conste la llamada que resuelve el nombre de la ubicación.
            homeName: nil,
            category: family,
            productName: kind,
            isOnline: raw["online"]?.boolValue ?? health["online"]?.boolValue,
            capabilities: capabilities,
            raw: raw
        )
        return RingDeviceRecord(id: id, family: family, kind: kind, raw: raw, device: device)
    }

    private func batteryPercentage(_ raw: [String: JSONValue]) -> Double? {
        // Un porcentaje fuera de 0–100 no es un dato enseñable:
        // se trata como sin dato, no se recorta ni se inventa.
        func valida(_ valor: Double?) -> Double? {
            guard let valor, (0...100).contains(valor) else { return nil }
            return valor
        }
        let first = valida(raw["battery_life"]?.numberValue)
        let second = valida(raw["battery_life_2"]?.numberValue)
        switch (first, second) {
        case let (a?, b?): return min(a, b)
        case let (a?, nil): return a
        case let (nil, b?): return b
        case (nil, nil): return nil
        }
    }

    // MARK: - Eventos e historial

    /// Sondea los eventos activos respetando el intervalo mínimo; si aún no
    /// toca, devuelve los últimos conocidos sin pedir nada a Ring.
    public func pollEvents() async throws -> [RingEvent] {
        if let lastEventPollAt,
           clock.now().timeIntervalSince(lastEventPollAt) < minPollInterval {
            return lastEvents
        }
        try await ensureConnected()
        let response = try await query(method: "GET", path: "/clients_api/dings/active")
        // Parsear antes de tocar el estado: una respuesta ilegible
        // (200 con objeto de error o no-JSON) no es «sin eventos»,
        // no borra los conocidos y no consume el intervalo mínimo,
        // para que el reintento pueda volver a pedir.
        let eventos = try parseEvents(response.body)
        lastEventPollAt = clock.now()
        // `dings/active` es la foto del momento, no un historial: la
        // lista sustituye a la anterior para que una llamada ya
        // terminada no siga enseñándose como activa. Un evento que
        // solo hubiera llegado por push y ya no conste activo sale
        // también; si sigue activo, la cuenta lo lista aquí.
        var seen = Set<String>()
        lastEvents = eventos.filter {
            seen.insert($0.id).inserted
        }
        return lastEvents
    }

    /// Eventos activos ahora mismo en este dispositivo, desde el
    /// sondeo ya existente de `dings/active` (sin petición nueva ni
    /// payload inventado). Solo se atribuye un evento si la cuenta
    /// declara su `doorbot_id` y coincide con este dispositivo, y
    /// solo se enseña si su fecha consta en un formato conocido,
    /// igual que en el historial: sin fecha legible no se inventa
    /// una hora. Sin verificar con cuenta real.
    public func activeDoorEvents(deviceID: String) async throws -> [DoorEvent] {
        _ = try await record(for: deviceID)
        let events = try await pollEvents()
        return events.compactMap { event in
            guard event.deviceID == deviceID,
                  let date = Self.eventDate(in: event.raw)
            else { return nil }
            return DoorEvent(id: event.id, date: date, kind: event.kind)
        }
        .sorted { $0.date > $1.date }
    }

    /// Ingesta de un evento push futuro, deduplicado por identificador.
    public func ingestPushEvent(_ event: RingEvent) {
        lastEvents = mergeEvents(lastEvents, [event])
    }

    /// Historial de un dispositivo, si su familia lo ofrece.
    public func history(deviceID: String, limit: Int = 20) async throws -> [RingEvent] {
        let record = try await record(for: deviceID)
        guard ["doorbots", "authorized_doorbots", "stickup_cams", "other"].contains(record.family)
        else {
            throw RingError.accionNoDisponible("este dispositivo no tiene historial")
        }
        let response = try await query(
            method: "GET",
            path: "/clients_api/doorbots/\(record.id)/history?limit=\(max(1, limit))"
        )
        return try parseEvents(response.body)
    }

    /// Eventos de visita para la pantalla de familia, desde el historial.
    ///
    /// La fecha solo se enseña si consta en el payload en un formato
    /// conocido (ISO 8601 o epoch en segundos/milisegundos, en
    /// `created_at` y claves equivalentes). Un evento sin fecha legible
    /// no se inventa ni se coloca en el rango: se descarta de esta
    /// lista, y la interfaz avisa de esa posibilidad al enseñar vacío.
    /// Sin verificar con cuenta real qué formato devuelve hoy Ring.
    public func doorEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [DoorEvent] {
        let events = try await history(deviceID: deviceID, limit: 50)
        var seen = Set<String>()
        return events.compactMap { event in
            guard seen.insert(event.id).inserted else { return nil }
            guard let date = Self.eventDate(in: event.raw),
                  date >= query.from, date <= query.to
            else { return nil }
            // La grabación de este evento se pide aparte por su
            // identificador (`recordingURL`); la instantánea por
            // evento no consta en el payload y no se afirma.
            return DoorEvent(id: event.id, date: date, kind: event.kind)
        }
        .sorted { $0.date > $1.date }
    }

    /// Fecha del evento si consta en un formato conocido; nil si no.
    private static func eventDate(in raw: [String: JSONValue]) -> Date? {
        for key in ["created_at", "createdAt", "timestamp", "time", "date"] {
            guard let value = raw[key] else { continue }
            if let number = value.numberValue {
                // Epoch en segundos o en milisegundos según magnitud.
                let seconds = number > 10_000_000_000 ? number / 1000 : number
                if seconds > 0 {
                    return Date(timeIntervalSince1970: seconds)
                }
            }
            guard let text = value.stringValue, !text.isEmpty else { continue }
            if let epoch = Double(text), epoch > 0 {
                let seconds = epoch > 10_000_000_000 ? epoch / 1000 : epoch
                return Date(timeIntervalSince1970: seconds)
            }
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime,
                                        .withFractionalSeconds]
            if let date = fractional.date(from: text) { return date }
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: text) { return date }
        }
        return nil
    }

    /// Lista de eventos tal como la declara la cuenta. Un array
    /// vacío legítimo es «sin eventos»; cualquier otra cosa (objeto
    /// de error, no-JSON) es respuesta inválida, nunca vacío fingido.
    /// Un array con entradas y ninguna legible (no-objetos o sin
    /// identificador) tampoco es «sin eventos»: si no, el sondeo
    /// borraría los activos conocidos y consumiría el intervalo.
    private func parseEvents(_ body: Data) throws -> [RingEvent] {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: body),
              case .array(let items) = value
        else { throw RingError.respuestaInvalida }
        let eventos: [RingEvent] = items.compactMap { item in
            guard case .object(let raw) = item else { return nil }
            guard let id = Self.identificador(raw["id"]) else { return nil }
            return RingEvent(
                id: id,
                deviceID: Self.identificador(raw["doorbot_id"]),
                kind: raw["kind"]?.stringValue ?? "desconocido",
                raw: raw
            )
        }
        if !items.isEmpty, eventos.isEmpty {
            throw RingError.respuestaInvalida
        }
        return eventos
    }

    private func mergeEvents(_ old: [RingEvent], _ new: [RingEvent]) -> [RingEvent] {
        var seen = Set(old.map(\.id))
        var result = old
        for event in new where !seen.contains(event.id) {
            seen.insert(event.id)
            result.append(event)
        }
        return result
    }

    // MARK: - Instantánea y grabaciones

    /// Instantánea JPEG reciente del dispositivo, si Ring la ofrece.
    public func snapshot(deviceID: String) async throws -> Data {
        let record = try await record(for: deviceID)
        guard record.device.capabilities.contains(where: {
            if case .camera = $0 { return true }
            return false
        }) else {
            throw RingError.accionNoDisponible("este dispositivo no tiene cámara")
        }
        let oldestMs = Int((clock.now().timeIntervalSince1970 - 30) * 1000)
        let path = "/snapshots/next/\(record.id)?after-ms=\(oldestMs)&max-wait-ms=10000&extras=force"
        let response = try await query(
            method: "GET", path: path, base: Self.snapshotBase, allowNotFound: true
        )
        if response.statusCode == 200, Self.esImagen(response.body) {
            return response.body
        }
        // Respaldo de las notas: la última instantánea guardada. Un
        // 200 que no es imagen (objeto de error, HTML) no bloquea
        // el respaldo ni se devuelve como foto.
        let respaldo = try await query(
            method: "GET", path: "/clients_api/snapshots/image/\(record.id)",
            allowNotFound: true)
        if respaldo.statusCode == 200, Self.esImagen(respaldo.body) {
            return respaldo.body
        }
        throw RingError.accionNoDisponible("Ring no ha devuelto instantánea ahora mismo")
    }

    /// Imagen de verdad por su cabecera (JPEG o PNG, los formatos
    /// que la cuenta devuelve para instantáneas); cualquier otro
    /// cuerpo 200 no es una foto.
    static func esImagen(_ datos: Data) -> Bool {
        let cabecera = [UInt8](datos.prefix(8))
        if cabecera.count >= 3, cabecera[0] == 0xFF,
           cabecera[1] == 0xD8, cabecera[2] == 0xFF {
            return true
        }
        return cabecera == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    }

    /// Vía genérica del protocolo: la instantánea de `snapshot`, con su
    /// error claro si Ring no devuelve imagen ahora mismo.
    public func snapshotImage(deviceID: String) async throws -> Data? {
        try await snapshot(deviceID: deviceID)
    }

    /// URL temporal de la grabación de un evento concreto del
    /// historial, por la misma vía ya conocida de `share/play` con
    /// el identificador tal como lo lista el historial de este
    /// dispositivo. Si el evento no consta en ese historial, no se
    /// pide nada: la grabación no se atribuye a este dispositivo
    /// sin evidencia. Nil si la cuenta no devuelve URL reproducible
    /// (sin plan de grabación o evento sin vídeo guardado).
    /// Sin verificar con cuenta real.
    public func recordingURL(
        deviceID: String, eventID: String
    ) async throws -> URL? {
        let events = try await history(deviceID: deviceID, limit: 50)
        guard events.contains(where: { $0.id == eventID }) else {
            throw RingError.accionNoDisponible(
                "ese evento no consta en el historial de este dispositivo")
        }
        return try await recordingURL(eventID: eventID)
    }

    /// URL temporal de la última grabación, si hay historial con
    /// fecha legible y plan que la guarde. La más reciente se elige
    /// por la fecha que declara cada evento, no por el orden de la
    /// lista: si ningún evento trae fecha legible, no consta cuál
    /// es la última y se devuelve nil en vez de enseñar otra como
    /// si lo fuera.
    public func lastRecordingURL(deviceID: String) async throws -> URL? {
        let events = try await history(deviceID: deviceID, limit: 50)
        let fechados = events.compactMap { event in
            Self.eventDate(in: event.raw).map { (event: event, date: $0) }
        }
        guard let ultimo = fechados.max(by: { $0.date < $1.date }) else {
            return nil
        }
        return try await recordingURL(eventID: ultimo.event.id)
    }

    /// Vía común de reproducción compartida de un evento; el
    /// identificador se valida como componente de ruta antes de
    /// interpolarlo, sin inventar ningún campo de la respuesta:
    /// solo se acepta la `url` que declare la cuenta.
    private func recordingURL(eventID: String) async throws -> URL? {
        guard !eventID.isEmpty,
              eventID.allSatisfy({ $0.isLetter || $0.isNumber
                  || $0 == "-" || $0 == "_" })
        else {
            throw RingError.accionNoDisponible(
                "identificador de evento no válido")
        }
        let response = try await query(
            method: "GET", path: "/clients_api/dings/\(eventID)/share/play",
            allowNotFound: true
        )
        guard response.statusCode == 200,
              let object = try? jsonObject(response.body),
              let text = object["url"]?.stringValue
        else { return nil }
        return URL(string: text)
    }

    /// El directo WebRTC no está en esta tanda: error explícito, sin fingirlo.
    public func videoURL(for deviceID: String) async throws -> URL? {
        _ = try await record(for: deviceID)
        throw RingError.videoEnDirectoPendiente
    }

    // MARK: - Acciones

    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        let record = try await record(for: deviceID)
        let settings = objectValue(record.raw["settings"])
        switch action {
        case .setPower(_, let isOn):
            // Solo se escribe lo declarado «on»/«off»: un
            // `led_status` presente con otro valor consta «sin
            // dato» en solo lectura y aquí se rechaza sin enviar.
            let led = record.raw["led_status"]?.stringValue
            guard led == "on" || led == "off" else {
                throw RingError.accionNoDisponible("este dispositivo no declara luz")
            }
            _ = try await query(
                method: "PUT",
                path: "/clients_api/doorbots/\(record.id)/floodlight_light_\(isOn ? "on" : "off")"
            )
        case .genericBool(let code, let value) where code == "ring_siren":
            // Sin `seconds_remaining` numérico no negativo la
            // sirena consta «sin dato» en solo lectura: se
            // rechaza sin enviar.
            guard let segundos = objectValue(record.raw["siren_status"])["seconds_remaining"]?.numberValue,
                  segundos >= 0 else {
                throw RingError.accionNoDisponible("este dispositivo no declara sirena")
            }
            let path = value
                ? "/clients_api/doorbots/\(record.id)/siren_on?duration=30"
                : "/clients_api/doorbots/\(record.id)/siren_off"
            _ = try await query(method: "PUT", path: path)
        case .genericBool(let code, let value) where code == "ring_in_home_chime":
            // Solo se escribe lo declarado con valor válido: un
            // `enable` presente sin booleano ni número consta
            // «sin dato» y aquí se rechaza sin enviar nada.
            let enable = objectValue(settings["chime_settings"])["enable"]
            guard enable?.boolValue != nil || enable?.numberValue != nil else {
                throw RingError.accionNoDisponible("este timbre no declara chime interior")
            }
            let queryString = formQuery([
                ("doorbot[settings][chime_settings][enable]", value ? "1" : "0"),
            ])
            _ = try await query(
                method: "PUT",
                path: "/clients_api/doorbots/\(record.id)?\(queryString)"
            )
        case .setCameraMotionDetection(let enabled):
            // Solo se escribe lo declarado como booleano: un
            // campo presente sin booleano consta «sin dato» en
            // solo lectura y aquí se rechaza sin enviar nada.
            guard settings["motion_detection_enabled"]?.boolValue != nil else {
                throw RingError.accionNoDisponible(
                    "este dispositivo no declara detección de movimiento"
                )
            }
            _ = try await query(
                method: "PATCH",
                path: "/devices/v1/devices/\(record.id)/settings",
                json: ["motion_settings": .object([
                    "motion_detection_enabled": .bool(enabled),
                ])]
            )
        case .genericBool(let code, let value) where code == "ring_motion_detection":
            try await perform(.setCameraMotionDetection(value), on: deviceID)
        case .genericBool(let code, let value)
            where code == "ring_advanced_motion_detection":
            try await setMotionSetting(
                record: record, settings: settings,
                campo: "advanced_motion_detection_enabled", valor: value)
        case .genericBool(let code, let value)
            where code == "ring_people_only_motion":
            try await setMotionSetting(
                record: record, settings: settings,
                campo: "advanced_motion_detection_human_only_mode",
                valor: value)
        case .genericNumber(let code, let value) where code == "ring_volume":
            try await setVolume(record: record, settings: settings, value: value)
        case .genericEnum(let code, let value) where code == "ring_chime_sound":
            guard record.family == "chimes", ["ding", "motion"].contains(value) else {
                throw RingError.accionNoDisponible("sonido de chime no válido para este dispositivo")
            }
            _ = try await query(
                method: "POST",
                path: "/clients_api/chimes/\(record.id)/play_sound?kind=\(value)"
            )
        case .setLock(let isLocked):
            guard !isLocked else {
                throw RingError.accionNoDisponible("el intercom solo se puede abrir, no cerrar")
            }
            try await openIntercom(record: record)
        default:
            throw RingError.accionNoDisponible("acción no soportada en Ring")
        }
    }

    /// Ajuste booleano de movimiento por el PATCH ya conocido de
    /// ajustes del dispositivo, dentro de `motion_settings` y con el
    /// nombre de campo tal como lo declara la cuenta en `settings`.
    /// Si el listado no lo declara como booleano, se rechaza: no se
    /// manda un campo que este dispositivo no ha declarado.
    private func setMotionSetting(
        record: RingDeviceRecord, settings: [String: JSONValue],
        campo: String, valor: Bool
    ) async throws {
        guard settings[campo]?.boolValue != nil else {
            throw RingError.accionNoDisponible(
                "este dispositivo no declara ese ajuste de movimiento")
        }
        _ = try await query(
            method: "PATCH",
            path: "/devices/v1/devices/\(record.id)/settings",
            json: ["motion_settings": .object([campo: .bool(valor)])]
        )
    }

    private func setVolume(
        record: RingDeviceRecord, settings: [String: JSONValue], value: Double
    ) async throws {
        // Solo se escribe lo que la capacidad declara escribible:
        // el volumen del timbre consta en solo lectura porque la
        // cuenta no declara su rango, así que aquí se rechaza sin
        // enviar nada (antes se escribía cualquier valor >= 0, sin
        // techo, pese a no ofrecerse deslizador).
        if settings["doorbell_volume"] != nil {
            throw RingError.accionNoDisponible(
                "el volumen del timbre es de solo lectura: la cuenta no declara su rango")
        }
        let volume = Int(value.rounded())
        guard record.family == "chimes",
              settings["volume"]?.numberValue != nil,
              (0...11).contains(volume) else {
            throw RingError.accionNoDisponible("volumen de chime fuera de 0 a 11")
        }
        let queryString = formQuery([
            ("chime[description]", record.device.name),
            ("chime[settings][volume]", String(volume)),
        ])
        _ = try await query(
            method: "PUT", path: "/clients_api/chimes/\(record.id)?\(queryString)"
        )
    }

    private func openIntercom(record: RingDeviceRecord) async throws {
        guard esIntercom(
            kind: record.kind,
            settings: objectValue(record.raw["settings"])
        ) else {
            throw RingError.accionNoDisponible("este dispositivo no es un intercom que abra puerta")
        }
        let payload: [String: JSONValue] = [
            "command_name": .string("device_rpc"),
            "request": .object([
                "id": .string(UUID().uuidString),
                "jsonrpc": .string("2.0"),
                "method": .string("unlock_door"),
                "params": .object([
                    "door_id": .number(0),
                    "user_id": .number(-1),
                ]),
            ]),
        ]
        let response = try await query(
            method: "PUT",
            path: "/commands/v1/devices/\(record.id)/device_rpc",
            json: payload
        )
        let object = try jsonObject(response.body)
        let code = objectValue(object["result"])["code"]?.numberValue
        guard code == 0 else {
            throw RingError.accionNoDisponible("el intercom no ha confirmado la apertura")
        }
    }

    // MARK: - Transporte

    private func record(for deviceID: String) async throws -> RingDeviceRecord {
        if records.isEmpty {
            _ = try await discoverDevices()
        }
        guard let record = records[deviceID] else {
            throw RingError.dispositivoNoEncontrado(deviceID)
        }
        return record
    }

    private func ensureConnected() async throws {
        if accessToken == nil || !sessionCreated {
            try await connect()
        }
    }

    private func query(
        method: String,
        path: String,
        base: String = RingProvider.apiBase,
        json: [String: JSONValue]? = nil,
        allowNotFound: Bool = false
    ) async throws -> RingHTTPResponse {
        try checkBlocked()
        if let accessTokenExpiresAt,
           accessTokenExpiresAt.timeIntervalSince(clock.now()) < 60,
           refreshToken != nil {
            try await refreshAccessToken()
        }
        guard let accessToken else { throw RingError.faltaConexion }
        guard let url = URL(string: base + path) else {
            throw RingError.respuestaInvalida
        }
        var headers = baseHeaders()
        headers["Authorization"] = "Bearer \(accessToken)"
        var body: Data?
        if let json {
            headers["Content-Type"] = "application/json"
            body = try JSONEncoder().encode(json)
        }
        var response = try await transport.send(
            method: method, url: url, headers: headers, body: body
        )
        if response.statusCode == 401, refreshToken != nil {
            try await refreshAccessToken()
            headers["Authorization"] = "Bearer \(self.accessToken ?? accessToken)"
            response = try await transport.send(
                method: method, url: url, headers: headers, body: body
            )
        }
        if response.statusCode == 429 {
            throw registerRateLimit(response)
        }
        consecutiveRateLimits = 0
        if response.statusCode == 401 {
            throw RingError.sesionCaducada
        }
        guard (200...299).contains(response.statusCode)
            || (allowNotFound && response.statusCode == 404)
        else {
            throw RingError.http(response.statusCode)
        }
        return response
    }

    private func checkBlocked() throws {
        if let blockedUntil, blockedUntil > clock.now() {
            throw RingError.bloqueado(
                segundos: Int(blockedUntil.timeIntervalSince(clock.now()).rounded(.up))
            )
        }
    }

    private func registerRateLimit(_ response: RingHTTPResponse) -> RingError {
        consecutiveRateLimits += 1
        let retryAfter = response.headers.first {
            $0.key.lowercased() == "retry-after"
        }.flatMap { Int($0.value) }
        let backoff = retryAfter
            ?? min(900, 60 * (1 << min(consecutiveRateLimits - 1, 4)))
        blockedUntil = clock.now().addingTimeInterval(TimeInterval(backoff))
        return .bloqueado(segundos: backoff)
    }

    private func baseHeaders() -> [String: String] {
        [
            "User-Agent": "House Control",
            "hardware_id": hardwareID,
            "Accept": "application/json",
        ]
    }

    private func formBody(_ pairs: [(String, String)]) -> Data {
        Data(formQuery(pairs).utf8)
    }

    private func formQuery(_ pairs: [(String, String)]) -> String {
        pairs.map { "\(formEncode($0.0))=\(formEncode($0.1))" }
            .joined(separator: "&")
    }

    private func formEncode(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    private func jsonObject(_ body: Data) throws -> [String: JSONValue] {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: body),
              case .object(let object) = value
        else {
            throw RingError.respuestaInvalida
        }
        return object
    }

    private func objectValue(_ value: JSONValue?) -> [String: JSONValue] {
        guard let value, case .object(let object) = value else { return [:] }
        return object
    }

    /// Intercom que abre puerta: lo declara el `kind` de
    /// auricular o un `settings.intercom_settings` que sea un
    /// objeto de ajustes. La clave presente sin objeto
    /// (`null`, `false`, texto vacío) no declara nada: antes
    /// bastaba su presencia para ofrecer «Abrir puerta» en
    /// cualquier cámara y enviar `unlock_door` igual.
    private func esIntercom(
        kind: String?, settings: [String: JSONValue]
    ) -> Bool {
        if kind?.hasPrefix("intercom_handset") == true { return true }
        guard let ajustes = settings["intercom_settings"],
              case .object = ajustes else { return false }
        return true
    }
}

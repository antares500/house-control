import Foundation

// SmartThings en la nube (OAuth oficial de Samsung), todo dentro de la app y
// sin servidor propio.
//
// La persona usuaria crea su propia aplicación de acceso en el centro de
// desarrolladores de SmartThings y pega su clientId y clientSecret en la app;
// se guardan en el llavero y se inyectan aquí, nunca en el repositorio. El
// secreto no puede incrustarse en una app distribuida: por eso es de cada
// usuario, igual que las claves de Aqara.
//
// Aviso importante: desde diciembre de 2026 las llamadas OAuth directas de
// SmartThings exigen un plan de API de pago y la disponibilidad del plan por
// país debe reverificarse antes de prometer la conexión en cada mercado (en
// la investigación inicial España no aparecía entre los países del plan
// individual). Por eso el cliente cuenta la cuota mensual, la expone en
// ajustes y degrada el sondeo antes de agotarla; sin plan activo Samsung
// puede limitar, pausar o desactivar el acceso.
//
// Hechos de protocolo según la documentación oficial de SmartThings: OAuth
// 2.0 authorization code, token de acceso de unas 24 horas con refresh
// token, installed_app_id, listado paginado con _links, estado por
// componente y capacidad, comandos que responden ACCEPTED sin confirmar la
// ejecución y escenas ejecutables. El histórico de eventos por dispositivo
// (`GET history/devices`, con locationId obligatorio y paginación por
// epoch/hash) consta en el SDK oficial de SmartThings
// (SmartThingsCommunity/smartthings-core-sdk, `src/endpoint/history.ts`),
// aunque no en la referencia pública de la API: se usa solo para lo que el
// dispositivo declara (energía de enchufe y movimiento/botón de cámara),
// sin agregaciones ni fechas inventadas, y sin verificar con cuenta ni
// plan reales que el ámbito concedido lo permita. La instantánea de
// cámara usa la capacidad declarada `imageCapture` (definición oficial
// v1, estado «live»: atributo `image` con la URL de la captura,
// `captureTime` y comando `take` con argumentos opcionales); solo se
// ofrece si el dispositivo la declara.

/// Identidad de aplicación inyectada desde fuera del repositorio, como en
/// Tapo y Xiaomi: puede ser la aplicación de acceso propia de la persona
/// usuaria o, si algún día hay acuerdo con Samsung, la identidad de House
/// Control invisible para quien conecta, que entonces solo entra con su
/// cuenta Samsung en la página oficial. Sin valores reales en el código.
public struct SmartThingsAppIdentity: Equatable, Sendable {
    public var clientID: String
    public var clientSecret: String
    public var redirectURI: String

    public init(clientID: String, clientSecret: String, redirectURI: String) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.redirectURI = redirectURI
    }

    public var estaCompleta: Bool {
        !clientID.isEmpty && !clientSecret.isEmpty && !redirectURI.isEmpty
    }
}

/// Configuración de la cuenta SmartThings. Las credenciales OAuth son de la
/// aplicación de acceso propia de la persona usuaria; la app las guarda en el
/// llavero y las inyecta aquí.
public struct SmartThingsConfiguration: Sendable {
    public var clientID: String
    public var clientSecret: String
    /// URI de redirección registrada en la aplicación de acceso del usuario.
    public var redirectURI: String
    /// Ámbitos solicitados: dispositivos, ubicaciones, escenas y eventos.
    public var scopes: [String]
    /// Base de la API. Oficial por defecto.
    public var baseURL: URL
    /// Cuota mensual de llamadas del plan (100.000 en el plan ordinario).
    public var quotaLimit: Int
    /// Llamadas ya consumidas este mes, si la app las persiste entre arranques.
    public var quotaUsedInitially: Int
    /// Pausa del sondeo de estado, configurable desde ajustes.
    public var pollingPaused: Bool
    /// Si el plan y el ámbito permiten eventos SSE, no hace falta sondear.
    public var usesServerSentEvents: Bool

    public init(
        clientID: String,
        clientSecret: String,
        redirectURI: String,
        scopes: [String] = [
            "r:devices:*", "x:devices:*", "r:locations:*",
            // Listar escenas exige su ámbito de lectura y ejecutarlas
            // el de ejecución: sin `r:scenes:*` la cuenta puede
            // ejecutar una escena que esta app no puede ni enseñar.
            "r:scenes:*", "x:scenes:*"
        ],
        baseURL: URL = URL(string: "https://api.smartthings.com/v1")!,
        quotaLimit: Int = 100_000,
        quotaUsedInitially: Int = 0,
        pollingPaused: Bool = false,
        usesServerSentEvents: Bool = false
    ) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.redirectURI = redirectURI
        self.scopes = scopes
        self.baseURL = baseURL
        self.quotaLimit = quotaLimit
        self.quotaUsedInitially = quotaUsedInitially
        self.pollingPaused = pollingPaused
        self.usesServerSentEvents = usesServerSentEvents
    }

    /// Con identidad inyectada: quien conecta solo entra con su cuenta.
    public init(identity: SmartThingsAppIdentity) {
        self.init(
            clientID: identity.clientID,
            clientSecret: identity.clientSecret,
            redirectURI: identity.redirectURI)
    }

    public var identity: SmartThingsAppIdentity {
        SmartThingsAppIdentity(
            clientID: clientID, clientSecret: clientSecret,
            redirectURI: redirectURI)
    }
}

/// Sesión OAuth autorizada. La app la persiste en el llavero mediante el
/// callback; cada renovación puede rotar el refresh token y se notifica.
public struct SmartThingsSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var installedAppID: String?
    public var expiresAt: Date

    public init(
        accessToken: String,
        refreshToken: String,
        installedAppID: String?,
        expiresAt: Date
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.installedAppID = installedAppID
        self.expiresAt = expiresAt
    }
}

/// Estado de conexión que la interfaz debe reflejar.
public enum SmartThingsConnectionState: Equatable, Sendable {
    case desconectado
    /// Falta completar la autorización OAuth en el navegador.
    case esperandoAutorizacion
    case conectado
    /// La sesión murió y hay que autorizar de nuevo.
    case necesitaReautorizacion
}

/// Consumo de cuota mensual, expuesto para ajustes.
public struct SmartThingsQuota: Equatable, Sendable {
    public var used: Int
    public var limit: Int
    /// Mes al que pertenece el contador, en formato «2026-12».
    public var month: String

    public var remaining: Int { max(0, limit - used) }
    public var fractionUsed: Double {
        limit > 0 ? Double(used) / Double(limit) : 1
    }
}

/// Escena de la cuenta, ejecutable desde la app. Se crea y se edita
/// en la app oficial de SmartThings (rutina manual); aquí solo se
/// lista y se ejecuta, que es lo que la API de escenas permite.
public struct SmartThingsScene: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var locationID: String?
    /// Nombre de la casa de la escena si la cuenta lo declara en el
    /// listado de ubicaciones; sin declaración, nil y no se enseña
    /// el identificador como si fuera un nombre.
    public var locationName: String?

    public init(id: String, name: String, locationID: String?,
                locationName: String? = nil) {
        self.id = id
        self.name = name
        self.locationID = locationID
        self.locationName = locationName
    }
}

public enum SmartThingsError: Error, Equatable, Sendable {
    /// Falta completar la autorización OAuth.
    case necesitaAutorizacion
    case sinSesion
    case accionNoDisponible(String)
    /// Acción sensible (cerradura) sin confirmación explícita.
    case accionSensibleSinConfirmar(String)
    /// La cámara no entrega una URL reproducible en su estado.
    case videoNoDisponible
    case cuotaAgotada
    case api(codigo: Int, mensaje: String)
    case respuestaInvalida(String)
}

extension SmartThingsError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .necesitaAutorizacion:
            return "Autoriza tu cuenta SmartThings para conectar."
        case .sinSesion:
            return "La cuenta SmartThings no está autorizada todavía."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en este dispositivo SmartThings: \(detalle)."
        case .accionSensibleSinConfirmar(let detalle):
            return "Confirma expresamente antes de \(detalle)."
        case .videoNoDisponible:
            return "Esta cámara SmartThings no ofrece un vídeo reproducible desde la cuenta."
        case .cuotaAgotada:
            return "Se ha agotado la cuota mensual de llamadas de SmartThings."
        case .api(let codigo, let mensaje):
            return "SmartThings respondió con error \(codigo): \(mensaje)."
        case .respuestaInvalida(let detalle):
            return "Respuesta de SmartThings no reconocida: \(detalle)."
        }
    }
}

/// Transporte HTTP inyectable para probar sin red ni credenciales reales.
public protocol SmartThingsHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Transporte real con URLSession.
public struct SmartThingsURLSessionTransport: SmartThingsHTTPTransport {
    public init() {}
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SmartThingsError.respuestaInvalida("respuesta sin HTTP")
        }
        return (data, http)
    }
}

/// Reloj inyectable para caducidades y cuota mensual.
public protocol SmartThingsClock: Sendable {
    func now() -> Date
}

public struct SmartThingsSystemClock: SmartThingsClock {
    public init() {}
    public func now() -> Date { Date() }
}

/// Componente de un dispositivo con sus capacidades declaradas.
struct SmartThingsComponent: Sendable {
    var id: String
    var capabilities: [String]
    /// Versión declarada de cada capacidad, para pedir su definición
    /// oficial (`GET capabilities/{id}/{version}`). Si el listado no
    /// la trae, la documentación oficial dice que solo existe la 1.
    var versiones: [String: Int] = [:]
}

/// Dispositivo crudo de la cuenta, antes de mapear a capacidades.
struct SmartThingsRawDevice: Sendable {
    var deviceID: String
    var parentDeviceID: String?
    var name: String
    var locationID: String?
    var roomID: String?
    var category: String?
    var productName: String?
    var isOnline: Bool?
    /// Componentes con sus capacidades declaradas, en orden de la cuenta.
    var components: [SmartThingsComponent] = []
    /// Estado: componente → capacidad → atributo → valor.
    var status: [String: [String: [String: JSONValue]]] = [:]
    /// Unidades por «componente:capacidad:atributo».
    var units: [String: String] = [:]
    var videoURL: URL?
    var raw: [String: JSONValue] = [:]
}

public actor SmartThingsProvider: DeviceProvider {
    public let providerID: ProviderID = .smartThings

    private var configuration: SmartThingsConfiguration
    private let transport: SmartThingsHTTPTransport
    private let clock: SmartThingsClock
    private let onSessionUpdated: @Sendable (SmartThingsSession?) -> Void

    public private(set) var state: SmartThingsConnectionState = .desconectado
    /// Comandos aceptados por Samsung aún no confirmados por relectura.
    public private(set) var accionesPendientes: [String: Date] = [:]
    private var session: SmartThingsSession?
    private var quotaUsed: Int
    private var quotaMonth: String
    private var devices: [String: SmartThingsRawDevice] = [:]
    private var deviceOrder: [String] = []
    /// Definiciones oficiales de capacidad ya pedidas, por
    /// «id/versión»: el ORM de la marca. Se piden una vez por sesión
    /// y solo de lo no mapeado a mano (más los rangos impuestos),
    /// para no gastar cuota del plan en cada sondeo.
    private var definiciones: [String: [String: JSONValue]] = [:]
    /// Definiciones que ya fallaron en esta sesión: no reintentar en
    /// cada refresco quemando cuota; lo desconocido sigue genérico
    /// de solo lectura y avisado como capacidad extra.
    private var definicionesFallidas: Set<String> = []
    private var locationNames: [String: String] = [:]
    private var roomNames: [String: String] = [:]

    public init(
        configuration: SmartThingsConfiguration,
        session: SmartThingsSession? = nil,
        transport: SmartThingsHTTPTransport = SmartThingsURLSessionTransport(),
        clock: SmartThingsClock = SmartThingsSystemClock(),
        onSessionUpdated: @escaping @Sendable (SmartThingsSession?) -> Void = { _ in }
    ) {
        self.configuration = configuration
        self.session = session
        self.transport = transport
        self.clock = clock
        self.onSessionUpdated = onSessionUpdated
        self.quotaUsed = configuration.quotaUsedInitially
        self.quotaMonth = Self.monthKey(clock.now())
        if session != nil { state = .conectado }
    }

    // MARK: - OAuth

    /// URL que la interfaz abre en el navegador para autorizar la cuenta.
    public func authorizationURL(state oauthState: String) -> URL {
        var components = URLComponents(
            url: configuration.baseURL.appendingPathComponent("oauth/authorize"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: configuration.clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: configuration.redirectURI),
            URLQueryItem(name: "scope", value: configuration.scopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: oauthState)
        ]
        return components.url!
    }

    /// Reanuda la sesión guardada; renueva si está a punto de caducar.
    public func connect() async throws {
        guard let current = session else {
            state = .esperandoAutorizacion
            throw SmartThingsError.necesitaAutorizacion
        }
        if current.expiresAt.timeIntervalSince(clock.now()) < 60 {
            try await refreshSession()
        }
        state = .conectado
    }

    /// Intercambia el código de autorización por la sesión.
    public func completarAutorizacion(codigo: String) async throws {
        let json = try await tokenRequest(fields: [
            "grant_type": "authorization_code",
            "code": codigo,
            "redirect_uri": configuration.redirectURI,
            "client_id": configuration.clientID
        ])
        try storeSession(from: json, previous: nil)
        if session?.installedAppID == nil {
            // Algunas respuestas no traen installed_app_id: se lee de la cuenta.
            if let apps = try? await getJSON(path: "installedapps"),
               let first = Self.array(apps["items"])?.first,
               case .object(let fields) = first,
               let installed = fields["installedAppId"]?.stringValue {
                session?.installedAppID = installed
                onSessionUpdated(session)
            }
        }
        state = .conectado
    }

    /// Renueva la sesión con el refresh token, notificando la rotación.
    public func renovarSesion() async throws {
        try await refreshSession()
        state = .conectado
    }

    private func refreshSession() async throws {
        guard let current = session else {
            state = .esperandoAutorizacion
            throw SmartThingsError.sinSesion
        }
        do {
            let json = try await tokenRequest(fields: [
                "grant_type": "refresh_token",
                "refresh_token": current.refreshToken,
                "client_id": configuration.clientID
            ])
            try storeSession(from: json, previous: current)
        } catch {
            state = .necesitaReautorizacion
            throw error
        }
    }

    private func tokenRequest(fields: [String: String]) async throws -> [String: JSONValue] {
        var request = URLRequest(
            url: configuration.baseURL.appendingPathComponent("oauth/token")
        )
        request.httpMethod = "POST"
        let basic = Data(
            "\(configuration.clientID):\(configuration.clientSecret)".utf8
        ).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        request.setValue(
            "application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type"
        )
        request.httpBody = Data(
            fields
                .map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }
                .sorted()
                .joined(separator: "&")
                .utf8
        )
        return try await sendJSON(request, countQuota: true)
    }

    private func storeSession(
        from json: [String: JSONValue],
        previous: SmartThingsSession?
    ) throws {
        guard let access = json["access_token"]?.stringValue else {
            throw SmartThingsError.respuestaInvalida("token sin access_token")
        }
        let refresh = json["refresh_token"]?.stringValue ?? previous?.refreshToken ?? ""
        let expiresIn = json["expires_in"]?.numberValue ?? 86_400
        session = SmartThingsSession(
            accessToken: access,
            refreshToken: refresh,
            installedAppID: json["installed_app_id"]?.stringValue
                ?? previous?.installedAppID,
            expiresAt: clock.now().addingTimeInterval(expiresIn)
        )
        onSessionUpdated(session)
    }

    public func disconnect() async {
        // Cierra en memoria sin borrar la cuenta guardada en el llavero.
        state = .desconectado
    }

    // MARK: - Cuota y sondeo

    public func cuotaActual() -> SmartThingsQuota {
        rollQuotaMonthIfNeeded()
        return SmartThingsQuota(
            used: quotaUsed, limit: configuration.quotaLimit, month: quotaMonth
        )
    }

    /// Intervalo de sondeo recomendado; `nil` si hay SSE, pausa o sin cuota.
    /// Degrada al consumir cuota para no agotar el plan a mitad de mes.
    public func intervaloSondeoRecomendado() -> TimeInterval? {
        if configuration.pollingPaused || configuration.usesServerSentEvents {
            return nil
        }
        let quota = cuotaActual()
        if quota.remaining <= 0 { return nil }
        switch quota.fractionUsed {
        case ..<0.5: return 60
        case ..<0.8: return 300
        case ..<0.95: return 900
        default: return 3600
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
            .dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    // MARK: - Descubrimiento

    public func discoverDevices() async throws -> [ProviderDevice] {
        try await ensureSession()
        await loadLocations()
        var found: [SmartThingsRawDevice] = []
        var entradas = 0
        var nextPath: String? = "devices?max=200"
        while let path = nextPath {
            let page = try await getJSON(path: path)
            // Una página sin `items` legible no es «sin dispositivos»:
            // antes se trataba como vacía y un listado ilegible
            // borraba los conocidos y devolvía la cuenta vacía en
            // falso. Ahora lanza sin tocar lo ya conocido.
            guard let items = Self.array(page["items"]) else {
                throw SmartThingsError.respuestaInvalida(
                    "listado sin items legibles")
            }
            entradas += items.count
            for item in items {
                if case .object(let fields) = item,
                   let device = Self.parseDevice(fields) {
                    found.append(device)
                }
            }
            nextPath = Self.nextLink(page, baseURL: configuration.baseURL)
        }
        // Entradas presentes pero ninguna legible (sin `deviceId` o
        // con `deviceId` vacío) tampoco es una cuenta vacía.
        if entradas > 0, found.isEmpty {
            throw SmartThingsError.respuestaInvalida(
                "listado sin dispositivos legibles")
        }
        // Un mismo dispositivo repetido entre páginas (la lista se
        // movió al paginar) entra una vez, con su lectura más
        // reciente; antes salía duplicado en el listado y en el
        // refresco.
        var porID: [String: SmartThingsRawDevice] = [:]
        var orden: [String] = []
        for device in found {
            if porID[device.deviceID] == nil {
                orden.append(device.deviceID)
            }
            porID[device.deviceID] = device
        }
        var unicos = orden.compactMap { porID[$0] }
        for index in unicos.indices {
            try await loadStatus(into: &unicos[index])
        }
        await cargarDefiniciones(de: unicos)
        devices = [:]
        deviceOrder = []
        for device in unicos {
            devices[device.deviceID] = device
            deviceOrder.append(device.deviceID)
        }
        return unicos.map(mapDevice)
    }

    /// Casas y habitaciones de la cuenta, de mejor esfuerzo: si fallan, el
    /// listado sigue con los identificadores.
    private func loadLocations() async {
        guard let page = try? await getJSON(path: "locations") else { return }
        for item in Self.array(page["items"]) ?? [] {
            guard case .object(let fields) = item,
                  let id = fields["locationId"]?.stringValue else { continue }
            locationNames[id] = fields["name"]?.stringValue
            if let rooms = try? await getJSON(path: "locations/\(id)/rooms") {
                for room in Self.array(rooms["items"]) ?? [] {
                    guard case .object(let roomFields) = room,
                          let roomID = roomFields["roomId"]?.stringValue
                    else { continue }
                    roomNames[roomID] = roomFields["name"]?.stringValue
                }
            }
        }
    }

    private static func parseDevice(
        _ fields: [String: JSONValue]
    ) -> SmartThingsRawDevice? {
        // Sin identificador no hay dispositivo: un `deviceId` vacío
        // creaba un fantasma accionable con id «».
        guard let id = fields["deviceId"]?.stringValue,
              !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        var device = SmartThingsRawDevice(
            deviceID: id,
            parentDeviceID: fields["parentDeviceId"]?.stringValue,
            name: fields["label"]?.stringValue
                ?? fields["name"]?.stringValue
                ?? "Dispositivo SmartThings",
            locationID: fields["locationId"]?.stringValue,
            roomID: fields["roomId"]?.stringValue,
            category: nil,
            productName: fields["deviceTypeName"]?.stringValue
                ?? fields["manufacturerName"]?.stringValue,
            isOnline: nil,
            raw: sanitized(fields)
        )
        if case .object(let health) = fields["health"] ?? .null,
           let healthState = health["state"]?.stringValue {
            // Solo ONLINE/OFFLINE constan: un estado desconocido
            // (p. ej. UNKNOWN) es «sin dato», no «sin conexión».
            switch healthState.uppercased() {
            case "ONLINE": device.isOnline = true
            case "OFFLINE": device.isOnline = false
            default: device.isOnline = nil
            }
        }
        for component in array(fields["components"]) ?? [] {
            // Un componente sin id (o solo espacios) no es una salida:
            // contarlo como tal desplazaba los canales de una regleta
            // y el canal 2 escribía en la salida 1. Y el mismo id
            // repetido es el mismo componente, no otra salida: se
            // fusionan sus capacidades declaradas en una sola entrada.
            guard case .object(let comp) = component,
                  let compID = comp["id"]?.stringValue,
                  !compID.trimmingCharacters(in: .whitespaces).isEmpty
            else { continue }
            var capabilities: [String] = []
            var versiones: [String: Int] = [:]
            for capability in array(comp["capabilities"]) ?? [] {
                if case .object(let cap) = capability,
                   let capID = cap["id"]?.stringValue,
                   !capID.trimmingCharacters(in: .whitespaces).isEmpty,
                   !capabilities.contains(capID) {
                    capabilities.append(capID)
                    versiones[capID] = cap["version"]?.numberValue
                        .map(Int.init) ?? 1
                }
            }
            if device.category == nil,
               let first = array(comp["categories"])?.first,
               case .object(let category) = first {
                device.category = category["name"]?.stringValue
            }
            if let indice = device.components.firstIndex(
                where: { $0.id == compID }) {
                for capID in capabilities
                where !device.components[indice].capabilities
                    .contains(capID) {
                    device.components[indice].capabilities.append(capID)
                    device.components[indice].versiones[capID] =
                        versiones[capID]
                }
            } else {
                device.components.append(SmartThingsComponent(
                    id: compID, capabilities: capabilities,
                    versiones: versiones))
            }
        }
        if device.components.isEmpty {
            device.components = [SmartThingsComponent(id: "main", capabilities: [])]
        }
        return device
    }

    private func loadStatus(into device: inout SmartThingsRawDevice) async throws {
        let json = try await getJSON(path: "devices/\(device.deviceID)/status")
        // Un 200 sin `components` legible no es «sin cambios»: antes
        // se volvía en silencio y el estado anterior se enseñaba
        // como actual. Ahora lanza sin tocar el estado guardado.
        guard case .object(let components) = json["components"] ?? .null else {
            throw SmartThingsError.respuestaInvalida(
                "estado sin componentes legibles")
        }
        device.status = [:]
        device.units = [:]
        device.videoURL = nil
        for (compID, compValue) in components {
            guard case .object(let capabilities) = compValue else { continue }
            for (capID, capValue) in capabilities {
                guard case .object(let attributes) = capValue else { continue }
                for (attr, attrValue) in attributes {
                    guard case .object(let detail) = attrValue else { continue }
                    device.status[compID, default: [:]][capID, default: [:]][attr] =
                        detail["value"] ?? .null
                    if let unit = detail["unit"]?.stringValue {
                        device.units["\(compID):\(capID):\(attr)"] = unit
                    }
                    // Vídeo solo si el estado trae una URL reproducible
                    // aquí (HTTPS/HLS; un RTSP no lo reproduce AVPlayer y
                    // no se devuelve como si lo hiciera). La definición
                    // de `videoStream` declara el atributo `stream` como
                    // objeto, no como texto: las URL viven en
                    // `OutHomeURL`/`InHomeURL` de ese objeto. Antes solo
                    // se miraba un valor de texto, así que una cámara
                    // real con el objeto declarado nunca daba directo.
                    if capID == "videoStream" || capID == "videoCamera" {
                        var candidatas: [String] = []
                        if let text = detail["value"]?.stringValue {
                            candidatas.append(text)
                        }
                        if case .object(let flujo) =
                            detail["value"] ?? .null {
                            for clave in ["OutHomeURL", "InHomeURL"] {
                                if let text = flujo[clave]?.stringValue {
                                    candidatas.append(text)
                                }
                            }
                        }
                        for text in candidatas
                        where text.hasPrefix("https://") {
                            guard let url = URL(string: text) else {
                                continue
                            }
                            if device.videoURL == nil
                                || text.contains(".m3u8") {
                                device.videoURL = url
                            }
                        }
                    }
                }
            }
        }
    }

    /// Capacidades ya mapeadas a mano en `mapDevice`: su definición no
    /// hace falta para pintarlas. Las de rango impuesto sí se piden
    /// (`colorTemperature`, `fanSpeed`, consignas) para enseñar el
    /// rango que la definición declara y no uno del cliente.
    private static let capacidadesMapeadas: Set<String> = [
        "switch", "switchLevel", "colorControl",
        "temperatureMeasurement", "relativeHumidityMeasurement",
        "battery", "powerMeter", "energyMeter", "powerConsumptionReport",
        "voltageMeasurement",
        "currentMeasurement", "lock", "windowShadeLevel",
        "windowShade", "videoCamera", "videoStream", "imageCapture",
        "thermostat", "thermostatMode", "thermostatOperatingState",
        "presenceSensor", "washerOperatingState", "dryerOperatingState",
        "dishwasherOperatingState", "ovenOperatingState", "washerMode",
        "dryerMode", "dishwasherMode", "ovenMode", "custom.washerCycle",
        "custom.dryerCycle", "refrigerator", "custom.refrigerator",
        "motionSensor", "contactSensor", "waterSensor", "smokeDetector",
        "carbonMonoxideDetector", "audioVolume", "audioMute",
        "mediaInputSource", "samsungvd.mediaInputSource",
        "mediaPlayback", "mediaTrackControl", "tvChannel",
        "thermostatFanMode", "airConditionerMode",
        "airConditionerFanMode", "healthCheck", "refresh",
        "configuration", "ocf", "execute", "custom.error"
    ]

    /// Pide la definición oficial de cada capacidad presente que no
    /// esté mapeada a mano, de mejor esfuerzo: si Samsung la niega o
    /// no existe, el dispositivo se mapea igual, genérico de solo
    /// lectura y avisado como capacidad extra. Nunca bloquea el
    /// listado ni inventa un comando sin definición que lo declare.
    private func cargarDefiniciones(de devices: [SmartThingsRawDevice]) async {
        var pendientes: [(id: String, version: Int)] = []
        var vistas: Set<String> = []
        for device in devices {
            for comp in device.components {
                for capability in comp.capabilities
                where !Self.capacidadesMapeadas.contains(capability) {
                    let version = comp.versiones[capability] ?? 1
                    let clave = "\(capability)/\(version)"
                    if definiciones[clave] == nil,
                       !definicionesFallidas.contains(clave),
                       vistas.insert(clave).inserted {
                        pendientes.append((capability, version))
                    }
                }
            }
        }
        for pendiente in pendientes {
            let clave = "\(pendiente.id)/\(pendiente.version)"
            let idRuta = pendiente.id.addingPercentEncoding(
                withAllowedCharacters: .urlPathAllowed
                    .subtracting(CharacterSet(charactersIn: "/"))
            ) ?? pendiente.id
            if let definicion = try? await getJSON(
                path: "capabilities/\(idRuta)/\(pendiente.version)") {
                definiciones[clave] = definicion
            } else {
                definicionesFallidas.insert(clave)
            }
        }
    }

    /// Definición cacheada de una capacidad de un componente, si se
    /// pudo pedir. Sin definición no se afirma rango ni escritura.
    private func definicion(
        _ capability: String, en comp: SmartThingsComponent
    ) -> [String: JSONValue]? {
        definiciones["\(capability)/\(comp.versiones[capability] ?? 1)"]
    }

    /// Esquema del valor de un atributo según su definición:
    /// `attributes.<atributo>.schema.properties.value`, tal como lo
    /// documenta Samsung (tipo, `enum`, `minimum`/`maximum`).
    private static func esquemaValor(
        _ definicion: [String: JSONValue]?, atributo: String
    ) -> [String: JSONValue]? {
        guard case .object(let atributos) = definicion?["attributes"] ?? .null,
              case .object(let atributoDef) = atributos[atributo] ?? .null,
              case .object(let esquema) = atributoDef["schema"] ?? .null,
              case .object(let propiedades) = esquema["properties"] ?? .null,
              case .object(let valor) = propiedades["value"] ?? .null
        else { return nil }
        return valor
    }

    /// Rango declarado en la definición para un atributo, si declara
    /// ambos extremos; si no, `nil` y manda el respaldo del cliente.
    private func rangoDeclarado(
        _ capability: String, atributo: String,
        en comp: SmartThingsComponent
    ) -> ClosedRange<Double>? {
        let esquema = Self.esquemaValor(
            definicion(capability, en: comp), atributo: atributo)
        guard let minimo = esquema?["minimum"]?.numberValue,
              let maximo = esquema?["maximum"]?.numberValue,
              minimo < maximo else { return nil }
        return minimo...maximo
    }

    /// Comando `setter` que la definición declara para un atributo,
    /// solo si existe en `commands` con un único argumento. Es la
    /// única vía de escritura de una capacidad desconocida: el
    /// comando lo declara Samsung, no se deduce del nombre. Lo
    /// sensible (cerradura, alarma, seguridad, códigos) nunca se
    /// ofrece como genérico: exige confirmación expresa, no un
    /// interruptor de «Más controles».
    private func setterDeclarado(
        _ capability: String, atributo: String,
        en comp: SmartThingsComponent
    ) -> String? {
        let sensible = ["lock", "alarm", "security", "code", "pin"]
            .contains { capability.lowercased().contains($0)
                || atributo.lowercased().contains($0) }
        guard !sensible,
              let definicion = definicion(capability, en: comp),
              case .object(let atributos) = definicion["attributes"] ?? .null,
              case .object(let atributoDef) = atributos[atributo] ?? .null,
              let setter = atributoDef["setter"]?.stringValue,
              esquemaArgumentoSetter(
                  capability, atributo: atributo, en: comp) != nil
        else { return nil }
        return setter
    }

    /// Esquema del único argumento del `setter` declarado: sus
    /// valores pueden ser más estrechos que los del atributo (la
    /// puerta se abre/cierra por comando pero su estado admite más),
    /// así que lo ofrecido y lo enviado salen de aquí.
    private func esquemaArgumentoSetter(
        _ capability: String, atributo: String,
        en comp: SmartThingsComponent
    ) -> [String: JSONValue]? {
        guard let definicion = definicion(capability, en: comp),
              case .object(let atributos) = definicion["attributes"] ?? .null,
              case .object(let atributoDef) = atributos[atributo] ?? .null,
              let setter = atributoDef["setter"]?.stringValue,
              case .object(let comandos) = definicion["commands"] ?? .null,
              case .object(let comando) = comandos[setter] ?? .null,
              let argumentos = Self.array(comando["arguments"]),
              argumentos.count == 1,
              case .object(let argumento) = argumentos[0],
              case .object(let esquema) = argumento["schema"] ?? .null
        else { return nil }
        return esquema
    }

    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        try await ensureSession()
        if devices.isEmpty {
            let all = try await discoverDevices()
            return deviceIDs.isEmpty
                ? all
                : all.filter { deviceIDs.contains($0.id) }
        }
        let ids = deviceIDs.isEmpty ? deviceOrder : deviceIDs
        var result: [ProviderDevice] = []
        for id in ids {
            guard var device = devices[id] else { continue }
            try await loadStatus(into: &device)
            devices[id] = device
            result.append(mapDevice(device))
        }
        return result
    }

    // MARK: - Escenas

    public func listarEscenas() async throws -> [SmartThingsScene] {
        try await ensureSession()
        // Los nombres de casa salen del mismo listado de ubicaciones
        // que el de dispositivos; si aún no se ha pedido, se pide
        // ahora de mejor esfuerzo y sin él la escena va sin casa.
        if locationNames.isEmpty { await loadLocations() }
        var scenes: [SmartThingsScene] = []
        var nextPath: String? = "scenes"
        while let path = nextPath {
            let page = try await getJSON(path: path)
            for item in Self.array(page["items"]) ?? [] {
                guard case .object(let fields) = item,
                      let id = fields["sceneId"]?.stringValue else { continue }
                let locationID = fields["locationId"]?.stringValue
                scenes.append(SmartThingsScene(
                    id: id,
                    // Sin nombre declarado no se inventa uno que
                    // parezca de la cuenta: se dice que no lo trae.
                    name: fields["sceneName"]?.stringValue
                        .flatMap { $0.isEmpty ? nil : $0 }
                        ?? "Escena sin nombre",
                    locationID: locationID,
                    locationName: locationID.flatMap {
                        locationNames[$0]
                    }
                ))
            }
            nextPath = Self.nextLink(page, baseURL: configuration.baseURL)
        }
        return scenes
    }

    public func ejecutarEscena(id: String) async throws {
        guard !id.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw SmartThingsError.accionNoDisponible(
                "escena sin identificador")
        }
        try await ensureSession()
        _ = try await sendJSON(
            apiRequest(path: "scenes/\(id)/execute", method: "POST"),
            countQuota: true
        )
    }

    // MARK: - Acciones

    /// Acción del protocolo común. La cerradura exige la variante confirmada.
    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        try await perform(action, on: deviceID, confirmada: false)
    }

    public func perform(
        _ action: DeviceAction,
        on deviceID: String,
        confirmada: Bool
    ) async throws {
        try await ensureSession()
        if devices[deviceID] == nil {
            _ = try await discoverDevices()
        }
        guard let device = devices[deviceID] else {
            throw SmartThingsError.accionNoDisponible("dispositivo no encontrado")
        }
        let command = try resolve(action, device: device, confirmada: confirmada)
        let body: [String: Any] = ["commands": [command]]
        var request = apiRequest(
            path: "devices/\(deviceID)/commands", method: "POST"
        )
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try await sendJSON(request, countQuota: true)
        // ACCEPTED no confirma la ejecución: queda pendiente hasta relectura.
        var accepted = false
        for result in Self.array(json["results"]) ?? [] {
            guard case .object(let fields) = result else { continue }
            switch fields["status"]?.stringValue?.uppercased() {
            case "COMPLETED":
                accepted = true
            case "ACCEPTED":
                accepted = true
                accionesPendientes[deviceID] = clock.now()
            case "FAILED":
                throw SmartThingsError.accionNoDisponible(
                    "Samsung rechazó el comando"
                )
            default:
                break
            }
        }
        // Sin un resultado COMPLETED/ACCEPTED explícito no hay éxito que
        // dar: una respuesta sin `results` (o ilegible) no confirma nada.
        if !accepted {
            throw SmartThingsError.accionNoDisponible("sin confirmación de Samsung")
        }
        // Relectura única de confirmación; si el estado ya refleja la acción,
        // deja de estar pendiente. Si no, se conserva como pendiente sin
        // fingir que se ejecutó.
        if accionesPendientes[deviceID] != nil,
           var refreshed = devices[deviceID] {
            try? await loadStatus(into: &refreshed)
            devices[deviceID] = refreshed
            if Self.actionReflected(action, in: refreshed) {
                accionesPendientes[deviceID] = nil
            }
        }
    }

    /// Si el último comando sobre el dispositivo sigue sin confirmar.
    public func accionPendiente(deviceID: String) -> Bool {
        accionesPendientes[deviceID] != nil
    }

    private func resolve(
        _ action: DeviceAction,
        device: SmartThingsRawDevice,
        confirmada: Bool
    ) throws -> [String: Any] {
        func component(with capability: String) throws -> String {
            for comp in device.components
            where comp.capabilities.contains(capability) {
                return comp.id
            }
            throw SmartThingsError.accionNoDisponible(
                "sin capacidad \(capability)"
            )
        }
        func command(
            _ capability: String,
            _ name: String,
            _ arguments: [Any] = []
        ) throws -> [String: Any] {
            [
                "component": try component(with: capability),
                "capability": capability,
                "command": name,
                "arguments": arguments
            ]
        }
        switch action {
        case .setPower(let canal, let isOn):
            // Cada salida de una regleta o enchufe múltiple declara su
            // propio componente con `switch`: el canal elige ese
            // componente, no el primero que declare la capacidad.
            // Sin canal (o canal 1) va a la primera salida declarada,
            // como hasta ahora en el enchufe simple. Un canal que la
            // cuenta no declara se rechaza, sin tocar otra salida.
            let salidas = device.components.filter {
                $0.capabilities.contains("switch")
            }
            let indice = (canal ?? 1) - 1
            guard salidas.indices.contains(indice) else {
                throw SmartThingsError.accionNoDisponible(
                    "salida no declarada por la cuenta"
                )
            }
            return [
                "component": salidas[indice].id,
                "capability": "switch",
                "command": isOn ? "on" : "off",
                "arguments": [Any]()
            ]
        case .setBrightness(let value):
            return try command(
                "switchLevel", "setLevel", [Int(min(100, max(0, value)))]
            )
        case .setColorTemperature(let value):
            return try command(
                "colorTemperature", "setColorTemperature", [Int(value)]
            )
        case .setColor(let value):
            // La acción común de color llega como #RRGGBB (el selector del
            // supercomponente de familia); Samsung espera tono y
            // saturación en porcentaje 0–100 en `colorControl.setColor`.
            // Sin esta conversión el selector enseñaba un color y al
            // aplicarlo la acción se rechazaba siempre. Se sigue
            // aceptando «tono,saturación» por compatibilidad interna.
            let tonoSaturacion: (Double, Double)?
            let parts = value.split(separator: ",")
            if parts.count == 2,
               let hue = Double(parts[0]),
               let saturation = Double(parts[1]) {
                tonoSaturacion = (hue, saturation)
            } else {
                tonoSaturacion = Self.tonoSaturacionDesdeHex(value)
            }
            guard let (hue, saturation) = tonoSaturacion else {
                throw SmartThingsError.accionNoDisponible(
                    "color sin tono y saturación"
                )
            }
            return try command("colorControl", "setColor", [[
                "hue": min(100, max(0, hue)),
                "saturation": min(100, max(0, saturation))
            ]])
        case .setThermostatTarget(let value):
            if device.components.contains(
                where: { $0.capabilities.contains("thermostatHeatingSetpoint") }
            ) {
                return try command(
                    "thermostatHeatingSetpoint", "setHeatingSetpoint", [value]
                )
            }
            return try command(
                "thermostatCoolingSetpoint", "setCoolingSetpoint", [value]
            )
        case .setThermostatMode(let mode):
            return try command("thermostatMode", "setThermostatMode", [mode])
        case .setLock(let isLocked):
            guard confirmada else {
                throw SmartThingsError.accionSensibleSinConfirmar(
                    isLocked ? "bloquear la cerradura" : "desbloquear la cerradura"
                )
            }
            return try command("lock", isLocked ? "lock" : "unlock")
        case .setCoverPosition(let value):
            // `setShadeLevel` vive en `windowShadeLevel`, no en
            // `windowShade` (esa solo declara abrir/cerrar/pausar): enviarlo
            // a `windowShade` hacía fallar el deslizador siempre, y buscar
            // ese componente rechazaba las persianas que solo declaran el
            // nivel. Sin `windowShadeLevel` declarado no hay posición que
            // escribir y se dice, sin inventar el comando en otra capacidad.
            return try command(
                "windowShadeLevel", "setShadeLevel",
                [Int(min(100, max(0, value)))]
            )
        case .setFanPower(let isOn):
            return try command("switch", isOn ? "on" : "off")
        case .setFanSpeed(let value):
            return try command("fanSpeed", "setFanSpeed", [Int(value)])
        case .setCameraPrivacy, .setCameraNightVision, .setCameraMotionDetection:
            throw SmartThingsError.accionNoDisponible(
                "ajustes de cámara no expuestos por la cuenta"
            )
        case .pauseAppliance, .resumeAppliance:
            // Pausar/reanudar con `setMachineState` de la capacidad
            // de estado que el dispositivo declara; sin ella se
            // rechaza, sin inventar el comando en otra capacidad.
            // Reanudar es «run»: la interfaz lo confirma antes.
            let capacidad = ["washerOperatingState",
                             "dryerOperatingState",
                             "dishwasherOperatingState",
                             "ovenOperatingState"].first { nombre in
                device.components.contains {
                    $0.capabilities.contains(nombre)
                }
            }
            guard let capacidad else {
                throw SmartThingsError.accionNoDisponible(
                    "sin estado de máquina declarado")
            }
            let estadoMaquina: String
            if case .pauseAppliance = action {
                estadoMaquina = "pause"
            } else {
                estadoMaquina = "run"
            }
            return try command(
                capacidad, "setMachineState", [estadoMaquina])
        case .genericBool(let code, _),
             .genericNumber(let code, _),
             .genericEnum(let code, _),
             .genericText(let code, _):
            // Solo genéricos con comando conocido y declarado escribible.
            return try genericCommand(action, code: code, device: device)
        default:
            throw SmartThingsError.accionNoDisponible(
                "acción no mapeada en capacidades"
            )
        }
    }

    /// Comandos genéricos seguros: capacidad y atributo conocidos, con el
    /// comando que Samsung documenta para ellos. Nada de comandos inventados.
    private func genericCommand(
        _ action: DeviceAction,
        code: String,
        device: SmartThingsRawDevice
    ) throws -> [String: Any] {
        let parts = code.split(separator: ":").map(String.init)
        guard parts.count == 3 else {
            throw SmartThingsError.accionNoDisponible(code)
        }
        let (comp, capability, attribute) = (parts[0], parts[1], parts[2])
        guard device.components.contains(where: {
            $0.id == comp && $0.capabilities.contains(capability)
        }) else {
            throw SmartThingsError.accionNoDisponible(code)
        }
        func make(_ name: String, _ arguments: [Any]) -> [String: Any] {
            [
                "component": comp, "capability": capability,
                "command": name, "arguments": arguments
            ]
        }
        switch (capability, attribute, action) {
        case ("audioVolume", "volume", .genericNumber(_, let value)):
            return make("setVolume", [Int(min(100, max(0, value)))])
        case ("audioMute", "mute", .genericEnum(_, let value)):
            return make(value == "muted" ? "mute" : "unmute", [])
        case ("audioMute", "mute", .genericBool(_, let value)):
            // El supercomponente de TV/altavoz manda el silencio
            // tipado como booleano; el comando es el mismo.
            return make(value ? "mute" : "unmute", [])
        case ("mediaInputSource", "inputSource",
              .genericEnum(_, let value)),
             ("samsungvd.mediaInputSource", "inputSource",
              .genericEnum(_, let value)):
            // Solo valores que la cuenta declaró en su lista de
            // fuentes: el selector ya solo ofrece esos y aquí se
            // rechaza cualquier otro sin enviarlo.
            return make("setInputSource", [value])
        case ("mediaPlayback", "playbackStatus",
              .genericEnum(_, let value)):
            // Valor de estado elegido → comando que declara la
            // definición de `mediaPlayback`. Otro valor se
            // rechaza, sin inventar comando.
            let comando: String
            switch value.lowercased() {
            case "playing", "play": comando = "play"
            case "paused", "pause": comando = "pause"
            case "stopped", "stop": comando = "stop"
            case "fast forwarding", "fastforward":
                comando = "fastForward"
            case "rewinding", "rewind": comando = "rewind"
            default:
                throw SmartThingsError.accionNoDisponible(code)
            }
            return make(comando, [])
        case ("mediaTrackControl", "track",
              .genericEnum(_, let value)):
            switch value.lowercased() {
            case "next", "siguiente": return make("nextTrack", [])
            case "previous", "anterior":
                return make("previousTrack", [])
            default:
                throw SmartThingsError.accionNoDisponible(code)
            }
        case ("tvChannel", "tvChannel", .genericEnum(_, let value)):
            switch value.lowercased() {
            case "up", "subir": return make("channelUp", [])
            case "down", "bajar": return make("channelDown", [])
            default:
                throw SmartThingsError.accionNoDisponible(code)
            }
        case ("thermostatFanMode", "thermostatFanMode", .genericEnum(_, let value)):
            return make("setThermostatFanMode", [value])
        case ("airConditionerMode", "airConditionerMode", .genericEnum(_, let value)):
            return make("setAirConditionerMode", [value])
        case ("airConditionerFanMode", "fanMode", .genericEnum(_, let value)):
            return make("setFanMode", [value])
        default:
            // Capacidad desconocida: solo el `setter` que su definición
            // oficial declara para ese atributo, con el valor tal cual
            // lo eligió la interfaz entre lo declarado. Sin definición
            // cacheada (o sensible) se rechaza, sin inventar comando.
            guard let compDef = device.components.first(
                      where: { $0.id == comp }),
                  let setter = setterDeclarado(
                      capability, atributo: attribute, en: compDef)
            else {
                throw SmartThingsError.accionNoDisponible(code)
            }
            switch action {
            case .genericBool(_, let value):
                return make(setter, [value])
            case .genericNumber(_, let value):
                // Entero si el argumento lo declara entero; si no,
                // el número tal cual.
                let tipo = esquemaArgumentoSetter(
                    capability, atributo: attribute, en: compDef
                )?["type"]?.stringValue
                return tipo == "integer"
                    ? make(setter, [Int(value.rounded())])
                    : make(setter, [value])
            case .genericEnum(_, let value),
                 .genericText(_, let value):
                return make(setter, [value])
            default:
                throw SmartThingsError.accionNoDisponible(code)
            }
        }
    }

    private static func actionReflected(
        _ action: DeviceAction,
        in device: SmartThingsRawDevice
    ) -> Bool {
        func value(_ capability: String, _ attribute: String) -> JSONValue? {
            for (_, capabilities) in device.status {
                if let found = capabilities[capability]?[attribute] {
                    return found
                }
            }
            return nil
        }
        switch action {
        case .setPower(let canal, let isOn):
            // La confirmación se relee de la salida a la que se
            // escribió: otra salida ya en ese estado no confirma nada.
            let salidas = device.components.filter {
                $0.capabilities.contains("switch")
            }
            let indice = (canal ?? 1) - 1
            guard salidas.indices.contains(indice) else { return false }
            let estado = device.status[salidas[indice].id]?["switch"]?["switch"]
            return estado?.stringValue == (isOn ? "on" : "off")
        case .setFanPower(let isOn):
            return value("switch", "switch")?.stringValue == (isOn ? "on" : "off")
        case .setBrightness(let target):
            guard let current = value("switchLevel", "level")?.numberValue
            else { return false }
            return abs(current - target) < 1
        case .setLock(let isLocked):
            return value("lock", "lock")?.stringValue
                == (isLocked ? "locked" : "unlocked")
        case .genericNumber(let code, let target)
            where code.hasSuffix(":audioVolume:volume"):
            guard let current = value("audioVolume", "volume")?
                .numberValue else { return false }
            return abs(current - target) < 1
        case .genericBool(let code, let silencio)
            where code.hasSuffix(":audioMute:mute"):
            return value("audioMute", "mute")?.stringValue
                == (silencio ? "muted" : "unmuted")
        case .genericEnum(let code, let valor)
            where code.hasSuffix(":audioMute:mute"):
            return value("audioMute", "mute")?.stringValue == valor
        case .genericEnum(let code, let valor)
            where code.hasSuffix("mediaInputSource:inputSource"):
            // La variante samsungvd comparte sufijo de atributo
            // pero su capacidad lleva el prefijo: se relee de la
            // capacidad que el código declara.
            let capacidad = code.contains("samsungvd.")
                ? "samsungvd.mediaInputSource" : "mediaInputSource"
            return value(capacidad, "inputSource")?.stringValue == valor
        case .genericEnum(let code, let valor)
            where code.hasSuffix(":mediaPlayback:playbackStatus"):
            return value("mediaPlayback", "playbackStatus")?
                .stringValue == valor
        case .setCoverPosition(let target):
            // La posición vive en `windowShadeLevel.shadeLevel`; leerla de
            // `windowShade` dejaba el comando sin confirmar nunca.
            guard let current = value("windowShadeLevel", "shadeLevel")?
                .numberValue
            else { return false }
            return abs(current - target) < 1
        default:
            return false
        }
    }

    /// Confirmación de un comando de cámara (`startStream`/`take`):
    /// como en `perform`, solo un `COMPLETED`/`ACCEPTED` explícito
    /// vale. Antes bastaba con que ningún resultado dijera `FAILED`,
    /// así que una respuesta sin `results`, vacía o ilegible se daba
    /// por buena y la URL o la foto anteriores se enseñaban como si
    /// la cámara acabara de responder.
    private static func confirmarComandoCamara(
        _ json: [String: JSONValue],
        alRechazar: SmartThingsError
    ) throws {
        var confirmado = false
        for result in Self.array(json["results"]) ?? [] {
            guard case .object(let fields) = result else { continue }
            switch fields["status"]?.stringValue?.uppercased() {
            case "COMPLETED", "ACCEPTED":
                confirmado = true
            case "FAILED":
                throw alRechazar
            default:
                break
            }
        }
        if !confirmado {
            throw SmartThingsError.accionNoDisponible(
                "sin confirmación de Samsung")
        }
    }

    public func videoURL(for deviceID: String) async throws -> URL? {
        try await ensureSession()
        if devices[deviceID] == nil {
            _ = try await discoverDevices()
        }
        if let url = devices[deviceID]?.videoURL {
            return url
        }
        // Sin URL en el estado, la definición de `videoStream` declara
        // el comando `startStream`: se pide una vez (la persona acaba de
        // tocar «Ver en directo») y se relee el estado una vez. Si la
        // cámara solo entrega RTSP o no entrega nada, error claro, sin
        // fingir un directo reproducible. No se manda `stopStream`:
        // ninguna pantalla avisa del cierre y pararlo al salir de esta
        // llamada cortaría el vídeo que se va a reproducir.
        guard var device = devices[deviceID],
              let comp = device.components.first(where: {
                  $0.capabilities.contains("videoStream")
              })
        else {
            throw SmartThingsError.videoNoDisponible
        }
        let body: [String: Any] = ["commands": [[
            "component": comp.id, "capability": "videoStream",
            "command": "startStream", "arguments": [Any]()
        ]]]
        var request = apiRequest(
            path: "devices/\(deviceID)/commands", method: "POST"
        )
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try await sendJSON(request, countQuota: true)
        try Self.confirmarComandoCamara(
            json, alRechazar: .videoNoDisponible)
        try await loadStatus(into: &device)
        devices[deviceID] = device
        guard let url = device.videoURL else {
            throw SmartThingsError.videoNoDisponible
        }
        return url
    }

    /// Instantánea de la cámara que declara `imageCapture`: se pide
    /// una captura con su comando `take` (argumentos opcionales, no
    /// se manda ninguno) y se relee el estado una vez para leer la
    /// URL del atributo `image`. Puede ser la última guardada por la
    /// cuenta si la cámara aún no ha publicado la nueva: la interfaz
    /// ya lo dice y enseña la hora de carga, sin fingir que es de
    /// este instante. Sin `imageCapture` declarado no hay
    /// instantánea que pedir y se devuelve nil, sin inventarla desde
    /// el directo. La URL puede caducar y contener credenciales: no
    /// se guarda ni se registra, y al descargarla no se envía el
    /// token de la cuenta (es un destino declarado por el
    /// dispositivo, no la API de Samsung). Solo HTTPS y solo
    /// JPEG/PNG reconocibles por su cabecera, con tope de tamaño:
    /// cualquier otra cosa se rechaza en vez de enseñarla como foto.
    public func snapshotImage(deviceID: String) async throws -> Data? {
        try await ensureSession()
        if devices[deviceID] == nil {
            _ = try await discoverDevices()
        }
        guard var device = devices[deviceID],
              let comp = device.components.first(where: {
                  $0.capabilities.contains("imageCapture")
              })
        else {
            return nil
        }
        let body: [String: Any] = ["commands": [[
            "component": comp.id, "capability": "imageCapture",
            "command": "take", "arguments": [Any]()
        ]]]
        var request = apiRequest(
            path: "devices/\(deviceID)/commands", method: "POST"
        )
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try await sendJSON(request, countQuota: true)
        try Self.confirmarComandoCamara(
            json,
            alRechazar: .accionNoDisponible(
                "la cámara rechazó la captura de instantánea"))
        try await loadStatus(into: &device)
        devices[deviceID] = device
        // El atributo `image` declara su valor como URL; según el
        // modelo llega como texto o como objeto con esa URL en
        // `value`. Se aceptan ambas formas declaradas y ninguna otra.
        let valor = device.status[comp.id]?["imageCapture"]?["image"]
        let texto: String?
        if let directo = valor?.stringValue {
            texto = directo
        } else if case .object(let objeto) = valor ?? .null {
            texto = objeto["value"]?.stringValue
        } else {
            texto = nil
        }
        guard let texto, texto.hasPrefix("https://"),
              let url = URL(string: texto), url.host != nil
        else {
            throw SmartThingsError.accionNoDisponible(
                "la cuenta no devolvió una instantánea descargable"
            )
        }
        var descarga = URLRequest(url: url)
        descarga.setValue("image/jpeg, image/png",
                          forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.send(descarga)
        guard (200..<300).contains(response.statusCode),
              !data.isEmpty, data.count <= 10_000_000,
              Self.esJPEGOPNG(data)
        else {
            throw SmartThingsError.accionNoDisponible(
                "la instantánea devuelta no es una imagen válida"
            )
        }
        return data
    }

    /// Cabecera JPEG (FF D8 FF) o PNG (89 50 4E 47), nada más: el
    /// tipo que declare el servidor no basta para enseñar bytes como
    /// foto de la cámara.
    private static func esJPEGOPNG(_ data: Data) -> Bool {
        let cabecera = [UInt8](data.prefix(4))
        return cabecera.starts(with: [0xFF, 0xD8, 0xFF] as [UInt8])
            || cabecera == [0x89, 0x50, 0x4E, 0x47]
    }

    // MARK: - Histórico y eventos

    /// Un evento del histórico tal como lo declara el SDK oficial:
    /// componente, capacidad, atributo, valor, unidad, epoch y hash.
    private struct EventoHistorico {
        var component: String
        var capability: String
        var attribute: String
        var value: JSONValue
        var unit: String?
        var date: Date
        var epoch: Double
        var hash: Double?
    }

    /// Lee `GET history/devices` para un dispositivo y rango, paginando
    /// por epoch/hash como declara el SDK oficial. Tope de páginas para
    /// no quemar la cuota del plan: si se alcanza, se devuelve lo leído
    /// hasta ahí, sin afirmar que el rango esté completo. Un evento de
    /// otro dispositivo o sin fecha legible se descarta, no se le
    /// inventa la hora.
    private func eventosHistoricos(
        device: SmartThingsRawDevice, query: HistoryQuery
    ) async throws -> [EventoHistorico] {
        guard let locationID = device.locationID else { return [] }
        var eventos: [EventoHistorico] = []
        var despuesDe = Int64(
            query.from.timeIntervalSince1970 * 1000) - 1
        var despuesDeHash: Int64?
        for _ in 0..<5 {
            var path = "history/devices?locationId=\(locationID)"
                + "&deviceId=\(device.deviceID)"
                + "&limit=200&oldestFirst=true"
                + "&pagingAfterEpoch=\(despuesDe)"
            if let despuesDeHash {
                path += "&pagingAfterHash=\(despuesDeHash)"
            }
            let json = try await getJSON(path: path)
            let items = Self.array(json["items"]) ?? []
            if items.isEmpty { break }
            var ultimoEpoch: Double?
            var ultimoHash: Double?
            for item in items {
                guard case .object(let fields) = item,
                      fields["deviceId"]?.stringValue == device.deviceID,
                      let epoch = fields["epoch"]?.numberValue
                else { continue }
                ultimoEpoch = epoch
                ultimoHash = fields["hash"]?.numberValue
                let fecha = Date(timeIntervalSince1970: epoch / 1000)
                guard fecha >= query.from, fecha <= query.to,
                      let component = fields["component"]?.stringValue,
                      let capability = fields["capability"]?.stringValue,
                      let attribute = fields["attribute"]?.stringValue
                else { continue }
                eventos.append(EventoHistorico(
                    component: component, capability: capability,
                    attribute: attribute,
                    value: fields["value"] ?? .null,
                    unit: fields["unit"]?.stringValue,
                    date: fecha, epoch: epoch,
                    hash: fields["hash"]?.numberValue
                ))
            }
            guard let ultimoEpoch else { break }
            if Date(timeIntervalSince1970: ultimoEpoch / 1000) > query.to {
                break
            }
            despuesDe = Int64(ultimoEpoch)
            despuesDeHash = ultimoHash.map(Int64.init)
            if items.count < 200 { break }
        }
        return eventos.sorted { $0.date < $1.date }
    }

    /// Serie histórica de la magnitud declarada que pide `code`
    /// («componente:capacidad:atributo»), o de la primera declarada
    /// si no se pide ninguna: potencia/consumo/tensión/corriente de
    /// `powerMeter`/`energyMeter`/`voltageMeasurement`/
    /// `currentMeasurement`/`powerConsumptionReport` y
    /// temperatura/humedad/contacto del termómetro y la puerta.
    /// Un código no declarado devuelve `nil`, sin serie inventada.
    /// Las muestras son los eventos del histórico tal cual, sin
    /// agregar a la resolución pedida (Samsung no declara esa
    /// agregación aquí). El contacto va 1 = abierta, 0 = cerrada,
    /// la polaridad común de su código; otro valor no es estado.
    public func history(
        deviceID: String, code: String?, query: HistoryQuery
    ) async throws -> HistorySeries? {
        try await ensureSession()
        if devices[deviceID] == nil {
            _ = try await discoverDevices()
        }
        guard let device = devices[deviceID],
              device.locationID != nil
        else { return nil }
        // Magnitudes declaradas, en orden de componente. El código
        // pedido distingue la magnitud: el informe
        // `powerConsumptionReport` trae dos en el mismo atributo
        // objeto (potencia en W y acumulado en Wh) y con un solo
        // código la serie del acumulado quedaba inalcanzable y se
        // pisaba con la de potencia en la pantalla. La potencia
        // conserva su código `…:powerConsumption` y el acumulado
        // va como `…:energy`, el campo del objeto, igual que
        // `deltaEnergy` ya nombra su campo en su código.
        var declaradas: [(comp: String, cap: String, attr: String,
                          codigo: String, campo: String?)] = []
        for comp in device.components {
            func declarar(_ cap: String, _ attr: String,
                          campo: String? = nil,
                          codigo: String? = nil) {
                declaradas.append((
                    comp.id, cap, attr,
                    codigo ?? "\(comp.id):\(cap):\(attr)", campo))
            }
            if comp.capabilities.contains("powerMeter") {
                declarar("powerMeter", "power")
            }
            if comp.capabilities.contains("energyMeter") {
                declarar("energyMeter", "energy")
            }
            // Tensión y corriente también tienen serie en el mismo
            // histórico: el estado actual ya las enseñaba, pero sin
            // declararlas aquí su código devolvía `nil` y el enchufe
            // quedaba sin su histórico fechado.
            if comp.capabilities.contains("voltageMeasurement") {
                declarar("voltageMeasurement", "voltage")
            }
            if comp.capabilities.contains("currentMeasurement") {
                declarar("currentMeasurement", "current")
            }
            if comp.capabilities.contains("powerConsumptionReport") {
                declarar("powerConsumptionReport", "powerConsumption",
                         campo: "power")
                declarar("powerConsumptionReport", "powerConsumption",
                         campo: "energy",
                         codigo: "\(comp.id):powerConsumptionReport:energy")
            }
            if comp.capabilities.contains("temperatureMeasurement") {
                declarar("temperatureMeasurement", "temperature")
            }
            if comp.capabilities.contains(
                "relativeHumidityMeasurement") {
                declarar("relativeHumidityMeasurement", "humidity")
            }
            if comp.capabilities.contains("contactSensor") {
                declarar("contactSensor", "contact")
            }
        }
        let objetivo: (comp: String, cap: String, attr: String,
                       codigo: String, campo: String?)?
        if let code {
            objetivo = declaradas.first { $0.codigo == code }
        } else {
            objetivo = declaradas.first
        }
        guard let objetivo else { return nil }
        let eventos = try await eventosHistoricos(
            device: device, query: query)
        var muestras: [HistorySample] = []
        var unidad: String?
        for evento in eventos
        where evento.component == objetivo.comp
            && evento.capability == objetivo.cap
            && evento.attribute == objetivo.attr {
            let valor: Double?
            switch objetivo.cap {
            case "powerConsumptionReport":
                // El informe trae potencia (W) y energía acumulada
                // (Wh) en el mismo objeto: cada código pide su
                // campo. El acumulado se pasa a kWh como en el
                // estado actual y en `energyMeter`; un informe sin
                // ese campo no aporta muestra a esa serie, y
                // `deltaEnergy` (solo el periodo) nunca entra como
                // consumo total.
                if case .object(let informe) = evento.value {
                    if objetivo.campo == "energy" {
                        valor = informe["energy"]?.numberValue
                            .map { $0 / 1000 }
                        unidad = unidad ?? "kWh"
                    } else {
                        valor = informe["power"]?.numberValue
                        unidad = unidad ?? "W"
                    }
                } else {
                    valor = nil
                }
            case "contactSensor":
                // «open»/«closed» tal como los declara Samsung;
                // otro texto no se convierte en estado.
                switch evento.value.stringValue?.lowercased() {
                case "open": valor = 1
                case "closed": valor = 0
                default: valor = nil
                }
            case "temperatureMeasurement",
                 "relativeHumidityMeasurement":
                valor = evento.value.numberValue
                    ?? evento.value.stringValue.flatMap(Double.init)
                unidad = unidad ?? evento.unit
            default:
                valor = evento.value.numberValue
                    ?? evento.value.stringValue.flatMap(Double.init)
                // Unidad del evento si la trae; si no, la de la
                // propia capacidad, nunca la de otra magnitud
                // (tensión en «kWh» sería un dato falso).
                let unidadCapacidad: String = switch objetivo.cap {
                case "powerMeter": "W"
                case "voltageMeasurement": "V"
                case "currentMeasurement": "A"
                default: "kWh"
                }
                unidad = unidad ?? evento.unit ?? unidadCapacidad
            }
            if let valor {
                muestras.append(HistorySample(
                    date: evento.date, value: valor))
            }
        }
        return HistorySeries(
            code: objetivo.codigo,
            unit: unidad, resolution: query.resolution,
            samples: muestras
        )
    }

    /// Eventos de cámara/timbre desde el mismo histórico: movimiento
    /// activo (`motionSensor.motion = active`) y botón pulsado
    /// (`button.button = pushed`) solo si el dispositivo declara
    /// cámara. Sin grabación ni instantánea por evento: no constan.
    /// El botón no se presenta como llamada de timbre si la cuenta no
    /// lo declara como tal: va como «button» y la interfaz lo enseña
    /// como otro evento.
    public func doorEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [DoorEvent] {
        try await ensureSession()
        if devices[deviceID] == nil {
            _ = try await discoverDevices()
        }
        guard let device = devices[deviceID],
              device.locationID != nil,
              device.components.contains(where: {
                  $0.capabilities.contains("videoStream")
                      || $0.capabilities.contains("videoCamera")
                      || $0.capabilities.contains("imageCapture")
              })
        else { return [] }
        let eventos = try await eventosHistoricos(
            device: device, query: query)
        var resultado: [DoorEvent] = []
        for evento in eventos {
            let tipo: String?
            switch (evento.capability, evento.attribute,
                    evento.value.stringValue) {
            case ("motionSensor", "motion", "active"):
                tipo = "motion"
            case ("button", "button", "pushed"):
                tipo = "button"
            default:
                tipo = nil
            }
            guard let tipo else { continue }
            resultado.append(DoorEvent(
                id: "\(deviceID):\(Int64(evento.epoch))"
                    + ":\(Int64(evento.hash ?? 0)):\(tipo)",
                date: evento.date, kind: tipo,
                hasSnapshot: false, hasRecording: false
            ))
        }
        return resultado.sorted { $0.date > $1.date }
    }

    // MARK: - Correspondencia a capacidades

    private func mapDevice(_ device: SmartThingsRawDevice) -> ProviderDevice {
        var capabilities: [Capability] = []
        var thermostat: Capability?
        var appliance = ApplianceState()
        var hasAppliance = false
        var presence: PresenceState?
        // Televisión/altavoz como un solo reproductor tipado: los
        // papeles llegan en capacidades separadas (volumen,
        // silencio, fuente, reproducción, canal) y se fusionan en
        // una capacidad, en vez de genéricos crudos sueltos.
        var reproductor: MediaPlayerState?
        func fusionarReproductor(_ papel: MediaPlayerState) {
            reproductor = reproductor?.fusionado(con: papel) ?? papel
        }
        for comp in device.components {
            for capability in comp.capabilities {
                let attributes = device.status[comp.id]?[capability] ?? [:]
                func attr(_ name: String) -> JSONValue? { attributes[name] }
                func number(_ name: String) -> Double? {
                    attr(name)?.numberValue
                        ?? attr(name)?.stringValue.flatMap(Double.init)
                }
                func text(_ name: String) -> String? { attr(name)?.stringValue }
                func code(_ attribute: String) -> String {
                    "\(comp.id):\(capability):\(attribute)"
                }
                func unit(_ attribute: String) -> String? {
                    device.units[code(attribute)]
                }
                switch capability {
                case "switch":
                    // Varias salidas (regleta, enchufe múltiple): cada
                    // componente `switch` es un canal numerado en el
                    // orden declarado, para que el supercomponente las
                    // distinga («Canal 1», «Canal 2»…) y la escritura
                    // vaya a esa salida. Con una sola, sin canal, como
                    // el enchufe simple de siempre.
                    let salidas = device.components.filter {
                        $0.capabilities.contains("switch")
                    }
                    let canal: Int? = salidas.count > 1
                        ? salidas.firstIndex { $0.id == comp.id }
                            .map { $0 + 1 }
                        : nil
                    // Solo «on»/«off» afirman estado: otro texto
                    // declarado es sin dato, nunca un apagado
                    // fingido (mismo criterio que los sensores).
                    let estadoSwitch: Bool? =
                        switch text("switch") {
                        case "on": true
                        case "off": false
                        default: nil
                        }
                    capabilities.append(.power(
                        code: code("switch"), channel: canal,
                        isOn: estadoSwitch
                    ))
                case "switchLevel":
                    capabilities.append(.brightness(
                        code: code("level"), range: 0...100, value: number("level")
                    ))
                case "colorTemperature":
                    // Solo con el rango de la definición oficial
                    // si se pudo pedir; sin rango declarado no se
                    // impone 2200...6500 y queda genérico sin
                    // deslizador, en solo lectura.
                    if let rango = rangoDeclarado(
                        "colorTemperature",
                        atributo: "colorTemperature", en: comp) {
                        capabilities.append(.colorTemperature(
                            code: code("colorTemperature"),
                            range: rango,
                            value: number("colorTemperature")))
                    } else {
                        capabilities.append(.genericNumber(
                            code: code("colorTemperature"),
                            value: number("colorTemperature"),
                            range: nil, unit: nil, writable: false))
                    }
                case "colorControl":
                    // Valor unificado en #RRGGBB, como el resto de marcas,
                    // para que el selector arranque en el color actual.
                    // Si el estado trae el atributo `color` en hex se usa
                    // tal cual; si no, se convierte desde tono/saturación
                    // (porcentaje 0–100) con brillo pleno, porque el
                    // brillo real va aparte en `switchLevel`.
                    let hue = number("hue")
                    let saturation = number("saturation")
                    let hexEstado = text("color").flatMap { valor in
                        Self.tonoSaturacionDesdeHex(valor) != nil
                            ? valor : nil
                    }
                    capabilities.append(.color(
                        code: code("color"),
                        value: hexEstado ?? (hue != nil && saturation != nil
                            ? Self.hexDesdeTonoSaturacion(
                                hue: hue!, saturation: saturation!)
                            : nil)
                    ))
                case "temperatureMeasurement":
                    capabilities.append(.temperature(
                        code: code("temperature"), value: number("temperature"),
                        unit: unit("temperature") ?? "°C"
                    ))
                case "relativeHumidityMeasurement":
                    capabilities.append(.humidity(
                        code: code("humidity"), value: number("humidity")
                    ))
                case "battery":
                    capabilities.append(.battery(
                        code: code("battery"), percentage: number("battery")
                    ))
                case "powerMeter":
                    capabilities.append(.energy(
                        code: code("power"), kind: .power,
                        value: number("power"), unit: unit("power") ?? "W"
                    ))
                case "energyMeter":
                    capabilities.append(.energy(
                        code: code("energy"), kind: .totalConsumption,
                        value: number("energy"), unit: unit("energy") ?? "kWh"
                    ))
                case "voltageMeasurement":
                    capabilities.append(.energy(
                        code: code("voltage"), kind: .voltage,
                        value: number("voltage"), unit: unit("voltage") ?? "V"
                    ))
                case "currentMeasurement":
                    capabilities.append(.energy(
                        code: code("current"), kind: .current,
                        value: number("current"), unit: unit("current") ?? "A"
                    ))
                case "powerConsumptionReport":
                    // Informe de consumo de un periodo (electrodomésticos
                    // y TV Samsung que no declaran powerMeter/energyMeter):
                    // el atributo `powerConsumption` es un objeto
                    // {start, end, energy, power, deltaEnergy, ...} según
                    // su definición, con `power` en W y las energías en
                    // Wh. Antes caía a genérico y, al ser objeto, a
                    // `unknown`: la medición actual no se enseñaba.
                    // `energy` es el acumulado y se pasa a kWh como
                    // `energyMeter`; `deltaEnergy` es solo lo del periodo
                    // del informe, así que va genérico de solo lectura en
                    // Wh y nunca como consumo total. Si el mismo
                    // componente ya declara powerMeter/energyMeter, esos
                    // mandan y no se duplica la magnitud.
                    if case .object(let informe) =
                        attr("powerConsumption") ?? .null {
                        if !comp.capabilities.contains("powerMeter"),
                           let potencia = informe["power"]?.numberValue {
                            capabilities.append(.energy(
                                code: code("powerConsumption"),
                                kind: .power, value: potencia, unit: "W"
                            ))
                        }
                        if !comp.capabilities.contains("energyMeter"),
                           let energia = informe["energy"]?.numberValue {
                            // Código propio del campo `energy`, como
                            // `deltaEnergy` nombra el suyo: compartir
                            // el de la potencia dejaba el acumulado
                            // sin serie histórica propia.
                            capabilities.append(.energy(
                                code: code("energy"),
                                kind: .totalConsumption,
                                value: energia / 1000, unit: "kWh"
                            ))
                        }
                        if let delta = informe["deltaEnergy"]?.numberValue {
                            capabilities.append(.genericNumber(
                                code: code("deltaEnergy"), value: delta,
                                range: nil, unit: "Wh", writable: false
                            ))
                        }
                    }
                case "lock":
                    // Solo los dos valores oficiales dicen algo:
                    // un texto desconocido («unknown», un enum
                    // nuevo) no es «desbloqueada», queda sin dato.
                    let cerrada: Bool? = switch text("lock") {
                    case "locked": true
                    case "unlocked": false
                    default: nil
                    }
                    capabilities.append(.lock(
                        code: code("lock"),
                        isLocked: cerrada,
                        writable: true
                    ))
                case "windowShadeLevel":
                    // Única capacidad con posición escribible: atributo
                    // `shadeLevel` 0–100 (0 cerrada, 100 abierta) y comando
                    // `setShadeLevel`, según la definición oficial.
                    capabilities.append(.cover(
                        code: code("shadeLevel"),
                        position: number("shadeLevel"),
                        range: 0...100, writable: true
                    ))
                case "windowShade":
                    // Solo abrir/cerrar/pausar y estado en texto
                    // (`open`/`closed`/`partially open`…), sin nivel: no se
                    // le inventa un deslizador escribible. Si el mismo
                    // componente declara el nivel, esa fila ya representa la
                    // persiana y esta no se duplica; si no, se enseña la
                    // posición solo en los extremos que el estado afirma
                    // (abierta 100, cerrada 0) y sin escribir.
                    if !comp.capabilities.contains("windowShadeLevel") {
                        let posicion: Double? = switch text("windowShade") {
                        case "open": 100
                        case "closed": 0
                        default: nil
                        }
                        capabilities.append(.cover(
                            code: code("windowShade"),
                            position: posicion,
                            range: 0...100, writable: false
                        ))
                    }
                case "fanSpeed":
                    capabilities.append(.fan(
                        isOn: nil, speed: number("fanSpeed"),
                        // Sin rango declarado, sin deslizador:
                        // no se impone 0...4.
                        speedRange: rangoDeclarado(
                            "fanSpeed", atributo: "fanSpeed", en: comp)
                    ))
                case "videoCamera", "videoStream", "imageCapture":
                    if !capabilities.contains(where: {
                        if case .camera = $0 { return true }
                        return false
                    }) {
                        capabilities.append(.camera(
                            privacy: nil, nightVision: nil,
                            motionDetection: nil, recording: nil,
                            panTilt: false
                        ))
                    }
                case "thermostat", "thermostatHeatingSetpoint",
                     "thermostatCoolingSetpoint", "thermostatMode",
                     "thermostatOperatingState":
                    if thermostat == nil {
                        let current = device.status[comp.id]?[
                            "temperatureMeasurement"
                        ]?["temperature"]?.numberValue
                        let target = number("heatingSetpoint")
                            ?? number("coolingSetpoint")
                            ?? device.status[comp.id]?[
                                "thermostatHeatingSetpoint"
                            ]?["heatingSetpoint"]?.numberValue
                        var modes: [String] = []
                        if case .array(let values) =
                            attr("supportedThermostatModes") ?? .null {
                            modes = values.compactMap(\.stringValue)
                        }
                        thermostat = .thermostat(
                            currentTemperature: current,
                            targetTemperature: target,
                            targetRange: rangoDeclarado(
                                "thermostatHeatingSetpoint",
                                atributo: "heatingSetpoint", en: comp)
                                ?? rangoDeclarado(
                                    "thermostatCoolingSetpoint",
                                    atributo: "coolingSetpoint", en: comp),
                            mode: text("thermostatMode")
                                ?? device.status[comp.id]?["thermostatMode"]?[
                                    "thermostatMode"
                                ]?.stringValue,
                            availableModes: modes
                        )
                    }
                case "presenceSensor":
                    // Igual: solo present / not present; otro
                    // texto no es «sin nadie», queda sin dato.
                    let ocupada: Bool? = switch text("presence") {
                    case "present": true
                    case "not present": false
                    default: nil
                    }
                    presence = PresenceState(
                        code: code("presence"),
                        occupied: ocupada
                    )
                case "washerOperatingState", "dryerOperatingState",
                     "dishwasherOperatingState", "ovenOperatingState":
                    // `machineState` (run/pause/stop) dice si marcha;
                    // la fase del ciclo va en `*JobState` si la
                    // cuenta la declara. Pausar solo en marcha y
                    // reanudar solo en pausa, con el comando
                    // `setMachineState` de esta capacidad: antes
                    // ambos botones salían siempre y la acción no
                    // estaba mapeada, así que fallaban siempre.
                    hasAppliance = true
                    let maquina = text("machineState")
                        ?? text("operatingState")
                    appliance.phase = text("washerJobState")
                        ?? text("dryerJobState")
                        ?? text("dishwasherJobState")
                        ?? text("ovenJobState")
                        ?? maquina
                    appliance.isRunning = maquina.map {
                        $0.lowercased() == "run"
                    }
                    appliance.isPaused = maquina.map {
                        $0.lowercased() == "pause"
                    }
                    appliance.canPause = appliance.isRunning == true
                    appliance.canResume = appliance.isPaused == true
                    // `completionTime` es la hora de fin declarada:
                    // el restante sale de ella y de la hora de
                    // lectura, no se enseña la fecha como fase.
                    if let fin = text("completionTime"),
                       let fechaFin = ISO8601DateFormatter()
                           .date(from: fin) {
                        let restante = fechaFin.timeIntervalSince(
                            clock.now())
                        appliance.remainingSeconds =
                            restante > 0 ? restante : nil
                    }
                case "washerMode", "dryerMode", "dishwasherMode",
                     "ovenMode", "custom.washerCycle", "custom.dryerCycle":
                    hasAppliance = true
                    appliance.program = text("washerMode") ?? text("dryerMode")
                        ?? text("dishwasherMode") ?? text("ovenMode")
                        ?? attributes.values.compactMap(\.stringValue).first
                    appliance.availablePrograms = Self.stringList(
                        attr("supportedWasherModes")
                    ) + Self.stringList(attr("supportedDryerModes"))
                case "refrigerator", "custom.refrigerator":
                    hasAppliance = true
                case "motionSensor", "contactSensor",
                     "waterSensor", "smokeDetector", "carbonMonoxideDetector":
                    // Solo el atributo principal que define cada
                    // capacidad oficial y solo sus dos valores de
                    // estado: cualquier otro texto («tested» en humo
                    // y CO, un valor nuevo) es sin dato, nunca un
                    // «no» fingido. Antes todo atributo entraba como
                    // booleano y lo desconocido se pintaba apagado.
                    let principal: (atributo: String, afirmativo: String,
                                    negativo: String) = switch capability {
                    case "motionSensor": ("motion", "active", "inactive")
                    case "contactSensor": ("contact", "open", "closed")
                    case "waterSensor": ("water", "wet", "dry")
                    case "smokeDetector": ("smoke", "detected", "clear")
                    default: ("carbonMonoxide", "detected", "clear")
                    }
                    let textoEstado = text(principal.atributo)
                    let estado: Bool? =
                        textoEstado == principal.afirmativo ? true
                        : textoEstado == principal.negativo ? false
                        : attr(principal.atributo)?.boolValue
                    capabilities.append(.genericBool(
                        code: code(principal.atributo),
                        value: estado,
                        writable: false
                    ))
                case "audioVolume":
                    // Volumen 0–100 según su definición oficial;
                    // escritura `setVolume` en `genericCommand`.
                    fusionarReproductor(MediaPlayerState(
                        volumen: number("volume"),
                        rangoVolumen: 0...100,
                        codigoVolumen: code("volume"),
                        volumenEscribible: true))
                case "audioMute":
                    // «muted»/«unmuted» tipado a silencio sí/no; otro
                    // valor no se convierte y queda sin dato.
                    fusionarReproductor(MediaPlayerState(
                        silencio: text("mute").flatMap {
                            switch $0.lowercased() {
                            case "muted": return true
                            case "unmuted": return false
                            default: return nil
                            }
                        },
                        codigoSilencio: code("mute"),
                        silencioEscribible: true))
                case "mediaInputSource":
                    // Fuente/entrada: solo se ofrecen las que la
                    // cuenta declara en `supportedInputSources`;
                    // sin esa lista, la fuente actual en solo
                    // lectura y ningún selector inventado.
                    // Escritura `setInputSource` con el valor
                    // declarado elegido.
                    let fuentes = Self.stringList(
                        attr("supportedInputSources"))
                    fusionarReproductor(MediaPlayerState(
                        fuente: text("inputSource"),
                        fuentes: fuentes,
                        codigoFuente: code("inputSource"),
                        fuenteEscribible: fuentes.count > 1))
                case "samsungvd.mediaInputSource":
                    // Variante Samsung de la fuente: las entradas
                    // reales van en `supportedInputSourcesMap`
                    // (mapas con `id`). Solo rellena si la estándar
                    // no declaró fuente, para no duplicar el
                    // selector con dos listas distintas.
                    if reproductor?.codigoFuente == nil {
                        var fuentes: [String] = []
                        if case .array(let mapas) =
                            attr("supportedInputSourcesMap") ?? .null {
                            for mapa in mapas {
                                if case .object(let campos) = mapa,
                                   let id = campos["id"]?.stringValue,
                                   !fuentes.contains(id) {
                                    fuentes.append(id)
                                }
                            }
                        }
                        fusionarReproductor(MediaPlayerState(
                            fuente: text("inputSource"),
                            fuentes: fuentes,
                            codigoFuente: code("inputSource"),
                            fuenteEscribible: fuentes.count > 1))
                    }
                case "mediaPlayback":
                    // Estado de reproducción declarado y acciones
                    // que su definición constata (play/pause/stop/
                    // fastForward/rewind): se ofrecen como valores
                    // de estado y `genericCommand` los traduce a
                    // su comando; sin estado leído no se afirma
                    // reproduciendo ni en pausa.
                    let estado = text("playbackStatus")
                    fusionarReproductor(MediaPlayerState(
                        reproduciendo: estado.flatMap {
                            switch $0.lowercased() {
                            case "playing": return true
                            case "paused", "stopped": return false
                            default: return nil
                            }
                        },
                        estadoReproduccion: estado,
                        codigoReproduccion: code("playbackStatus"),
                        reproducciones: ["playing", "paused",
                                         "stopped",
                                         "fast forwarding",
                                         "rewinding"]))
                case "mediaTrackControl":
                    // Pista anterior/siguiente: la capacidad
                    // declarada es el control; no trae atributo de
                    // estado que enseñar.
                    fusionarReproductor(MediaPlayerState(
                        codigoPista: code("track")))
                case "tvChannel":
                    // Canal actual tal como lo declara (texto o
                    // número) y subir/bajar canal por código; no
                    // se ofrece teclear un número sin rango ni
                    // lista de canales declarados.
                    fusionarReproductor(MediaPlayerState(
                        canal: text("tvChannel") ?? number("tvChannel")
                            .map {
                                $0.formatted(.number.precision(
                                    .fractionLength(0...0)))
                            },
                        codigoCanal: code("tvChannel")))
                case "thermostatFanMode":
                    capabilities.append(.genericEnum(
                        code: code("thermostatFanMode"),
                        value: text("thermostatFanMode"),
                        values: Self.stringList(attr("supportedThermostatFanModes")),
                        writable: true
                    ))
                case "airConditionerMode":
                    capabilities.append(.genericEnum(
                        code: code("airConditionerMode"),
                        value: text("airConditionerMode"),
                        values: Self.stringList(attr("supportedAcModes")),
                        writable: true
                    ))
                case "airConditionerFanMode":
                    capabilities.append(.genericEnum(
                        code: code("fanMode"), value: text("fanMode"),
                        values: Self.stringList(attr("supportedAcFanModes")),
                        writable: true
                    ))
                case "healthCheck", "refresh", "configuration",
                     "ocf", "execute", "custom.error":
                    // Internas sin pantalla: quedan en el payload crudo
                    // (`componentes`) y no se pintan ni como capacidad
                    // extra, que es el aviso de lo desconocido real.
                    break
                default:
                    // Desconocida: se mapea desde su definición oficial
                    // si se pudo pedir (valores del `enum`, rango y
                    // `setter` declarado); sin definición, genérica de
                    // solo lectura según el valor del estado. Nunca se
                    // inventa un comando ni un rango.
                    let definicionCap = definicion(capability, en: comp)
                    if attributes.isEmpty {
                        // Sin estado que enseñar: aviso de capacidad
                        // extra con el nombre que declara la definición
                        // (o el identificador si no se pudo pedir).
                        capabilities.append(.unknown(
                            code: "\(comp.id):\(capability)",
                            type: definicionCap?["name"]?.stringValue
                                ?? capability,
                            value: nil
                        ))
                    } else {
                        for (attribute, value) in attributes
                            .sorted(by: { $0.key < $1.key }) {
                            let esquema = Self.esquemaValor(
                                definicionCap, atributo: attribute)
                            let escribible = setterDeclarado(
                                capability, atributo: attribute,
                                en: comp) != nil
                            switch value {
                            case .bool(let flag):
                                capabilities.append(.genericBool(
                                    code: code(attribute), value: flag,
                                    writable: escribible
                                ))
                            case .number(let amount):
                                let rango = rangoDeclarado(
                                    capability, atributo: attribute,
                                    en: comp)
                                capabilities.append(.genericNumber(
                                    code: code(attribute), value: amount,
                                    range: rango, unit: unit(attribute),
                                    // Sin rango declarado no hay
                                    // deslizador honesto que ofrecer.
                                    writable: escribible && rango != nil
                                ))
                            case .string(let label):
                                // Valores del argumento del setter si
                                // los declara (más estrechos); si no,
                                // los del atributo.
                                let valoresSetter = Self.stringList(
                                    esquemaArgumentoSetter(
                                        capability, atributo: attribute,
                                        en: comp)?["enum"])
                                let valores = valoresSetter.isEmpty
                                    ? Self.stringList(esquema?["enum"])
                                    : valoresSetter
                                capabilities.append(.genericEnum(
                                    code: code(attribute), value: label,
                                    values: valores.isEmpty
                                        ? [label] : valores,
                                    writable: escribible
                                        && valores.count > 1
                                ))
                            default:
                                capabilities.append(.unknown(
                                    code: code(attribute),
                                    type: definicionCap?["name"]?
                                        .stringValue ?? capability,
                                    value: value
                                ))
                            }
                        }
                    }
                }
            }
        }
        if let thermostat {
            capabilities.append(thermostat)
        }
        if hasAppliance {
            // Compartimentos por componente: frigorífico/congelador/horno
            // declaran su temperatura en su propio componente.
            for comp in device.components {
                guard let temp = device.status[comp.id]?[
                    "temperatureMeasurement"
                ]?["temperature"]?.numberValue else { continue }
                let target = device.status[comp.id]?[
                    "thermostatCoolingSetpoint"
                ]?["coolingSetpoint"]?.numberValue
                appliance.compartments.append(CompartmentTemperature(
                    id: comp.id, name: comp.id, current: temp,
                    target: target, writable: target != nil
                ))
            }
            capabilities.append(.appliance(appliance))
        }
        if let presence {
            capabilities.append(.presence(presence))
        }
        if let reproductor, reproductor.tieneContenido {
            capabilities.append(.mediaPlayer(reproductor))
        }
        // Histórico de energía solo si el dispositivo declara medición
        // y se conoce su ubicación, que el endpoint de histórico exige.
        // Sin resoluciones declaradas: las muestras son los eventos tal
        // cual, sin agregar por hora/día ni inventar un rango máximo.
        let magnitudesEnergia: [(String, EnergyKind)] =
            device.components.flatMap { comp in
                comp.capabilities.flatMap { capacidad
                    -> [(String, EnergyKind)] in
                    switch capacidad {
                    case "powerMeter":
                        return [("\(comp.id):powerMeter:power", .power)]
                    case "energyMeter":
                        return [("\(comp.id):energyMeter:energy",
                                 .totalConsumption)]
                    case "voltageMeasurement":
                        return [("\(comp.id):voltageMeasurement:voltage",
                                 .voltage)]
                    case "currentMeasurement":
                        return [("\(comp.id):currentMeasurement:current",
                                 .current)]
                    case "powerConsumptionReport":
                        // Las dos magnitudes del informe, cada una
                        // con su código, salvo la que ya declara
                        // el mismo componente con su medidor: esa
                        // manda y no se duplica la serie.
                        var magnitudes: [(String, EnergyKind)] = []
                        if !comp.capabilities.contains("powerMeter") {
                            magnitudes.append((
                                "\(comp.id):powerConsumptionReport"
                                    + ":powerConsumption", .power))
                        }
                        if !comp.capabilities.contains("energyMeter") {
                            magnitudes.append((
                                "\(comp.id):powerConsumptionReport"
                                    + ":energy", .totalConsumption))
                        }
                        return magnitudes
                    default:
                        return []
                    }
                }
            }
        if device.locationID != nil {
            // Una capacidad por magnitud declarada, como Tuya y
            // Xiaomi: con una sola y la lista de magnitudes, el
            // perfil solo ofrecía la primera (potencia) y el
            // consumo total con histórico quedaba sin pantalla.
            var codigosVistos: Set<String> = []
            for (codigo, kind) in magnitudesEnergia
            where codigosVistos.insert(codigo).inserted {
                capabilities.append(.energyHistory(EnergyHistoryState(
                    code: codigo, kinds: [kind],
                    resolutions: [], maxRangeDays: nil
                )))
            }
            // Termómetro y puerta/ventana por el mismo histórico:
            // temperatura, humedad y contacto declarados tienen
            // serie con fecha en `history/devices`, igual que la
            // energía. Sin ubicación no se ofrece, porque el
            // endpoint la exige.
            let magnitudesSensor: [(String, String)] =
                device.components.flatMap { comp in
                    comp.capabilities.compactMap { capacidad in
                        switch capacidad {
                        case "temperatureMeasurement":
                            return ("\(comp.id):temperatureMeasurement"
                                + ":temperature", "temperatura")
                        case "relativeHumidityMeasurement":
                            return ("\(comp.id)"
                                + ":relativeHumidityMeasurement"
                                + ":humidity", "humedad")
                        case "contactSensor":
                            return ("\(comp.id):contactSensor"
                                + ":contact", "contacto")
                        default:
                            return nil
                        }
                    }
                }
            for (codigo, kind) in magnitudesSensor
            where codigosVistos.insert(codigo).inserted {
                capabilities.append(.sensorHistory(SensorHistoryState(
                    code: codigo, kind: kind, unit: nil,
                    resolutions: [], maxRangeDays: nil
                )))
            }
        }
        // Instantánea y eventos de cámara, cada uno solo si se declara:
        // la instantánea si algún componente declara `imageCapture`
        // (su comando `take` y su atributo `image`), y los eventos si
        // declara una señal de evento (movimiento o botón) y se conoce
        // la ubicación que el histórico exige. Va después de `.camera`
        // para que una cámara normal siga siendo cámara y no mirilla
        // (la familia se deduce en orden de capacidades); el timbre se
        // reconoce por su nombre/categoría como hasta ahora. Sin
        // grabación por evento ni eventos activos: no constan, y
        // `hasActiveEvents` queda a falso.
        let declaraCamara = device.components.contains {
            $0.capabilities.contains("videoStream")
                || $0.capabilities.contains("videoCamera")
                || $0.capabilities.contains("imageCapture")
        }
        let declaraInstantanea = device.components.contains {
            $0.capabilities.contains("imageCapture")
        }
        let declaraEventoCamara = device.components.contains {
            $0.capabilities.contains("motionSensor")
                || $0.capabilities.contains("button")
        }
        let hayHistorialEventos = device.locationID != nil
            && declaraEventoCamara
        if declaraCamara, declaraInstantanea || hayHistorialEventos {
            capabilities.append(.doorViewer(DoorViewerState(
                code: nil, canChime: false, intercom: nil,
                recentEvents: [], hasEventHistory: hayHistorialEventos,
                hasSnapshot: declaraInstantanea, hasActiveEvents: false
            )))
        }
        if capabilities.isEmpty {
            capabilities.append(.unknown(
                code: device.deviceID, type: device.category ?? "desconocido",
                value: nil
            ))
        }
        var raw = device.raw
        raw["componentes"] = .array(device.components.map { comp in
            .object([
                "id": .string(comp.id),
                "capacidades": .array(comp.capabilities.map(JSONValue.string))
            ])
        })
        if let locationID = device.locationID {
            raw["locationId"] = .string(locationID)
        }
        if let roomID = device.roomID {
            raw["roomId"] = .string(roomID)
        }
        return ProviderDevice(
            provider: .smartThings,
            id: device.deviceID,
            parentID: device.parentDeviceID,
            name: device.name,
            homeName: device.locationID.flatMap { locationNames[$0] }
                ?? device.locationID,
            roomName: device.roomID.flatMap { roomNames[$0] } ?? device.roomID,
            category: device.category,
            productName: device.productName,
            isOnline: device.isOnline,
            capabilities: capabilities,
            raw: raw
        )
    }

    // MARK: - Transporte

    private func ensureSession() async throws {
        guard let current = session else {
            state = .esperandoAutorizacion
            throw SmartThingsError.sinSesion
        }
        if current.expiresAt.timeIntervalSince(clock.now()) < 60 {
            try await refreshSession()
        }
        state = .conectado
    }

    private func apiRequest(path: String, method: String = "GET") -> URLRequest {
        var request = URLRequest(
            url: URL(string: path, relativeTo: configuration.baseURL
                .appendingPathComponent(""))!
        )
        request.httpMethod = method
        if let session {
            request.setValue(
                "Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization"
            )
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if method != "GET" {
            request.setValue(
                "application/json", forHTTPHeaderField: "Content-Type"
            )
        }
        return request
    }

    private func getJSON(path: String) async throws -> [String: JSONValue] {
        do {
            return try await sendJSON(apiRequest(path: path), countQuota: true)
        } catch SmartThingsError.api(let codigo, _) where codigo == 401 {
            // Una renovación y un reintento; nunca en bucle.
            try await refreshSession()
            return try await sendJSON(apiRequest(path: path), countQuota: true)
        }
    }

    private func sendJSON(
        _ request: URLRequest,
        countQuota: Bool
    ) async throws -> [String: JSONValue] {
        if countQuota {
            rollQuotaMonthIfNeeded()
            guard quotaUsed < configuration.quotaLimit else {
                throw SmartThingsError.cuotaAgotada
            }
            quotaUsed += 1
        }
        let (data, response) = try await transport.send(request)
        let decoded = try? JSONDecoder().decode(
            [String: JSONValue].self, from: data
        )
        guard (200..<300).contains(response.statusCode) else {
            let message = decoded?["message"]?.stringValue
                ?? decoded?["error"]?.stringValue
                ?? "HTTP \(response.statusCode)"
            throw SmartThingsError.api(
                codigo: response.statusCode, mensaje: message
            )
        }
        if data.isEmpty {
            return [:]
        }
        guard let decoded else {
            throw SmartThingsError.respuestaInvalida("JSON no reconocido")
        }
        return decoded
    }

    // MARK: - Ayudantes

    private static func array(_ value: JSONValue?) -> [JSONValue]? {
        if case .array(let values) = value ?? .null { return values }
        return nil
    }

    private static func stringList(_ value: JSONValue?) -> [String] {
        (array(value) ?? []).compactMap(\.stringValue)
    }

    /// Siguiente página de _links, solo si sigue en el mismo servidor para
    /// no enviar el token a un destino inesperado.
    private static func nextLink(
        _ page: [String: JSONValue],
        baseURL: URL
    ) -> String? {
        guard case .object(let links) = page["_links"] ?? .null,
              case .object(let next) = links["next"] ?? .null,
              let href = next["href"]?.stringValue,
              let url = URL(string: href, relativeTo: baseURL),
              url.scheme == "https",
              url.host == baseURL.host else {
            return nil
        }
        var path = url.path
        if path.hasPrefix("/v1/") {
            path = String(path.dropFirst(4))
        } else if path.hasPrefix("/") {
            path = String(path.dropFirst())
        }
        if let query = url.query {
            path += "?\(query)"
        }
        return path
    }

    /// Payload crudo sin secretos: fuera cualquier clave de token.
    static func sanitized(
        _ object: [String: JSONValue]
    ) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for (key, value) in object {
            let lowered = key.lowercased()
            if lowered.contains("token") || lowered.contains("secret")
                || lowered.contains("password") {
                continue
            }
            switch value {
            case .object(let nested):
                result[key] = .object(sanitized(nested))
            case .array(let values):
                result[key] = .array(values.map { item in
                    if case .object(let nested) = item {
                        return .object(sanitized(nested))
                    }
                    return item
                })
            default:
                result[key] = value
            }
        }
        return result
    }

    /// #RRGGBB a tono y saturación en porcentaje 0–100, la escala que
    /// declara `colorControl` (tono 0–100 sobre el círculo de 360°).
    /// Nil si el texto no es un hex de seis dígitos.
    static func tonoSaturacionDesdeHex(
        _ hex: String
    ) -> (hue: Double, saturation: Double)? {
        var texto = hex.trimmingCharacters(in: .whitespaces)
        if texto.hasPrefix("#") { texto.removeFirst() }
        guard texto.count == 6, let valor = UInt32(texto, radix: 16)
        else { return nil }
        let r = Double((valor >> 16) & 0xFF) / 255
        let g = Double((valor >> 8) & 0xFF) / 255
        let b = Double(valor & 0xFF) / 255
        let maximo = max(r, g, b)
        let minimo = min(r, g, b)
        let delta = maximo - minimo
        var grados = 0.0
        if delta > 0 {
            if maximo == r {
                grados = 60 * ((g - b) / delta)
                    .truncatingRemainder(dividingBy: 6)
            } else if maximo == g {
                grados = 60 * ((b - r) / delta + 2)
            } else {
                grados = 60 * ((r - g) / delta + 4)
            }
        }
        if grados < 0 { grados += 360 }
        let saturacion = maximo == 0 ? 0 : delta / maximo * 100
        return (grados / 360 * 100, saturacion)
    }

    /// Tono y saturación en porcentaje 0–100 a #RRGGBB con brillo pleno.
    static func hexDesdeTonoSaturacion(
        hue: Double, saturation: Double
    ) -> String {
        let grados = min(100, max(0, hue)) / 100 * 360
        let saturacion = min(100, max(0, saturation)) / 100
        let croma = saturacion
        let x = croma * (1 - abs((grados / 60)
            .truncatingRemainder(dividingBy: 2) - 1))
        let m = 1 - croma
        let (r, g, b): (Double, Double, Double)
        switch grados {
        case ..<60: (r, g, b) = (croma, x, 0)
        case ..<120: (r, g, b) = (x, croma, 0)
        case ..<180: (r, g, b) = (0, croma, x)
        case ..<240: (r, g, b) = (0, x, croma)
        case ..<300: (r, g, b) = (x, 0, croma)
        default: (r, g, b) = (croma, 0, x)
        }
        func byte(_ componente: Double) -> Int {
            min(255, max(0, Int(((componente + m) * 255).rounded())))
        }
        return String(
            format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    static func formEncode(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

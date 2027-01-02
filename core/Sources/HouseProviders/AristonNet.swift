import Foundation

// Cliente de Ariston NET (nube remotethermo) para HouseProviders.
//
// Hechos de protocolo verificados en proyectos abiertos (python-ariston-net-api
// e integración de Home Assistant de Ariston, MIT; gladys-ariston, Apache-2.0),
// sin copiar su código:
// - Base: https://www.ariston-net.remotethermo.com/api/v2/
// - Login: POST accounts/login con {"usr": ..., "pwd": ...}; la respuesta trae
//   "token" y las demás peticiones lo llevan en la cabecera "ar.authToken".
// - Un token caducado se responde con HTTP 405: toca iniciar sesión de nuevo.
// - Desde 2024 la nube responde 429 "Requests are blocked for N seconds" si se
//   le pide demasiado: hay que serializar, espaciar y respetar el bloqueo.
// - Plantas: GET remote/plants (calderas/bombas) y GET velis/plants (termos).
//   Cada planta trae "gw" (identificador), "name" y "sys": 3 = GALEVO,
//   4 = VELIS, 5 = BSB. Los termos añaden "wheType" (familia del termo).
// - GALEVO: GET remote/plants/<gw>/features declara zonas y funciones; el
//   estado se lee con POST remote/dataItems/<gw>/get?umsys=si y se escribe
//   con POST remote/dataItems/<gw>/set?umsys=si, llevando el valor anterior.
// - BSB: estado en GET remote/bsbPlantData/<gw> (zonas dentro de "zones").
// - VELIS: estado en GET velis/<plantData>/<gw>, donde plantData depende de la
//   familia (plantData, medPlantData, sePlantData o slpPlantData).
// - Consumo: la nube lo expone (los proyectos abiertos leen energía con
//   update_energy y el informe del mes pasado; ver matriz), pero aquí no
//   se pide: sin el payload constatado en esta pasada y con los cubos de
//   dos horas que esos proyectos discuten, enseñarlo sería arriesgar un
//   consumo falso. Nada de gráficas de relleno.

/// Respuesta HTTP mínima que necesita el cliente Ariston.
public struct AristonHTTPResponse: Sendable {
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
public protocol AristonHTTPTransport: Sendable {
    func send(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?
    ) async throws -> AristonHTTPResponse
}

/// Transporte real con URLSession.
public struct AristonURLSessionTransport: AristonHTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?
    ) async throws -> AristonHTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AristonNetError.respuestaInvalida
        }
        var responseHeaders: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String {
                responseHeaders[name] = value
            }
        }
        return AristonHTTPResponse(
            statusCode: http.statusCode,
            headers: responseHeaders,
            body: data
        )
    }
}

/// Reloj inyectable para espaciar peticiones y respetar bloqueos sin esperar
/// de verdad en las pruebas.
public protocol AristonClock: Sendable {
    func now() -> Date
    func sleep(seconds: TimeInterval) async
}

/// Reloj real del sistema.
public struct AristonSystemClock: AristonClock {
    public init() {}
    public func now() -> Date { Date() }
    public func sleep(seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// Errores del cliente Ariston NET, con mensaje listo para la interfaz.
public enum AristonNetError: Error, Equatable, LocalizedError, Sendable {
    case credencialesRechazadas
    case sesionCaducada
    case bloqueado(segundos: Int)
    case http(Int)
    case respuestaInvalida
    case dispositivoNoEncontrado(String)
    case accionNoDisponible(String)

    public var errorDescription: String? {
        switch self {
        case .credencialesRechazadas:
            return "Ariston NET ha rechazado el usuario o la contraseña."
        case .sesionCaducada:
            return "La sesión de Ariston NET ha caducado; vuelve a conectar la cuenta."
        case .bloqueado(let segundos):
            return "Ariston NET bloquea las peticiones durante \(textoCantidadSegundos(segundos)); espera antes de reintentar."
        case .http(let codigo):
            return "Ariston NET ha respondido con un error HTTP \(codigo)."
        case .respuestaInvalida:
            return "Ariston NET ha devuelto una respuesta que no se entiende."
        case .dispositivoNoEncontrado(let id):
            return "No se encuentra el dispositivo \(id) en la cuenta de Ariston NET."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en este equipo de Ariston NET: \(detalle)."
        }
    }
}

/// Familia de planta según el campo "sys" que declara la nube.
enum AristonFamily: String, Sendable {
    case galevo = "GALEVO"
    case bsb = "BSB"
    case velis = "VELIS"
    case desconocida = "desconocida"
}

/// Subfamilia de termo VELIS según "wheType": dónde se lee su estado
/// (plantData), dónde se escriben modo y consigna, y qué códigos de modo usa.
/// Es correspondencia por familia declarada, no por modelo concreto.
struct AristonVelisKind: Sendable {
    var lectura: String
    var escritura: String
    var accionModo: String
    var campoModo: String
    var campoActual: String
    var campoConsigna: String?
    var modos: [(codigo: Int, nombre: String)]
    var consignaPorDuchas: Bool

    static func from(wheType: Int?) -> AristonVelisKind? {
        let manualPrograma: [(Int, String)] = [(1, "manual"), (5, "programa")]
        switch wheType {
        case 1: // Velis Evo: se lee en plantData, se escribe en medPlantData.
            return AristonVelisKind(
                lectura: "plantData", escritura: "medPlantData",
                accionModo: "mode", campoModo: "mode",
                campoActual: "temp", campoConsigna: nil,
                modos: manualPrograma + [(8, "noche")],
                consignaPorDuchas: true
            )
        case 2: // Lydos Hybrid.
            return AristonVelisKind(
                lectura: "sePlantData", escritura: "sePlantData",
                accionModo: "mode", campoModo: "mode",
                campoActual: "temp", campoConsigna: "reqTemp",
                modos: [(1, "iMemory"), (2, "green"), (6, "programa"), (7, "boost")],
                consignaPorDuchas: false
            )
        case 3, 5, 6, 7, 8: // Lydos, Andris 2, Velis Evo 2, Lux 2, Lux.
            let modos = wheType == 3 || wheType == 8
                ? manualPrograma + [(9, "boost")]
                : manualPrograma
            return AristonVelisKind(
                lectura: "medPlantData", escritura: "medPlantData",
                accionModo: "mode", campoModo: "mode",
                campoActual: "temp", campoConsigna: "reqTemp",
                modos: modos,
                consignaPorDuchas: false
            )
        case 4: // Nuos Split: modo operativo y consignas comfort/reducida.
            return AristonVelisKind(
                lectura: "slpPlantData", escritura: "slpPlantData",
                accionModo: "operativeMode", campoModo: "opMode",
                campoActual: "waterTemp", campoConsigna: "comfortTemp",
                modos: [(0, "green"), (1, "comfort"), (2, "boost"), (3, "iMemory")],
                consignaPorDuchas: false
            )
        default:
            return nil
        }
    }
}

/// Planta ya leída de la cuenta, con su estado cacheado para acciones.
struct AristonPlant: Sendable {
    var gw: String
    var nombre: String
    var familia: AristonFamily
    var velis: AristonVelisKind?
    var raw: [String: JSONValue]
    var features: [String: JSONValue] = [:]
    /// Items de dataItems (GALEVO) indexados por "<id>:<zona>".
    var items: [String: [String: JSONValue]] = [:]
    /// Estado crudo de BSB o VELIS.
    var estado: [String: JSONValue] = [:]
    var dispositivos: [ProviderDevice] = []
    var leidaEl: Date?
    /// Modo de planta que tenía al apagarla desde el interruptor de
    /// encendido, para volver a él al encender en la misma sesión:
    /// «encendido» no es un modo de la planta (verano, invierno,
    /// vacaciones… lo son) y forzar invierno al volver pisaría el
    /// modo elegido. Solo memoria: tras reiniciar no consta y
    /// encender una planta ya apagada va a invierno, dicho en la
    /// interfaz.
    var modoAntesDeApagar: Int?
}

/// Sesión Ariston persistible en el llavero por la app.
public struct AristonSession: Codable, Equatable, Sendable {
    public var token: String
    public init(token: String) { self.token = token }
}

/// Cliente de la cuenta Ariston NET.
///
/// Las credenciales las inyecta la app (desde el llavero); aquí solo viven en
/// memoria; el token se notifica por callback para persistirlo en el
/// llavero y reanudar sin re-login. Todas las peticiones de la cuenta se
/// serializan y se espacian al menos un segundo, porque la nube bloquea la
/// cuenta entera (429) si se le pide más rápido.
public actor AristonNetProvider: DeviceProvider {
    public var providerID: ProviderID { .aristonNet }

    private let username: String
    private let password: String
    private let transport: AristonHTTPTransport
    private let baseURL: URL
    private let culture: String
    private let clock: AristonClock
    private let minRequestInterval: TimeInterval
    private let minRefreshInterval: TimeInterval

    private let onSessionUpdated: @Sendable (AristonSession?) -> Void
    private var token: String?
    private var plants: [AristonPlant] = []
    private var lastDiscoveryAt: Date?
    private var lastRequestAt: Date?
    private var blockedUntil: Date?
    private var requestInFlight = false
    private var requestWaiters: [CheckedContinuation<Void, Never>] = []

    public init(
        username: String,
        password: String,
        transport: AristonHTTPTransport = AristonURLSessionTransport(),
        baseURL: URL = URL(string: "https://www.ariston-net.remotethermo.com/api/v2/")!,
        culture: String = "es-ES",
        clock: AristonClock = AristonSystemClock(),
        minRequestInterval: TimeInterval = 1,
        minRefreshInterval: TimeInterval = 300,
        session: AristonSession? = nil,
        onSessionUpdated: @escaping @Sendable (AristonSession?) -> Void = { _ in }
    ) {
        self.username = username
        self.password = password
        self.transport = transport
        self.baseURL = baseURL
        self.culture = culture
        self.clock = clock
        self.minRequestInterval = minRequestInterval
        self.minRefreshInterval = minRefreshInterval
        self.token = session?.token
        self.onSessionUpdated = onSessionUpdated
    }

    // MARK: - DeviceProvider

    public func connect() async throws {
        if token == nil {
            try await login()
        }
    }

    public func disconnect() async {
        token = nil
        onSessionUpdated(nil)
    }

    public func discoverDevices() async throws -> [ProviderDevice] {
        try await connect()
        let remote = try await get("remote/plants")
        let velis = try await get("velis/plants")
        var found: [AristonPlant] = []
        for raw in Self.plantList(remote) + Self.plantList(velis) {
            guard let gw = raw["gw"]?.texto, !gw.isEmpty else { continue }
            if found.contains(where: { $0.gw == gw }) { continue }
            found.append(Self.makePlant(raw: raw, gw: gw))
        }
        // El modo anterior al apagado sobrevive al redescubrimiento
        // de la misma planta; una planta que ya no está lo pierde.
        for index in found.indices {
            found[index].modoAntesDeApagar = plants.first {
                $0.gw == found[index].gw
            }?.modoAntesDeApagar
        }
        plants = found
        lastDiscoveryAt = clock.now()
        for index in plants.indices {
            try await loadState(at: index)
        }
        return plants.flatMap(\.dispositivos)
    }

    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        // Redescubrimiento espaciado: recoger altas y bajas de plantas sin
        // martillear la nube que bloquea la cuenta.
        if deviceIDs.isEmpty, let lastDiscoveryAt,
           clock.now().timeIntervalSince(lastDiscoveryAt) > minRefreshInterval * 12 {
            return try await discoverDevices()
        }
        if plants.isEmpty {
            let all = try await discoverDevices()
            return Self.filter(all, deviceIDs: deviceIDs)
        }
        let now = clock.now()
        for index in plants.indices {
            let plant = plants[index]
            let wanted = deviceIDs.isEmpty
                || plant.dispositivos.contains { deviceIDs.contains($0.id) }
            guard wanted else { continue }
            if let leidaEl = plant.leidaEl,
               now.timeIntervalSince(leidaEl) < minRefreshInterval {
                continue // Refresco espaciado: la nube bloquea si se insiste.
            }
            try await loadState(at: index)
        }
        return Self.filter(plants.flatMap(\.dispositivos), deviceIDs: deviceIDs)
    }

    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        if plants.isEmpty {
            _ = try await discoverDevices()
        }
        guard let index = plants.firstIndex(where: { plant in
            plant.dispositivos.contains { $0.id == deviceID }
        }) else {
            throw AristonNetError.dispositivoNoEncontrado(deviceID)
        }
        let plant = plants[index]
        let zone = Self.zoneNumber(fromDeviceID: deviceID, gw: plant.gw)
        switch plant.familia {
        case .galevo:
            try await performGalevo(action, plant: plant, zone: zone)
        case .bsb:
            try await performBsb(action, plant: plant, zone: zone)
        case .velis:
            try await performVelis(action, plant: plant)
        case .desconocida:
            throw AristonNetError.accionNoDisponible(
                "familia de planta no reconocida; solo se puede leer su estado"
            )
        }
        plants[index].leidaEl = nil // Tras escribir, el próximo refresco relee.
    }

    // MARK: - Sesión y transporte

    private func login() async throws {
        let answer = try await send(
            method: "POST",
            path: "accounts/login",
            body: .object(["usr": .string(username), "pwd": .string(password)]),
            authenticated: false
        )
        guard let newToken = answer.objeto?["token"]?.stringValue, !newToken.isEmpty else {
            throw AristonNetError.credencialesRechazadas
        }
        token = newToken
        onSessionUpdated(AristonSession(token: newToken))
    }

    private func get(_ path: String) async throws -> JSONValue {
        do {
            return try await request(method: "GET", path: path, body: nil)
        } catch AristonNetError.bloqueado(let segundos) {
            // Lectura: un reintento acotado tras la espera indicada.
            // Las escrituras (post) nunca se reintentan solas.
            await clock.sleep(seconds: TimeInterval(segundos))
            return try await request(method: "GET", path: path, body: nil)
        }
    }

    private func post(_ path: String, body: JSONValue) async throws -> JSONValue {
        try await request(method: "POST", path: path, body: body)
    }

    /// Petición autenticada con re-login único ante 405 (token caducado).
    private func request(method: String, path: String, body: JSONValue?) async throws -> JSONValue {
        try await connect()
        do {
            return try await send(method: method, path: path, body: body, authenticated: true)
        } catch AristonNetError.sesionCaducada {
            token = nil
            try await login()
            return try await send(method: method, path: path, body: body, authenticated: true)
        }
    }

    /// Una sola petición en vuelo por cuenta, espaciada y respetando el 429.
    private func send(
        method: String,
        path: String,
        body: JSONValue?,
        authenticated: Bool
    ) async throws -> JSONValue {
        await acquireRequestSlot()
        defer { releaseRequestSlot() }

        if let blockedUntil, clock.now() < blockedUntil {
            let seconds = Int(blockedUntil.timeIntervalSince(clock.now()).rounded(.up))
            throw AristonNetError.bloqueado(segundos: max(seconds, 1))
        }
        if let lastRequestAt {
            let wait = minRequestInterval - clock.now().timeIntervalSince(lastRequestAt)
            if wait > 0 {
                await clock.sleep(seconds: wait)
            }
        }
        guard let url = URL(string: baseURL.absoluteString + path) else {
            throw AristonNetError.respuestaInvalida
        }
        var headers = ["Accept": "application/json", "User-Agent": "RestSharp/106.11.7.0"]
        if authenticated, let token {
            headers["ar.authToken"] = token
        }
        var bodyData: Data?
        if let body {
            headers["Content-Type"] = "application/json"
            bodyData = try JSONEncoder().encode(body)
        }
        lastRequestAt = clock.now()
        let response = try await transport.send(
            method: method, url: url, headers: headers, body: bodyData
        )
        lastRequestAt = clock.now()

        switch response.statusCode {
        case 200...299:
            if response.body.isEmpty { return .null }
            do {
                return try JSONDecoder().decode(JSONValue.self, from: response.body)
            } catch {
                throw AristonNetError.respuestaInvalida
            }
        case 401, 403:
            throw authenticated
                ? AristonNetError.sesionCaducada
                : AristonNetError.credencialesRechazadas
        case 404:
            return .null
        case 405:
            throw authenticated
                ? AristonNetError.sesionCaducada
                : AristonNetError.credencialesRechazadas
        case 429:
            let seconds = Self.blockSeconds(
                retryAfter: response.headers.first {
                    $0.key.lowercased() == "retry-after"
                }?.value,
                body: response.body
            )
            blockedUntil = clock.now().addingTimeInterval(TimeInterval(seconds))
            throw AristonNetError.bloqueado(segundos: seconds)
        default:
            throw AristonNetError.http(response.statusCode)
        }
    }

    private func acquireRequestSlot() async {
        if !requestInFlight {
            requestInFlight = true
            return
        }
        await withCheckedContinuation { continuation in
            requestWaiters.append(continuation)
        }
    }

    private func releaseRequestSlot() {
        if requestWaiters.isEmpty {
            requestInFlight = false
        } else {
            requestWaiters.removeFirst().resume()
        }
    }

    /// Segundos de bloqueo de un 429: Retry-After o "blocked for N seconds".
    static func blockSeconds(retryAfter: String?, body: Data) -> Int {
        if let retryAfter, let seconds = Int(retryAfter.trimmingCharacters(in: .whitespaces)) {
            return max(seconds, 1)
        }
        let text = String(decoding: body, as: UTF8.self).lowercased()
        if let range = text.range(of: "blocked for ") {
            let digits = text[range.upperBound...].prefix { $0.isNumber }
            if let seconds = Int(digits) {
                return max(seconds, 1)
            }
        }
        return 60
    }

    // MARK: - Listado y estado

    private static func plantList(_ value: JSONValue) -> [[String: JSONValue]] {
        value.arreglo?.compactMap(\.objeto) ?? []
    }

    private static func makePlant(raw: [String: JSONValue], gw: String) -> AristonPlant {
        let sys = raw["sys"]?.numero.map { Int($0) }
        let familia: AristonFamily
        switch sys {
        case 3: familia = .galevo
        case 5: familia = .bsb
        case 4: familia = .velis
        default:
            // Sin sys conocido, una planta con wheType es un termo VELIS.
            familia = raw["wheType"] != nil ? .velis : .desconocida
        }
        let nombre = raw["name"]?.stringValue.flatMap {
            $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0
        } ?? gw
        return AristonPlant(
            gw: gw,
            nombre: nombre,
            familia: familia,
            velis: familia == .velis
                ? AristonVelisKind.from(wheType: raw["wheType"]?.numero.map { Int($0) })
                : nil,
            raw: raw
        )
    }

    private func loadState(at index: Int) async throws {
        switch plants[index].familia {
        case .galevo:
            try await loadGalevo(at: index)
        case .bsb:
            let gw = plants[index].gw
            plants[index].estado = try await get("remote/bsbPlantData/\(gw)").objeto ?? [:]
            plants[index].leidaEl = clock.now()
            plants[index].dispositivos = Self.bsbDevices(plants[index])
        case .velis:
            if let kind = plants[index].velis {
                let gw = plants[index].gw
                plants[index].estado =
                    try await get("velis/\(kind.lectura)/\(gw)").objeto ?? [:]
            }
            plants[index].leidaEl = clock.now()
            plants[index].dispositivos = Self.velisDevices(plants[index])
        case .desconocida:
            plants[index].leidaEl = clock.now()
            plants[index].dispositivos = [Self.unknownDevice(plants[index])]
        }
    }

    private func loadGalevo(at index: Int) async throws {
        let gw = plants[index].gw
        let features = try await get("remote/plants/\(gw)/features").objeto ?? [:]
        plants[index].features = features
        let zones = Self.zoneNumbers(features: features)
        var items: [JSONValue] = Self.plantItemIDs.map {
            .object(["id": .string($0), "zn": .number(0)])
        }
        for zone in zones {
            items += Self.zoneItemIDs.map {
                .object(["id": .string($0), "zn": .number(Double(zone))])
            }
        }
        let answer = try await post(
            "remote/dataItems/\(gw)/get?umsys=si",
            body: .object([
                "useCache": .bool(false),
                "items": .array(items),
                "features": .object(features),
                "culture": .string(culture),
            ])
        )
        var indexed: [String: [String: JSONValue]] = [:]
        for item in answer.objeto?["items"]?.arreglo?.compactMap(\.objeto) ?? [] {
            guard let id = item["id"]?.stringValue else { continue }
            let zone = item["zone"]?.numero.map { Int($0) } ?? 0
            indexed["\(id):\(zone)"] = item
        }
        plants[index].items = indexed
        plants[index].leidaEl = clock.now()
        plants[index].dispositivos = Self.galevoDevices(plants[index], zones: zones)
    }

    private static let plantItemIDs = [
        "PlantMode", "IsFlameOn", "IsHeatingPumpOn", "HeatingCircuitPressure",
        "OutsideTemp", "ChFlowTemp", "DhwTemp", "DhwStorageTemperature",
        "DhwMode", "Holiday",
    ]
    private static let zoneItemIDs = [
        "ZoneMeasuredTemp", "ZoneDesiredTemp", "ZoneComfortTemp",
        "ZoneEconomyTemp", "ZoneMode", "ZoneHeatRequest",
    ]

    private static func zoneNumbers(features: [String: JSONValue]) -> [Int] {
        (features["zones"]?.arreglo?.compactMap(\.objeto) ?? [])
            .filter { $0["isHidden"]?.booleano != true }
            .compactMap { $0["num"]?.numero.map { Int($0) } }
            .sorted()
    }

    private static func zoneName(features: [String: JSONValue], zone: Int) -> String? {
        (features["zones"]?.arreglo?.compactMap(\.objeto) ?? [])
            .first { $0["num"]?.numero.map { Int($0) } == zone }?["name"]?.stringValue
    }

    private static func hasDhw(features: [String: JSONValue]) -> Bool {
        ["hasBoiler", "dhwBoilerPresent", "dhwModeChangeable", "dhwProgSupported"]
            .contains { features[$0]?.booleano == true }
    }

    // MARK: - Correspondencia a dispositivos y capacidades

    private static func baseDevice(
        _ plant: AristonPlant,
        capabilities: [Capability],
        rawExtra: [String: JSONValue] = [:]
    ) -> ProviderDevice {
        var raw = plant.raw
        for (key, value) in rawExtra { raw[key] = value }
        // Cuándo se leyó este estado de la nube (no cuándo midió el
        // sensor, que la nube no declara): la vista lo enseña para que
        // una temperatura de hace minutos no parezca de ahora mismo,
        // porque el refresco se espacia 300 s contra el bloqueo 429.
        if let leidaEl = plant.leidaEl {
            raw["leidaEl"] = .string(ISO8601DateFormatter().string(from: leidaEl))
        }
        return ProviderDevice(
            provider: .aristonNet,
            id: plant.gw,
            name: plant.nombre,
            category: plant.familia.rawValue,
            // Solo consta «sin conexión» cuando la nube dice que
            // lleva 48 h sin verse; lo contrario no prueba que esté
            // en línea ahora, así que no se afirma.
            isOnline: plant.raw["isOffline48H"]?.booleano == true
                ? false : nil,
            capabilities: capabilities,
            raw: raw
        )
    }

    private static func galevoDevices(_ plant: AristonPlant, zones: [Int]) -> [ProviderDevice] {
        func item(_ id: String, _ zone: Int = 0) -> [String: JSONValue]? {
            plant.items["\(id):\(zone)"]
        }
        var capabilities: [Capability] = []
        var encendidoEsModoDePlanta = false
        if let mode = item("PlantMode") {
            let options = mode["options"]?.arreglo?.compactMap(\.numero).map { Int($0) } ?? []
            let names = options.isEmpty
                ? Self.plantModes.map(\.nombre)
                : options.compactMap { code in
                    Self.plantModes.first { $0.codigo == code }?.nombre
                }
            let codigoActual = mode["value"]?.numero.map { Int($0) }
            capabilities.append(.genericEnum(
                code: "PlantMode",
                value: codigoActual.flatMap { codigo in
                    Self.plantModes.first { $0.codigo == codigo }?.nombre
                },
                values: names,
                writable: true
            ))
            // Código de modo que esta versión no conoce: el selector
            // saldría sin valor y el número se perdería. Queda como
            // capacidad extra tal cual, sin traducirlo a un modo
            // inventado ni deducir encendido/apagado de él.
            if let codigoActual,
               !Self.plantModes.contains(where: {
                   $0.codigo == codigoActual
               }) {
                capabilities.append(.unknown(
                    code: "PlantMode",
                    type: "código de modo leído sin interpretar",
                    value: .number(Double(codigoActual))))
            }
            // Encendido de la planta sobre la misma escritura de
            // PlantMode ya constatada, sin payload nuevo. Solo si
            // el modo actual es conocido (un código desconocido no
            // se traduce a encendido/apagado a ciegas) y las
            // opciones declaradas, si vienen, admiten «apagado» y
            // algún modo de encendido; si no, queda el selector de
            // modo y no un interruptor que fallaría siempre.
            if let codigoActual,
               Self.plantModes.contains(where: { $0.codigo == codigoActual }),
               options.isEmpty
                   || (options.contains(5)
                       && options.contains { codigo in
                           codigo != 5
                               && Self.plantModes.contains {
                                   $0.codigo == codigo
                               }
                       }) {
                encendidoEsModoDePlanta = true
                capabilities.append(.power(
                    code: "PlantMode", channel: nil,
                    isOn: codigoActual != 5
                ))
            }
        }
        if hasDhw(features: plant.features), let dhw = item("DhwTemp") {
            // Sin genérico duplicado: la consigna ya va en el
            // termostato de ACS y su escritura es la misma
            // (`setThermostatTarget` escribe `DhwTemp`).
            capabilities.append(.thermostat(
                currentTemperature: item("DhwStorageTemperature")?["value"]?.numero,
                targetTemperature: dhw["value"]?.numero,
                targetRange: Self.range(dhw),
                mode: nil,
                availableModes: []
            ))
        } else {
            // Sin ACS declarado en `features` (o sin consigna que
            // enseñar) no se inventa un termostato de agua caliente,
            // pero si la planta devuelve estos valores son datos
            // leídos: quedan como extra sin interpretar en vez de
            // descartarse en silencio.
            for code in ["DhwTemp", "DhwStorageTemperature"] {
                if let value = item(code)?["value"]?.numero {
                    capabilities.append(.unknown(
                        code: code,
                        type: "valor leído sin interpretar",
                        value: .number(value)))
                }
            }
        }
        if let outside = item("OutsideTemp")?["value"]?.numero {
            capabilities.append(.temperature(code: "OutsideTemp", value: outside, unit: "°C"))
        }
        // Impulsión: ya se pedía en cada lectura y se descartaba.
        // Solo lectura y sin rango: no consta escritura de este item
        // y sin rango la vista lo enseña como dato, no como deslizador.
        if let flow = item("ChFlowTemp")?["value"]?.numero {
            capabilities.append(.genericNumber(
                code: "ChFlowTemp", value: flow, range: nil,
                unit: "°C", writable: false
            ))
        }
        for code in ["IsFlameOn", "IsHeatingPumpOn"] {
            if let value = item(code)?["value"]?.numero {
                capabilities.append(.genericBool(code: code, value: value != 0, writable: false))
            }
        }
        if let pressure = item("HeatingCircuitPressure")?["value"]?.numero {
            capabilities.append(.sensor(code: "HeatingCircuitPressure", value: pressure, unit: "bar"))
        }
        // DhwMode y Holiday ya se pedían en cada lectura y se
        // descartaban. Su enumerado no consta sin cuenta real, así
        // que no se traducen a un modo ni a un sí/no inventados:
        // quedan como capacidad extra en solo lectura con el
        // código tal cual, para ver el valor que declara la planta
        // y poder constatar su significado con la cuenta real.
        for code in ["DhwMode", "Holiday"] {
            if let value = item(code)?["value"]?.numero {
                capabilities.append(.unknown(
                    code: code,
                    type: "código leído sin interpretar",
                    value: .number(value)))
            }
        }
        // Items que la nube devuelve fuera de la lista fija que se
        // pide: era el hueco ORM de GALEVO (una magnitud nueva de
        // una familia conocida se descartaba en silencio, a
        // diferencia de BSB/VELIS). Quedan como capacidad extra en
        // solo lectura con su valor tal cual, en la planta o en su
        // zona si la zona consta; sin comando ni significado
        // inventado. No se piden items nuevos: solo se conserva lo
        // que la respuesta ya traía, sin gastar peticiones contra
        // el bloqueo 429.
        var extrasPorZona: [Int: [Capability]] = [:]
        let itemsDevueltos = plant.items.values.sorted {
            (($0["zone"]?.numero ?? 0), $0["id"]?.stringValue ?? "")
                < (($1["zone"]?.numero ?? 0),
                   $1["id"]?.stringValue ?? "")
        }
        for devuelto in itemsDevueltos {
            guard let code = devuelto["id"]?.stringValue else {
                continue
            }
            let zone = devuelto["zone"]?.numero.map { Int($0) } ?? 0
            let conocido = zone == 0
                ? Self.plantItemIDs.contains(code)
                : zones.contains(zone)
                    && Self.zoneItemIDs.contains(code)
            guard !conocido else { continue }
            let capacidad = Capability.unknown(
                code: zones.contains(zone) || zone == 0
                    ? code : "\(code) (zona \(zone))",
                type: "valor leído sin interpretar",
                value: devuelto["value"] ?? .null)
            if zones.contains(zone) {
                extrasPorZona[zone, default: []].append(capacidad)
            } else {
                capabilities.append(capacidad)
            }
        }
        // Qué es cada temperatura actual, para que la vista no enseñe
        // dos «Temperatura» sin decir cuál es el acumulador y cuál la
        // exterior (el perfil unificado no conserva el código).
        var titulos: [String: JSONValue] = [:]
        if encendidoEsModoDePlanta {
            // La vista lo usa para confirmar en ambos sentidos y
            // explicar que encender vuelve a un modo, no a un
            // encendido eléctrico del equipo.
            titulos["encendidoEsModoDePlanta"] = .bool(true)
        }
        if hasDhw(features: plant.features), item("DhwTemp") != nil {
            titulos["temperaturaActualTitulo"] =
                .string("Agua caliente (acumulador)")
        }
        if item("OutsideTemp")?["value"]?.numero != nil {
            titulos["temperaturaSensorTitulo"] =
                .string("Temperatura exterior")
        }
        var devices = [baseDevice(
            plant, capabilities: capabilities, rawExtra: titulos)]

        for zone in zones {
            let target = Self.zoneTargetItemID(plant, zone: zone)
                .flatMap { item($0, zone) }
            var zoneCapabilities: [Capability] = []
            let modeValue = item("ZoneMode", zone)?["value"]?.numero
                .map { Int($0) }
            if target != nil || item("ZoneMeasuredTemp", zone) != nil {
                let modeOptions = item("ZoneMode", zone)?["options"]?.arreglo?
                    .compactMap(\.numero).map { Int($0) } ?? []
                zoneCapabilities.append(.thermostat(
                    currentTemperature: item("ZoneMeasuredTemp", zone)?["value"]?.numero,
                    targetTemperature: target?["value"]?.numero,
                    targetRange: target.flatMap(Self.range),
                    mode: modeValue.flatMap { code in
                        Self.zoneModes.first { $0.codigo == code }?.nombre
                    },
                    availableModes: modeOptions.isEmpty
                        ? Self.zoneModes.map(\.nombre)
                        : modeOptions.compactMap { code in
                            Self.zoneModes.first { $0.codigo == code }?.nombre
                        }
                ))
            }
            // Código de modo de zona desconocido (o modo leído sin
            // termostato que lo enseñe): se conserva tal cual como
            // extra, sin traducirlo a un modo inventado.
            if let modeValue,
               (target == nil
                   && item("ZoneMeasuredTemp", zone) == nil)
                   || !Self.zoneModes.contains(where: {
                       $0.codigo == modeValue
                   }) {
                zoneCapabilities.append(.unknown(
                    code: "ZoneMode",
                    type: "código de modo leído sin interpretar",
                    value: .number(Double(modeValue))))
            }
            zoneCapabilities += extrasPorZona[zone] ?? []
            if let heat = item("ZoneHeatRequest", zone)?["value"]?.numero {
                zoneCapabilities.append(
                    .genericBool(code: "ZoneHeatRequest", value: heat != 0, writable: false)
                )
            }
            // Reducida: ya se pedía en cada lectura y se descartaba.
            // Solo lectura: no consta escritura de este item aquí.
            if let economy = item("ZoneEconomyTemp", zone)?["value"]?.numero {
                zoneCapabilities.append(.genericNumber(
                    code: "ZoneEconomyTemp", value: economy, range: nil,
                    unit: "°C", writable: false
                ))
            }
            devices.append(ProviderDevice(
                provider: .aristonNet,
                id: "\(plant.gw)#zona-\(zone)",
                parentID: plant.gw,
                name: zoneName(features: plant.features, zone: zone) ?? "Zona \(zone)",
                category: "GALEVO",
                capabilities: zoneCapabilities,
                raw: Self.rawZona(plant, zone: zone)
            ))
        }
        return devices
    }

    private static func bsbDevices(_ plant: AristonPlant) -> [ProviderDevice] {
        let data = plant.estado
        var capabilities: [Capability] = []
        // Solo se excluye de las capacidades extra lo que de verdad
        // se enseña arriba: un campo conocido que llega sin el
        // termostato que lo enseñaría (o con un valor que no se
        // sabe leer) quedaba excluido igual y se perdía en silencio.
        var yaEnsenados: Set<String> = ["zones"]
        let dhwComfort = data["dhwComfTemp"]?.objeto
        if dhwComfort != nil || data["dhwTemp"] != nil {
            if dhwComfort != nil { yaEnsenados.insert("dhwComfTemp") }
            if data["dhwTemp"]?.numero != nil {
                yaEnsenados.insert("dhwTemp")
            }
            let modeValue = data["dhwMode"]?.objeto?["value"]?.numero.map { Int($0) }
            if modeValue != nil { yaEnsenados.insert("dhwMode") }
            capabilities.append(.thermostat(
                currentTemperature: data["dhwTemp"]?.numero,
                targetTemperature: dhwComfort?["value"]?.numero,
                targetRange: dhwComfort.flatMap(Self.range),
                mode: modeValue.map { $0 == 0 ? "apagado" : "encendido" },
                availableModes: ["apagado", "encendido"]
            ))
            // Reducida de ACS: ya venía en el estado (se conserva al
            // escribir la consigna) y se descartaba. Solo lectura.
            if let reduced = data["dhwReduTemp"]?.objeto?["value"]?.numero {
                yaEnsenados.insert("dhwReduTemp")
                capabilities.append(.genericNumber(
                    code: "dhwReduTemp", value: reduced, range: nil,
                    unit: "°C", writable: false
                ))
            }
        }
        if let outside = data["outTemp"]?.numero {
            yaEnsenados.insert("outTemp")
            capabilities.append(.temperature(code: "outTemp", value: outside, unit: "°C"))
        }
        for code in ["flame", "hpOn"] {
            if let value = data[code]?.booleano {
                yaEnsenados.insert(code)
                capabilities.append(.genericBool(code: code, value: value, writable: false))
            }
        }
        capabilities += Self.capacidadesExtra(
            data, yaEnsenados: yaEnsenados)
        var titulos: [String: JSONValue] = [:]
        if dhwComfort != nil || data["dhwTemp"] != nil {
            titulos["temperaturaActualTitulo"] =
                .string("Temperatura del agua caliente")
        }
        if data["outTemp"]?.numero != nil {
            titulos["temperaturaSensorTitulo"] =
                .string("Temperatura exterior")
        }
        var devices = [baseDevice(
            plant, capabilities: capabilities, rawExtra: titulos)]

        let zones = data["zones"]?.objeto ?? [:]
        for key in zones.keys.sorted(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) {
            guard let zone = Int(key), let zoneData = zones[key]?.objeto else { continue }
            let comfort = zoneData["chComfTemp"]?.objeto
            var zoneCapabilities: [Capability] = []
            let modeValue = zoneData["mode"]?.objeto?["value"]?.numero.map { Int($0) }
                ?? zoneData["mode"]?.numero.map { Int($0) }
            if comfort != nil || zoneData["roomTemp"] != nil {
                zoneCapabilities.append(.thermostat(
                    currentTemperature: zoneData["roomTemp"]?.numero,
                    targetTemperature: comfort?["value"]?.numero,
                    targetRange: comfort.flatMap(Self.range),
                    mode: modeValue.flatMap { code in
                        Self.bsbZoneModes.first { $0.codigo == code }?.nombre
                    },
                    availableModes: Self.bsbZoneModes.map(\.nombre)
                ))
            }
            // Código de modo de zona que esta versión no conoce (o
            // modo leído sin termostato que lo enseñe): se conserva
            // tal cual como extra, sin traducirlo a un modo
            // inventado. Era el mismo hueco que GALEVO ya cerró y
            // en BSB el código se perdía excluido de las extra.
            if let modeValue,
               (comfort == nil && zoneData["roomTemp"] == nil)
                   || !Self.bsbZoneModes.contains(where: {
                       $0.codigo == modeValue
                   }) {
                zoneCapabilities.append(.unknown(
                    code: "mode",
                    type: "código de modo leído sin interpretar",
                    value: .number(Double(modeValue))))
            }
            // Reducida de la zona: ya venía en el estado y se
            // descartaba. Solo lectura, sin rango inventado.
            if let reduced = zoneData["chRedTemp"]?.objeto?["value"]?.numero {
                zoneCapabilities.append(.genericNumber(
                    code: "chRedTemp", value: reduced, range: nil,
                    unit: "°C", writable: false
                ))
            }
            var zonaYaEnsenados: Set<String> = []
            if comfort != nil { zonaYaEnsenados.insert("chComfTemp") }
            if zoneData["roomTemp"]?.numero != nil {
                zonaYaEnsenados.insert("roomTemp")
            }
            if modeValue != nil { zonaYaEnsenados.insert("mode") }
            if zoneData["chRedTemp"]?.objeto?["value"]?.numero != nil {
                zonaYaEnsenados.insert("chRedTemp")
            }
            zoneCapabilities += Self.capacidadesExtra(
                zoneData, yaEnsenados: zonaYaEnsenados)
            devices.append(ProviderDevice(
                provider: .aristonNet,
                id: "\(plant.gw)#zona-\(zone)",
                parentID: plant.gw,
                name: "Zona \(zone)",
                category: "BSB",
                capabilities: zoneCapabilities,
                raw: Self.rawZona(
                    plant, zone: zone, extra: ["estado": .object(zoneData)])
            ))
        }
        return devices
    }

    private static func velisDevices(_ plant: AristonPlant) -> [ProviderDevice] {
        guard let kind = plant.velis else {
            // Termo de familia no reconocida: se muestra, solo lectura.
            return [unknownDevice(plant)]
        }
        let data = plant.estado
        var capabilities: [Capability] = []
        if let on = data["on"]?.booleano {
            capabilities.append(.power(code: "on", channel: nil, isOn: on))
        }
        let modeCode = data[kind.campoModo]?.numero.map { Int($0) }
        // Sin genérico duplicado: el modo ya va en el termostato
        // del termo y su escritura es la misma
        // (`setThermostatMode` escribe el modo de la familia).
        // Y sin estado leído no se inventa el termostato: si la
        // nube no devolvió ni temperatura ni consigna ni modo, no
        // hay nada que enseñar ni que ajustar.
        let hayTermostato = data[kind.campoActual] != nil
            || data[kind.campoModo] != nil
            || kind.campoConsigna.map({ data[$0] != nil }) == true
        if hayTermostato {
            capabilities.append(.thermostat(
                currentTemperature: data[kind.campoActual]?.numero,
                targetTemperature:
                    kind.campoConsigna.flatMap { data[$0]?.numero },
                targetRange: nil,
                mode: modeCode.flatMap { code in
                    kind.modos.first { $0.codigo == code }?.nombre
                },
                availableModes: kind.modos.map(\.nombre)
            ))
        }
        // Código de modo que esta subfamilia no conoce: el
        // termostato saldría sin modo y el número se perdería
        // excluido de las extra. Queda como capacidad extra tal
        // cual, sin traducirlo a un modo inventado.
        if let modeCode,
           !kind.modos.contains(where: { $0.codigo == modeCode }) {
            capabilities.append(.unknown(
                code: kind.campoModo,
                type: "código de modo leído sin interpretar",
                value: .number(Double(modeCode))))
        }
        // Reducida (Nuos Split): ya venía en el estado (se conserva
        // al escribir la consigna) y se descartaba. Solo lectura.
        if let reduced = data["reducedTemp"]?.numero {
            capabilities.append(.genericNumber(
                code: "reducedTemp", value: reduced, range: nil,
                unit: "°C", writable: false
            ))
        }
        for code in ["eco", "boostOn", "antiLeg"] {
            if let value = data[code]?.booleano {
                capabilities.append(.genericBool(
                    code: code, value: value, writable: code != "antiLeg"
                ))
            }
        }
        if let showers = data["avShw"]?.numero {
            capabilities.append(.sensor(code: "avShw", value: showers, unit: "duchas"))
        }
        // Solo se excluye de las extra lo enseñado de verdad: un
        // campo conocido con un valor que no se sabe leer (eco que
        // no es sí/no, duchas que no son número…) quedaba excluido
        // igual y se perdía en silencio.
        var yaEnsenados: Set<String> = []
        if modeCode != nil { yaEnsenados.insert(kind.campoModo) }
        if data["on"]?.booleano != nil { yaEnsenados.insert("on") }
        if hayTermostato {
            if data[kind.campoActual]?.numero != nil {
                yaEnsenados.insert(kind.campoActual)
            }
            if let consigna = kind.campoConsigna,
               data[consigna]?.numero != nil {
                yaEnsenados.insert(consigna)
            }
        }
        if data["reducedTemp"]?.numero != nil {
            yaEnsenados.insert("reducedTemp")
        }
        for code in ["eco", "boostOn", "antiLeg"]
        where data[code]?.booleano != nil {
            yaEnsenados.insert(code)
        }
        if data["avShw"]?.numero != nil { yaEnsenados.insert("avShw") }
        capabilities += Self.capacidadesExtra(
            data, yaEnsenados: yaEnsenados)
        return [baseDevice(
            plant, capabilities: capabilities,
            rawExtra: [
                "estado": .object(data),
                "temperaturaActualTitulo":
                    .string("Temperatura del agua del termo"),
            ])]
    }

    /// Campos del estado que esta familia aún no sabe interpretar:
    /// capacidad extra en solo lectura con su valor tal cual, en
    /// vez de ignorarlos en silencio (lo nuevo dentro de una
    /// familia conocida era el hueco ORM de la marca). Sin comando
    /// ni significado inventado; el resto ya enseñado se excluye
    /// por su código para no duplicarlo.
    private static func capacidadesExtra(
        _ data: [String: JSONValue], yaEnsenados: Set<String>
    ) -> [Capability] {
        data.sorted(by: { $0.key < $1.key })
            .filter { !yaEnsenados.contains($0.key) }
            .map { code, value in
                .unknown(code: code,
                         type: "valor leído sin interpretar",
                         value: value)
            }
    }

    /// Planta desconocida: campos escalares como genéricos de solo lectura.
    private static func unknownDevice(_ plant: AristonPlant) -> ProviderDevice {
        var capabilities: [Capability] = []
        // Sin duplicados: gw, nombre, familia y conexión ya son el
        // identificador, el nombre, la categoría y el estado del
        // dispositivo; enseñarlos otra vez como datos sueltos (un
        // «sys: 7» sin significado) es ruido, no información.
        let yaEnsenados: Set<String> = [
            "gw", "name", "sys", "wheType", "isOffline48H",
        ]
        for (code, value) in plant.raw.sorted(by: { $0.key < $1.key })
        where !yaEnsenados.contains(code) {
            switch value {
            case .bool(let bool):
                capabilities.append(.genericBool(code: code, value: bool, writable: false))
            case .number(let number):
                capabilities.append(.genericNumber(
                    code: code, value: number, range: nil, unit: nil, writable: false
                ))
            case .string(let string):
                capabilities.append(.genericText(code: code, value: string, writable: false))
            case .null, .array, .object:
                capabilities.append(.unknown(code: code, type: "json", value: value))
            }
        }
        return baseDevice(plant, capabilities: capabilities)
    }

    /// Raw de una zona hija: su temperatura actual es la ambiente de
    /// la zona y se leyó con el resto de la planta.
    private static func rawZona(
        _ plant: AristonPlant, zone: Int,
        extra: [String: JSONValue] = [:]
    ) -> [String: JSONValue] {
        var raw: [String: JSONValue] = [
            "zone": .number(Double(zone)),
            "temperaturaActualTitulo":
                .string("Temperatura ambiente de la zona"),
        ]
        for (key, value) in extra { raw[key] = value }
        if let leidaEl = plant.leidaEl {
            raw["leidaEl"] =
                .string(ISO8601DateFormatter().string(from: leidaEl))
        }
        return raw
    }

    /// Item de consigna de zona que se enseña y se escribe: el
    /// mismo en lectura y escritura. Confort con valor manda;
    /// si no trae valor y la deseada sí, manda la deseada (antes
    /// se enseñaba la deseada y al escribir se exigía confort,
    /// así que esa consigna fallaba siempre); sin valor en
    /// ninguna, confort si existe, por su rango declarado.
    private static func zoneTargetItemID(
        _ plant: AristonPlant, zone: Int
    ) -> String? {
        let comfort = plant.items["ZoneComfortTemp:\(zone)"]
        let desired = plant.items["ZoneDesiredTemp:\(zone)"]
        if comfort?["value"]?.numero != nil { return "ZoneComfortTemp" }
        if desired?["value"]?.numero != nil { return "ZoneDesiredTemp" }
        if comfort != nil { return "ZoneComfortTemp" }
        if desired != nil { return "ZoneDesiredTemp" }
        return nil
    }

    private static func range(_ item: [String: JSONValue]) -> ClosedRange<Double>? {
        guard let min = item["min"]?.numero, let max = item["max"]?.numero, min < max else {
            return nil
        }
        return min...max
    }

    private static func filter(_ devices: [ProviderDevice], deviceIDs: [String]) -> [ProviderDevice] {
        deviceIDs.isEmpty ? devices : devices.filter { deviceIDs.contains($0.id) }
    }

    private static func zoneNumber(fromDeviceID deviceID: String, gw: String) -> Int? {
        let prefix = "\(gw)#zona-"
        guard deviceID.hasPrefix(prefix) else { return nil }
        return Int(deviceID.dropFirst(prefix.count))
    }

    // MARK: - Modos

    static let plantModes: [(codigo: Int, nombre: String)] = [
        (0, "verano"), (1, "invierno"), (2, "solo calefacción"),
        (3, "refrigeración"), (4, "solo refrigeración"),
        (5, "apagado"), (6, "vacaciones"),
    ]
    static let zoneModes: [(codigo: Int, nombre: String)] = [
        (0, "apagado"), (1, "manual noche"), (2, "manual"), (3, "programa"),
    ]
    static let bsbZoneModes: [(codigo: Int, nombre: String)] = [
        (0, "apagado"), (1, "programa"), (2, "manual noche"), (3, "manual"),
    ]

    // MARK: - Acciones GALEVO

    private func registrarValorEscrito(
        gw: String, id: String, zone: Int, value: Double
    ) {
        guard let index = plants.firstIndex(where: { $0.gw == gw }),
              var item = plants[index].items["\(id):\(zone)"]
        else { return }
        item["value"] = .number(value)
        plants[index].items["\(id):\(zone)"] = item
    }

    private func registrarModoAntesDeApagar(gw: String, codigo: Int?) {
        guard let index = plants.firstIndex(where: { $0.gw == gw })
        else { return }
        plants[index].modoAntesDeApagar = codigo
    }

    private func performGalevo(
        _ action: DeviceAction, plant: AristonPlant, zone: Int?
    ) async throws {
        func setItem(id: String, zone: Int, value: Double) async throws {
            let previous = plant.items["\(id):\(zone)"]?["value"]?.numero ?? value
            _ = try await post(
                "remote/dataItems/\(plant.gw)/set?umsys=si",
                body: .object([
                    "items": .array([.object([
                        "id": .string(id),
                        "prevValue": .number(previous),
                        "value": .number(value),
                        "zone": .number(Double(zone)),
                    ])]),
                    "features": .object(plant.features),
                ])
            )
            // La nube aceptó la escritura: la caché pasa a decir
            // ese valor, para que la siguiente acción (p. ej.
            // encender tras apagar) no decida sobre el modo viejo
            // ni gaste otra petición contra el bloqueo 429. El
            // refresco espaciado sigue mandando al releer.
            registrarValorEscrito(
                gw: plant.gw, id: id, zone: zone, value: value)
        }

        switch action {
        case .setThermostatMode(let mode) where zone == nil:
            guard let code = Self.plantModes.first(where: { $0.nombre == mode })?.codigo,
                  plant.items["PlantMode:0"] != nil else {
                throw AristonNetError.accionNoDisponible("modo de planta «\(mode)»")
            }
            try await setItem(id: "PlantMode", zone: 0, value: Double(code))
            // Modo elegido a mano: ya no consta un «antes de
            // apagar» del interruptor que restaurar.
            registrarModoAntesDeApagar(gw: plant.gw, codigo: nil)
        case .genericEnum(let code, let value) where code == "PlantMode" && zone == nil:
            try await performGalevo(.setThermostatMode(value), plant: plant, zone: nil)
        case .setPower(_, let isOn) where zone == nil:
            // Encendido de planta = modo PlantMode, misma
            // escritura ya constatada. Apagar guarda el modo que
            // había para volver a él en esta sesión; encender una
            // planta que ya estaba apagada va a invierno, y solo
            // si las opciones declaradas lo admiten: si no, se
            // dice y se elige el modo en su selector, sin mandar
            // un código que la planta no declara.
            guard let modeItem = plant.items["PlantMode:0"],
                  let codigoActual = modeItem["value"]?.numero.map({ Int($0) }),
                  Self.plantModes.contains(where: { $0.codigo == codigoActual })
            else {
                throw AristonNetError.accionNoDisponible(
                    "encendido de la planta sin modo conocido")
            }
            if isOn == (codigoActual != 5) {
                return // Ya está así: ni petición ni cambio de modo.
            }
            let options = modeItem["options"]?.arreglo?
                .compactMap(\.numero).map { Int($0) } ?? []
            if isOn {
                let candidatos = [plant.modoAntesDeApagar, 1]
                    .compactMap { $0 }
                    .filter { codigo in
                        codigo != 5
                            && Self.plantModes.contains {
                                $0.codigo == codigo
                            }
                            && (options.isEmpty
                                || options.contains(codigo))
                    }
                guard let destino = candidatos.first else {
                    throw AristonNetError.accionNoDisponible(
                        "encender no está entre los modos que declara "
                            + "la planta; elige el modo en «Modo de la "
                            + "instalación»")
                }
                try await setItem(
                    id: "PlantMode", zone: 0, value: Double(destino))
                registrarModoAntesDeApagar(gw: plant.gw, codigo: nil)
            } else {
                guard options.isEmpty || options.contains(5) else {
                    throw AristonNetError.accionNoDisponible(
                        "apagar no está entre los modos que declara "
                            + "la planta; elige el modo en «Modo de la "
                            + "instalación»")
                }
                try await setItem(id: "PlantMode", zone: 0, value: 5)
                registrarModoAntesDeApagar(
                    gw: plant.gw, codigo: codigoActual)
            }
        case .setThermostatTarget(let target) where zone == nil:
            guard Self.hasDhw(features: plant.features),
                  plant.items["DhwTemp:0"] != nil else {
                throw AristonNetError.accionNoDisponible("consigna de agua caliente")
            }
            try await setItem(id: "DhwTemp", zone: 0, value: target)
        case .genericNumber(let code, let value) where code == "DhwTemp" && zone == nil:
            try await performGalevo(.setThermostatTarget(value), plant: plant, zone: nil)
        case .setThermostatTarget(let target):
            // Se escribe en el item cuya consigna se enseña
            // (confort o deseada, el mismo criterio en lectura).
            guard let zone,
                  let itemID = Self.zoneTargetItemID(plant, zone: zone)
            else {
                throw AristonNetError.accionNoDisponible("consigna de la zona")
            }
            try await setItem(id: itemID, zone: zone, value: target)
        case .setThermostatMode(let mode):
            guard let zone,
                  let code = Self.zoneModes.first(where: { $0.nombre == mode })?.codigo,
                  plant.items["ZoneMode:\(zone)"] != nil else {
                throw AristonNetError.accionNoDisponible("modo de la zona «\(mode)»")
            }
            try await setItem(id: "ZoneMode", zone: zone, value: Double(code))
        default:
            throw AristonNetError.accionNoDisponible("acción no admitida en GALEVO")
        }
    }

    // MARK: - Acciones BSB

    private func performBsb(
        _ action: DeviceAction, plant: AristonPlant, zone: Int?
    ) async throws {
        let data = plant.estado
        switch action {
        case .setThermostatTarget(let target) where zone == nil:
            guard let comfort = data["dhwComfTemp"]?.objeto else {
                throw AristonNetError.accionNoDisponible("consigna de agua caliente")
            }
            _ = try await post(
                "remote/bsbPlantData/\(plant.gw)/dhwTemp",
                body: .object([
                    "new": .object([
                        "comf": .number(target),
                        "econ": data["dhwReduTemp"]?.objeto?["value"] ?? .number(target),
                    ]),
                    "old": .object([
                        "comf": comfort["value"] ?? .null,
                        "econ": data["dhwReduTemp"]?.objeto?["value"] ?? .null,
                    ]),
                ])
            )
        case .setThermostatMode(let mode) where zone == nil:
            guard data["dhwMode"] != nil, mode == "encendido" || mode == "apagado" else {
                throw AristonNetError.accionNoDisponible("modo de agua caliente «\(mode)»")
            }
            _ = try await post(
                "remote/bsbPlantData/\(plant.gw)/dhwMode",
                body: .object(["new": .number(mode == "encendido" ? 1 : 0)])
            )
        case .setPower(_, let isOn) where zone == nil:
            try await performBsb(
                .setThermostatMode(isOn ? "encendido" : "apagado"), plant: plant, zone: nil
            )
        case .setThermostatTarget(let target):
            guard let zone,
                  let zoneData = data["zones"]?.objeto?[String(zone)]?.objeto,
                  let comfort = zoneData["chComfTemp"]?.objeto else {
                throw AristonNetError.accionNoDisponible("consigna de la zona")
            }
            _ = try await post(
                "remote/bsbZones/\(plant.gw)/\(zone)/temperatures?isCooling=false",
                body: .object([
                    "new": .object([
                        "comf": .number(target),
                        "econ": zoneData["chRedTemp"]?.objeto?["value"] ?? .number(target),
                    ]),
                    "old": .object([
                        "comf": comfort["value"] ?? .null,
                        "econ": zoneData["chRedTemp"]?.objeto?["value"] ?? .null,
                    ]),
                ])
            )
        case .setThermostatMode(let mode):
            guard let zone,
                  let zoneData = data["zones"]?.objeto?[String(zone)]?.objeto,
                  let code = Self.bsbZoneModes.first(where: { $0.nombre == mode })?.codigo
            else {
                throw AristonNetError.accionNoDisponible("modo de la zona «\(mode)»")
            }
            let old = zoneData["mode"]?.objeto?["value"]?.numero
                ?? zoneData["mode"]?.numero ?? Double(code)
            _ = try await post(
                "remote/bsbZones/\(plant.gw)/\(zone)/mode?isCooling=false",
                body: .object(["new": .number(Double(code)), "old": .number(old)])
            )
        default:
            throw AristonNetError.accionNoDisponible("acción no admitida en BSB")
        }
    }

    // MARK: - Acciones VELIS

    private func performVelis(_ action: DeviceAction, plant: AristonPlant) async throws {
        guard let kind = plant.velis else {
            throw AristonNetError.accionNoDisponible(
                "familia de termo no reconocida; solo lectura"
            )
        }
        let data = plant.estado
        switch action {
        case .setPower(_, let isOn):
            guard data["on"] != nil else {
                throw AristonNetError.accionNoDisponible("encendido del termo")
            }
            _ = try await post("velis/\(kind.lectura)/\(plant.gw)/switch", body: .bool(isOn))
        case .setThermostatTarget(let target):
            if kind.consignaPorDuchas {
                throw AristonNetError.accionNoDisponible(
                    "este termo se ajusta por número de duchas, no por temperatura"
                )
            }
            guard kind.campoConsigna != nil else {
                throw AristonNetError.accionNoDisponible("consigna del termo")
            }
            if kind.escritura == "slpPlantData" {
                _ = try await post(
                    "velis/\(kind.escritura)/\(plant.gw)/temperatures",
                    body: .object([
                        "new": .object([
                            "comfort": .number(target),
                            "reduced": data["reducedTemp"] ?? .number(target),
                        ]),
                        "old": .object([
                            "comfort": data["comfortTemp"] ?? .null,
                            "reduced": data["reducedTemp"] ?? .null,
                        ]),
                    ])
                )
            } else {
                _ = try await post(
                    "velis/\(kind.escritura)/\(plant.gw)/temperature",
                    body: .object(["new": .number(target)])
                )
            }
        case .setThermostatMode(let mode):
            guard let code = kind.modos.first(where: { $0.nombre == mode })?.codigo else {
                throw AristonNetError.accionNoDisponible("modo del termo «\(mode)»")
            }
            var body: [String: JSONValue] = ["new": .number(Double(code))]
            if kind.accionModo == "operativeMode" {
                // La nube ignora algunos cambios sin el modo anterior.
                body["old"] = data[kind.campoModo] ?? .number(code == 0 ? 1 : 0)
            }
            _ = try await post(
                "velis/\(kind.escritura)/\(plant.gw)/\(kind.accionModo)",
                body: .object(body)
            )
        case .genericEnum(let code, let value) where code == kind.campoModo:
            try await performVelis(.setThermostatMode(value), plant: plant)
        case .genericBool(let code, let value) where code == "eco" && data["eco"] != nil:
            _ = try await post(
                "velis/\(kind.escritura)/\(plant.gw)/switchEco", body: .bool(value)
            )
        case .genericBool(let code, let value) where code == "boostOn" && data["boostOn"] != nil:
            _ = try await post(
                "velis/\(kind.escritura)/\(plant.gw)/boost", body: .bool(value)
            )
        default:
            throw AristonNetError.accionNoDisponible("acción no admitida en el termo")
        }
    }
}

// MARK: - Ayudas JSON

extension JSONValue {
    var objeto: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    var arreglo: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    /// Número venga como número o como texto numérico.
    var numero: Double? {
        switch self {
        case .number(let value): return value
        case .string(let value): return Double(value)
        default: return nil
        }
    }

    /// Booleano venga como booleano o como 0/1.
    var booleano: Bool? {
        switch self {
        case .bool(let value): return value
        case .number(let value): return value != 0
        default: return nil
        }
    }

    /// Texto venga como texto o como número (identificadores de planta).
    var texto: String? {
        switch self {
        case .string(let value): return value
        case .number(let value):
            return value == value.rounded() ? String(Int(value)) : String(value)
        default: return nil
        }
    }
}

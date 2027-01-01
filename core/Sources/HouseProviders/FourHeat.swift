import Foundation

// 4HEAT / TiEmme en la nube de marcas blancas, sin TCP local.
//
// Todo ocurre dentro de las aplicaciones hablando HTTPS con la nube del
// proveedor: login OAuth de usuario y contraseña, detalle de cada estufa,
// descarga del filemap (mapa de parámetros por placa) y estado/comandos por
// nube. Es un aparato de combustión: solo acciones ordinarias, dentro de los
// límites que declare el filemap, encendido con confirmación explícita y sin
// filemap confirmado todo queda en solo lectura «sin mapear».
//
// Hechos de protocolo según proyectos abiertos (MIT) y documentación de
// TiEmme: POST /Token, GET /api/devices/Details, GET /api/Devices/FileMap,
// GET /api/DeviceTypes/LastVersion, GET /api/devices/realTime y
// POST /api/devices/command. La familia (syevo o 2ways) sale del filemap.

/// Configuración de la cuenta 4HEAT. La app inyecta las credenciales desde el
/// llavero; nunca se guardan en el repositorio.
public struct FourHeatConfiguration: Sendable {
    public var username: String
    public var password: String
    /// Base de la nube TiEmme compartida por las marcas blancas.
    public var baseURL: URL
    /// Identificadores de estufa pegados por la persona usuaria. Si la info
    /// de usuario devuelve la lista de la cuenta, se unen sin duplicar.
    public var deviceIDs: [String]
    /// PIN de emparejamiento por dispositivo, solo para descargar su filemap.
    public var pairingPINs: [String: String]
    /// Intervalo mínimo entre lecturas de estado, en segundos.
    public var pollingInterval: TimeInterval

    public init(
        username: String,
        password: String,
        baseURL: URL = URL(string: "https://wifi4heat.azurewebsites.net")!,
        deviceIDs: [String] = [],
        pairingPINs: [String: String] = [:],
        pollingInterval: TimeInterval = 60
    ) {
        self.username = username
        self.password = password
        self.baseURL = baseURL
        self.deviceIDs = deviceIDs
        self.pairingPINs = pairingPINs
        self.pollingInterval = pollingInterval
    }
}

/// Sesión 4HEAT persistible en el llavero por la app.
public struct FourHeatSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var expiresAt: Date
    /// IDs de estufa conocidos, para redescubrir sin volver a pegarlos.
    public var deviceIDs: [String]
    public init(accessToken: String, expiresAt: Date, deviceIDs: [String] = []) {
        self.accessToken = accessToken
        self.expiresAt = expiresAt
        self.deviceIDs = deviceIDs
    }
}

/// Estado de un comando enviado por la nube.
public enum FourHeatCommandState: Equatable, Sendable {
    case sinComandos
    /// Enviado y esperando a que el estado real lo refleje; la nube encola
    /// el comando y el módulo lo recoge en su siguiente ciclo.
    case esperandoConfirmacion(desde: Date)
    case confirmado
}

public enum FourHeatError: Error, Equatable, Sendable {
    case sinSesion
    case credencialesRechazadas
    /// Bloqueo temporal de la nube; segundos de espera indicados.
    case bloqueado(segundos: Int)
    /// Sin filemap confirmado para esa placa no se escribe nada.
    case sinFilemap(deviceID: String)
    /// Encender exige confirmación explícita de la persona.
    case encendidoSinConfirmar
    case accionNoDisponible(String)
    case fueraDeLimites(String)
    case api(codigo: Int, mensaje: String)
    case respuestaInvalida(String)
}

extension FourHeatError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .sinSesion:
            return "La cuenta 4HEAT no está conectada todavía."
        case .credencialesRechazadas:
            return "La nube 4HEAT rechazó el usuario o la contraseña."
        case .bloqueado(let segundos):
            return "La nube 4HEAT pide esperar \(textoCantidadSegundos(segundos))."
        case .sinFilemap:
            return "Sin el mapa de parámetros confirmado de esta placa, la estufa queda en solo lectura."
        case .encendidoSinConfirmar:
            return "Confirma expresamente antes de encender la caldera."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en esta estufa: \(detalle)."
        case .fueraDeLimites(let detalle):
            return "Valor fuera de los límites que declara la placa: \(detalle)."
        case .api(let codigo, let mensaje):
            return "La nube 4HEAT respondió con error \(codigo): \(mensaje)."
        case .respuestaInvalida(let detalle):
            return "Respuesta de 4HEAT no reconocida: \(detalle)."
        }
    }
}

/// Transporte HTTP inyectable para probar sin red ni credenciales reales.
public protocol FourHeatHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Transporte real con URLSession.
public struct FourHeatURLSessionTransport: FourHeatHTTPTransport {
    public init() {}
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FourHeatError.respuestaInvalida("respuesta sin HTTP")
        }
        return (data, http)
    }
}

/// Reloj inyectable para caducidades y esperas de confirmación.
public protocol FourHeatClock: Sendable {
    func now() -> Date
}

public struct FourHeatSystemClock: FourHeatClock {
    public init() {}
    public func now() -> Date { Date() }
}

/// Familia de codificación de registros, según el filemap.
enum FourHeatFamily: String, Sendable {
    case syevo
    case twoWays = "2ways"
    case desconocida
}

/// Registro declarado por el filemap de una placa.
struct FourHeatRegister: Equatable, Sendable {
    var id: String
    var label: String
    var unit: String?
    var minValue: Double?
    var maxValue: Double?
    var writable: Bool
    /// Papel semántico: power, setpoint, powerLevel, temperature, alarm…
    var role: String?
    /// Código de comando si el filemap lo declara distinto del id.
    var commandCode: String?
}

/// Mapa de parámetros de una placa, cacheado por familia|código|versión.
struct FourHeatFileMap: Sendable {
    var family: FourHeatFamily
    var productCode: String?
    var productVersion: String?
    var registers: [FourHeatRegister]
    var raw: [String: JSONValue]

    var cacheKey: String {
        "\(family.rawValue)|\(productCode ?? "")|\(productVersion ?? "")"
    }

    func register(role: String) -> FourHeatRegister? {
        registers.first { $0.role == role }
    }
    func register(id: String) -> FourHeatRegister? {
        registers.first { $0.id == id || $0.commandCode == id }
    }
}

/// Estufa conocida, antes de mapear a capacidades.
struct FourHeatRawDevice: Sendable {
    var id: String
    var name: String
    var productCode: String?
    var productVersion: String?
    var familyHint: FourHeatFamily = .desconocida
    var fileMap: FourHeatFileMap?
    var values: [String: JSONValue] = [:]
    var raw: [String: JSONValue] = [:]
    /// Cuándo se leyó por última vez el estado de la cuenta
    /// (`realTime`) con éxito. Es la fecha de nuestra lectura, no
    /// una fecha declarada por la placa: si la respuesta trae su
    /// propia marca, queda en `metadatosRealTime` sin interpretar
    /// hasta constatar su formato con una cuenta real.
    var ultimaLectura: Date?
    /// Campos de `realTime` ajenos a `Values`, saneados y sin
    /// interpretar: se conservan para constatar con una cuenta
    /// real si la nube declara fecha, conexión o series, en vez
    /// de descartarlos y luego inventar esos datos en pantalla.
    var metadatosRealTime: [String: JSONValue] = [:]
}

public actor FourHeatProvider: DeviceProvider {
    public let providerID: ProviderID = .fourHeat

    private let configuration: FourHeatConfiguration
    private let transport: FourHeatHTTPTransport
    private let clock: FourHeatClock
    private let onSessionUpdated: @Sendable (FourHeatSession?) -> Void
    private let sleep: @Sendable (TimeInterval) async -> Void
    private var blockedUntil: Date?
    private var blockLevel = 0
    private var lastDiscoveryAt: Date?

    private var accessToken: String?
    private var tokenExpiresAt: Date?
    private var devices: [String: FourHeatRawDevice] = [:]
    private var deviceOrder: [String] = []
    /// Filemaps cacheados por familia|código|versión.
    private var fileMapCache: [String: FourHeatFileMap] = [:]
    private var commandStates: [String: FourHeatCommandState] = [:]
    private var pendingExpectations: [String: (registerID: String, value: Double)] = [:]
    private var lastRefreshAt: Date?

    public init(
        configuration: FourHeatConfiguration,
        transport: FourHeatHTTPTransport = FourHeatURLSessionTransport(),
        clock: FourHeatClock = FourHeatSystemClock(),
        session: FourHeatSession? = nil,
        onSessionUpdated: @escaping @Sendable (FourHeatSession?) -> Void = { _ in },
        sleep: @escaping @Sendable (TimeInterval) async -> Void = { segundos in
            try? await Task.sleep(nanoseconds: UInt64(segundos * 1_000_000_000))
        }
    ) {
        self.configuration = configuration
        self.transport = transport
        self.clock = clock
        self.onSessionUpdated = onSessionUpdated
        self.sleep = sleep
        if let session {
            accessToken = session.accessToken
            tokenExpiresAt = session.expiresAt
            deviceOrder = session.deviceIDs
        }
    }

    // MARK: - Sesión

    /// Inicia sesión o reanuda el token si sigue vigente.
    public func connect() async throws {
        if let tokenExpiresAt, tokenExpiresAt > clock.now().addingTimeInterval(3600),
           accessToken != nil {
            return
        }
        try await login()
    }

    private func login() async throws {
        var request = URLRequest(url: configuration.baseURL.appendingPathComponent("Token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "grant_type=password",
            "username=\(Self.formEncode(configuration.username.lowercased()))",
            "password=\(Self.formEncode(configuration.password))",
        ].joined(separator: "&")
        request.httpBody = Data(body.utf8)
        let (data, http) = try await transport.send(request)
        guard http.statusCode == 200 else {
            if http.statusCode == 400 || http.statusCode == 401 {
                throw FourHeatError.credencialesRechazadas
            }
            throw FourHeatError.api(codigo: http.statusCode, mensaje: "login")
        }
        let json = try Self.decodeObject(data)
        guard let token = json["access_token"]?.stringValue, !token.isEmpty else {
            throw FourHeatError.respuestaInvalida("login sin access_token")
        }
        accessToken = token
        let expiresIn = json["expires_in"]?.numberValue ?? 14 * 86_400
        tokenExpiresAt = clock.now().addingTimeInterval(expiresIn)
        notifySession()
    }

    private func notifySession() {
        guard let accessToken, let tokenExpiresAt else {
            onSessionUpdated(nil)
            return
        }
        onSessionUpdated(FourHeatSession(
            accessToken: accessToken,
            expiresAt: tokenExpiresAt,
            deviceIDs: deviceOrder
        ))
    }

    public func disconnect() async {
        accessToken = nil
        tokenExpiresAt = nil
        onSessionUpdated(nil)
    }

    /// Petición autenticada; ante 401 reautentica una sola vez y reintenta.
    private func authorized(
        path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        jsonBody: [String: JSONValue]? = nil,
        allowAnonymous: Bool = false
    ) async throws -> [String: JSONValue] {
        for attempt in 0...1 {
            if !allowAnonymous {
                try await connect()
            }
            var components = URLComponents(
                url: configuration.baseURL.appendingPathComponent(path),
                resolvingAgainstBaseURL: false
            )
            components?.queryItems = query.isEmpty ? nil : query
            guard let url = components?.url else {
                throw FourHeatError.respuestaInvalida("URL no válida: \(path)")
            }
            var request = URLRequest(url: url)
            request.httpMethod = method
            if let accessToken {
                request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            }
            if let jsonBody {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(jsonBody)
            }
            if let blockedUntil, blockedUntil > clock.now(), method != "GET" {
                throw FourHeatError.bloqueado(
                    segundos: Int(blockedUntil.timeIntervalSince(clock.now()).rounded(.up))
                )
            }
            let (data, http) = try await transport.send(request)
            if http.statusCode == 429 {
                // Backoff exponencial; las lecturas reintentan una vez tras
                // la espera, las escrituras nunca se repiten solas.
                blockLevel += 1
                let wait = pow(2, Double(blockLevel - 1))
                blockedUntil = clock.now().addingTimeInterval(wait)
                if method == "GET", attempt == 0 {
                    await sleep(wait)
                    blockedUntil = nil
                    continue
                }
                throw FourHeatError.bloqueado(segundos: Int(wait.rounded(.up)))
            }
            if (200..<300).contains(http.statusCode) {
                blockLevel = 0
            }
            if http.statusCode == 401, attempt == 0, !allowAnonymous {
                accessToken = nil
                tokenExpiresAt = nil
                continue
            }
            guard (200..<300).contains(http.statusCode) else {
                throw FourHeatError.api(codigo: http.statusCode, mensaje: path)
            }
            if data.isEmpty { return [:] }
            return try Self.decodeObject(data)
        }
        throw FourHeatError.sinSesion
    }

    // MARK: - Descubrimiento

    /// Lista las estufas: las pegadas por la persona más las que devuelva la
    /// info de usuario si la nube las expone, deduplicadas por ID.
    public func discoverDevices() async throws -> [ProviderDevice] {
        try await connect()
        var ids = configuration.deviceIDs
        if let fromAccount = try? await accountDeviceIDs() {
            for id in fromAccount where !ids.contains(id) { ids.append(id) }
        }
        deviceOrder = ids
        lastDiscoveryAt = clock.now()
        notifySession()
        for id in ids {
            var device = devices[id] ?? FourHeatRawDevice(id: id, name: "Caldera \(id)")
            if let details = try? await authorized(
                path: "api/devices/Details",
                query: [URLQueryItem(name: "id", value: id)]
            ) {
                device.raw = Self.sanitized(details)
                device.name = details["Name"]?.stringValue
                    ?? details["name"]?.stringValue ?? device.name
                device.productCode = details["ProductCode"]?.stringValue
                    ?? details["productCode"]?.stringValue
                device.productVersion = details["ProductVersion"]?.stringValue
                    ?? details["productVersion"]?.stringValue
                if let family = details["Family"]?.stringValue ?? details["family"]?.stringValue {
                    device.familyHint = FourHeatFamily(rawValue: family.lowercased()) ?? .desconocida
                }
            }
            device.fileMap = await downloadFileMap(for: device)
            devices[id] = device
        }
        return try await refresh(deviceIDs: ids)
    }

    /// Intenta leer las estufas asociadas a la cuenta; si la nube no lo
    /// expone, devuelve lista vacía y manda el ID pegado por la persona.
    private func accountDeviceIDs() async throws -> [String] {
        let info = try await authorized(path: "api/User/Info")
        var ids: [String] = []
        func collect(_ value: JSONValue) {
            switch value {
            case .object(let object):
                for (key, child) in object {
                    let lowered = key.lowercased()
                    if ["deviceid", "device_id"].contains(lowered),
                       let id = child.stringValue, !ids.contains(id) {
                        ids.append(id)
                    } else {
                        collect(child)
                    }
                }
            case .array(let array):
                array.forEach(collect)
            default:
                break
            }
        }
        collect(.object(info))
        return ids
    }

    /// Descarga el filemap por emparejamiento (con PIN) o por modelo, con
    /// caché por familia|código|versión. Sin filemap, `nil`: solo lectura.
    private func downloadFileMap(for device: FourHeatRawDevice) async -> FourHeatFileMap? {
        let key = "\(device.familyHint.rawValue)|\(device.productCode ?? "")|\(device.productVersion ?? "")"
        if let cached = fileMapCache[key], device.productCode != nil {
            return cached
        }
        var payload: [String: JSONValue]?
        if let pin = configuration.pairingPINs[device.id] {
            payload = try? await authorized(
                path: "api/Devices/FileMap",
                query: [
                    URLQueryItem(name: "pin", value: pin),
                    URLQueryItem(name: "id", value: device.id),
                ]
            )
        }
        if payload == nil, let code = device.productCode {
            let versionID = "\(device.familyHint.rawValue)|\(code)|\(device.productVersion ?? "")"
            if let response = try? await authorized(
                path: "api/DeviceTypes/LastVersion",
                query: [URLQueryItem(name: "id", value: versionID)],
                allowAnonymous: true
            ) {
                payload = Self.fileMapPayload(from: response)
            }
        }
        guard let payload, let map = Self.parseFileMap(payload) else { return nil }
        fileMapCache[map.cacheKey] = map
        return map
    }

    /// El filemap puede venir como objeto o como JSON dentro de `JsonMap`.
    static func fileMapPayload(from response: [String: JSONValue]) -> [String: JSONValue]? {
        if let text = response["JsonMap"]?.stringValue ?? response["jsonMap"]?.stringValue,
           let data = text.data(using: .utf8),
           let object = try? decodeObject(data) {
            return object
        }
        return response
    }

    /// Interpreta el filemap sin lista de modelos: familia, registros,
    /// etiquetas, unidades, límites y si son escribibles.
    static func parseFileMap(_ payload: [String: JSONValue]) -> FourHeatFileMap? {
        let familyText = (payload["comunicazione"]?.stringValue
            ?? payload["family"]?.stringValue ?? "").lowercased()
        let family = FourHeatFamily(rawValue: familyText) ?? .desconocida
        let rawRegisters = array(payload["comandi_log"])
            ?? array(payload["registers"])
            ?? array(payload["parameters"])
            ?? []
        // Sin registros declarados no hay mapa confirmado: no se escribe.
        guard !rawRegisters.isEmpty else { return nil }
        var registers: [FourHeatRegister] = []
        for item in rawRegisters {
            guard case .object(let object) = item else { continue }
            let id = object["id"]?.stringValue
                ?? object["code"]?.stringValue
                ?? object["Id"]?.stringValue
            guard let id else { continue }
            registers.append(FourHeatRegister(
                id: id,
                label: object["label"]?.stringValue ?? object["name"]?.stringValue ?? id,
                unit: object["unit"]?.stringValue,
                minValue: object["min"]?.numberValue ?? object["minValue"]?.numberValue,
                maxValue: object["max"]?.numberValue ?? object["maxValue"]?.numberValue,
                writable: object["writable"]?.boolValue ?? object["write"]?.boolValue ?? false,
                role: object["role"]?.stringValue ?? object["semantic"]?.stringValue,
                commandCode: object["command"]?.stringValue ?? object["commandCode"]?.stringValue
            ))
        }
        guard !registers.isEmpty else { return nil }
        return FourHeatFileMap(
            family: family,
            productCode: payload["productCode"]?.stringValue ?? payload["ProductCode"]?.stringValue,
            productVersion: payload["productVersion"]?.stringValue ?? payload["ProductVersion"]?.stringValue,
            registers: registers,
            raw: sanitized(payload)
        )
    }

    // MARK: - Estado

    /// Refresca el estado por nube y confirma comandos pendientes cuando el
    /// estado real ya los refleja.
    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        // Redescubrimiento espaciado para recoger estufas nuevas de la cuenta.
        if deviceIDs.isEmpty, let lastDiscoveryAt,
           clock.now().timeIntervalSince(lastDiscoveryAt)
               > configuration.pollingInterval * 30 {
            return try await discoverDevices()
        }
        if devices.isEmpty,
           !deviceOrder.isEmpty || !configuration.deviceIDs.isEmpty {
            return try await discoverDevices()
        }
        try await connect()
        let ids = deviceIDs.isEmpty ? deviceOrder : deviceIDs
        for id in ids {
            guard var device = devices[id] else { continue }
            let response = try await authorized(
                path: "api/devices/realTime",
                query: [URLQueryItem(name: "id", value: id)]
            )
            device.values = Self.decodeValues(
                response["Values"] ?? response["values"],
                family: device.fileMap?.family ?? device.familyHint
            )
            // Solo tras una lectura con éxito: un fallo conserva la
            // fecha anterior y la pantalla no finge estado fresco.
            device.ultimaLectura = clock.now()
            device.metadatosRealTime = Self.sanitized(response).filter {
                !["values"].contains($0.key.lowercased())
            }
            if let pending = pendingExpectations[id],
               let current = device.values[pending.registerID]?.numberValue,
               abs(current - pending.value) < 0.001 {
                pendingExpectations[id] = nil
                commandStates[id] = .confirmado
            }
            devices[id] = device
        }
        lastRefreshAt = clock.now()
        return ids.compactMap { devices[$0].map(providerDevice) }
    }

    /// Estado del último comando de una estufa, para la interfaz.
    public func commandState(for deviceID: String) -> FourHeatCommandState {
        commandStates[deviceID] ?? .sinComandos
    }

    /// Decodifica los valores de `realTime` según la familia del filemap.
    /// - 2ways: objeto id→valor o lista de objetos id/value.
    /// - syevo: cadenas de 18 caracteres marcador+id(5)+valor(12).
    static func decodeValues(_ raw: JSONValue?, family: FourHeatFamily) -> [String: JSONValue] {
        guard let raw else { return [:] }
        var values: [String: JSONValue] = [:]
        switch raw {
        case .object(let object):
            for (key, value) in object { values[key] = value }
        case .array(let array):
            for item in array {
                switch item {
                case .object(let object):
                    if let id = object["id"]?.stringValue ?? object["Id"]?.stringValue,
                       let value = object["value"] ?? object["Value"] {
                        values[id] = value
                    }
                case .string(let text):
                    if family == .syevo, let parsed = parseSyevoValue(text) {
                        values[parsed.id] = .number(parsed.value)
                    } else if let separator = text.firstIndex(of: ":") {
                        let id = String(text[..<separator])
                        let rest = String(text[text.index(after: separator)...])
                        values[id] = Double(rest).map(JSONValue.number) ?? .string(rest)
                    }
                default:
                    break
                }
            }
        default:
            break
        }
        return values
    }

    /// Valor syevo: marcador (1) + id de 5 dígitos + valor de 12 dígitos.
    static func parseSyevoValue(_ text: String) -> (id: String, value: Double)? {
        let characters = Array(text)
        guard characters.count == 18 else { return nil }
        let id = String(characters[1..<6])
        let rawValue = String(characters[6..<18])
        guard let value = Double(rawValue) else { return nil }
        return (id, value)
    }

    // MARK: - Acciones ordinarias

    /// Sin confirmación explícita, encender se rechaza siempre.
    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        try await perform(action, on: deviceID, confirmandoEncendido: false)
    }

    /// Acciones ordinarias dentro de los límites del filemap. Tras enviar,
    /// el comando queda «esperando confirmación» hasta que `realTime` lo
    /// refleje; nunca se reintenta una escritura automáticamente.
    public func perform(
        _ action: DeviceAction,
        on deviceID: String,
        confirmandoEncendido: Bool
    ) async throws {
        guard let device = devices[deviceID] else {
            throw FourHeatError.accionNoDisponible("estufa desconocida")
        }
        guard let fileMap = device.fileMap else {
            throw FourHeatError.sinFilemap(deviceID: deviceID)
        }
        let register: FourHeatRegister
        let value: Double
        switch action {
        case .setPower(_, let isOn):
            if isOn && !confirmandoEncendido {
                throw FourHeatError.encendidoSinConfirmar
            }
            guard let found = fileMap.register(role: "power"), found.writable else {
                throw FourHeatError.accionNoDisponible("encendido no declarado escribible")
            }
            register = found
            value = isOn ? 1 : 0
        case .setThermostatTarget(let target):
            guard let found = fileMap.register(role: "setpoint"), found.writable else {
                throw FourHeatError.accionNoDisponible("consigna no declarada escribible")
            }
            register = found
            value = target
        case .genericNumber(let code, let number):
            guard let found = fileMap.register(id: code)
                    ?? fileMap.register(role: code), found.writable,
                  ["powerLevel", "setpoint"].contains(found.role ?? "") else {
                throw FourHeatError.accionNoDisponible("solo potencia y consigna ordinarias")
            }
            register = found
            value = number
        case .genericEnum(let code, let text):
            guard code == "powerLevel" || fileMap.register(id: code)?.role == "powerLevel",
                  text.lowercased() == "auto",
                  let found = fileMap.register(role: "powerLevel"), found.writable else {
                throw FourHeatError.accionNoDisponible("solo potencia Auto como opción")
            }
            register = found
            // Auto se codifica como 0 cuando el filemap lo admite en su rango.
            value = 0
        default:
            throw FourHeatError.accionNoDisponible("acción no ordinaria para una caldera")
        }
        if let minValue = register.minValue, value < minValue {
            throw FourHeatError.fueraDeLimites("\(register.label): mínimo \(minValue)")
        }
        if let maxValue = register.maxValue, value > maxValue {
            throw FourHeatError.fueraDeLimites("\(register.label): máximo \(maxValue)")
        }
        let comando = Self.encodeCommand(register: register, value: value, family: fileMap.family)
        _ = try await authorized(
            path: "api/devices/command",
            method: "POST",
            jsonBody: [
                "id": .string(deviceID),
                "comando": .array(comando.map(JSONValue.string)),
            ]
        )
        pendingExpectations[deviceID] = (register.id, value)
        commandStates[deviceID] = .esperandoConfirmacion(desde: clock.now())
    }

    /// Codifica un comando ordinario según la familia del filemap.
    static func encodeCommand(
        register: FourHeatRegister,
        value: Double,
        family: FourHeatFamily
    ) -> [String] {
        let code = register.commandCode ?? register.id
        let formatted = value == value.rounded()
            ? String(Int(value)) : String(value)
        switch family {
        case .twoWays, .desconocida:
            return ["2WC", "1", code, formatted]
        case .syevo:
            let id = String(repeating: "0", count: max(0, 5 - register.id.count)) + register.id
            let raw = String(repeating: "0", count: max(0, 12 - formatted.count)) + formatted
            return ["SEC", "S\(id)\(raw)"]
        }
    }

    public func videoURL(for deviceID: String) async throws -> URL? { nil }

    // MARK: - Mapeo a capacidades

    private func providerDevice(_ device: FourHeatRawDevice) -> ProviderDevice {
        var capabilities: [Capability] = []
        if let fileMap = device.fileMap {
            for register in fileMap.registers {
                let value = device.values[register.id]?.numberValue
                switch register.role {
                case "power":
                    capabilities.append(.power(
                        code: register.id, channel: nil,
                        isOn: value.map { $0 != 0 }
                    ))
                case "setpoint":
                    // Rango solo si el filemap declara ambos extremos
                    // coherentes; sin rango, consigna en solo lectura.
                    let range: ClosedRange<Double>? = if let min = register.minValue,
                                                         let max = register.maxValue,
                                                         min <= max {
                        min...max
                    } else { nil }
                    capabilities.append(.thermostat(
                        currentTemperature: fileMap.register(role: "temperature")
                            .flatMap { device.values[$0.id]?.numberValue },
                        targetTemperature: value,
                        targetRange: range,
                        mode: nil,
                        availableModes: []
                    ))
                case "powerLevel":
                    // Código unificado por papel, no el id numérico del
                    // registro: el perfil de caldera agrupa por código
                    // conocido y `perform` resuelve el papel al registro
                    // real. Rango solo si el filemap declara ambos
                    // extremos; sin rango no se inventa 0...5 y la
                    // potencia queda en solo lectura con aviso.
                    let range: ClosedRange<Double>? =
                        if let min = register.minValue,
                           let max = register.maxValue, min <= max {
                            min...max
                        } else { nil }
                    capabilities.append(.genericNumber(
                        code: "powerLevel",
                        value: value,
                        range: range,
                        unit: register.unit,
                        writable: register.writable && range != nil
                    ))
                case "temperature":
                    // Unidad solo si el filemap la declara: sin
                    // declaración no se impone «°C» a un valor que
                    // podría venir en otra escala.
                    capabilities.append(.temperature(
                        code: register.id, value: value, unit: register.unit
                    ))
                case "alarm":
                    // Código unificado por papel para que la alarma
                    // entre en la sección Caldera; solo lectura siempre.
                    capabilities.append(.genericBool(
                        code: "alarm",
                        value: value.map { $0 != 0 },
                        writable: false
                    ))
                    // El valor crudo distinto de cero se conserva
                    // tal cual como texto de alarma: booleanizarlo
                    // sin enseñar el código que declara la placa
                    // perdería el dato real (p. ej. el número de
                    // error) y fingiría un sí/no que la cuenta no
                    // ha dicho con esas palabras.
                    if let value, value != 0 {
                        capabilities.append(.genericText(
                            code: "alarm",
                            value: value == value.rounded()
                                ? String(Int(value)) : String(value),
                            writable: false
                        ))
                    }
                default:
                    capabilities.append(.sensor(
                        code: register.id, value: value, unit: register.unit
                    ))
                }
            }
            // Valores que el filemap no declara: desconocidos en solo
            // lectura con aviso de capacidad extra, nunca descartados
            // en silencio ni convertidos en comando.
            let declared = Set(fileMap.registers.map(\.id))
            for (id, value) in device.values.sorted(by: { $0.key < $1.key })
            where !declared.contains(id) {
                capabilities.append(.unknown(
                    code: id, type: "sin mapear", value: value))
            }
        } else {
            // Sin mapa confirmado: valores crudos en solo lectura, etiquetados.
            for (id, value) in device.values.sorted(by: { $0.key < $1.key }) {
                capabilities.append(.unknown(code: id, type: "sin mapear", value: value))
            }
            if capabilities.isEmpty {
                capabilities.append(.unknown(code: "sin-mapear", type: "sin mapear", value: nil))
            }
        }
        var raw = device.raw
        raw["familia"] = .string((device.fileMap?.family ?? device.familyHint).rawValue)
        raw["conFilemap"] = .bool(device.fileMap != nil)
        // Fecha de la última lectura con éxito de la cuenta, para
        // enseñarla como tal junto al estado actual. Sin lectura
        // todavía no hay fecha que enseñar.
        if let ultimaLectura = device.ultimaLectura {
            raw["ultimaLectura"] = .string(
                ISO8601DateFormatter().string(from: ultimaLectura))
        }
        if !device.metadatosRealTime.isEmpty {
            raw["realTime"] = .object(device.metadatosRealTime)
        }
        // Unidad de la consigna solo si el filemap la declara; la
        // capacidad de termostato común no lleva unidad y sin esto
        // la pantalla tendría que inventarla.
        if let unidad = device.fileMap?.register(role: "setpoint")?.unit {
            raw["unidadConsigna"] = .string(unidad)
        }
        return ProviderDevice(
            provider: .fourHeat,
            id: device.id,
            name: device.name,
            category: "caldera",
            productName: device.productCode,
            isOnline: nil,
            capabilities: capabilities,
            raw: raw
        )
    }

    // MARK: - Utilidades

    static func decodeObject(_ data: Data) throws -> [String: JSONValue] {
        let value = try JSONDecoder().decode(JSONValue.self, from: data)
        guard case .object(let object) = value else {
            throw FourHeatError.respuestaInvalida("se esperaba un objeto JSON")
        }
        return object
    }

    /// Retira secretos del payload antes de conservarlo o mostrarlo.
    static func sanitized(_ object: [String: JSONValue]) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for (key, value) in object {
            let lowered = key.lowercased()
            if lowered.contains("devicekey") || lowered.contains("token")
                || lowered.contains("password") || lowered == "pin" {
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

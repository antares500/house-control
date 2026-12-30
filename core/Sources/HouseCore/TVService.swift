import Foundation
import Network

/// Un televisor que conoce este dispositivo: cómo llegar a él y lo que nos dio al emparejarlo
/// (el certificado de cliente de un Android TV, un token Samsung, una clave de cliente LG).
public struct TVRecord: Codable, Equatable {
    /// Id estable al que enlaza el plano (`link: {service: "tv", id}`).
    public var id: String
    public var name: String
    /// "androidtv", "cast", "samsung", "lg" o "roku".
    public var kind: String
    public var host: String
    public var port: Int?
    /// Para Wake-on-LAN, cuando el televisor la dio (Samsung, LG) o el dueño la tecleó.
    public var mac: String?
    public var model: String?
    public var maker: String?
    /// La dirección Google Cast del mismo televisor, cuando tiene una: qué suena y su volumen.
    public var castHost: String?
    /// Lo que dejó el emparejamiento: "cert" / "key" (DER base64), "token", "clientKey"…
    public var secrets: [String: String]

    public init(id: String, name: String, kind: String, host: String, port: Int? = nil, mac: String? = nil,
                model: String? = nil, maker: String? = nil, castHost: String? = nil, secrets: [String: String] = [:]) {
        self.id = id
        self.name = name
        self.kind = kind
        self.host = host
        self.port = port
        self.mac = mac
        self.model = model
        self.maker = maker
        self.castHost = castHost
        self.secrets = secrets
    }

    /// Lo que muestra el editor: nunca un secreto.
    public var dictionary: [String: Any] {
        var out: [String: Any] = ["id": id, "name": name, "kind": kind, "host": host, "title": TVService.kindTitle(kind)]
        if let model { out["model"] = model }
        if let maker { out["maker"] = maker }
        if let mac { out["mac"] = mac }
        if castHost != nil { out["cast"] = true }
        return out
    }
}

/// Cómo habla House Control con un tipo de televisor. Un controlador se hace para un
/// televisor emparejado y se conserva mientras siga emparejado; puede mantener una conexión
/// abierta (Android TV, LG) y decir por `onChange` cuándo el televisor cambió por sí mismo.
@MainActor
public protocol TVDriver: AnyObject {
    var onChange: (() -> Void)? { get set }
    /// El estado del televisor y lo que puede hacer (`DeviceReading.tv`, `.tvFeatures`); lanza
    /// cuando no se puede llegar al televisor (está apagado sin espera de red, o se fue).
    func read() async throws -> DeviceReading
    /// Aplica un comando del panel (ver `TVVocabulary`).
    func send(_ patch: [String: Any]) async throws
    /// Mantiene una conexión abierta para los informes propios del televisor mientras `on` (el plano lo enlaza).
    func watch(_ on: Bool)
    func close()
}

public extension TVDriver {
    func watch(_ on: Bool) {}
}

/// Los televisores en House Control: Android TV / Google TV (TCL, Xiaomi, Sony, Philips,
/// Hisense, Chromecast con Google TV…), Samsung (Tizen), LG (webOS), Roku y Google Cast, cada
/// uno emparejado una vez y después hablado directamente en la red local. La lista, con lo que
/// dio el emparejamiento, viaja a iPhones y Macs emparejados como las demás conexiones.
@MainActor
public final class TVService: DeviceService {
    public let id = "tv"
    public let title = "TVs"
    public var onChange: (() -> Void)?

    private let vault: SecretStore
    public private(set) var records: [TVRecord] = []
    private var drivers: [String: TVDriver] = [:]
    private var watched: Set<String> = []
    /// El emparejamiento Android TV en curso: el televisor muestra un código.
    private var pending: (record: TVRecord, pairing: AndroidTVPairing)?
    /// Lo que salió mal con cada televisor la última vez que se le preguntó.
    private var problems: [String: String] = [:]

    public init(vault: SecretStore) {
        self.vault = vault
        load()
    }

    private func load() {
        guard let data = vault.read(), let list = try? JSONDecoder().decode([TVRecord].self, from: data) else { return }
        records = list
    }

    private func save() {
        vault.write(records.isEmpty ? nil : try? JSONEncoder().encode(records))
    }

    public var isConnected: Bool { !records.isEmpty }
    /// Un Android TV muestra un código de emparejamiento.
    public var isPairing: Bool { pending != nil }

    public var info: [String: Any] {
        var out: [String: Any] = ["connected": isConnected, "tvs": records.map { r -> [String: Any] in
            var d = r.dictionary
            if let problem = problems[r.id] { d["error"] = problem }
            return d
        }]
        if let pending { out["pairing"] = pending.record.dictionary }
        return out
    }

    public nonisolated static func kindTitle(_ kind: String) -> String {
        switch kind {
        case "androidtv": "Android TV"
        case "cast": "Google Cast"
        case "samsung": "Samsung"
        case "lg": "LG webOS"
        case "roku": "Roku"
        default: kind
        }
    }

    // MARK: - Controladores

    private func driver(_ id: String) -> TVDriver? {
        if let existing = drivers[id] { return existing }
        guard let record = records.first(where: { $0.id == id }) else { return nil }
        let made: TVDriver
        let saveRecord: (TVRecord) -> Void = { [weak self] updated in self?.update(updated) }
        switch record.kind {
        case "androidtv": made = AndroidTVDriver(record: record)
        case "cast": made = CastTVDriver(record: record)
        case "samsung": made = SamsungTVDriver(record: record, save: saveRecord)
        case "lg": made = LGTVDriver(record: record, save: saveRecord)
        case "roku": made = RokuTVDriver(record: record)
        default: return nil
        }
        made.onChange = { [weak self] in self?.onChange?() }
        made.watch(watched.contains(id))
        drivers[id] = made
        return made
    }

    /// El lado Cast del mismo televisor, que sabe qué suena (Android TV solo dice qué app).
    private var castHelpers: [String: CastTVDriver] = [:]
    private func castHelper(_ record: TVRecord) -> CastTVDriver? {
        guard record.kind != "cast", let host = record.castHost else { return nil }
        if let existing = castHelpers[record.id] { return existing }
        let helper = CastTVDriver(record: TVRecord(id: record.id + "-cast", name: record.name, kind: "cast", host: host))
        castHelpers[record.id] = helper
        return helper
    }

    /// Conserva el registro que refrescó un controlador (un token Samsung nuevo) sin reiniciarlo.
    private func update(_ record: TVRecord) {
        guard let i = records.firstIndex(where: { $0.id == record.id }), records[i] != record else { return }
        records[i] = record
        save()
    }

    private func drop(_ id: String) {
        drivers.removeValue(forKey: id)?.close()
        castHelpers.removeValue(forKey: id)?.close()
    }

    // MARK: - DeviceService

    public func devices() async throws -> [ServiceDevice] {
        records.map { r in
            var d = ServiceDevice(id: r.id, name: r.name, kind: .tv)
            d.detail = [Self.kindTitle(r.kind), r.model, r.host].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            d.online = problems[r.id] == nil
            return d
        }
    }

    public func read(_ ids: Set<String>) async throws -> [String: DeviceReading] {
        var out: [String: DeviceReading] = [:]
        for id in ids {
            guard let record = records.first(where: { $0.id == id }), let driver = driver(id) else { continue }
            do {
                var reading = try await withTimeout(6) { try await driver.read() }
                if let cast = castHelper(record), reading.tv?["on"] as? Bool != false,
                   let extra = try? await withTimeout(3, { try await cast.read() }).tv {
                    // Cast sabe qué suena y hasta dónde; el protocolo propio del televisor sabe el resto.
                    var tv = reading.tv ?? [:]
                    for key in ["title", "playing"] where tv[key] == nil { tv[key] = extra[key] }
                    if tv["app"] == nil || (tv["app"] as? String)?.isEmpty == true { tv["app"] = extra["app"] }
                    reading.tv = tv
                }
                problems[id] = nil
                out[id] = reading
            } catch {
                problems[id] = error.localizedDescription
                out[id] = DeviceReading(tv: ["on": false], online: false)
            }
        }
        return out
    }

    public func send(kind: DeviceKind, id: String, patch: [String: Any], state: [String: Any]) async throws {
        guard let record = records.first(where: { $0.id == id }), let driver = driver(id) else {
            throw ServiceFailure("Este televisor ya no está emparejado")
        }
        // Un televisor apagado y dormido en la red quizá solo despierte por Wake-on-LAN.
        if patch["on"] as? Bool == true, let mac = record.mac {
            await WakeOnLAN.send(mac: mac, host: record.host)
        }
        // Las teclas de medios llegan a una sesión solo Cast (un móvil emitiendo) por Cast.
        if let cast = castHelper(record), let key = patch["key"] as? String, ["playpause", "play", "pause", "stop"].contains(key),
           (try? await cast.sendMedia(key)) == true {
            return
        }
        do {
            try await withTimeout(8) { try await driver.send(patch) }
        } catch {
            // Un controlador cuya conexión se quedó vieja se hace otra vez en el siguiente comando.
            drop(id)
            throw error
        }
    }

    public func watch(_ ids: Set<String>) {
        watched = ids
        for (id, driver) in drivers { driver.watch(ids.contains(id)) }
        for id in ids where drivers[id] == nil { _ = driver(id) }
    }

    public func disconnect() {
        for id in Array(drivers.keys) { drop(id) }
        pending?.pairing.cancel()
        pending = nil
        records = []
        problems = [:]
        save()
    }

    // MARK: - Emparejamiento

    /// Televisores encontrados en esta red (Bonjour, y SSDP donde el sistema lo permite), con los
    /// ya emparejados marcados.
    public func discover() async -> [[String: Any]] {
        let found = await TVDiscovery.scan()
        return found.map { tv in
            var d = tv.dictionary
            d["paired"] = records.contains { $0.host == tv.host && $0.kind == tv.kind }
            return d
        }
    }

    /// Empieza a emparejar el televisor en `host`. Android TV responde "code" (el televisor ahora
    /// muestra un código para `finishPairing`); Samsung y LG esperan a que el dueño permita House
    /// Control en el televisor; Roku y Cast no necesitan nada. Devuelve la info del servicio, con `pairing` puesto mientras debe un código.
    public func pair(kind: String, host: String, port: Int?, name: String?, model: String? = nil,
                     maker: String? = nil, castHost: String? = nil) async throws -> [String: Any] {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else { throw ServiceFailure("Escribe la dirección del televisor") }
        let kind = kind.isEmpty ? try await TVDiscovery.probe(host) : kind
        var record = TVRecord(id: Self.newId(kind: kind, host: host), name: name?.isEmpty == false ? name! : Self.kindTitle(kind),
                              kind: kind, host: host, port: port, model: model, maker: maker, castHost: castHost)
        if let old = records.first(where: { $0.host == host && $0.kind == kind }) { record.id = old.id }
        switch kind {
        case "androidtv":
            pending?.pairing.cancel()
            let identity = try AndroidTVIdentity.make()
            record.secrets = identity.secrets
            let pairing = AndroidTVPairing(host: host, port: 6467, identity: identity)
            try await pairing.start(clientName: "House Control")
            pending = (record, pairing)
            if record.castHost == nil { record.castHost = await TVDiscovery.castHost(near: host) }
            pending = (record, pairing)
            return info
        case "samsung":
            record = try await SamsungTVDriver.pair(record)
        case "lg":
            record = try await LGTVDriver.pair(record)
        case "roku":
            record = try await RokuTVDriver.probe(record)
        case "cast":
            record = try await CastTVDriver.probe(record)
        default:
            throw ServiceFailure("House Control no puede emparejar este tipo de televisor")
        }
        add(record)
        return info
    }

    /// Termina un emparejamiento Android TV con el código en la pantalla del televisor.
    public func finishPairing(code: String) async throws -> [String: Any] {
        guard let (record, pairing) = pending else { throw ServiceFailure("Empieza el emparejamiento otra vez: el televisor ya no muestra un código") }
        try await pairing.finish(code: code.trimmingCharacters(in: .whitespaces).uppercased())
        pending = nil
        var paired = record
        // El puerto de mando dice quién hizo el televisor y qué es.
        let probe = AndroidTVDriver(record: paired)
        if (try? await withTimeout(6, { try await probe.read() })) != nil {
            paired.model = probe.model.flatMap { $0.isEmpty ? nil : $0 } ?? paired.model
            paired.maker = probe.vendor.flatMap { $0.isEmpty ? nil : $0 } ?? paired.maker
        }
        probe.close()
        add(paired)
        return info
    }

    public func cancelPairing() {
        pending?.pairing.cancel()
        pending = nil
    }

    /// Olvida un televisor.
    public func remove(_ id: String) {
        drop(id)
        records.removeAll { $0.id == id }
        problems[id] = nil
        save()
    }

    private func add(_ record: TVRecord) {
        drop(record.id)
        records.removeAll { $0.id == record.id }
        records.append(record)
        problems[record.id] = nil
        save()
        onChange?()
    }

    static func newId(kind: String, host: String) -> String {
        "\(kind)-" + UUID().uuidString.prefix(8).lowercased()
    }

    // MARK: - Compartido con dispositivos emparejados

    /// Cada televisor emparejado con lo que dio el emparejamiento, para un iPhone o Mac emparejado.
    public var shareable: [String: Any]? {
        guard !records.isEmpty, let data = try? JSONEncoder().encode(records),
              let list = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return ["tvs": list]
    }

    /// Toma los televisores que emparejó otro dispositivo.
    public func adopt(_ shared: [String: Any]) {
        guard let list = shared["tvs"], let data = try? JSONSerialization.data(withJSONObject: list),
              let incoming = try? JSONDecoder().decode([TVRecord].self, from: data) else { return }
        for id in Array(drivers.keys) { drop(id) }
        records = incoming
        save()
    }
}

/// Ejecuta `work`, rindiéndose tras `seconds` segundos.
func withTimeout<T>(_ seconds: Double, _ work: @escaping @MainActor () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { @MainActor in try await work() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw ServiceFailure("El televisor no respondió")
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw ServiceFailure("El televisor no respondió") }
        return first
    }
}

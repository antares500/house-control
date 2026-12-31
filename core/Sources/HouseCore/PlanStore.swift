import Foundation
import CryptoKit

/// Persiste qué plano está activo y el archivo de plano propio del usuario.
/// Todo vive en ~/Library/Application Support/HouseControl (o HOUSE_DATA_DIR).
public final class PlanStore {
    public static let bundled = ["home", "studio", "house"]

    public let directory: URL
    public var customPlanURL: URL { directory.appendingPathComponent("plan.json") }
    private var settingsURL: URL { directory.appendingPathComponent("settings.json") }

    /// «home» / «studio» / «house» para las demos incluidas, o «custom» para plan.json.
    public private(set) var activePlan = "home"

    public init() {
        // HOUSE_DATA_DIR apunta la app a otra carpeta: una desechable para pruebas o capturas deja
        // en paz el plano real y la sesión de Smart Life.
        if let custom = ProcessInfo.processInfo.environment["HOUSE_DATA_DIR"], !custom.isEmpty {
            directory = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            directory = base.appendingPathComponent("HouseControl", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: settingsURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let plan = json["plan"] as? String {
            activePlan = plan
        }
        if activePlan == "custom", customPlan() == nil { activePlan = "home" }
        migrarNombreDireccion()
    }

    /// Migración de planos antiguos cuyo nombre es la dirección (o la
    /// referencia) en mayúsculas, de cuando Casa completa la ponía
    /// como nombre: la casa pasa a llamarse «Mi casa» y la dirección
    /// queda como dato secundario (`direccion` y `location`, que es
    /// lo que enseña Ajustes bajo el nombre). El resto del plano no
    /// se toca y no se guarda copia entre las casas anteriores: es
    /// la misma casa, solo cambia qué es nombre y qué es dirección.
    private func migrarNombreDireccion() {
        guard var plan = customPlan(),
              let nombre = plan["name"] as? String else { return }
        let entorno = plan["entorno"] as? [String: Any]
        let direccion = plan["direccion"] as? String
            ?? entorno?["direccion"] as? String
        let referencia = entorno?["referencia"] as? String
        guard Catastro.nombrePropio(nombre, direccion: direccion,
                                    referencia: referencia) != nombre
        else { return }
        let secundaria = direccion
            ?? (Catastro.pareceDireccion(nombre) ? nombre : nil)
        plan["name"] = "Mi casa"
        if let secundaria {
            if plan["direccion"] == nil { plan["direccion"] = secundaria }
            let ubicacion = (plan["location"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if ubicacion == nil || ubicacion?.isEmpty == true {
                plan["location"] = secundaria
            }
        }
        if let data = try? Self.encode(plan) {
            try? data.write(to: customPlanURL, options: .atomic)
        }
    }

    public func customPlan() -> [String: Any]? {
        guard let data = try? Data(contentsOf: customPlanURL) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    public var hasCustomPlan: Bool { FileManager.default.fileExists(atPath: customPlanURL.path) }

    /// El nombre que el usuario dio a su casa, para los menús. Nunca
    /// la dirección ni la referencia: si un plano antiguo las trae
    /// como nombre, se enseña «Mi casa» y la dirección va secundaria.
    public var customPlanName: String? {
        guard let plan = customPlan() else { return nil }
        return Catastro.nombrePropio(
            plan["name"] as? String,
            direccion: plan["direccion"] as? String
                ?? (plan["entorno"] as? [String: Any])?["direccion"]
                    as? String,
            referencia: (plan["entorno"] as? [String: Any])?["referencia"]
                as? String)
    }

    /// La dirección de la casa propia, como dato secundario del
    /// nombre (nunca lo sustituye).
    public var customPlanDireccion: String? {
        guard let plan = customPlan() else { return nil }
        if let direccion = plan["direccion"] as? String
            ?? (plan["entorno"] as? [String: Any])?["direccion"] as? String {
            return direccion
        }
        // Antes de la migración (o si no se pudo escribir): si el
        // nombre guardado es la dirección, es aquí donde va.
        if let nombre = plan["name"] as? String,
           Catastro.pareceDireccion(nombre) {
            return nombre
        }
        return nil
    }

    /// Huella del plano del usuario tal como está guardado; dos dispositivos con la misma
    /// revisión no tienen nada que intercambiar.
    public var customPlanRevision: String? {
        (try? Data(contentsOf: customPlanURL)).map(Self.revision(of:))
    }

    public static func revision(of data: Data) -> String {
        SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    public func select(_ plan: String) {
        guard Self.bundled.contains(plan) || (plan == "custom" && customPlan() != nil) else { return }
        activePlan = plan
        let data = try? JSONSerialization.data(withJSONObject: ["plan": plan])
        try? data?.write(to: settingsURL, options: .atomic)
    }

    /// Guarda `plan` como plano del usuario y lo activa.
    public func saveCustom(_ plan: [String: Any]) throws {
        try saveCustom(data: Self.encode(plan))
    }

    /// Guarda un plano ya serializado byte a byte, para que su revisión coincida con la del emisor.
    /// El plano que sustituye se conserva antes entre las casas anteriores.
    public func saveCustom(data: Data, select: Bool = true) throws {
        keepEarlier(before: data)
        try data.write(to: customPlanURL, options: .atomic)
        if select { self.select("custom") }
    }

    // MARK: - Casas anteriores

    /// Una copia de la casa tal como era antes de que algo la sustituyera.
    public struct Earlier: Identifiable, Equatable, Sendable {
        public let url: URL
        public let date: Date
        public let name: String
        public let rooms: Int
        public let devices: Int
        public var id: String { url.lastPathComponent }
    }

    /// Dónde se guardan las copias, junto a plan.json.
    public var earlierDirectory: URL { directory.appendingPathComponent("Earlier homes", isDirectory: true) }

    /// Cuántas copias se guardan; las más viejas salen primero.
    static let earlierLimit = 40

    /// Las copias guardadas, de la más nueva a la más vieja.
    public func earlierHomes() -> [Earlier] {
        let files = (try? FileManager.default.contentsOfDirectory(at: earlierDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url),
                  let plan = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let devices = ((plan["lights"] as? [Any])?.count ?? 0) + ((plan["acs"] as? [Any])?.count ?? 0)
            return Earlier(url: url, date: date,
                           name: Catastro.nombrePropio(
                               plan["name"] as? String,
                               direccion: plan["direccion"] as? String
                                   ?? (plan["entorno"] as? [String: Any])?["direccion"]
                                       as? String,
                               referencia: (plan["entorno"] as? [String: Any])?["referencia"]
                                   as? String),
                           rooms: (plan["rooms"] as? [Any])?.count ?? 0, devices: devices)
        }
        .sorted { $0.date > $1.date }
    }

    /// Vuelve a poner una copia guardada como casa (la que sustituye se guarda a su vez) y devuelve sus bytes.
    @discardableResult
    public func restore(_ earlier: Earlier) throws -> Data {
        let data = try Data(contentsOf: earlier.url)
        _ = try Self.validate(data)
        try saveCustom(data: data)
        return data
    }

    /// Guarda el plano actual antes de que `next` lo sustituya. Una casa distinta (otro nombre,
    /// otras habitaciones) se guarda siempre; una edición de la misma, como mucho una vez por hora,
    /// para que una sesión larga en el editor no expulse las casas más viejas.
    private func keepEarlier(before next: Data) {
        guard let current = try? Data(contentsOf: customPlanURL), current != next,
              let old = try? JSONSerialization.jsonObject(with: current) as? [String: Any] else { return }
        let new = (try? JSONSerialization.jsonObject(with: next) as? [String: Any]) ?? [:]
        let fm = FileManager.default
        let kept = earlierHomes()
        if Self.sameHome(old, new), let last = kept.first, Date().timeIntervalSince(last.date) < 3600 { return }
        if kept.contains(where: { (try? Data(contentsOf: $0.url)) == current }) { return }
        try? fm.createDirectory(at: earlierDirectory, withIntermediateDirectories: true)
        let stamp = Self.stampFormatter.string(from: Date())
        let url = earlierDirectory.appendingPathComponent("plan-\(stamp)-\(Self.revision(of: current)).json")
        try? current.write(to: url, options: .atomic)
        for extra in earlierHomes().dropFirst(Self.earlierLimit) { try? fm.removeItem(at: extra.url) }
    }

    /// La misma casa, editada: su nombre y sus habitaciones son los mismos.
    static func sameHome(_ a: [String: Any], _ b: [String: Any]) -> Bool {
        func rooms(_ p: [String: Any]) -> [String] { ((p["rooms"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }.sorted() }
        return (a["name"] as? String) == (b["name"] as? String) && rooms(a) == rooms(b)
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    public static func encode(_ plan: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: plan, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Comprueba que `data` es siquiera un plano antes de que sustituya al del usuario.
    public static func validate(_ data: Data) throws -> [String: Any] {
        guard let plan = try JSONSerialization.jsonObject(with: data) as? [String: Any], plan["rooms"] is [Any] else {
            throw NSError(domain: "HouseControl", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Este archivo no es un plano de House Control (sin lista \"rooms\")."])
        }
        return plan
    }

    public func importPlan(from url: URL) throws {
        try saveCustom(Self.validate(try Data(contentsOf: url)))
    }

    /// «Eliminar todo»: vacía la carpeta de datos entera (plano, casas
    /// anteriores, ajustes, organización de proveedores, registros y los
    /// archivos de sesión que vivan aquí) y vuelve a la demo incluida,
    /// como recién instalada. Las sesiones del llavero las borra la app.
    public func borrarTodo() {
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: url)
        }
        activePlan = "home"
    }

    /// Olvida el plano del usuario y vuelve a la demo incluida.
    public func removeCustom() {
        try? FileManager.default.removeItem(at: customPlanURL)
        if activePlan == "custom" { select("home") }
    }

    /// El plano que la interfaz debe dibujar: el JSON personalizado en línea, o el nombre de una demo incluida.
    public func bootPayload() -> [String: Any] {
        var boot: [String: Any] = ["plan": activePlan, "hasCustomPlan": hasCustomPlan]
        // El desplegable de casas de la cabecera: nombre propio y casas anteriores recuperables.
        if let customPlanName { boot["customPlanName"] = customPlanName }
        if let customPlanDireccion {
            boot["customPlanDireccion"] = customPlanDireccion
        }
        boot["earlierHomes"] = earlierHomes().prefix(12).map { ["id": $0.id, "name": $0.name] }
        // El desplegable de casas, completo y siempre presente: la
        // propia (nombre editable, dirección secundaria) y las
        // anteriores recuperables. Las de las cuentas de proveedores
        // las añade la app en su bootPayload («casasProveedores»),
        // porque conectar no crea plano ni enlaza nada por sí solo.
        var casas: [[String: Any]] = []
        if hasCustomPlan {
            var propia: [String: Any] = [
                "id": "custom", "nombre": customPlanName ?? "Mi casa",
                "activa": activePlan == "custom",
            ]
            if let customPlanDireccion {
                propia["direccion"] = customPlanDireccion
            }
            casas.append(propia)
        }
        casas += earlierHomes().prefix(12).map {
            ["id": "anterior:\($0.id)", "nombre": $0.name, "activa": false]
        }
        // Una sola lista de casas: los ejemplos también van en ella,
        // con el mismo nombre en Ajustes y en el desplegable.
        casas += [("home", "Demo · Piso"), ("studio", "Demo · Estudio"),
                  ("house", "Demo · Casa de dos plantas")].map {
            ["id": $0.0, "nombre": $0.1, "activa": activePlan == $0.0]
        }
        boot["casas"] = casas
        if activePlan == "custom", let plan = customPlan() { boot["config"] = plan }
        return boot
    }
}

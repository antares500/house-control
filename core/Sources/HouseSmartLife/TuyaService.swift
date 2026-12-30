import Foundation
import HouseCore
import HouseProviders
import CryptoKit

/// Cliente mínimo para la OpenAPI de Tuya Cloud (proyecto «Smart Home» con la cuenta de la
/// app Smart Life enlazada a él). Cubre exactamente lo que la app necesita: listar
/// dispositivos, leer su estado, enviar comandos.
@MainActor
final class TuyaService {
    struct Credentials: Codable {
        var accessId: String
        var accessSecret: String
        var region: String
    }

    struct Failure: LocalizedError {
        let message: String
        var code = ""
        var errorDescription: String? { message }
    }

    static let hosts: [String: String] = [
        "eu": "openapi.tuyaeu.com",        // Europa Central
        "eu-w": "openapi-weaz.tuyaeu.com", // Europa Occidental
        "us": "openapi.tuyaus.com",        // América Occidental
        "us-e": "openapi-ueaz.tuyaus.com", // América Oriental
        "cn": "openapi.tuyacn.com",
        "in": "openapi.tuyain.com",
        "sg": "openapi-sg.iotbing.com",
    ]

    private let fileURL: URL
    private(set) var credentials: Credentials?
    private var token: String?
    private var tokenExpiry = Date.distantPast
    /// Códigos de punto de datos que informó cada dispositivo, usados para elegir el dialecto de comando correcto.
    private(set) var knownCodes: [String: Set<String>] = [:]
    private(set) var knownRanges: [String: TuyaMapper.Ranges] = [:]
    /// Nunca se rellena aquí: esta ruta no lee especificaciones de dispositivo, así que los
    /// mapeos caen a los valores del conjunto de instrucciones estándar.
    private(set) var knownEnums: [String: TuyaMapper.Enums] = [:]
    /// Esta ruta no lee especificaciones: el proveedor infiere descriptores
    /// del estado y de los códigos semánticos conocidos, sin fingir el resto.
    private(set) var descriptoresConocidos: [String: [ProviderFunctionDescriptor]] = [:]

    init(directory: URL) {
        fileURL = directory.appendingPathComponent("tuya.json")
        if let data = try? Data(contentsOf: fileURL) {
            credentials = try? JSONDecoder().decode(Credentials.self, from: data)
        }
    }

    var isConfigured: Bool {
        guard let c = credentials else { return false }
        return !c.accessId.isEmpty && !c.accessSecret.isEmpty && Self.hosts[c.region] != nil
    }

    /// Lo que la interfaz puede saber: nunca el propio secreto.
    var publicInfo: [String: Any] {
        ["configured": isConfigured, "accessId": credentials?.accessId ?? "", "region": credentials?.region ?? "eu",
         "hasSecret": !(credentials?.accessSecret.isEmpty ?? true)]
    }

    func save(_ new: Credentials?) throws {
        credentials = new
        token = nil
        tokenExpiry = .distantPast
        guard let new else {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        try JSONEncoder().encode(new).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    // MARK: - API

    /// Cada dispositivo de la cuenta Smart Life enlazada, con los códigos DP que admite.
    func listDevices() async throws -> [[String: Any]] {
        var devices: [[String: Any]] = []
        var lastKey: String?
        repeat {
            var query = ["size": "50"]
            if let lastKey { query["last_row_key"] = lastKey }
            let result = try await request("GET", "/v1.0/iot-01/associated-users/devices", query: query)
            guard let page = result as? [String: Any] else { break }
            for d in page["devices"] as? [[String: Any]] ?? [] {
                guard let id = d["id"] as? String else { continue }
                let status = d["status"] as? [[String: Any]] ?? []
                let codes = status.compactMap { $0["code"] as? String }
                knownCodes[id] = Set(codes)
                var dispositivo: [String: Any] = [
                    "id": id,
                    "name": d["name"] as? String ?? id,
                    "category": d["category"] as? String ?? "",
                    "product": d["product_name"] as? String ?? "",
                    "online": d["online"] as? Bool ?? false,
                    "codes": codes,
                    // Estado crudo y parentesco para el modelo común.
                    "status": status,
                ]
                if let casa = (d["home_name"] as? String)
                    ?? (d["homeName"] as? String) ?? (d["home"] as? String),
                   !casa.isEmpty {
                    dispositivo["home"] = casa
                }
                if let habitacion = (d["room_name"] as? String)
                    ?? (d["roomName"] as? String) ?? (d["room"] as? String),
                   !habitacion.isEmpty {
                    dispositivo["room"] = habitacion
                }
                if let padre = (d["parent_id"] as? String)
                    ?? (d["parentId"] as? String)
                    ?? (d["parent_device_id"] as? String),
                   !padre.isEmpty {
                    dispositivo["parentId"] = padre
                }
                if let sub = d["sub"] { dispositivo["sub"] = sub }
                devices.append(dispositivo)
            }
            lastKey = (page["has_more"] as? Bool ?? false) ? page["last_row_key"] as? String : nil
        } while lastKey != nil
        return devices
    }

    /// Puntos de datos actuales de los dispositivos dados, claveados por id de dispositivo.
    func status(of ids: [String]) async throws -> [String: [[String: Any]]] {
        var out: [String: [[String: Any]]] = [:]
        for chunk in stride(from: 0, to: ids.count, by: 20).map({ Array(ids[$0..<min($0 + 20, ids.count)]) }) {
            let result = try await request("GET", "/v1.0/iot-03/devices/status", query: ["device_ids": chunk.joined(separator: ",")])
            for entry in result as? [[String: Any]] ?? [] {
                guard let id = entry["id"] as? String, let status = entry["status"] as? [[String: Any]] else { continue }
                out[id] = status
                knownCodes[id] = Set(status.compactMap { $0["code"] as? String })
            }
        }
        return out
    }

    func send(_ commands: [[String: Any]], to deviceId: String) async throws {
        guard !commands.isEmpty else { return }
        let body = try JSONSerialization.data(withJSONObject: ["commands": commands])
        _ = try await request("POST", "/v1.0/iot-03/devices/\(deviceId)/commands", body: body)
    }

    /// La dirección de emisión en directo de una cámara ("hls", "rtsp"…), de la API IPC de la plataforma IoT.
    func streamURL(_ deviceId: String, type: String) async throws -> String? {
        let body = try JSONSerialization.data(withJSONObject: ["type": type])
        let result = try await request("POST", "/v1.0/devices/\(deviceId)/stream/actions/allocate", body: body)
        return (result as? [String: Any])?["url"] as? String
    }

    // MARK: - Firma

    private func accessToken() async throws -> String {
        if let token, tokenExpiry > Date().addingTimeInterval(60) { return token }
        let result = try await request("GET", "/v1.0/token", query: ["grant_type": "1"], authorized: false)
        guard let dict = result as? [String: Any], let value = dict["access_token"] as? String else {
            throw Failure(message: "Tuya no devolvió un token de acceso")
        }
        token = value
        tokenExpiry = Date().addingTimeInterval(TimeInterval(dict["expire_time"] as? Int ?? 3600))
        return value
    }

    private func request(_ method: String, _ path: String, query: [String: String] = [:],
                         body: Data? = nil, authorized: Bool = true, retry: Bool = true) async throws -> Any {
        guard let c = credentials, isConfigured, let host = Self.hosts[c.region] else {
            throw Failure(message: "Las credenciales de Tuya no están puestas")
        }
        let sorted = query.sorted { $0.key < $1.key }
        let queryString = sorted.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        let signedURL = queryString.isEmpty ? path : "\(path)?\(queryString)"
        guard let url = URL(string: "https://\(host)\(signedURL)") else { throw Failure(message: "URL de petición no válida") }

        let bodyHash = SHA256.hash(data: body ?? Data()).map { String(format: "%02x", $0) }.joined()
        let t = String(Int(Date().timeIntervalSince1970 * 1000))
        let token = authorized ? try await accessToken() : ""
        let payload = c.accessId + token + t + "\(method)\n\(bodyHash)\n\n\(signedURL)"
        let mac = HMAC<SHA256>.authenticationCode(for: Data(payload.utf8), using: SymmetricKey(data: Data(c.accessSecret.utf8)))
        let sign = mac.map { String(format: "%02X", $0) }.joined()

        var req = URLRequest(url: url, timeoutInterval: 12)
        req.httpMethod = method
        req.httpBody = body
        req.setValue(c.accessId, forHTTPHeaderField: "client_id")
        req.setValue(sign, forHTTPHeaderField: "sign")
        req.setValue(t, forHTTPHeaderField: "t")
        req.setValue("HMAC-SHA256", forHTTPHeaderField: "sign_method")
        if authorized { req.setValue(token, forHTTPHeaderField: "access_token") }
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }

        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(message: "Respuesta inesperada de Tuya")
        }
        if json["success"] as? Bool == true { return json["result"] ?? NSNull() }
        let code = json["code"] as? Int ?? 0
        // 1010 / 1011: token caducado o no válido. Traer uno nuevo una vez.
        if authorized, retry, code == 1010 || code == 1011 {
            self.token = nil
            return try await request(method, path, query: query, body: body, authorized: true, retry: false)
        }
        throw Failure(message: "\(json["msg"] as? String ?? "Tuya request failed") (código \(code))", code: String(code))
    }
}

/// Traduce entre el estado de dispositivo de la app y el «conjunto de instrucciones estándar» de Tuya.
/// Los dispositivos difieren en qué puntos de datos exponen y en sus rangos de valores, así
/// que cada mapeo comprueba los códigos que el dispositivo informó de verdad y salta en silencio lo que no puede hacer.
enum TuyaMapper {
    /// (min, max) de un punto de datos numérico, de la especificación del dispositivo cuando se conoce.
    typealias Ranges = [String: (Double, Double)]
    /// Los valores que toma un punto de datos enum (o las etiquetas de los bits de un bitmap), de
    /// la especificación del dispositivo cuando se conoce.
    typealias Enums = [String: [String]]

    private static let acModes = ["cool": "cold", "heat": "hot", "dry": "wet", "fan": "wind", "auto": "auto"]
    private static let acFans = ["auto": "auto", "low": "low", "medium": "mid", "high": "high", "turbo": "strong"]
    // Los aires infrarrojos (un mando aprendido por un emisor IR) numeran sus modos y velocidades de ventilador.
    private static let irModes = ["cool": 0, "heat": 1, "auto": 2, "fan": 3, "dry": 4]
    private static let irFans = ["auto": 0, "low": 1, "medium": 2, "high": 3, "turbo": 3]

    private static func pick(_ candidates: [String], in codes: Set<String>, override: Any?) -> String? {
        if let o = override as? String, !o.isEmpty { return o }
        return candidates.first { codes.contains($0) }
    }

    /// Rango de un punto de brillo / temperatura: gana la especificación; si no, los puntos
    /// `_v2` son 0…1000 y los legacy 0…255.
    private static func range(_ code: String, _ ranges: Ranges, floor: Double = 0) -> (Double, Double) {
        if let r = ranges[code], r.1 > r.0 { return r }
        return code.hasSuffix("_v2") ? (floor > 0 ? 10 : 0, 1000) : (floor, 255)
    }

    static func lightCommands(patch: [String: Any], state: [String: Any], link: [String: Any],
                              codes: Set<String>, ranges: Ranges = [:]) -> [[String: Any]] {
        let custom = link["codes"] as? [String: Any] ?? [:]
        var out: [[String: Any]] = []
        if let on = patch["on"] as? Bool {
            // Un enchufe plano solo tiene un interruptor; asumir switch_1 cuando el dispositivo aún no informó.
            let code = pick(["switch_led", "switch_1", "switch"], in: codes, override: custom["switch"]) ?? "switch_1"
            out.append(["code": code, "value": on])
        }
        if let b = patch["brightness"] as? Double, let code = pick(["bright_value_v2", "bright_value"], in: codes, override: nil) {
            let (lo, hi) = range(code, ranges, floor: 25)
            out.append(["code": code, "value": Int((lo + b * (hi - lo)).rounded())])
        }
        if let k = patch["temp"] as? Double, let code = pick(["temp_value_v2", "temp_value"], in: codes, override: nil) {
            let t = max(0, min(1, (k - 2200) / (6500 - 2200)))
            let (lo, hi) = range(code, ranges)
            if codes.contains("work_mode") { out.append(["code": "work_mode", "value": "white"]) }
            out.append(["code": code, "value": Int((lo + t * (hi - lo)).rounded())])
        }
        if let hex = patch["color"] as? String, let (h, s, _) = hsv(hex),
           let code = pick(["colour_data_v2", "colour_data"], in: codes, override: nil) {
            // La saturación y el valor comparten la escala de brillo de la misma generación.
            let scale = range(code == "colour_data_v2" ? "bright_value_v2" : "bright_value", ranges).1 > 255 ? 1000.0 : 255.0
            let v = max(0.01, state["brightness"] as? Double ?? 1)
            if codes.contains("work_mode") { out.append(["code": "work_mode", "value": "colour"]) }
            // Enviado como cadena JSON, que es también como lo informa el dispositivo.
            out.append(["code": code, "value": "{\"h\":\(Int(h)),\"s\":\(Int(s * scale)),\"v\":\(Int(v * scale))}"])
        }
        return out
    }

    static func lightState(from status: [[String: Any]], ranges: Ranges = [:]) -> [String: Any] {
        var out: [String: Any] = [:]
        for dp in status {
            guard let code = dp["code"] as? String, let value = dp["value"] else { continue }
            switch code {
            case "switch_led", "switch_1", "switch":
                if out["on"] == nil, let v = value as? Bool { out["on"] = v }
            case "bright_value_v2", "bright_value":
                if let v = value as? Double {
                    let (lo, hi) = range(code, ranges, floor: 25)
                    out["brightness"] = max(0.05, min(1, (v - lo) / (hi - lo)))
                }
            case "temp_value_v2", "temp_value":
                if let v = value as? Double {
                    let (lo, hi) = range(code, ranges)
                    out["temp"] = 2200 + max(0, min(1, (v - lo) / (hi - lo))) * 4300
                }
            default: break
            }
        }
        return out
    }

    /// Verdadero para un aire que es un mando aprendido por un emisor infrarrojo. Esos aceptan el
    /// conjunto de teclas «PowerOn / PowerOff / T / M / F» y nunca informan su estado de vuelta.
    static func isInfraredAC(_ codes: Set<String>) -> Bool {
        codes.contains("PowerOn") || codes.contains("PowerOff")
    }

    /// Una pulsación de un mando infrarrojo, y la pieza de estado de la app que lleva.
    struct InfraredKey {
        let field: String
        let command: [String: Any]
    }

    /// Las pulsaciones que llevan un aire infrarrojo a `patch`. El orden importa para un mando:
    /// encendido primero, después modo, después la consigna y el ventilador.
    static func infraredKeys(patch: [String: Any]) -> [InfraredKey] {
        var out: [InfraredKey] = []
        if let on = patch["on"] as? Bool {
            let key = on ? "PowerOn" : "PowerOff"
            out.append(InfraredKey(field: "on", command: ["code": key, "value": key]))
        }
        if let m = patch["mode"] as? String, let v = irModes[m] {
            out.append(InfraredKey(field: "mode", command: ["code": "M", "value": v]))
        }
        if let t = patch["target"] as? Double {
            out.append(InfraredKey(field: "target", command: ["code": "T", "value": Int(t)]))
        }
        if let f = patch["fan"] as? String, let v = irFans[f] {
            out.append(InfraredKey(field: "fan", command: ["code": "F", "value": v]))
        }
        return out
    }

    /// Lo que el panel puede ofrecer para un aire enlazado. Los controles para los que el
    /// dispositivo no tiene función se ocultan en vez de fingir que funcionan. Nil hasta conocer las funciones.
    static func acFeatures(codes: Set<String>, ranges: Ranges) -> [String: Any]? {
        guard !codes.isEmpty else { return nil }
        let allModes = ["cool", "heat", "dry", "fan", "auto"]
        if isInfraredAC(codes) {
            let m = ranges["M"] ?? (0, 4), f = ranges["F"] ?? (0, 3)
            return [
                "infrared": true,
                "modes": allModes.filter { Double(irModes[$0] ?? 99) >= m.0 && Double(irModes[$0] ?? 99) <= m.1 },
                // Turbo comparte la velocidad máxima con High en un mando, así que no se ofrece dos veces.
                "fans": ["auto", "low", "medium", "high"].filter { Double(irFans[$0] ?? 99) >= f.0 && Double(irFans[$0] ?? 99) <= f.1 },
                "sleep": false, "eco": false, "swing": false,
            ]
        }
        return [
            "infrared": false,
            "modes": codes.contains("mode") ? allModes : [],
            "fans": codes.contains("fan_speed_enum") || codes.contains("windspeed") ? ["auto", "low", "medium", "high", "turbo"] : [],
            "sleep": codes.contains("sleep"), "eco": codes.contains("eco"), "swing": false,
        ]
    }

    static func acCommands(patch: [String: Any], link: [String: Any], codes: Set<String>) -> [[String: Any]] {
        let custom = link["codes"] as? [String: Any] ?? [:]
        var out: [[String: Any]] = []

        if isInfraredAC(codes) { return infraredKeys(patch: patch).map(\.command) }

        if let on = patch["on"] as? Bool {
            out.append(["code": pick(["switch", "power", "switch_1"], in: codes, override: custom["switch"]) ?? "switch", "value": on])
        }
        if let t = patch["target"] as? Double {
            out.append(["code": pick(["temp_set"], in: codes, override: custom["target"]) ?? "temp_set", "value": Int(t)])
        }
        if let m = patch["mode"] as? String, let v = acModes[m] {
            out.append(["code": pick(["mode"], in: codes, override: custom["mode"]) ?? "mode", "value": v])
        }
        if let f = patch["fan"] as? String, let v = acFans[f],
           let code = pick(["fan_speed_enum", "windspeed"], in: codes, override: custom["fan"]) {
            out.append(["code": code, "value": v])
        }
        if let s = patch["sleep"] as? Bool, codes.contains("sleep") { out.append(["code": "sleep", "value": s]) }
        if let e = patch["eco"] as? Bool, codes.contains("eco") { out.append(["code": "eco", "value": e]) }
        return out
    }

    // MARK: Cámaras («sp» y amigos)

    /// Las categorías de cámara de Tuya; un dispositivo con los puntos de datos de cámara también cuenta.
    static let cameraCategories: Set<String> = ["sp", "dghsxj", "sp_wnq", "spxj", "ipc"]
    static func isCamera(category: String, codes: Set<String>) -> Bool {
        cameraCategories.contains(category) || codes.contains("basic_private") || codes.contains("ptz_control")
            || (codes.contains("record_switch") && codes.contains("motion_switch"))
    }

    /// La visión nocturna del panel y el enum `basic_nightvision` de Tuya.
    private static let nightModes = ["auto": "0", "off": "1", "on": "2"]
    private static let ptzDirections = ["up": "0", "right": "2", "down": "4", "left": "6"]

    static func cameraFeatures(codes: Set<String>) -> [String: Any] {
        [
            "privacy": codes.contains("basic_private"),
            "night": codes.contains("basic_nightvision"),
            "motion": codes.contains("motion_switch"),
            "record": codes.contains("record_switch"),
            "flip": codes.contains("basic_flip"),
            "led": codes.contains("basic_indicator"),
            "ptz": codes.contains("ptz_control"),
            "snapshot": false, // Tuya solo emite vídeo
            "stream": true,
        ]
    }

    static func cameraState(from status: [[String: Any]]) -> [String: Any] {
        var out: [String: Any] = [:]
        for dp in status {
            guard let code = dp["code"] as? String, let value = dp["value"] else { continue }
            switch code {
            case "basic_private": if let v = value as? Bool { out["on"] = !v }
            case "basic_nightvision":
                let v = (value as? String) ?? (value as? NSNumber)?.stringValue ?? ""
                if let mode = nightModes.first(where: { $0.value == v })?.key { out["night"] = mode }
            case "motion_switch": if let v = value as? Bool { out["motion"] = v }
            case "record_switch": if let v = value as? Bool { out["record"] = v }
            case "basic_flip": if let v = value as? Bool { out["flip"] = v }
            case "basic_indicator": if let v = value as? Bool { out["led"] = v }
            default: break
            }
        }
        return out
    }

    /// El cambio del panel a una cámara como puntos de datos; `ptz` la gira un paso (seguido de una parada).
    static func cameraCommands(patch: [String: Any], codes: Set<String>) -> [[String: Any]] {
        var out: [[String: Any]] = []
        func add(_ code: String, _ value: Any) { if codes.isEmpty || codes.contains(code) { out.append(["code": code, "value": value]) } }
        if let on = patch["on"] as? Bool { add("basic_private", !on) }
        if let night = patch["night"] as? String, let v = nightModes[night] { add("basic_nightvision", v) }
        if let v = patch["motion"] as? Bool { add("motion_switch", v) }
        if let v = patch["record"] as? Bool { add("record_switch", v) }
        if let v = patch["flip"] as? Bool { add("basic_flip", v) }
        if let v = patch["led"] as? Bool { add("basic_indicator", v) }
        if let dir = patch["ptz"] as? String, let v = ptzDirections[dir] { add("ptz_control", v) }
        return out
    }

    // MARK: Aspiradoras robot («sd»)

    /// La categoría de aspiradora robot de Tuya; un dispositivo con los puntos de datos básicos de aspiradora también cuenta.
    static func isVacuum(category: String, codes: Set<String>) -> Bool {
        category == "sd" || (codes.contains("power_go") && ["suction", "seek", "switch_charge"].contains(where: codes.contains))
    }

    /// Los valores estándar de `status` y cómo los llama el panel (la integración Tuya de Home
    /// Assistant los lee del mismo modo). Cualquier cosa desconocida deja el estado fuera.
    private static let vacuumStatuses: [String: String] = [
        "standby": "idle", "sleep": "idle",
        "smart_clean": "cleaning", "smart": "cleaning", "cleaning": "cleaning", "wall_clean": "cleaning",
        "wall_follow": "cleaning", "spot_clean": "cleaning", "mop_clean": "cleaning", "part_clean": "cleaning",
        "zone_clean": "cleaning", "pick_zone_clean": "cleaning", "random": "cleaning", "goto_pos": "cleaning",
        "pos_arrived": "cleaning", "pos_unarrive": "cleaning", "select_room": "cleaning",
        "goto_charge": "returning", "docking": "returning",
        "charging": "charging",
        "charge_done": "docked", "chargecompleted": "docked", "chargego": "docked",
        "paused": "paused", "pause": "paused",
        "fault": "error",
    ]
    private static let batteryCodes = ["electricity_left", "residual_electricity", "battery_percentage"]
    private static let waterCodes = ["cistern", "water_level"]
    /// Lo que ofrece una aspiradora cuando su especificación se desconoce: los valores estándar.
    private static let standardSuction = ["gentle", "normal", "strong"]
    private static let standardWater = ["closed", "low", "middle", "high"]

    /// El caudal de agua del panel para uno de los valores propios del dispositivo.
    static func mopLevel(_ value: String) -> String? {
        switch value.lowercased() {
        case "closed", "close", "off", "none", "no_water": "off"
        case "low", "small", "little", "1": "low"
        case "middle", "medium", "mid", "normal", "2": "medium"
        case "high", "large", "big", "strong", "3": "high"
        default: nil
        }
    }

    /// Para cada caudal de agua del panel, el valor propio del dispositivo para él.
    private static func mopTable(_ values: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for value in values { if let level = mopLevel(value), out[level] == nil { out[level] = value } }
        return out
    }

    static func vacuumState(from status: [[String: Any]], enums: Enums = [:]) -> [String: Any] {
        var out: [String: Any] = [:]
        var dps: [String: Any] = [:]
        for dp in status {
            if let code = dp["code"] as? String, let value = dp["value"] { dps[code] = value }
        }
        func number(_ code: String) -> Double? { (dps[code] as? NSNumber)?.doubleValue ?? (dps[code] as? String).flatMap(Double.init) }
        if let raw = dps["status"] as? String, let status = vacuumStatuses[raw] {
            out["status"] = status
        } else if dps["pause"] as? Bool == true {
            out["status"] = "paused"
        } else if let going = dps["power_go"] as? Bool ?? dps["switch_go"] as? Bool {
            out["status"] = going ? "cleaning" : "idle"
        }
        if let code = batteryCodes.first(where: { dps[$0] != nil }), let level = number(code) {
            out["battery"] = Int(max(0, min(100, level)).rounded())
            // Cargada del todo mientras está en la base se lee como en base, no cargando.
            if out["status"] as? String == "charging", level >= 100 { out["status"] = "docked" }
        }
        if let suction = dps["suction"] as? String, let fan = VacuumVocabulary.fan(suction) { out["fan"] = fan }
        if let code = waterCodes.first(where: { dps[$0] != nil }), let value = dps[code] as? String,
           let level = mopLevel(value) { out["mop"] = level }
        if let area = number("clean_area") { out["area"] = area }
        if let time = number("clean_time") { out["time"] = Int(time.rounded()) }
        // `fault` es un bitmap: cualquier bit puesto es un error, nombrado por las etiquetas de la especificación.
        if let fault = number("fault").map(Int.init), fault != 0 {
            out["status"] = "error"
            let labels = enums["fault"] ?? []
            let names = labels.indices.filter { fault & (1 << $0) != 0 }.map { labels[$0].replacingOccurrences(of: "_", with: " ") }
            out["error"] = names.isEmpty ? "fallo \(fault)" : names.joined(separator: ", ")
        }
        return out
    }

    /// Lo que el panel puede ofrecer para una aspiradora enlazada; nil hasta conocer sus puntos de datos.
    static func vacuumFeatures(codes: Set<String>, enums: Enums = [:]) -> [String: Any]? {
        guard !codes.isEmpty else { return nil }
        let fans = VacuumVocabulary.fanTable(enums["suction"] ?? standardSuction)
        let water = waterCodes.first(where: codes.contains)
        let mops = water.map { mopTable(enums[$0] ?? standardWater) } ?? [:]
        return [
            "fans": codes.contains("suction") ? VacuumVocabulary.fans.filter { fans[$0] != nil } : [],
            "mops": VacuumVocabulary.mops.filter { mops[$0] != nil },
            "locate": codes.contains("seek"),
            "stop": codes.contains("power_go") || codes.contains("switch_go"),
            // La limpieza por habitaciones va por comandos de mapa en bruto que difieren por fabricante: no se ofrece.
            "rooms": [[String: String]](),
        ]
    }

    /// El comando del panel a una aspiradora como puntos de datos. Aspiración y agua van
    /// primero, para que una limpieza empezada con ellos corra así desde el principio. `rooms` no se admite.
    static func vacuumCommands(patch: [String: Any], codes: Set<String>, enums: Enums = [:]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        // Antes de que el dispositivo haya informado, asumir el conjunto estándar.
        func has(_ code: String) -> Bool { codes.isEmpty || codes.contains(code) }
        if let fan = patch["fan"] as? String, has("suction"),
           let value = VacuumVocabulary.fanTable(enums["suction"] ?? standardSuction)[fan] {
            out.append(["code": "suction", "value": value])
        }
        if let mop = patch["mop"] as? String, let code = waterCodes.first(where: codes.contains) ?? (codes.isEmpty ? "cistern" : nil),
           let value = mopTable(enums[code] ?? standardWater)[mop] {
            out.append(["code": code, "value": value])
        }
        // Los modelos nuevos arrancan y paran con `switch_go` en vez de `power_go`.
        let go = codes.contains("power_go") || !codes.contains("switch_go") ? "power_go" : "switch_go"
        switch patch["action"] as? String {
        case "clean":
            if codes.contains("pause") { out.append(["code": "pause", "value": false]) }
            if has(go) {
                out.append(["code": go, "value": true])
            } else if codes.contains("mode") {
                out.append(["code": "mode", "value": "smart"])
            }
        case "pause":
            out.append(codes.contains("pause") ? ["code": "pause", "value": true] : ["code": go, "value": false])
        case "stop":
            out.append(["code": go, "value": false])
        case "dock":
            out.append(codes.contains("switch_charge") ? ["code": "switch_charge", "value": true] : ["code": "mode", "value": "chargego"])
        case "locate":
            if has("seek") { out.append(["code": "seek", "value": true]) }
        default: break
        }
        return out
    }

    static func acState(from status: [[String: Any]]) -> [String: Any] {
        var out: [String: Any] = [:]
        for dp in status {
            guard let code = dp["code"] as? String, let value = dp["value"] else { continue }
            switch code {
            case "switch", "power": if let v = value as? Bool { out["on"] = v }
            case "temp_set": if let v = value as? Double { out["target"] = v }
            case "temp_current": if let v = value as? Double { out["roomTemp"] = v }
            case "mode": if let v = value as? String, let m = acModes.first(where: { $0.value == v })?.key { out["mode"] = m }
            case "fan_speed_enum", "windspeed": if let v = value as? String, let f = acFans.first(where: { $0.value == v })?.key { out["fan"] = f }
            default: break
            }
        }
        return out
    }

    /// Lectura de un sensor de temperatura en °C (Tuya informa décimas de grado).
    static func sensorTemperature(from status: [[String: Any]]) -> Double? {
        for dp in status {
            guard let code = dp["code"] as? String, ["temp_current", "va_temperature"].contains(code),
                  let v = dp["value"] as? Double else { continue }
            return abs(v) > 60 ? v / 10 : v
        }
        return nil
    }

    private static func hsv(_ hex: String) -> (Double, Double, Double)? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let n = Int(s, radix: 16) else { return nil }
        let r = Double((n >> 16) & 255) / 255, g = Double((n >> 8) & 255) / 255, b = Double(n & 255) / 255
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h *= 60
            if h < 0 { h += 360 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }
}

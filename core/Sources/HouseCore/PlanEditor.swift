import Foundation

/// Pequeñas ediciones de un plano que el iPhone hace sin el editor de dibujo: enlazar una
/// lámpara o un aire a un dispositivo real, añadir dispositivos reales a una habitación, empezar una casa nueva.
/// Trabaja sobre el plano tal como está guardado (`[String: Any]`), la misma forma que edita
/// el editor web, y sigue sus reglas (`web/src/editor/connections.js`, `web/src/config.js`).
public struct PlanEditor {
    public private(set) var plan: [String: Any]

    public init(plan: [String: Any]) { self.plan = plan }

    /// Una lámpara o un aire del plano, para listas.
    public struct Item: Identifiable, Equatable {
        public let id: String
        public let kind: DeviceKind
        public let name: String
        public let room: String
        public let roomName: String
        /// `service` es "smartlife" para un enlace Smart Life.
        public let link: DeviceRef?
        /// El termómetro de un aire.
        public let sensor: DeviceRef?
        /// Una lámpara mostrada como enchufe (un enchufe inteligente en la pared).
        public var outlet = false
    }

    public struct DeviceRef: Hashable {
        public let service: String
        public let id: String
        public init(service: String, id: String) {
            self.service = service
            self.id = id
        }
    }

    public struct Room: Identifiable, Equatable {
        public let id: String
        public let name: String
        /// El nombre de su planta, en una casa con varias.
        public var floor: String? = nil

        /// "Dormitorio", o "Dormitorio · Primera planta" donde dos plantas podrían tener uno.
        public var title: String { floor.map { "\(name) · \($0)" } ?? name }
    }

    /// Las plantas de una casa con varias, la más baja primero (id, nombre); vacío para una casa con una.
    public var levels: [(id: String, name: String)] {
        let list = (plan["levels"] as? [[String: Any]] ?? []).compactMap { level -> (id: String, name: String)? in
            guard let id = level["id"] as? String, !id.isEmpty else { return nil }
            return (id, (level["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id)
        }
        return list.count > 1 ? list : []
    }

    // MARK: - Lectura

    public var name: String { plan["name"] as? String ?? "Home" }

    public var rooms: [Room] {
        let levels = self.levels
        let names = Dictionary(levels.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return (plan["rooms"] as? [[String: Any]] ?? []).compactMap { room in
            guard let id = room["id"] as? String else { return nil }
            let floor = levels.isEmpty ? nil : names[room["level"] as? String ?? levels[0].id]
            return Room(id: id, name: (room["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id, floor: floor)
        }
    }

    public var items: [Item] {
        let names = Dictionary(rooms.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        var out: [Item] = []
        for (kind, key) in [(DeviceKind.light, "lights"), (.ac, "acs")] {
            for device in plan[key] as? [[String: Any]] ?? [] {
                guard let id = device["id"] as? String else { continue }
                let room = device["room"] as? String ?? ""
                out.append(Item(id: id, kind: kind, name: (device["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id,
                                room: room, roomName: names[room] ?? room,
                                link: Self.link(of: device), sensor: Self.sensor(of: device),
                                outlet: device["outlet"] as? Bool == true))
            }
        }
        return out
    }

    static func link(of device: [String: Any]) -> DeviceRef? {
        if let link = device["link"] as? [String: Any], let service = link["service"] as? String,
           let id = link["id"] as? String, !service.isEmpty, !id.isEmpty {
            return DeviceRef(service: service, id: id)
        }
        if let tuya = device["tuya"] as? [String: Any], let id = tuya["deviceId"] as? String, !id.isEmpty {
            return DeviceRef(service: "smartlife", id: id)
        }
        return nil
    }

    static func sensor(of device: [String: Any]) -> DeviceRef? {
        if let sensor = device["sensor"] as? [String: Any], let service = sensor["service"] as? String,
           let id = sensor["id"] as? String, !id.isEmpty {
            return DeviceRef(service: service, id: id)
        }
        if let tuya = device["tuya"] as? [String: Any], let id = tuya["sensorId"] as? String, !id.isEmpty {
            return DeviceRef(service: "smartlife", id: id)
        }
        return nil
    }

    /// Dispositivos reales ya usados por el plano, con el nombre de lo que los usa.
    public var usedDevices: [DeviceRef: String] {
        var out: [DeviceRef: String] = [:]
        for item in items {
            if let link = item.link { out[link] = item.name }
            if let sensor = item.sensor { out[sensor] = "\(item.name) · habitación" }
        }
        return out
    }

    // MARK: - Enlace

    private func index(of id: String) -> (key: String, index: Int)? {
        for key in ["lights", "acs"] {
            if let i = (plan[key] as? [[String: Any]] ?? []).firstIndex(where: { $0["id"] as? String == id }) { return (key, i) }
        }
        return nil
    }

    private mutating func update(_ id: String, _ change: (inout [String: Any]) -> Void) {
        guard let (key, i) = index(of: id), var list = plan[key] as? [[String: Any]] else { return }
        change(&list[i])
        plan[key] = list
    }

    /// Enlaza la lámpara o aire `id` a `device` (un dispositivo tal como lo lista
    /// `DeviceHub.allDevices`), o lo desenlaza (nil). Una lámpara hereda lo que el dispositivo puede hacer, un aire su rango.
    public mutating func link(_ id: String, to device: [String: Any]?) {
        update(id) { item in
            item["link"] = nil
            if var tuya = item["tuya"] as? [String: Any] {
                tuya["deviceId"] = nil
                item["tuya"] = tuya.isEmpty ? nil : tuya
            }
            guard let device, let service = device["service"] as? String, let target = device["id"] as? String else { return }
            if service == "smartlife" {
                var tuya = item["tuya"] as? [String: Any] ?? [:]
                tuya["deviceId"] = target
                item["tuya"] = tuya
            } else {
                item["link"] = ["service": service, "id": target]
                // Un termómetro Smart Life solo funciona junto a un aire Smart Life.
                item["tuya"] = nil
            }
            let isAC = item["wall"] != nil
            if !isAC, let caps = device["capabilities"] as? [String] { item["capabilities"] = caps }
            if isAC, let min = (device["min"] as? NSNumber)?.doubleValue,
               let max = (device["max"] as? NSNumber)?.doubleValue {
                item["min"] = Int(min.rounded())
                item["max"] = Int(max.rounded())
            }
        }
    }

    /// Pone el termómetro del aire `id` (un dispositivo con `kind` "sensor"), o lo quita.
    public mutating func setSensor(_ id: String, to device: [String: Any]?) {
        update(id) { item in
            item["sensor"] = nil
            if var tuya = item["tuya"] as? [String: Any] {
                tuya["sensorId"] = nil
                item["tuya"] = tuya.isEmpty ? nil : tuya
            }
            guard let device, let service = device["service"] as? String, let target = device["id"] as? String else { return }
            if service == "smartlife" {
                var tuya = item["tuya"] as? [String: Any] ?? [:]
                tuya["sensorId"] = target
                item["tuya"] = tuya
            } else {
                item["sensor"] = ["service": service, "id": target]
            }
        }
    }

    // MARK: - Añadir dispositivos

    private var allIds: Set<String> {
        var ids = Set<String>()
        for key in ["rooms", "lights", "acs", "cameras", "vacuums", "tvs", "scenes"] {
            for entry in plan[key] as? [[String: Any]] ?? [] { if let id = entry["id"] as? String { ids.insert(id) } }
        }
        return ids
    }

    private func uniqueId(_ base: String, taken: Set<String>) -> String {
        if !taken.contains(base) { return base }
        var i = 2
        while taken.contains("\(base)\(i)") { i += 1 }
        return "\(base)\(i)"
    }

    private func rect(of room: String) -> [Double]? {
        guard let entry = (plan["rooms"] as? [[String: Any]] ?? []).first(where: { $0["id"] as? String == room }),
              let rect = entry["rect"] as? [NSNumber], rect.count == 4 else { return nil }
        return rect.map(\.doubleValue)
    }

    private static func fix(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }

    /// Verdadero cuando el nombre de un dispositivo dice que es una toma y no una lámpara
    /// ("Enchufe de la tetera", "Розетка у кровати"). Un enchufe con el nombre de la lámpara que alimenta sigue siendo lámpara.
    static func isOutlet(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["plug", "outlet", "socket", "розетк", "steckdose", "prise", "enchufe", "presa", "コンセント", "プラグ", "插座", "priz", "πρίζα"]
            .contains(where: n.contains)
    }

    /// La luminaria que probablemente es una lámpara, por su nombre.
    static func fixture(for name: String) -> String {
        let n = name.lowercased()
        if n.contains("strip") || n.contains("лент") { return "strip" }
        if n.contains("floor") || n.contains("торшер") { return "floor" }
        if ["desk", "table", "bedside", "night", "насто", "ночн"].contains(where: n.contains) { return "table" }
        if n.contains("pendant") || n.contains("люстр") { return "pendant" }
        if n.contains("spot") { return "spots" }
        return "ceiling"
    }

    /// Añade dispositivos reales (tal como los lista `DeviceHub.allDevices`) a `room` como
    /// lámparas y aires enlazados, repartidos por la habitación para que ninguno pise a otro. Los sensores se saltan.
    /// Devuelve los ids de los elementos nuevos.
    @discardableResult
    public mutating func add(_ devices: [[String: Any]], to room: String) -> [String] {
        guard let r = rect(of: room) else { return [] }
        let (x, z, w, d) = (r[0], r[1], r[2], r[3])
        var taken = allIds
        var lights = plan["lights"] as? [[String: Any]] ?? []
        var acs = plan["acs"] as? [[String: Any]] ?? []
        let newLights = devices.filter { ($0["kind"] as? String) == "light" }
        let newACs = devices.filter { ($0["kind"] as? String) == "ac" }
        var added: [String] = []

        // Lámparas en rejilla dentro de la habitación, lejos de las que ya están.
        let existing = lights.filter { $0["room"] as? String == room }.count
        let total = existing + newLights.count
        let columns = max(1, Int(Double(total).squareRoot().rounded(.up)))
        let rows = max(1, Int((Double(total) / Double(columns)).rounded(.up)))
        for (n, device) in newLights.enumerated() {
            let slot = existing + n
            let cx = x + w * (Double(slot % columns) + 0.5) / Double(columns)
            let cz = z + d * (Double(slot / columns) + 0.5) / Double(rows)
            let name = device["name"] as? String ?? "Light"
            // Enchufe si la plataforma lo declara (`outlet`, p. ej. el arquetipo «plug» de
            // Hue) o, sin declaración, si no admite nada y su nombre dice que es una toma.
            let outlet = device["outlet"] as? Bool == true
                || ((device["capabilities"] as? [String] ?? []).isEmpty && Self.isOutlet(name))
            let id = uniqueId(outlet ? "\(room).outlet" : "\(room).light", taken: taken)
            taken.insert(id)
            var light: [String: Any] = ["id": id, "name": name, "room": room, "type": Self.fixture(for: name),
                                        "pos": [Self.fix(cx), Self.fix(cz)],
                                        "capabilities": outlet ? [String]() : device["capabilities"] as? [String] ?? []]
            if light["type"] as? String == "strip" { light["length"] = 1.0 }
            if outlet {
                light["outlet"] = true
                light["type"] = "table" // lo que muestra en su lugar una app antigua
            }
            lights.append(light)
            added.append(id)
        }

        // Aires junto a la pared norte, después los demás, espaciados.
        let walls = ["north", "south", "west", "east"]
        let existingACs = acs.filter { $0["room"] as? String == room }.count
        for (n, device) in newACs.enumerated() {
            let slot = existingACs + n
            let wall = walls[slot % 4]
            let along = Double(slot / 4 + 1) / Double(slot / 4 + 2)
            let pos: [Double]
            switch wall {
            case "north": pos = [x + w * along, z]
            case "south": pos = [x + w * along, z + d]
            case "west": pos = [x, z + d * along]
            default: pos = [x + w, z + d * along]
            }
            let id = uniqueId("\(room).ac", taken: taken)
            taken.insert(id)
            var ac: [String: Any] = ["id": id, "name": device["name"] as? String ?? "AC", "room": room, "wall": wall,
                                     "pos": pos.map(Self.fix), "y": 2.2]
            if let min = (device["min"] as? NSNumber)?.doubleValue, let max = (device["max"] as? NSNumber)?.doubleValue {
                ac["min"] = Int(min.rounded())
                ac["max"] = Int(max.rounded())
            }
            acs.append(ac)
            added.append(id)
        }
        plan["lights"] = lights
        plan["acs"] = acs
        // Enlazar cada elemento nuevo a su dispositivo.
        for (id, device) in zip(added, newLights + newACs) { link(id, to: device) }
        return added
    }

    /// Quita una lámpara o un aire, y sus menciones en las escenas.
    public mutating func remove(_ id: String) {
        guard let (key, i) = index(of: id), var list = plan[key] as? [[String: Any]] else { return }
        list.remove(at: i)
        plan[key] = list
        guard var scenes = plan["scenes"] as? [[String: Any]] else { return }
        for s in scenes.indices {
            for map in ["lights", "acs"] {
                if var rules = scenes[s][map] as? [String: Any] {
                    rules[id] = nil
                    scenes[s][map] = rules
                }
            }
        }
        plan["scenes"] = scenes
    }

    /// Añade una habitación al este de las demás (en la primera planta de una casa con varias); devuelve su id.
    @discardableResult
    public mutating func addRoom(named name: String, width: Double = 4, depth: Double = 3.5) -> String {
        let ground = levels.first?.id
        let rooms = plan["rooms"] as? [[String: Any]] ?? []
        let rects = rooms.filter { ground == nil || ($0["level"] as? String ?? ground) == ground }
            .compactMap { ($0["rect"] as? [NSNumber])?.map(\.doubleValue) }.filter { $0.count == 4 }
        let maxX = rects.map { $0[0] + $0[2] }.max() ?? 0
        let minZ = rects.map { $0[1] }.min() ?? 0
        return addRoom(named: name, x: maxX, z: minZ, width: width, depth: depth)
    }

    /// Añade una habitación en el sitio indicado del plano (esquina `x`, `z`, en metros) y
    /// devuelve su identificador. Lo usa la propuesta de habitaciones para repartir las
    /// habitaciones aceptadas en filas en vez de encadenarlas todas hacia el este.
    @discardableResult
    public mutating func addRoom(named name: String, x: Double, z: Double,
                                 width: Double = 4, depth: Double = 3.5) -> String {
        addRoom(named: name, x: x, z: z, width: width, depth: depth, polygon: nil, source: nil)
    }

    /// Añade una habitación con su forma importada: el `rect` sigue siendo lo que el
    /// editor dibuja, pero cuando viene de un plano ajeno (el mapa de Roborock) es la
    /// caja que envuelve la estancia, una aproximación que queda etiquetada como tal
    /// (`approxRect`), con el contorno de verdad en `polygon` (`[x, z]` en metros) y
    /// de dónde salió en `source` (servicio, aparato y segmento), para poder volver a
    /// cruzarla con su origen sin adivinar por el nombre.
    @discardableResult
    public mutating func addRoom(named name: String, x: Double, z: Double,
                                 width: Double, depth: Double,
                                 polygon: [[Double]]?, source: [String: Any]?) -> String {
        var rooms = plan["rooms"] as? [[String: Any]] ?? []
        let ground = levels.first?.id
        let base = Self.slug(name)
        let id = uniqueId(base, taken: allIds)
        var room: [String: Any] = ["id": id, "name": name,
                                   "rect": [Self.fix(x), Self.fix(z), Self.fix(width), Self.fix(depth)],
                                   "floor": "oak"]
        if let ground { room["level"] = ground }
        if let polygon, polygon.count >= 3 {
            room["polygon"] = polygon.map { $0.map(Self.fix) }
            room["approxRect"] = true
        }
        if let source { room["source"] = source }
        rooms.append(room)
        plan["rooms"] = rooms
        return id
    }

    static func slug(_ text: String) -> String {
        let s = text.folding(options: .diacriticInsensitive, locale: nil).lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? String($0) : "-" }.joined()
        let trimmed = s.split(separator: "-").joined(separator: "-")
        return trimmed.isEmpty ? "habitacion" : trimmed
    }

    // MARK: - Casa nueva

    /// Una casa nueva con una habitación, lista para seguir dibujándola: el punto de partida de
    /// una casa configurada en el móvil.
    public static func blank(name: String) -> [String: Any] {
        [
            "version": 1,
            "name": name,
            "wallHeight": 2.6,
            "interiorWallHeight": 1.25,
            "camera": ["azimuth": 34, "elevation": 47],
            "rooms": [["id": "living", "name": "Salón", "rect": [0.0, 0.0, 5.0, 4.0], "floor": "oak"]],
            "openings": [[String: Any]](),
            "furniture": [[String: Any]](),
            "lights": [[String: Any]](),
            "acs": [[String: Any]](),
            "scenes": [
                ["id": "bright", "name": "Brillante", "icon": "sun", "lights": ["*": ["on": true, "brightness": 1]]],
                ["id": "off", "name": "Todo apagado", "icon": "moon", "lights": ["*": ["on": false]], "acs": ["*": ["on": false]]],
            ],
        ]
    }
}

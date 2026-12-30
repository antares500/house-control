import Foundation

/// Lo que los widgets y controles saben de la casa: las habitaciones, lámparas, aires y
/// escenas del plano con el estado en que quedó cada dispositivo. La página del panel lo
/// escribe (`web/src/widgets.js`) cada vez que algo cambia; un widget que cambia algo aplica
/// el cambio aquí primero, para poder mostrar el resultado al momento.
public struct HomeSnapshot: Codable, Equatable, Sendable {
    public struct Room: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        /// El rectángulo de la habitación en el plano, en metros.
        public var x: Double, z: Double, w: Double, d: Double
        public var floor: String?
        /// La planta en la que está, en una casa con varias; nil en una casa con una.
        public var level: String?
    }

    /// Una planta de una casa con varias, la más baja primero.
    public struct Level: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
    }

    public struct Light: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var room: String
        /// "ceiling", "pendant", "spots", "floor", "table", "strip", "outlet" para un enchufe
        /// mostrado como toma de pared, o "tree" / "garland" para luces de Navidad.
        public var type: String
        public var x: Double, z: Double
        /// Cuáles de "brightness", "temp", "color" admite.
        public var capabilities: [String]
        public var on: Bool
        public var brightness: Double
        /// Temperatura de blanco en kelvin.
        public var temp: Double
        /// "#rrggbb" mientras muestra un color en vez de blanco.
        public var color: String?
        /// La plataforma a la que está enlazado ("smartlife", "homeassistant", "hue", "homebridge", "homekit"); nil cuando es simulado.
        public var service: String?
        /// Los campos `tuya` / `link` / `sensor` del plano, para enviar comandos desde un widget.
        public var links: [String: JSONValue]?
    }

    public struct AC: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var room: String
        public var wall: String
        public var x: Double, z: Double
        public var min: Double, max: Double
        public var on: Bool
        public var target: Double
        public var mode: String
        public var fan: String
        public var roomTemp: Double?
        public var swing: String?
        public var sleep: Bool?
        public var eco: Bool?
        public var service: String?
        public var links: [String: JSONValue]?
    }

    public struct Scene: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        /// El nombre de icono del panel: "sun", "sofa", "film", "moon", "door", "table"…
        public var icon: String
        /// Id de dispositivo (o "*" para cada dispositivo) -> los campos que pone la escena.
        public var lights: [String: [String: JSONValue]]
        public var acs: [String: [String: JSONValue]]
        /// Una escena de encendido/apagado (un botón de habitación): aplicada otra vez encendida, apaga sus dispositivos.
        public var toggle: Bool?
    }

    /// Un mueble: su huella en el plano (`w` × `d` metros, girado `rot` grados).
    public struct Furniture: Codable, Equatable, Sendable {
        public var type: String
        public var x: Double, z: Double, w: Double, d: Double
        public var rot: Double
        public var color: String?
        public var level: String?
    }

    public var version = 1
    public var name: String
    /// "home" / "studio" / "house" para las demos incluidas, "custom" para el plano propio del usuario.
    public var plan: String
    public var outdoorTemp: Double?
    /// Las plantas de una casa con varias; nil en una casa con una.
    public var levels: [Level]?
    /// La planta que dibujan los widgets: la que tiene más lámparas encendidas (la elige el panel).
    public var shownLevel: String?
    public var rooms: [Room]
    public var lights: [Light]
    public var acs: [AC]
    public var furniture: [Furniture]?
    public var scenes: [Scene]
    /// La escena en la que está la casa, hasta que algo se cambia a mano.
    public var scene: String?
    /// Cuándo se escribió el estado por última vez, en segundos desde 1970.
    public var updated: Double

    public init(name: String, plan: String, outdoorTemp: Double? = nil, rooms: [Room], lights: [Light], acs: [AC],
                scenes: [Scene], scene: String? = nil, updated: Double = Date().timeIntervalSince1970) {
        self.name = name
        self.plan = plan
        self.outdoorTemp = outdoorTemp
        self.rooms = rooms
        self.lights = lights
        self.acs = acs
        self.scenes = scenes
        self.scene = scene
        self.updated = updated
    }

    public var lightsOn: Int { lights.filter(\.on).count }
    /// Distingue casas: el plano y su nombre.
    public var identity: String { "\(plan):\(name)" }
    public var acsOn: [AC] { acs.filter(\.on) }
    /// Verdadero cuando ningún dispositivo está enlazado a uno real.
    public var isSimulated: Bool { lights.allSatisfy { $0.service == nil } && acs.allSatisfy { $0.service == nil } }

    public func room(_ id: String) -> Room? { rooms.first { $0.id == id } }

    /// En una casa con varias plantas, la que dibujan los widgets (`shownLevel`): sus
    /// habitaciones, sus lámparas y aires y su mobiliario. Una casa de una planta vuelve tal cual.
    public var shownFloor: HomeSnapshot {
        guard let level = shownLevel, let first = levels?.first?.id, (levels?.count ?? 0) > 1 else { return self }
        var copy = self
        copy.rooms = rooms.filter { ($0.level ?? first) == level }
        let ids = Set(copy.rooms.map(\.id))
        copy.lights = lights.filter { ids.contains($0.room) }
        copy.acs = acs.filter { ids.contains($0.room) }
        copy.furniture = furniture?.filter { ($0.level ?? first) == level }
        copy.shownLevel = nil
        return copy
    }
    public func light(_ id: String) -> Light? { lights.first { $0.id == id } }
    public func ac(_ id: String) -> AC? { acs.first { $0.id == id } }
    public func lights(in room: String) -> [Light] { lights.filter { $0.room == room } }

    /// El fragmento de plano que lee `DeviceHub.setLinks`: cada dispositivo con sus enlaces.
    public var linksPlan: [String: Any] {
        func entry(_ id: String, _ links: [String: JSONValue]?) -> [String: Any] {
            var out: [String: Any] = ["id": id]
            for (key, value) in links ?? [:] { out[key] = value.any }
            return out
        }
        return ["lights": lights.map { entry($0.id, $0.links) }, "acs": acs.map { entry($0.id, $0.links) }]
    }
}

/// Algo que un widget o un control pide hacer a la casa. Guardado con valores explícitos
/// (un conmutador se resuelve a encendido o apagado cuando se hace), para que la app repita
/// exactamente lo que mostró el widget.
public struct HomeAction: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Una lámpara encendida o apagada.
        case light
        /// Cada lámpara de una habitación.
        case room
        /// Cada lámpara de la casa.
        case allLights
        case scene
        case acPower
        /// La consigna de un aire, en °C.
        case acTarget
    }

    public var kind: Kind
    public var id: String?
    /// Para light, room, allLights y acPower; nil significa «al revés».
    public var on: Bool?
    public var target: Double?

    public init(_ kind: Kind, id: String? = nil, on: Bool? = nil, target: Double? = nil) {
        self.kind = kind
        self.id = id
        self.on = on
        self.target = target
    }

    public static func light(_ id: String, on: Bool? = nil) -> HomeAction { .init(.light, id: id, on: on) }
    public static func room(_ id: String, on: Bool? = nil) -> HomeAction { .init(.room, id: id, on: on) }
    public static func allLights(on: Bool) -> HomeAction { .init(.allLights, on: on) }
    public static func scene(_ id: String) -> HomeAction { .init(.scene, id: id) }
    public static func acPower(_ id: String, on: Bool? = nil) -> HomeAction { .init(.acPower, id: id, on: on) }
    public static func acTarget(_ id: String, _ target: Double) -> HomeAction { .init(.acTarget, id: id, target: target) }
}

/// Un cambio que un dispositivo tiene que hacer, tal como lo acepta el `command` del concentrador.
public struct DeviceChange: @unchecked Sendable {
    public var kind: DeviceKind
    public var id: String
    public var patch: [String: Any]
    /// Todo el estado nuevo del dispositivo.
    public var state: [String: Any]

    public var message: [String: Any] { ["kind": kind.rawValue, "id": id, "patch": patch, "state": state] }
}

public extension HomeSnapshot {
    /// Aplica `action` como lo hace la tienda del panel (`web/src/store.js`): el mismo recorte a
    /// límites, las mismas reglas de escena. Devuelve la acción con cada conmutador resuelto y lo
    /// que cada dispositivo tiene que cambiar; una acción sin efecto no devuelve cambios.
    mutating func apply(_ action: HomeAction) -> (resolved: HomeAction, changes: [DeviceChange]) {
        var resolved = action
        var changes: [DeviceChange] = []
        switch action.kind {
        case .light:
            guard let id = action.id, let light = light(id) else { break }
            let on = action.on ?? !light.on
            resolved.on = on
            if let change = writeLight(id, ["on": .bool(on)]) { changes.append(change); scene = nil }
        case .room:
            guard let id = action.id else { break }
            let inRoom = lights(in: id)
            let on = action.on ?? !inRoom.contains(where: \.on)
            resolved.on = on
            changes = inRoom.compactMap { writeLight($0.id, ["on": .bool(on)]) }
            if !changes.isEmpty { scene = nil }
        case .allLights:
            let on = action.on ?? (lightsOn == 0)
            resolved.on = on
            changes = lights.compactMap { writeLight($0.id, ["on": .bool(on)]) }
            if !changes.isEmpty { scene = nil }
        case .scene:
            guard let id = action.id, let definition = scenes.first(where: { $0.id == id }) else { break }
            if isActive(definition) && definition.toggle == true {
                changes = definition.targets(lights.map(\.id)).compactMap { writeLight($0, ["on": .bool(false)]) }
                    + definition.targets(acs.map(\.id), in: \.acs).compactMap { writeAC($0, ["on": .bool(false)]) }
                if scene == id { scene = nil }
                break
            }
            for light in lights {
                var patch = (definition.lights["*"] ?? [:]).merging(definition.lights[light.id] ?? [:]) { $1 }
                // Una escena que pone una temperatura de blanco no debería quedar anulada por un color viejo.
                if patch["color"] == nil, patch["temp"] != nil { patch["color"] = .null }
                if let change = writeLight(light.id, patch) { changes.append(change) }
            }
            for ac in acs {
                let patch = (definition.acs["*"] ?? [:]).merging(definition.acs[ac.id] ?? [:]) { $1 }
                if !patch.isEmpty, let change = writeAC(ac.id, patch) { changes.append(change) }
            }
            scene = id
        case .acPower:
            guard let id = action.id, let ac = ac(id) else { break }
            let on = action.on ?? !ac.on
            resolved.on = on
            if let change = writeAC(id, ["on": .bool(on)]) { changes.append(change) }
        case .acTarget:
            guard let id = action.id, let target = action.target, let ac = ac(id) else { break }
            let clamped = Swift.min(ac.max, Swift.max(ac.min, target.rounded()))
            resolved.target = clamped
            if let change = writeAC(id, ["target": .number(clamped)]) { changes.append(change) }
        }
        if !changes.isEmpty { updated = Date().timeIntervalSince1970 }
        return (resolved, changes)
    }

    private mutating func writeLight(_ id: String, _ patch: [String: JSONValue]) -> DeviceChange? {
        guard let index = lights.firstIndex(where: { $0.id == id }) else { return nil }
        var light = lights[index]
        let caps = light.capabilities
        var diff: [String: Any] = [:]
        if let on = patch["on"]?.bool, on != light.on { light.on = on; diff["on"] = on }
        if caps.contains("brightness"), let b = patch["brightness"]?.number {
            let value = Swift.min(1, Swift.max(0.05, b))
            if value != light.brightness { light.brightness = value; diff["brightness"] = value }
        }
        if caps.contains("temp"), let t = patch["temp"]?.number {
            let value = Swift.min(6500, Swift.max(2200, t))
            if value != light.temp { light.temp = value; diff["temp"] = value }
            // Poner una temperatura de blanco descarta el color (store.js hace lo mismo).
            if light.color != nil { light.color = nil; diff["color"] = NSNull() }
        }
        if caps.contains("color"), let color = patch["color"] {
            let value = color.string
            if value != light.color { light.color = value; diff["color"] = value ?? NSNull() }
        }
        guard !diff.isEmpty else { return nil }
        lights[index] = light
        var state: [String: Any] = ["on": light.on, "brightness": light.brightness, "temp": light.temp]
        state["color"] = light.color ?? NSNull()
        return DeviceChange(kind: .light, id: id, patch: diff, state: state)
    }

    private mutating func writeAC(_ id: String, _ patch: [String: JSONValue]) -> DeviceChange? {
        guard let index = acs.firstIndex(where: { $0.id == id }) else { return nil }
        var ac = acs[index]
        var diff: [String: Any] = [:]
        if let on = patch["on"]?.bool, on != ac.on { ac.on = on; diff["on"] = on }
        if let t = patch["target"]?.number {
            let value = Swift.min(ac.max, Swift.max(ac.min, t.rounded()))
            if value != ac.target { ac.target = value; diff["target"] = value }
        }
        if let mode = patch["mode"]?.string, mode != ac.mode { ac.mode = mode; diff["mode"] = mode }
        if let fan = patch["fan"]?.string, fan != ac.fan { ac.fan = fan; diff["fan"] = fan }
        if let swing = patch["swing"]?.string, swing != ac.swing { ac.swing = swing; diff["swing"] = swing }
        if let sleep = patch["sleep"]?.bool, sleep != ac.sleep { ac.sleep = sleep; diff["sleep"] = sleep }
        if let eco = patch["eco"]?.bool, eco != ac.eco { ac.eco = eco; diff["eco"] = eco }
        guard !diff.isEmpty else { return nil }
        acs[index] = ac
        var state: [String: Any] = ["on": ac.on, "target": ac.target, "mode": ac.mode, "fan": ac.fan]
        if let swing = ac.swing { state["swing"] = swing }
        if let sleep = ac.sleep { state["sleep"] = sleep }
        if let eco = ac.eco { state["eco"] = eco }
        return DeviceChange(kind: .ac, id: id, patch: diff, state: state)
    }

    /// El estado con la forma que acepta el `adopt` del panel.
    var panelState: [String: Any] {
        var lightsOut: [String: Any] = [:]
        for l in lights { lightsOut[l.id] = ["on": l.on, "brightness": l.brightness, "temp": l.temp, "color": (l.color as Any?) ?? NSNull()] }
        var acsOut: [String: Any] = [:]
        for a in acs {
            var s: [String: Any] = ["on": a.on, "target": a.target, "mode": a.mode, "fan": a.fan]
            if let v = a.swing { s["swing"] = v }
            if let v = a.sleep { s["sleep"] = v }
            if let v = a.eco { s["eco"] = v }
            acsOut[a.id] = s
        }
        return ["lights": lightsOut, "acs": acsOut, "scene": (scene as Any?) ?? NSNull(), "source": "Widget"]
    }
}

// SF Symbols para los widgets, los controles y las acciones rápidas del iPhone.
public extension HomeSnapshot.Light {
    var symbol: String {
        switch type {
        case "ceiling": return "light.recessed.fill"
        case "pendant": return "light.cylindrical.ceiling.fill"
        case "spots": return "lightbulb.fill"
        case "floor": return "lamp.floor.fill"
        case "table": return "lamp.table.fill"
        case "strip": return "light.strip.2.fill"
        case "outlet": return "powerplug.fill"
        case "tree": return "tree.fill"
        case "garland": return "sparkles"
        default: return "lightbulb.fill"
        }
    }

}

public extension HomeSnapshot {
    /// Verdadero mientras `scene` está en vigor: una escena de encendido/apagado mientras alguna lámpara que enciende está encendida.
    func isActive(_ scene: Scene) -> Bool {
        guard scene.toggle == true else { return self.scene == scene.id }
        let lit = Set(lights.filter(\.on).map(\.id))
        return scene.targets(lights.map(\.id)).contains(where: lit.contains)
    }
}

public extension HomeSnapshot.Scene {
    /// Los dispositivos entre `ids` que esta escena enciende: los nombrados, o todos cuando lo hace "*".
    func targets(_ ids: [String], in rules: KeyPath<Self, [String: [String: JSONValue]]> = \.lights) -> [String] {
        let rules = self[keyPath: rules]
        return ids.filter { (rules[$0]?["on"] ?? rules["*"]?["on"])?.bool == true }
    }

    var symbol: String {
        switch icon {
        case "sun": return "sun.max.fill"
        case "sofa": return "sofa.fill"
        case "film": return "film.fill"
        case "moon": return "moon.stars.fill"
        case "door": return "door.left.hand.open"
        case "table": return "lamp.desk.fill"
        case "tv": return "tv.fill"
        case "bed": return "bed.double.fill"
        case "leaf": return "leaf.fill"
        case "power": return "power"
        default: return "sparkles"
        }
    }

}

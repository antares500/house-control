import SwiftUI
import WidgetKit
import HouseCore

/// La paleta del panel (web/src/style.css), para que un widget se lea como la misma app.
enum Palette {
    static let night = Color(hex: "#0a0e1a")
    static let dusk = Color(hex: "#161d33")
    static let text = Color(hex: "#f3f5fa")
    static let muted = Color(hex: "#dee6f7").opacity(0.6)
    static let faint = Color(hex: "#dee6f7").opacity(0.36)
    static let glass = Color.white.opacity(0.07)
    static let glassHigh = Color.white.opacity(0.12)
    static let line = Color.white.opacity(0.09)
    static let accent = Color(hex: "#3d8bff")
    static let warm = Color(hex: "#ffb46b")
    static let cool = Color(hex: "#56c2ff")
    static let heat = Color(hex: "#ff8a4c")
    static let green = Color(hex: "#4ade80")
}

extension Color {
    init(hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = UInt32(digits, radix: 16) ?? 0xffffff
        self.init(red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255,
                  blue: Double(value & 0xff) / 255)
    }

    /// El color de la luz blanca a `kelvin` (el ajuste de Tanner Helland), tan cálido como lo dibuja la vista 3D.
    init(kelvin: Double) {
        let t = max(1000, min(40000, kelvin)) / 100
        let r = t <= 66 ? 255 : 329.698727446 * pow(t - 60, -0.1332047592)
        let g = t <= 66 ? 99.4708025861 * log(t) - 161.1195681661 : 288.1221695283 * pow(t - 60, -0.0755148492)
        let b = t >= 66 ? 255 : (t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307)
        func c(_ v: Double) -> Double { max(0, min(255, v)) / 255 }
        self.init(red: c(r), green: c(g), blue: c(b))
    }
}

extension HomeSnapshot.Light {
    /// En qué brilla la lámpara: su color, o su temperatura de blanco (los enchufes brillan cálidos).
    var glow: Color {
        if let color { return Color(hex: color) }
        return capabilities.contains("temp") ? Color(kelvin: temp) : Palette.warm
    }

    var level: Double { capabilities.contains("brightness") ? brightness : 1 }

    var stateText: String {
        guard on else { return Words.lightOff }
        return capabilities.contains("brightness") ? (brightness).formatted(.percent.precision(.fractionLength(0))) : Words.lightOn
    }
}

extension HomeSnapshot.AC {
    var modeSymbol: String {
        switch mode {
        case "heat": return "flame.fill"
        case "dry": return "drop.fill"
        case "fan": return "fan.fill"
        case "auto": return "arrow.triangle.2.circlepath"
        default: return "snowflake"
        }
    }

    var modeName: String { Self.modeName(mode) }

    /// El nombre de un modo del aire acondicionado, como lo dicen los botones de modo del panel.
    static func modeName(_ mode: String) -> String {
        switch mode {
        case "cool": String(localized: "ac.mode.cool", defaultValue: "Cool", comment: "Modo del aire acondicionado: frío")
        case "heat": String(localized: "ac.mode.heat", defaultValue: "Heat", comment: "Modo del aire acondicionado: calor")
        case "dry": String(localized: "ac.mode.dry", defaultValue: "Dry", comment: "Modo del aire acondicionado: deshumidificar")
        case "fan": String(localized: "ac.mode.fan", defaultValue: "Fan", comment: "Modo del aire acondicionado: solo ventilador, sin frío ni calor")
        case "auto": String(localized: "ac.mode.auto", defaultValue: "Auto", comment: "Modo del aire acondicionado: automático")
        default: mode.prefix(1).uppercased() + mode.dropFirst()
        }
    }

    /// El nombre de la velocidad del ventilador.
    var fanName: String {
        switch fan {
        case "auto": String(localized: "ac.fan.auto", defaultValue: "Auto", comment: "Velocidad del ventilador del aire acondicionado: automática")
        case "low": String(localized: "ac.fan.low", defaultValue: "Low", comment: "Velocidad del ventilador del aire acondicionado")
        case "medium": String(localized: "ac.fan.medium", defaultValue: "Medium", comment: "Velocidad del ventilador del aire acondicionado")
        case "high": String(localized: "ac.fan.high", defaultValue: "High", comment: "Velocidad del ventilador del aire acondicionado")
        case "turbo": String(localized: "ac.fan.turbo", defaultValue: "Turbo", comment: "Velocidad del ventilador del aire acondicionado: la más fuerte")
        default: fan
        }
    }

    var tint: Color {
        guard on else { return Palette.muted }
        switch mode {
        case "heat": return Palette.heat
        case "fan", "dry": return Color(hex: "#7dd3c0")
        case "auto": return Color(hex: "#a78bfa")
        default: return Palette.cool
        }
    }

    var targetText: String { "\(Int(target))°" }
    var roomText: String? { roomTemp.map { String(format: "%.1f°", $0) } }
}

extension HomeSnapshot.Scene {
    /// Un color que dice qué hace el ambiente: su color más brillante, si no blanco cálido o frío.
    var tint: Color {
        let patches = lights.values
        if let hex = patches.compactMap({ $0["color"]?.string }).first { return Color(hex: hex) }
        let anyOn = patches.contains { $0["on"]?.bool == true }
        if !anyOn { return Color(hex: "#8b9cff") }
        if let t = patches.compactMap({ $0["temp"]?.number }).max() { return t >= 4000 ? Color(hex: "#ffe3a8") : Palette.warm }
        return Palette.warm
    }
}

extension HomeSnapshot {
    /// «6 de 11 luces encendidas», «Todas las luces apagadas». Con una sola
    /// lámpara no hay «1 de 1 luces encendidas»: «1 luz encendida», con la
    /// clave singular que ya usa Centro de control.
    var lightsLine: String {
        if lightsOn == 0 {
            return String(localized: "All lights off", comment: "Widget: cada lámpara de la casa está apagada")
        }
        if lights.count == 1 {
            return String(localized: "\(lightsOn) lights on", comment: "Centro de control: cuántas lámparas están encendidas; corto")
        }
        return String(localized: "\(lightsOn) of \(lights.count) lights on", comment: "Widget: cuántas lámparas de la casa están encendidas, p. ej. «6 de 11 luces encendidas»")
    }

    var climateLine: String? {
        guard let ac = acsOn.first else { return nil }
        return "\(ac.modeName) \(ac.targetText)"
    }

    var activeScene: Scene? { scenes.first { $0.id == scene } }

    /// Habitaciones con lámparas, en orden del plano.
    var roomsWithLights: [Room] { rooms.filter { r in lights.contains { $0.room == r.id } } }

    /// Solo una habitación, con sus lámparas, aires acondicionados y muebles: para un modelo de esa habitación sola.
    func only(_ id: String) -> HomeSnapshot {
        guard let room = room(id) else { return self }
        var copy = self
        copy.rooms = [room]
        copy.lights = lights.filter { $0.room == id }
        copy.acs = acs.filter { $0.room == id }
        copy.furniture = furniture?.filter {
            $0.level == room.level && $0.x >= room.x && $0.x <= room.x + room.w && $0.z >= room.z && $0.z <= room.z + room.d
        }
        copy.shownLevel = nil
        return copy
    }
}

/// El fondo azul noche sobre el que se sienta cada widget, con un resplandor cálido cuando hay lámparas encendidas.
struct WidgetBackdrop: View {
    var warmth: Double = 0

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.dusk, Palette.night], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Palette.warm.opacity(0.18 * warmth), .clear], center: .init(x: 0.5, y: 0.42),
                           startRadius: 0, endRadius: 220)
        }
    }
}

extension View {
    /// El fondo del widget, que el sistema quita en StandBy o en la pantalla de inicio teñida.
    func homeBackground(warmth: Double = 0) -> some View {
        containerBackground(for: .widget) { WidgetBackdrop(warmth: warmth) }
    }
}

/// Una etiqueta en versalitas sobre un grupo («AMBIENTES», «SALÓN»).
/// Las palabras que los widgets y controles dicen sobre el estado de un dispositivo. El «Apagada» de una lámpara y el de un aire acondicionado
/// son claves separadas: muchos idiomas les dan formas distintas.
enum Words {
    static var lightOn: String { String(localized: "light.on", defaultValue: "On", comment: "Estado de una lámpara: encendida") }
    static var lightOff: String { String(localized: "light.off", defaultValue: "Off", comment: "Estado de una lámpara: apagada") }
    static var lightsOn: String { String(localized: "lights.on", defaultValue: "On", comment: "Cada lámpara de la casa: encendida (plural)") }
    static var lightsOff: String { String(localized: "lights.off", defaultValue: "Off", comment: "Cada lámpara de la casa: apagada (plural)") }
    static var acOff: String { String(localized: "ac.off", defaultValue: "Off", comment: "Estado de un aire acondicionado: apagado") }

    /// Qué dice VoiceOver de una lámpara: su nombre y si está encendida.
    static func spoken(_ name: String, on: Bool) -> String {
        on ? String(localized: "\(name), on", comment: "VoiceOver: una lámpara que está encendida; el marcador es su nombre")
            : String(localized: "\(name), off", comment: "VoiceOver: una lámpara que está apagada; el marcador es su nombre")
    }
}

struct Caption: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        // En mayúsculas como las escribe el idioma (el griego pierde los acentos).
        Text(text)
            .textCase(.uppercase)
            .font(.system(size: 10.5, weight: .bold))
            .kerning(0.9)
            .foregroundStyle(Palette.faint)
            .lineLimit(1)
    }
}

/// Los enlaces profundos que entiende la app.
enum DeepLink {
    static func home() -> URL { URL(string: "housecontrol://open")! }
    static func device(_ id: String) -> URL {
        var c = URLComponents()
        c.scheme = "housecontrol"
        c.host = "open"
        c.queryItems = [URLQueryItem(name: "device", value: id)]
        return c.url!
    }
}

// MARK: - Familia y modo de renderizado

private struct StillFamilyKey: EnvironmentKey { static let defaultValue: WidgetFamily? = nil }
private struct StillModeKey: EnvironmentKey { static let defaultValue: WidgetRenderingMode? = nil }

extension EnvironmentValues {
    /// Fijado por `widgets/Render`, que dibuja los widgets como imágenes fijas fuera de WidgetKit
    /// (los valores propios del sistema no se pueden fijar ahí).
    var stillFamily: WidgetFamily? {
        get { self[StillFamilyKey.self] }
        set { self[StillFamilyKey.self] = newValue }
    }

    var stillRenderingMode: WidgetRenderingMode? {
        get { self[StillModeKey.self] }
        set { self[StillModeKey.self] = newValue }
    }
}

/// La familia para la que se dibuja un widget y si está a todo color (no la pantalla de inicio teñida o
/// transparente, StandBy de noche, o la pantalla de bloqueo).
struct WidgetLook: DynamicProperty {
    @Environment(\.widgetFamily) private var widgetFamily
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode
    @Environment(\.stillFamily) private var stillFamily
    @Environment(\.stillRenderingMode) private var stillRenderingMode

    var family: WidgetFamily { stillFamily ?? widgetFamily }

    enum Accessory { case circular, rectangular, inline }

    /// Qué forma de pantalla de bloqueo es esta (las familias de accesorio existen solo en el iPhone).
    var accessory: Accessory? {
        #if os(iOS)
        switch family {
        case .accessoryCircular: return .circular
        case .accessoryRectangular: return .rectangular
        case .accessoryInline: return .inline
        default: return nil
        }
        #else
        return nil
        #endif
    }
    var fullColor: Bool { (stillRenderingMode ?? widgetRenderingMode) == .fullColor }
}

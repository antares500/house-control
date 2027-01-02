import Foundation

/// Una plataforma de casa inteligente a la que se pueden enlazar las lámparas y aires del
/// plano, además de Smart Life: Home Assistant, Philips Hue, Apple Home. Cada una habla el
/// vocabulario propio del panel: una luz es `on` / `brightness` 0…1 / `temp` en kelvin /
/// `color` «#rrggbb», un aire es `on` / `target` / `mode` / `fan` / …; así el concentrador y la interfaz nunca ven lo de debajo.
@MainActor
public protocol DeviceService: AnyObject {
    /// «homeassistant», «hue», «homekit»: lo que dice el `link.service` de un plano.
    var id: String { get }
    var title: String { get }
    var isConnected: Bool { get }
    /// Lo que el editor puede mostrar de la conexión. Nunca un token ni una clave.
    var info: [String: Any] { get }
    /// Se llama cuando la plataforma dice que algo cambió (una lámpara conmutada desde su propia
    /// app), para que el concentrador relea los dispositivos enlazados sin esperar al siguiente sondeo.
    var onChange: (() -> Void)? { get set }

    /// Cada dispositivo que ofrece la plataforma, como `ServiceDevice.dictionary`.
    func devices() async throws -> [ServiceDevice]
    /// El estado actual de los dispositivos dados. Los que la plataforma no conoce se quedan fuera.
    func read(_ ids: Set<String>) async throws -> [String: DeviceReading]
    /// Aplica un cambio hecho en el panel. `state` es todo el estado nuevo, para plataformas
    /// que necesitan más que los campos cambiados (un color necesita también el brillo).
    func send(kind: DeviceKind, id: String, patch: [String: Any], state: [String: Any]) async throws
    /// Los dispositivos enlazados en el plano, cuyos cambios deben llegar a `onChange`.
    func watch(_ ids: Set<String>)
    /// Falso para un catálogo sobre el que este dispositivo no puede actuar (Apple Home en el Mac).
    var controlsDevices: Bool { get }
    /// Olvida la conexión y sus credenciales.
    func disconnect()
}

public extension DeviceService {
    func watch(_ ids: Set<String>) {}
    var controlsDevices: Bool { true }
}

public enum DeviceKind: String {
    case light, ac, sensor, camera, vacuum, tv, objeto

    /// Una lámpara que el panel muestra encendida, al darle un brillo o color nuevo, también se
    /// enciende: la real puede estar apagada (apagada en otro sitio desde la última lectura), y
    /// algunas plataformas ignoran un color enviado a una lámpara apagada.
    static func withPower(_ patch: [String: Any], state: [String: Any]) -> [String: Any] {
        guard patch["on"] == nil, state["on"] as? Bool == true,
              ["brightness", "temp", "color"].contains(where: { patch[$0] != nil }) else { return patch }
        return patch.merging(["on": true]) { a, _ in a }
    }
}

/// Un dispositivo tal como lo lista el editor.
public struct ServiceDevice {
    public var id: String
    public var name: String
    public var kind: DeviceKind
    public var room: String?
    /// Nombre de la casa en la plataforma de origen, cuando lo sabe (Apple Home y, en su
    /// día, los proveedores directos): sirve para proponer el nombre de la casa nueva y
    /// para quitar el prefijo «casa · » de la habitación. Viaja como `homeName`.
    public var homeName: String?
    /// Lo que el dispositivo sabe hacer y no cabe en los campos comunes; en una aspiradora,
    /// `rooms` con las habitaciones de su mapa (`[{"id": …, "name": …}]`), que la propuesta
    /// de habitaciones recoge aunque estén vacías. Viaja como `features`.
    public var features: [String: Any]?
    public var online = true
    /// Para luces: cuáles de «brightness», «temp», «color» admite.
    public var capabilities: [String] = []
    /// Una «luz» que en realidad es un enchufe inteligente, cuando la plataforma lo declara
    /// (el arquetipo «plug» de Hue): se propone como enchufe del plano, no como lámpara.
    /// Viaja como `outlet`, solo cuando es verdad.
    public var outlet = false
    /// Para aires: el rango de consigna que acepta.
    public var range: (min: Double, max: Double)?
    /// Una descripción técnica corta («luz · color_temp, hs»).
    public var detail = ""

    public init(id: String, name: String, kind: DeviceKind, room: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.room = room
    }

    public func dictionary(service: String) -> [String: Any] {
        var out: [String: Any] = ["service": service, "id": id, "name": name, "kind": kind.rawValue,
                                  "online": online, "capabilities": capabilities, "detail": detail]
        if let room { out["room"] = room }
        if let homeName { out["homeName"] = homeName }
        if let features { out["features"] = features }
        if let range { out["min"] = range.min; out["max"] = range.max }
        if outlet { out["outlet"] = true }
        return out
    }
}

/// Lo que informa un dispositivo, en los términos del panel.
public struct DeviceReading {
    public var light: [String: Any]?
    /// Lo que puede hacer una luz y no cabe en su estado: hoy `tempMin`/`tempMax`, el blanco
    /// en kelvin que la propia lámpara declara (Hue lo da en `mirek_schema`). Sin él, el
    /// panel usa su rango de siempre, 2200–6500 K.
    public var lightFeatures: [String: Any]?
    public var ac: [String: Any]?
    /// Lo que puede hacer un aire: `modes`, `fans`, `swing`, `sleep`, `eco` (ver acFeatures de la tienda).
    public var features: [String: Any]?
    /// La lectura de un sensor de temperatura en °C.
    public var temperature: Double?
    /// Los interruptores de una cámara en los términos del panel: `on` (false es modo privado),
    /// `motion`, `record`, `night` («auto», «on», «off»), `flip`, `led`, y si la cuenta los
    /// declara `tracking` y `battery` (0…100). Solo viaja lo conocido: sin dato no hay clave.
    public var camera: [String: Any]?
    /// Lo que puede hacer una cámara, solo lo declarado presente: `privacy`, `motion`, `record`,
    /// `night`, `flip`, `led`, `ptz` (con `ptzPan`/`ptzTilt`/`ptzZoom`, rangos en grados
    /// `panRange`/`tiltRange`/`zoomRange` y `presets` si se declaran), `snapshot`, `tracking`,
    /// `eventHistory`, `activeEvents`, `doorbell`, `doorViewer`, `chime`,
    /// `nightModes` (valores declarados de visión nocturna), `intercom`,
    /// `detections`/`detectionsTexto`, `controls` (papel, título, escribible
    /// y rango/unidad o valores declarados), `batteryDeclared`, `readAt` e
    /// `identity` ({`name`, `brand`, `room`, `home`}) para que su objeto 3D
    /// conserve quién es.
    public var cameraFeatures: [String: Any]?
    /// Una aspiradora robot en los términos del panel (ver `VacuumVocabulary`): `status`,
    /// `battery` 0…100, `fan`, `mop`, `area` (m² de la limpieza actual o la última), `time` (sus minutos), `error`.
    public var vacuum: [String: Any]?
    /// Lo que puede hacer una aspiradora robot: `fans` y `mops` (los nombres del panel que
    /// acepta, en orden), `locate`, `stop`, `rooms` ([{«id», «name»}] a las que se la puede mandar a limpiar de una en una).
    public var vacuumFeatures: [String: Any]?
    /// Un televisor en los términos del panel (ver `TVVocabulary`): `on`, `volume` 0…100,
    /// `muted`, `app`, `appId`, `source`, `playing`, `title`.
    public var tv: [String: Any]?
    /// Lo que puede hacer un televisor (ver `TVVocabulary.features`).
    public var tvFeatures: [String: Any]?
    /// Datos en su sitio (ver ui/datos-en-su-sitio.js): actual e
    /// histórico con fecha construidos desde capacidades unificadas,
    /// nunca el proveedor en crudo. Nil sin dato real que enseñar.
    public var datos: [String: Any]?
    public var online = true

    public init(light: [String: Any]? = nil, lightFeatures: [String: Any]? = nil, ac: [String: Any]? = nil, features: [String: Any]? = nil,
                temperature: Double? = nil, camera: [String: Any]? = nil, cameraFeatures: [String: Any]? = nil,
                vacuum: [String: Any]? = nil, vacuumFeatures: [String: Any]? = nil,
                tv: [String: Any]? = nil, tvFeatures: [String: Any]? = nil,
                datos: [String: Any]? = nil, online: Bool = true) {
        self.light = light
        self.lightFeatures = lightFeatures
        self.ac = ac
        self.features = features
        self.temperature = temperature
        self.camera = camera
        self.cameraFeatures = cameraFeatures
        self.vacuum = vacuum
        self.vacuumFeatures = vacuumFeatures
        self.tv = tv
        self.tvFeatures = tvFeatures
        self.datos = datos
        self.online = online
    }
}

/// Dónde se puede reproducir la imagen en directo de una cámara: una dirección que la página carga ella misma.
public struct CameraStream {
    /// «hls» (una lista para un <video>), «mjpeg» o «jpeg».
    public var kind: String
    public var url: String

    public init(kind: String, url: String) {
        self.kind = kind
        self.url = url
    }

    public var dictionary: [String: Any] { ["kind": kind, "url": url] }
}

/// Una plataforma cuyos dispositivos incluyen cámaras (Home Assistant). Las fotos vuelven en JPEG.
@MainActor
public protocol CameraSource: AnyObject {
    func cameraSnapshot(_ id: String) async throws -> Data
    /// Una emisión en directo que la página puede reproducir, o nil cuando la cámara no tiene.
    func cameraStream(_ id: String) async throws -> CameraStream?
}

public struct ServiceFailure: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

// MARK: - Color

/// Conversiones entre el «#rrggbb» del panel y lo que aceptan las plataformas.
public enum ColorMath {
    public static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    public static func hex(r: Double, g: Double, b: Double) -> String {
        func byte(_ v: Double) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
    }

    /// Tono en grados 0…360, saturación y valor 0…1.
    public static func hsv(_ hex: String) -> (h: Double, s: Double, v: Double)? {
        guard let (r, g, b) = rgb(hex) else { return nil }
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
        var h = 0.0
        if d > 0 {
            if hi == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if hi == g { h = 60 * ((b - r) / d + 2) }
            else { h = 60 * ((r - g) / d + 4) }
        }
        if h < 0 { h += 360 }
        return (h, hi == 0 ? 0 : d / hi, hi)
    }

    /// El color de un tono y saturación a valor completo, tal como lo muestra el panel.
    public static func hex(hue: Double, saturation: Double) -> String {
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let s = max(0, min(1, saturation))
        let c = s, x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = 1 - c
        let (r, g, b): (Double, Double, Double)
        switch Int(h) {
        case 0: (r, g, b) = (c, x, 0)
        case 1: (r, g, b) = (x, c, 0)
        case 2: (r, g, b) = (0, c, x)
        case 3: (r, g, b) = (0, x, c)
        case 4: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return hex(r: r + m, g: g + m, b: b + m)
    }

    /// xy CIE 1931 de un color sRGB (la conversión «wide gamut» de Philips).
    public static func xy(_ hex: String) -> (x: Double, y: Double)? {
        guard let (r, g, b) = rgb(hex) else { return nil }
        func linear(_ c: Double) -> Double { c > 0.04045 ? pow((c + 0.055) / 1.055, 2.4) : c / 12.92 }
        let (lr, lg, lb) = (linear(r), linear(g), linear(b))
        let X = lr * 0.4124 + lg * 0.3576 + lb * 0.1805
        let Y = lr * 0.2126 + lg * 0.7152 + lb * 0.0722
        let Z = lr * 0.0193 + lg * 0.1192 + lb * 0.9505
        let sum = X + Y + Z
        guard sum > 0 else { return (0.3127, 0.3290) } // negro: el punto blanco
        return ((X / sum * 10000).rounded() / 10000, (Y / sum * 10000).rounded() / 10000)
    }

    /// El color sRGB de una cromaticidad xy a brillo completo.
    public static func hex(x: Double, y: Double) -> String {
        guard y > 0 else { return "#ffffff" }
        let Y = 1.0, X = Y / y * x, Z = Y / y * (1 - x - y)
        var r = X * 3.2406 - Y * 1.5372 - Z * 0.4986
        var g = -X * 0.9689 + Y * 1.8758 + Z * 0.0415
        var b = X * 0.0557 - Y * 0.2040 + Z * 1.0570
        let top = max(r, g, b, 1e-9)
        (r, g, b) = (max(0, r / top), max(0, g / top), max(0, b / top))
        func gamma(_ c: Double) -> Double { c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055 }
        return hex(r: gamma(r), g: gamma(g), b: gamma(b))
    }

    /// Kelvin ↔ mired (lo que Hue y HomeKit usan para la temperatura de blanco).
    public static func mired(kelvin: Double) -> Double { 1_000_000 / max(1000, kelvin) }
    public static func kelvin(mired: Double) -> Double { 1_000_000 / max(1, mired) }
}

// MARK: - Vocabulario de aspiradora robot

/// Las palabras del panel para una aspiradora robot, esté en la plataforma que esté.
///
/// Estado (`DeviceReading.vacuum`): `status` es uno de `statuses`; `battery` 0…100; `fan` uno de
/// `fans`; `mop` uno de `mops` (para una aspiradora que friega); `area` en m² y `time` en minutos de
/// la limpieza en curso o la última; `error` un texto corto con el fallo que la aspiradora
/// informa, en cualquier estado (vacío o ausente: sin fallo).
///
/// Comandos (`send(kind: .vacuum, …)`, patch): `action` es una de `actions`; «clean» con
/// `rooms` (los ids de habitación propios de la plataforma, de `vacuumFeatures.rooms`) limpia solo esas; `fan`
/// o `mop` ponen la potencia de aspiración o el caudal de agua, solos o con una acción.
public enum VacuumVocabulary {
    public static let statuses = ["docked", "charging", "cleaning", "returning", "paused", "idle", "error"]
    public static let fans = ["quiet", "balanced", "turbo", "max"]
    public static let mops = ["off", "low", "medium", "high"]
    public static let actions = ["clean", "pause", "stop", "dock", "locate"]

    /// Mapea como llame una plataforma a una potencia de aspiración a las cuatro del panel.
    public static func fan(_ name: String) -> String? {
        let n = name.lowercased()
        if ["max", "strong", "boost", "full", "power", "turbo+"].contains(where: n.contains) { return "max" }
        if n.contains("turbo") || n.contains("high") { return "turbo" }
        if ["balanced", "standard", "normal", "medium", "auto", "middle", "smart"].contains(where: n.contains) { return "balanced" }
        if ["quiet", "silent", "gentle", "low", "eco", "min"].contains(where: n.contains) { return "quiet" }
        return nil
    }

    /// Para cada potencia de aspiración del panel, el nombre propio de la plataforma para ella (el primero que mapea).
    public static func fanTable(_ names: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for name in names where !["off", "custom"].contains(name.lowercased()) {
            if let p = fan(name), out[p] == nil { out[p] = name }
        }
        return out
    }
}

// MARK: - Vocabulario de televisor

/// Las palabras del panel para un televisor, sea el que sea (Android TV, Samsung, LG, Roku, Home Assistant…).
///
/// Estado (`DeviceReading.tv`): `on`; `volume` 0…100 y `muted` cuando el televisor lo dice; `app` el nombre
/// de lo que hay en pantalla («YouTube») y `appId` el id propio de la plataforma para ello (un paquete, un id de
/// app); `source` la entrada en uso (un id de `sources`); `playing` «playing», «paused» o
/// «idle» cuando se sabe; `title` lo que se reproduce, cuando se sabe.
///
/// Funciones (`DeviceReading.tvFeatures`): `power` (se puede encender desde aquí, no solo
/// apagar), `volume` «level» (se puede poner un nivel 0…100), «steps» (solo subir y bajar) o «none»;
/// `mute`; `keys` (las teclas del panel que acepta, de `keys`); `apps` y `sources`, cada una
/// [{«id», «name»}]; `text` (acepta texto tecleado).
///
/// Comandos (`send(kind: .tv, …)`, patch): `on`; `volume` 0…100; `muted`; `key` una de `keys`;
/// `app` un id de `apps` (o un enlace que la plataforma abre); `source` un id de `sources`;
/// `text` tecleado en el campo en pantalla.
public enum TVVocabulary {
    public static let keys = [
        "up", "down", "left", "right", "ok", "back", "home", "menu", "info", "guide", "settings", "input",
        "playpause", "play", "pause", "stop", "next", "previous", "rewind", "forward",
        "volumeUp", "volumeDown", "mute", "channelUp", "channelDown", "power",
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
    ]
    /// Las teclas que tiene todo mando: lo que se ofrece a un televisor que no dice otra cosa.
    public static let basicKeys = ["up", "down", "left", "right", "ok", "back", "home", "menu",
                                   "playpause", "volumeUp", "volumeDown", "mute"]
    public static let playing = ["playing", "paused", "idle"]

    /// Un nombre amable para un paquete Android o un id de app parecido, para las apps que ofrece
    /// el panel y las que un televisor informa solo por id.
    public static func appName(_ id: String) -> String {
        if let known = knownApps.first(where: { $0.ids.contains(id) }) { return known.name }
        let last = id.split(separator: ".").last.map(String.init) ?? id
        return last.prefix(1).uppercased() + last.dropFirst()
    }

    /// Apps que un televisor probablemente tiene, con su paquete Android TV y los ids que usan otras plataformas.
    public static let knownApps: [(name: String, ids: [String])] = [
        ("YouTube", ["com.google.android.youtube.tv", "com.google.android.youtube.tvkids", "youtube.leanback.v4", "837", "111299001912", "233637DE"]),
        ("Netflix", ["com.netflix.ninja", "netflix", "12", "3201907018807", "CA5E8412"]),
        ("Prime Video", ["com.amazon.amazonvideo.livingroom", "amazon", "13", "3201910019365"]),
        ("Disney+", ["com.disney.disneyplus", "291097", "3201901017640"]),
        ("Apple TV", ["com.apple.atve.androidtv.appletv", "com.apple.appletv", "551012", "3201807016597"]),
        ("Spotify", ["com.spotify.tv.android", "spotify-beehive", "22297", "3201606009684", "CC32E753"]),
        ("Twitch", ["tv.twitch.android.app", "tv.twitch.android.viewer", "50539"]),
        ("Plex", ["com.plexapp.android", "cdm.plex", "13535", "3201512006963"]),
        ("Kodi", ["org.xbmc.kodi"]),
        ("VLC", ["org.videolan.vlc"]),
        ("Max", ["com.wbd.stream", "com.hbo.hbonow", "61322"]),
        ("YouTube Music", ["com.google.android.youtube.tvmusic"]),
        ("Kinopoisk", ["ru.kinopoisk.tv", "ru.kinopoisk"]),
        ("Okko", ["ru.more.play", "tv.okko.androidtv"]),
        ("Ivi", ["ru.ivi.client"]),
        ("Wink", ["ru.rt.video.app.tv"]),
        ("VK Video", ["com.vk.tv"]),
        ("Google TV", ["com.google.android.tvlauncher", "com.google.android.apps.tv.launcherx"]),
        ("Home", ["com.google.android.leanbacklauncher", "com.mitv.tvhome", "com.tcl.home"]),
        ("Live TV", ["com.google.android.tv", "com.android.tv", "com.tcl.tvinput", "com.tcl.tv", "com.mitv.livetv"]),
        ("Settings", ["com.android.tv.settings", "com.android.settings"]),
        ("Play Store", ["com.android.vending"]),
    ]

    /// Las apps que el panel ofrece en un Android TV, que no puede listar las suyas: las comunes.
    public static let androidTVApps: [[String: String]] = [
        ("YouTube", "com.google.android.youtube.tv"), ("Netflix", "com.netflix.ninja"),
        ("Prime Video", "com.amazon.amazonvideo.livingroom"), ("Disney+", "com.disney.disneyplus"),
        ("Apple TV", "com.apple.atve.androidtv.appletv"), ("Max", "com.wbd.stream"),
        ("Spotify", "com.spotify.tv.android"), ("YouTube Music", "com.google.android.youtube.tvmusic"),
        ("Twitch", "tv.twitch.android.app"), ("Plex", "com.plexapp.android"), ("Kodi", "org.xbmc.kodi"),
        ("Kinopoisk", "ru.kinopoisk.tv"), ("Okko", "ru.more.play"), ("Wink", "ru.rt.video.app.tv"),
        ("VK Video", "com.vk.tv"), ("Play Store", "com.android.vending"),
    ].map { ["id": $0.1, "name": $0.0] }
}

// MARK: - Vocabulario de aire acondicionado

/// Mapea como llame una plataforma a sus velocidades de ventilador a las cinco del panel.
enum FanNames {
    static func panel(_ name: String) -> String? {
        let n = name.lowercased()
        if ["turbo", "max", "strong", "highest", "powerful", "boost", "very high"].contains(where: n.contains) { return "turbo" }
        if n.contains("high") { return "high" }
        if n.contains("med") || n.contains("mid") { return "medium" }
        if n.contains("low") || n.contains("quiet") || n.contains("silent") { return "low" }
        if n.contains("auto") { return "auto" }
        return nil
    }

    /// Para cada velocidad de ventilador del panel, el nombre propio de la plataforma para ella (el primero que mapea).
    static func table(_ names: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for name in names where name.lowercased() != "off" {
            if let p = panel(name), out[p] == nil { out[p] = name }
        }
        return out
    }

    static let order = ["auto", "low", "medium", "high", "turbo"]
}

extension Dictionary where Key == String, Value == Any {
    func double(_ key: String) -> Double? {
        if let v = self[key] as? Double { return v }
        if let v = self[key] as? Int { return Double(v) }
        if let v = self[key] as? NSNumber { return v.doubleValue }
        if let v = self[key] as? String { return Double(v) }
        return nil
    }
}

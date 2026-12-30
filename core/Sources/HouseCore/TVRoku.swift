import Foundation

/// Un elemento de un documento XML pequeño, tal como se leen las respuestas ECP de Roku y UPnP.
struct TVXMLElement: Equatable {
    /// El nombre sin su prefijo de namespace ("GetVolumeResponse", no "u:GetVolumeResponse").
    var name: String
    var attributes: [String: String]
    var text: String
    /// 0 para la raíz.
    var depth: Int
}

/// Lee un documento XML pequeño en sus elementos, en orden de documento.
enum TVXML {
    static func elements(_ data: Data) -> [TVXMLElement]? {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { return nil }
        return reader.out
    }

    /// El texto de cada elemento sin hijos, por nombre (el primero de cada nombre).
    static func values(_ data: Data) -> [String: String] {
        var out: [String: String] = [:]
        for element in elements(data) ?? [] where out[element.name] == nil && !element.text.isEmpty {
            out[element.name] = element.text
        }
        return out
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var out: [TVXMLElement] = []
        private var open: [Int] = [] // índices en `out` de los elementos aún no terminados

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            out.append(TVXMLElement(name: name, attributes: attributeDict, text: "", depth: open.count))
            open.append(out.count - 1)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard let current = open.last else { return }
            out[current].text += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            guard let current = open.popLast() else { return }
            out[current].text = out[current].text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

/// Reproductores Roku y televisores Roku, por el External Control Protocol de Roku: HTTP
/// plano en el puerto 8060, sin emparejamiento. Todo lo que hace un mando Roku es una
/// pulsación; las apps y las entradas de un televisor Roku se «lanzan». Dice si está
/// encendido, qué app está al frente y si reproduce, pero no su volumen, así que el volumen es solo subir y bajar.
@MainActor
final class RokuTVDriver: TVDriver {
    var onChange: (() -> Void)?
    private let record: TVRecord
    /// Las apps instaladas y (en un televisor Roku) entradas, leídas una vez.
    private var apps: [[String: String]]?
    private var sources: [[String: String]]?
    private var isTV = false
    /// Lo que dijo el reproductor por última vez, para que «reproducir» y «pausar» no conmuten al revés.
    private var playing: String?

    init(record: TVRecord) {
        self.record = record
    }

    private var port: Int { record.port ?? 8060 }
    private var base: String { TVNet.base(record.host, port) }

    /// Los nombres de Roku para las teclas del panel. Reproducir y pausar son la misma tecla en un Roku.
    static let keys: [String: String] = [
        "up": "Up", "down": "Down", "left": "Left", "right": "Right", "ok": "Select", "back": "Back",
        "home": "Home", "info": "Info", "menu": "Info", "playpause": "Play", "play": "Play", "pause": "Play",
        "rewind": "Rev", "forward": "Fwd", "next": "Fwd", "previous": "Rev", "volumeUp": "VolumeUp",
        "volumeDown": "VolumeDown", "mute": "VolumeMute", "channelUp": "ChannelUp", "channelDown": "ChannelDown",
        "power": "Power",
    ]

    // MARK: - Leer las respuestas de Roku

    /// `/query/device-info` como nombre → texto; nil cuando no es la respuesta de un Roku.
    nonisolated static func deviceInfo(_ data: Data) -> [String: String]? {
        guard let elements = TVXML.elements(data), elements.first?.name == "device-info" else { return nil }
        var out: [String: String] = [:]
        for element in elements where element.depth == 1 { out[element.name] = element.text }
        return out
    }

    nonisolated static func deviceInfo(host: String, port: Int, timeout: TimeInterval) async throws -> [String: String] {
        let (data, status) = try await TVNet.fetch(TVNet.base(host, port) + "/query/device-info", timeout: timeout)
        guard status == 200, let info = deviceInfo(data) else { throw ServiceFailure("Ningún Roku respondió en \(host)") }
        return info
    }

    /// El nombre que el dueño dio al Roku, o el de su modelo.
    nonisolated static func name(_ info: [String: String]) -> String? {
        for key in ["user-device-name", "friendly-device-name", "default-device-name", "model-name"] {
            if let value = info[key], !value.isEmpty { return value }
        }
        return nil
    }

    /// `/query/active-app`: la app al frente (la pantalla de inicio no tiene id).
    static func activeApp(_ data: Data) -> (id: String?, name: String)? {
        guard let app = TVXML.elements(data)?.first(where: { $0.name == "app" }) else { return nil }
        return (app.attributes["id"], app.text)
    }

    /// `/query/apps`: cada app instalada y, en un televisor Roku, cada entrada ("tvin").
    static func apps(_ data: Data) -> [(id: String, name: String, type: String)] {
        (TVXML.elements(data) ?? []).compactMap { element in
            guard element.name == "app", let id = element.attributes["id"] else { return nil }
            return (id, element.text, element.attributes["type"] ?? "appl")
        }
    }

    /// El estado de `/query/media-player` en las palabras del panel.
    static func playing(_ data: Data) -> String? {
        guard let player = TVXML.elements(data)?.first(where: { $0.name == "player" }),
              let state = player.attributes["state"] else { return nil }
        switch state {
        case "play", "buffer", "startup", "open": return "playing"
        case "pause": return "paused"
        case "close", "stop", "none": return "idle"
        default: return nil
        }
    }

    // MARK: - Emparejamiento

    static func probe(_ record: TVRecord) async throws -> TVRecord {
        let info = try await deviceInfo(host: record.host, port: record.port ?? 8060, timeout: 4)
        var out = record
        if out.name.isEmpty || out.name == TVService.kindTitle("roku"), let name = name(info) { out.name = name }
        out.model = info["model-name"] ?? out.model
        out.maker = info["vendor-name"].flatMap { $0.isEmpty ? nil : $0 } ?? "Roku"
        // Un televisor Roku con arranque rápido despierta por Wake-on-LAN cuando el propio ECP duerme.
        for key in ["ethernet-mac", "wifi-mac"] {
            if let mac = info[key], WakeOnLAN.packet(mac: mac) != nil, mac != "00:00:00:00:00:00" {
                out.mac = out.mac ?? mac
                break
            }
        }
        return out
    }

    // MARK: - TVDriver

    func read() async throws -> DeviceReading {
        let info = try await Self.deviceInfo(host: record.host, port: port, timeout: 3)
        isTV = info["is-tv"] == "true"
        // Un televisor Roku en espera dice "Ready" o "DisplayOff"; un reproductor siempre "PowerOn".
        let on = (info["power-mode"] ?? "PowerOn") == "PowerOn"
        var tv: [String: Any] = ["on": on]
        if on {
            if let data = await TVNet.get(base + "/query/active-app", timeout: 3),
               let app = Self.activeApp(data) {
                if let id = app.id {
                    tv["appId"] = id
                    tv["app"] = app.name
                    if id.hasPrefix("tvinput.") { tv["source"] = id }
                } else {
                    tv["app"] = "Home"
                }
            }
            if let data = await TVNet.get(base + "/query/media-player", timeout: 3) {
                playing = Self.playing(data)
                if let playing { tv["playing"] = playing }
            }
        }
        if apps == nil, let data = await TVNet.get(base + "/query/apps", timeout: 3) {
            let all = Self.apps(data)
            apps = all.filter { $0.type != "tvin" }.map { ["id": $0.id, "name": $0.name] }
            sources = all.filter { $0.type == "tvin" }.map { ["id": $0.id, "name": $0.name] }
        }
        var keys = TVVocabulary.keys.filter { Self.keys[$0] != nil }
        if !isTV { keys.removeAll { ["channelUp", "channelDown"].contains($0) } }
        var features: [String: Any] = ["power": true, "volume": "steps", "mute": false, "keys": keys, "text": true]
        if let apps { features["apps"] = apps }
        if isTV, let sources, !sources.isEmpty { features["sources"] = sources }
        return DeviceReading(tv: tv, tvFeatures: features)
    }

    func send(_ patch: [String: Any]) async throws {
        if let on = patch["on"] as? Bool {
            try await press(on ? "PowerOn" : "PowerOff")
        }
        if patch["volume"] != nil {
            throw ServiceFailure("Un Roku solo acepta subir y bajar el volumen")
        }
        if patch["muted"] != nil {
            try await press("VolumeMute")
        }
        if let key = patch["key"] as? String {
            guard let code = Self.keys[key] else { throw ServiceFailure("Un Roku no tiene tecla \(key)") }
            // Reproducir y pausar comparten tecla: saltarla cuando haría lo contrario.
            if key == "play", playing == "playing" { return }
            if key == "pause", playing != "playing" { return }
            try await press(code)
            if code == "Play" { playing = playing == "playing" ? "paused" : "playing" }
        }
        if let app = patch["app"] as? String, !app.isEmpty {
            try await post("/launch/" + Self.pathPart(app))
        }
        if let source = patch["source"] as? String, !source.isEmpty {
            try await post("/launch/" + Self.pathPart(source))
        }
        if let text = patch["text"] as? String {
            for character in text {
                try await press("Lit_" + Self.pathPart(String(character)))
            }
        }
    }

    func close() {}

    // MARK: - Comandos

    static func pathPart(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? text
    }

    private func press(_ key: String) async throws {
        try await post("/keypress/" + key)
    }

    private func post(_ path: String) async throws {
        let (_, status) = try await TVNet.fetch(base + path, method: "POST", body: Data(), timeout: 4)
        if status == 403 {
            throw ServiceFailure("El Roku rechaza el mando: activa Settings › System › Advanced system settings › Control by mobile apps")
        }
        guard (200..<300).contains(status) else { throw ServiceFailure("El Roku rechazó el comando (\(status))") }
    }
}

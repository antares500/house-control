import Foundation
import Network

/// Un valor que solo cambia en una cola serie.
private final class QueueBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}

/// Encuentra servidores Home Assistant, Hue Bridges y Homebridge en la red local con Bonjour,
/// para que conectar uno sea un clic y no teclear una dirección.
public enum ServiceDiscovery {
    public struct Found {
        public var name: String
        public var host: String
        public var port: Int
        public var txt: [String: String]

        public var dictionary: [String: Any] { ["name": name, "host": host, "port": port, "txt": txt] }
    }

    /// Todo lo que anuncia `type` («_hue._tcp», «_home-assistant._tcp») en `seconds` segundos.
    public static func browse(_ type: String, seconds: Double = 3) async -> [Found] {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: type, domain: nil), using: .tcp)
        let results: Set<NWBrowser.Result> = await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "house.discovery")
            let latest = QueueBox<Set<NWBrowser.Result>>([]) // solo se toca en `queue`
            browser.browseResultsChangedHandler = { results, _ in latest.value = results }
            browser.start(queue: queue)
            queue.asyncAfter(deadline: .now() + seconds) {
                browser.cancel()
                continuation.resume(returning: latest.value)
            }
        }
        var out: [Found] = []
        for result in results {
            guard case .service(let name, _, _, _) = result.endpoint else { continue }
            var txt: [String: String] = [:]
            if case .bonjour(let record) = result.metadata {
                for (key, value) in record.dictionary { txt[key] = value }
            }
            guard let (host, port) = await resolve(result.endpoint) else { continue }
            out.append(Found(name: name, host: host, port: port, txt: txt))
        }
        return out.sorted { $0.name < $1.name }
    }

    /// La dirección que hay tras un servicio Bonjour, encontrada abriendo (y cerrando) una conexión a él.
    private static func resolve(_ endpoint: NWEndpoint) async -> (String, Int)? {
        await withCheckedContinuation { continuation in
            let connection = NWConnection(to: endpoint, using: .tcp)
            let queue = DispatchQueue(label: "house.discovery.resolve")
            let done = QueueBox(false) // solo se toca en `queue`
            let finish: @Sendable ((String, Int)?) -> Void = { value in
                guard !done.value else { return }
                done.value = true
                connection.cancel()
                continuation.resume(returning: value)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case .hostPort(let host, let port) = connection.currentPath?.remoteEndpoint {
                        var name = "\(host)"
                        if let percent = name.firstIndex(of: "%") { name = String(name[..<percent]) } // quita «%en0»
                        if name.contains(":") { name = "[\(name)]" }
                        finish((name, Int(port.rawValue)))
                    } else {
                        finish(nil)
                    }
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 3) { finish(nil) }
        }
    }

    /// Servidores Home Assistant: su dirección anunciada cuando tienen una.
    public static func homeAssistants() async -> [[String: Any]] {
        await browse("_home-assistant._tcp").map { found in
            let url = [found.txt["internal_url"], found.txt["base_url"]].compactMap { $0 }.first { !$0.isEmpty }
                ?? "http://\(found.host):\(found.port)"
            return ["name": found.txt["location_name"] ?? found.name, "url": url, "version": found.txt["version"] ?? ""]
        }
    }

    /// Hue Bridges: primero Bonjour y después el servicio de descubrimiento de Philips para las redes que lo bloquean.
    public static func hueBridges() async -> [[String: Any]] {
        var out = await browse("_hue._tcp").map { found -> [String: Any] in
            // Los bridges reales sirven HTTPS en el 443; cualquier otra cosa (el bridge del laboratorio) conserva su puerto.
            ["name": found.name, "host": found.port == 443 ? found.host : "\(found.host):\(found.port)",
             "bridgeId": found.txt["bridgeid"] ?? ""]
        }
        if out.isEmpty, let url = URL(string: "https://discovery.meethue.com/"),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            out = list.compactMap { b in
                guard let ip = b["internalipaddress"] as? String else { return nil }
                return ["name": "Hue Bridge", "host": ip, "bridgeId": b["id"] as? String ?? ""]
            }
        }
        return out
    }

    /// Servidores Homebridge: sus bridges HomeKit se anuncian (`_hap._tcp` con modelo
    /// «homebridge»); a la interfaz web de la misma máquina se le pide entonces su nombre, en su
    /// puerto por defecto. `homebridge.local` (el nombre de la imagen de Raspberry Pi) se prueba cuando nada se anuncia.
    public static func homebridges() async -> [[String: Any]] {
        let bridges = await browse("_hap._tcp").filter { ($0.txt["md"] ?? "").lowercased().contains("homebridge") }
        var hosts: [String] = []
        for bridge in bridges where !hosts.contains(bridge.host) { hosts.append(bridge.host) }
        if hosts.isEmpty { hosts = ["homebridge.local"] }
        var out: [[String: Any]] = []
        await withTaskGroup(of: [String: Any]?.self) { group in
            for host in hosts { group.addTask { await homebridgeUI(at: "http://\(host):8581") } }
            for await found in group { if let found { out.append(found) } }
        }
        return out.sorted { ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "") }
    }

    /// La interfaz de Homebridge en `url`, si alguna responde ahí.
    static func homebridgeUI(at url: String) async -> [String: Any]? {
        guard let settings = URL(string: url + "/api/auth/settings") else { return nil }
        var request = URLRequest(url: settings, timeoutInterval: 3)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let env = json["env"] as? [String: Any], env["homebridgeVersion"] != nil else { return nil }
        let name = (env["homebridgeInstanceName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Homebridge"
        return ["name": name, "url": url, "version": env["homebridgeVersion"] as? String ?? "",
                "signIn": json["formAuth"] as? Bool ?? true]
    }
}

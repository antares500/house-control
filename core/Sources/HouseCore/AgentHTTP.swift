import Foundation
import Network

/// Una petición HTTP, todo lo que necesita la pasarela de IA.
public struct HTTPRequest {
    public var method: String
    /// La ruta sin la query, decodificada por segmentos por el enrutador.
    public var path: String
    public var query: [String: String]
    /// Nombres de cabecera en minúsculas.
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, query: [String: String] = [:], headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
    }
}

public struct HTTPResponse {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int = 200, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public static func text(_ text: String, status: Int = 200, type: String = "text/plain; charset=utf-8") -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": type], body: Data(text.utf8))
    }

    public static func json(_ object: Any, status: Int = 200) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        return HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: data)
    }

    public static let notFound = HTTPResponse.text("No encontrado\n", status: 404)

    static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 202: return "Accepted"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 413: return "Payload Too Large"
        case 429: return "Too Many Requests"
        case 503: return "Service Unavailable"
        default: return status < 400 ? "OK" : "Error"
        }
    }
}

/// Hasta dónde escucha el servidor HTTP de la pasarela IA.
///
/// - `loopback`: solo 127.0.0.1. Es lo del Mac: el mundo exterior llega por el proceso
///   del túnel, que corre en el propio Mac, y nada de la red local lo ve.
/// - `localNetwork`: también la red local (Wi-Fi), sin datos móviles. Es lo del iPhone,
///   donde no puede correr `cloudflared`: solo se usa con el consentimiento explícito
///   de la persona en la interfaz, apagado por defecto y siempre tras el token de la
///   pasarela (sin token, todo responde 404).
public enum AgentHTTPReach {
    case loopback
    case localNetwork
}

/// Un servidor HTTP/1.1 deliberadamente pequeño para la pasarela IA. Por defecto escucha
/// solo en loopback; el alcance de red local hay que pedirlo expresamente al arrancar.
@MainActor
public final class LoopbackHTTPServer {
    public typealias Handler = @MainActor (HTTPRequest) async -> HTTPResponse

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let handler: Handler
    /// Las peticiones más grandes que esto se rechazan (un plano son unas decenas de kB).
    public var maxBody = 4 * 1024 * 1024

    public init(handler: @escaping Handler) {
        self.handler = handler
    }

    public var port: UInt16? { listener?.port?.rawValue }
    public var isRunning: Bool { listener != nil }

    /// Empieza a escuchar en `preferredPort` si está libre y en cualquier puerto si no.
    /// `reach` es loopback salvo que quien llama pida la red local a propósito.
    /// Avisa con el puerto en cuanto el listener está listo.
    public func start(preferredPort: UInt16 = 0, reach: AgentHTTPReach = .loopback,
                      ready: @escaping @MainActor (Result<UInt16, Error>) -> Void) {
        stop()
        do {
            let listener = try makeListener(port: preferredPort, reach: reach)
            install(listener, preferredPort: preferredPort, reach: reach, ready: ready)
        } catch {
            if preferredPort != 0 { start(preferredPort: 0, reach: reach, ready: ready) } else { ready(.failure(error)) }
        }
    }

    private func makeListener(port: UInt16, reach: AgentHTTPReach) throws -> NWListener {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        switch reach {
        case .loopback:
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        case .localNetwork:
            // Red local sí, datos móviles no: el enlace es para la misma Wi-Fi.
            parameters.prohibitedInterfaceTypes = [.cellular]
            if port != 0 {
                parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.any), port: NWEndpoint.Port(rawValue: port) ?? .any)
            }
        }
        let listener = try NWListener(using: parameters)
        if reach == .localNetwork {
            // Anunciarse por Bonjour con tipo propio (declarado en NSBonjourServices)
            // hace que iOS pida el permiso de red local al encenderlo, que es justo el
            // consentimiento que la interfaz promete; no se mezcla con el tipo de la
            // sincronización con el Mac (`_housecontrol._tcp`).
            listener.service = NWListener.Service(name: "House Control AI", type: Self.bonjourType)
        }
        return listener
    }

    /// Tipo Bonjour del acceso IA en red local; debe estar en `NSBonjourServices`.
    public static let bonjourType = "_housecontrol-ai._tcp"

    private func install(_ listener: NWListener, preferredPort: UInt16, reach: AgentHTTPReach,
                         ready: @escaping @MainActor (Result<UInt16, Error>) -> Void) {
        var reported = false
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            MainActor.assumeIsolated {
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready:
                    if !reported, let port = listener.port?.rawValue { reported = true; ready(.success(port)) }
                case .failed(let error):
                    self.stop()
                    if !reported {
                        reported = true
                        // El puerto preferido está ocupado: sirve cualquier puerto libre.
                        if preferredPort != 0 { self.start(preferredPort: 0, reach: reach, ready: ready) } else { ready(.failure(error)) }
                    }
                default:
                    break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        self.listener = listener
        listener.start(queue: .main)
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        for connection in connections.values { connection.cancel() }
        connections = [:]
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        connections[key] = connection
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled: self?.connections[key] = nil
                default: break
                }
            }
        }
        connection.start(queue: .main)
        read(connection, buffer: Data())
    }

    /// Atiende peticiones una tras otra en una conexión keep-alive: responde lo que ya está en
    /// el búfer y lee más cuando una petición aún está incompleta.
    private func read(_ connection: NWConnection, buffer: Data) {
        var buffer = buffer
        switch HTTPParser.parse(&buffer, maxBody: maxBody) {
        case .invalid(let status):
            send(.text("Petición incorrecta\n", status: status), close: true, on: connection, rest: Data())
        case .request(let request, let keepAlive):
            Task { @MainActor in
                let response = await self.handler(request)
                self.send(response, close: !keepAlive, on: connection, rest: buffer)
            }
        case .incomplete:
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, _, error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard let data, !data.isEmpty, error == nil else { connection.cancel(); return }
                    self.read(connection, buffer: buffer + data)
                }
            }
        }
    }

    private func send(_ response: HTTPResponse, close: Bool, on connection: NWConnection, rest: Data) {
        var head = "HTTP/1.1 \(response.status) \(HTTPResponse.reason(response.status))\r\n"
        var headers = response.headers
        headers["Content-Length"] = headers["Content-Length"] ?? String(response.body.count)
        headers["Connection"] = close ? "close" : "keep-alive"
        headers["Cache-Control"] = headers["Cache-Control"] ?? "no-store"
        headers["X-Robots-Tag"] = "noindex, nofollow"
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
        head += "\r\n"
        connection.send(content: Data(head.utf8) + response.body, completion: .contentProcessed { [weak self] _ in
            MainActor.assumeIsolated {
                if close { connection.cancel() } else { self?.read(connection, buffer: rest) }
            }
        })
    }
}

extension LoopbackHTTPServer {
    /// Las direcciones IPv4 privadas de este aparato en la red local (Wi-Fi o cable),
    /// para construir el enlace que se enseña en la interfaz. Sin Wi-Fi devuelve vacío:
    /// la interfaz lo dice tal cual en vez de inventar una dirección.
    nonisolated public static func localNetworkAddresses() -> [String] {
        var addresses: [String] = []
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return [] }
        defer { freeifaddrs(interfaces) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let address = current.pointee.ifa_addr,
                  address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(cString: host)
            if isPrivateIPv4(text), !addresses.contains(text) { addresses.append(text) }
        }
        return addresses
    }

    /// 10/8, 172.16/12 y 192.168/16: lo que una Wi-Fi doméstica reparte.
    nonisolated static func isPrivateIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch parts[0] {
        case 10, 192: return parts[0] == 10 || parts[1] == 168
        case 172: return (16...31).contains(parts[1])
        default: return false
        }
    }
}

/// Analiza peticiones HTTP/1.1 desde un búfer de bytes (cuerpos de longitud fija y por trozos).
enum HTTPParser {
    enum Result {
        case incomplete
        case invalid(Int)
        case request(HTTPRequest, keepAlive: Bool)
    }

    /// Si sale bien, los bytes de la petición se retiran de `buffer`.
    static func parse(_ buffer: inout Data, maxBody: Int) -> Result {
        let separator = Data("\r\n\r\n".utf8)
        guard let end = buffer.range(of: separator) else {
            return buffer.count > 64 * 1024 ? .invalid(400) : .incomplete
        }
        guard let head = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else { return .invalid(400) }
        var lines = head.components(separatedBy: "\r\n")
        let parts = lines.removeFirst().split(separator: " ")
        guard parts.count == 3, parts[2].hasPrefix("HTTP/1.") else { return .invalid(400) }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }

        var cursor = end.upperBound
        var body = Data()
        if headers["transfer-encoding"]?.lowercased().contains("chunked") == true {
            while true {
                guard let lineEnd = buffer[cursor...].range(of: Data("\r\n".utf8)) else { return .incomplete }
                let sizeText = String(data: buffer[cursor..<lineEnd.lowerBound], encoding: .ascii)?
                    .split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                guard let size = Int(sizeText, radix: 16) else { return .invalid(400) }
                cursor = lineEnd.upperBound
                if size == 0 {
                    // Los trailers, si los hay, terminan con una línea vacía.
                    guard let trailerEnd = buffer[cursor...].range(of: Data("\r\n".utf8)) else { return .incomplete }
                    if trailerEnd.lowerBound != cursor {
                        guard let rest = buffer[cursor...].range(of: separator) else { return .incomplete }
                        cursor = rest.upperBound
                    } else {
                        cursor = trailerEnd.upperBound
                    }
                    break
                }
                guard body.count + size <= maxBody else { return .invalid(413) }
                guard buffer.distance(from: cursor, to: buffer.endIndex) >= size + 2 else { return .incomplete }
                body.append(buffer[cursor..<buffer.index(cursor, offsetBy: size)])
                cursor = buffer.index(cursor, offsetBy: size + 2)
            }
        } else if let lengthText = headers["content-length"] {
            guard let length = Int(lengthText), length >= 0 else { return .invalid(400) }
            guard length <= maxBody else { return .invalid(413) }
            guard buffer.distance(from: cursor, to: buffer.endIndex) >= length else { return .incomplete }
            body = Data(buffer[cursor..<buffer.index(cursor, offsetBy: length)])
            cursor = buffer.index(cursor, offsetBy: length)
        }

        let target = String(parts[1])
        let components = URLComponents(string: target.hasPrefix("/") ? "http://localhost\(target)" : target)
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] { query[item.name] = item.value ?? "" }
        let request = HTTPRequest(method: String(parts[0]).uppercased(),
                                  path: components?.percentEncodedPath ?? target,
                                  query: query, headers: headers, body: body)
        let keepAlive = headers["connection"]?.lowercased() != "close" && parts[2] == "HTTP/1.1"
        buffer = Data(buffer[cursor...])
        return .request(request, keepAlive: keepAlive)
    }
}

import Foundation
import Network
import CryptoKit

/// Lo que un iPhone necesita para encontrar su Mac y hablar con él: el Mac lo muestra una
/// vez como código QR (o se copia como enlace) y después se guarda en el llavero.
public struct SyncPairing: Codable, Equatable {
    /// Identifica al Mac entre los que se anuncian en la red.
    public var id: String
    /// El nombre del Mac, para mostrarlo.
    public var name: String
    /// 32 bytes aleatorios; ambos lados derivan de ahí la clave precompartida de la conexión.
    public var key: Data

    public init(id: String, name: String, key: Data) {
        self.id = id
        self.name = name
        self.key = key
    }

    public static func generate(name: String) -> SyncPairing {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return SyncPairing(id: UUID().uuidString.lowercased(), name: name, key: Data(bytes))
    }

    public static let scheme = "housecontrol"

    /// `housecontrol://pair?v=1&id=…&name=…&key=…`: el contenido del código QR de emparejamiento.
    public var link: String {
        var c = URLComponents()
        c.scheme = Self.scheme
        c.host = "pair"
        c.queryItems = [
            URLQueryItem(name: "v", value: "1"),
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "key", value: Self.base64URL(key)),
        ]
        return c.string ?? ""
    }

    /// Lee un enlace de emparejamiento; nil para cualquier cosa que no lo sea.
    public init?(link: String) {
        guard let c = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme == Self.scheme, c.host == "pair" else { return nil }
        let items = Dictionary((c.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard items["v"] == "1", let id = items["id"], !id.isEmpty,
              let key = items["key"].flatMap(Self.data(base64URL:)), key.count == 32 else { return nil }
        self.init(id: id, name: items["name"] ?? "Mac", key: key)
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func data(base64URL text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }
}

/// Lo que el Mac cuenta a un iPhone emparejado.
public struct SyncState {
    public var macName: String
    /// Huella del plano propio del Mac; vacía cuando solo tiene los planos de demo.
    public var revision: String
    /// El archivo del plano byte a byte. Nil cuando el iPhone ya tiene `revision`.
    public var plan: Data?
    /// El «User Code» de Smart Life introducido en el Mac, para ahorrar teclearlo en el móvil.
    /// Identifica la cuenta; no es una credencial.
    public var userCode: String
    public var smartLifeConnected: Bool
    /// Las conexiones de Home Assistant y Hue del Mac (dirección y token / clave del bridge), para
    /// que el móvil controle los mismos dispositivos sin configurar nada. Solo se envían por este
    /// canal, que nada salvo un móvil emparejado puede abrir. Nil desde un Mac anterior a ellas.
    public var connections: [String: Any]?

    public init(macName: String, revision: String, plan: Data?, userCode: String, smartLifeConnected: Bool,
                connections: [String: Any]? = nil) {
        self.macName = macName
        self.revision = revision
        self.plan = plan
        self.userCode = userCode
        self.smartLifeConnected = smartLifeConnected
        self.connections = connections
    }

    func message(includingPlan: Bool) -> [String: Any] {
        var out: [String: Any] = ["type": "state", "mac": macName, "rev": revision,
                                  "userCode": userCode, "smartLife": smartLifeConnected]
        if includingPlan, let plan, let text = String(data: plan, encoding: .utf8) { out["plan"] = text }
        if let connections { out["connections"] = connections }
        return out
    }

    init?(message: [String: Any]) {
        guard message["type"] as? String == "state" else { return nil }
        self.init(macName: message["mac"] as? String ?? "Mac",
                  revision: message["rev"] as? String ?? "",
                  plan: (message["plan"] as? String).map { Data($0.utf8) },
                  userCode: message["userCode"] as? String ?? "",
                  smartLifeConnected: message["smartLife"] as? Bool ?? false,
                  connections: message["connections"] as? [String: Any])
    }
}

enum SyncTransport {
    static let serviceType = "_housecontrol._tcp"
    static let maxFrame = 8 * 1024 * 1024

    /// TLS 1.2 con clave precompartida y nada más: un par que no tiene la clave de
    /// emparejamiento no puede completar el handshake, en ninguna dirección.
    static func parameters(key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        let derived = HMAC<SHA256>.authenticationCode(for: Data("HouseControl sync v1".utf8), using: SymmetricKey(data: key))
        let psk = derived.withUnsafeBytes { DispatchData(bytes: $0) }
        let hint = Data("housecontrol".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(options, psk as __DispatchData, hint as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)

        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 20
        tcp.noDelay = true
        return NWParameters(tls: tls, tcp: tcp)
    }
}

/// Mensajes JSON por una conexión, cada uno con su longitud delante (4 bytes, big endian).
/// Todo ocurre en la cola principal.
@MainActor
final class SyncChannel {
    let connection: NWConnection
    var onReady: (() -> Void)?
    var onMessage: (([String: Any]) -> Void)?
    /// Se llama una vez, con el error que terminó la conexión si lo hubo.
    var onClose: ((NWError?) -> Void)?
    private var closed = false

    init(_ connection: NWConnection) { self.connection = connection }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready:
                    self.onReady?()
                    self.receiveHeader()
                case .failed(let error): self.finish(error)
                case .waiting(let error): self.finish(error) // sin ruta / rechazada: que el dueño reintente
                case .cancelled: self.finish(nil)
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    func send(_ message: [String: Any]) {
        guard !closed, let body = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
        var frame = Data()
        withUnsafeBytes(of: UInt32(body.count).bigEndian) { frame.append(contentsOf: $0) }
        frame.append(body)
        connection.send(content: frame, completion: .contentProcessed { _ in })
    }

    func close() {
        guard !closed else { return }
        connection.cancel()
    }

    private func finish(_ error: NWError?) {
        guard !closed else { return }
        closed = true
        connection.stateUpdateHandler = nil
        connection.cancel()
        onClose?(error)
    }

    private func receiveHeader() {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                guard let data, data.count == 4, error == nil else { self.finish(error); return }
                let length = Int(data.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
                guard length > 0, length <= SyncTransport.maxFrame, !isComplete else { self.finish(nil); return }
                self.receiveBody(length)
            }
        }
    }

    private func receiveBody(_ length: Int) {
        connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, _, error in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                guard let data, data.count == length, error == nil else { self.finish(error); return }
                if let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    self.onMessage?(message)
                }
                self.receiveHeader()
            }
        }
    }
}

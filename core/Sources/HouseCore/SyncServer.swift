import Foundation
import Network

/// El lado del Mac en la sincronización: se anuncia en la red local y entrega su plano a
/// los iPhones emparejados con él. Nada escucha hasta que el usuario empareja un móvil
/// por primera vez.
@MainActor
public final class SyncServer {
    private let store: SecretStore
    private var listener: NWListener?
    private var peers: [ObjectIdentifier: Peer] = [:]
    private var advertise = true
    public private(set) var pairing: SyncPairing?
    /// Verdadero cuando Bonjour confirmó que los móviles pueden encontrar este Mac. Sigue falso
    /// cuando no se ha permitido a macOS dejar que la app use la red local.
    public private(set) var isAdvertised = false

    private final class Peer {
        let channel: SyncChannel
        var name = ""
        /// La revisión del plano que se sabe que tiene este iPhone.
        var revision = ""
        init(_ channel: SyncChannel) { self.channel = channel }
    }

    /// Qué enviar: se lee cada vez que un móvil se conecta o se llama a `broadcast()`.
    public var snapshot: (() -> SyncState)?
    /// Se llama cuando un móvil se conecta o se desconecta.
    public var onPeersChanged: (() -> Void)?
    /// Un móvil pide al Mac que muestre el código QR de su propio inicio de sesión de Smart Life
    /// (`content`), o que lo retire (nil). El segundo argumento es el nombre del móvil.
    /// Un móvil que se desconecta no retira su código: se escanea desde otra app de ese móvil,
    /// e iOS corta la conexión en cuanto la nuestra sale de pantalla.
    public var onShowQR: ((String?, String) -> Void)?
    /// Un móvil envía los dispositivos de su Apple Home (al que solo él puede llegar), para el editor.
    public var onCatalog: (([[String: Any]], String) -> Void)?
    /// Un móvil envía el plano que editó (el archivo byte a byte, ya comprobado que es un plano)
    /// y su nombre. El Mac lo guarda y llama a `broadcast()`.
    public var onPlan: ((Data, String) -> Void)?
    /// Un móvil envía sus conexiones de Home Assistant y Hue (ver `DeviceHub.adoptConnections`) y
    /// el User Code de Smart Life con el que inició sesión, si lo hay.
    public var onConnections: (([String: Any], String, String) -> Void)?

    /// `store` guarda el emparejamiento (por defecto `sync.json` junto al plano, legible solo por su usuario).
    public init(store: SecretStore) {
        self.store = store
        pairing = store.read().flatMap { try? JSONDecoder().decode(SyncPairing.self, from: $0) }
    }

    public var isEnabled: Bool { pairing != nil }
    /// Nombres de los iPhones conectados ahora mismo.
    public var connectedDevices: [String] { peers.values.map(\.name).filter { !$0.isEmpty }.sorted() }
    /// El puerto que obtuvo el listener, cuando ya corre.
    public var port: UInt16? { listener?.port?.rawValue }

    /// Asegura que este Mac se puede emparejar y devuelve lo que el móvil tiene que escanear.
    @discardableResult
    public func enable(name: String) -> SyncPairing {
        guard var current = pairing else { return reset(name: name) }
        if current.name != name {
            // El Mac cambió de nombre: misma clave, nombre nuevo en la red y en el código.
            current.name = name
            pairing = current
            store.write(try? JSONEncoder().encode(current))
            restart()
        } else {
            start()
        }
        return current
    }

    /// Clave nueva: cada móvil emparejado hasta ahora tiene que emparejarse otra vez.
    @discardableResult
    public func reset(name: String) -> SyncPairing {
        let fresh = SyncPairing.generate(name: name)
        pairing = fresh
        store.write(try? JSONEncoder().encode(fresh))
        restart()
        return fresh
    }

    public func disable() {
        pairing = nil
        store.write(nil)
        stop()
    }

    /// Empieza a escuchar si este Mac ya se emparejó antes. `advertise: false` salta Bonjour,
    /// para pruebas que se conectan directamente al puerto.
    public func start(advertise: Bool = true) {
        self.advertise = advertise
        guard let pairing, listener == nil else { return }
        guard let listener = try? NWListener(using: SyncTransport.parameters(key: pairing.key)) else { return }
        if advertise {
            var txt = NWTXTRecord()
            txt["id"] = pairing.id
            listener.service = NWListener.Service(name: pairing.name, type: SyncTransport.serviceType, txtRecord: txt)
            listener.serviceRegistrationUpdateHandler = { [weak self] change in
                MainActor.assumeIsolated {
                    guard let self, case .add = change, !self.isAdvertised else { return }
                    self.isAdvertised = true
                    self.onPeersChanged?()
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                // Un listener que falló (cambio de red, puerto perdido) se sustituye.
                guard let self, case .failed = state else { return }
                self.listener?.cancel()
                self.listener = nil
                self.isAdvertised = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.start(advertise: self.advertise) }
            }
        }
        self.listener = listener
        listener.start(queue: .main)
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isAdvertised = false
        for peer in peers.values { peer.channel.close() }
        peers = [:]
        onPeersChanged?()
    }

    private func restart() {
        stop()
        start(advertise: advertise)
    }

    /// Envía el estado actual a cada móvil conectado (después de guardar el plano, o de que
    /// cambiara la cuenta de Smart Life).
    public func broadcast() {
        guard let state = snapshot?() else { return }
        for peer in peers.values where !peer.name.isEmpty { send(state, to: peer) }
    }

    private func send(_ state: SyncState, to peer: Peer) {
        peer.channel.send(state.message(includingPlan: state.revision != peer.revision))
        peer.revision = state.revision
    }

    private func accept(_ connection: NWConnection) {
        let channel = SyncChannel(connection)
        let peer = Peer(channel)
        let key = ObjectIdentifier(channel)
        peers[key] = peer
        channel.onMessage = { [weak self, weak peer] message in
            guard let self, let peer else { return }
            self.handle(message, from: peer)
        }
        channel.onClose = { [weak self] _ in
            guard let self, let gone = self.peers.removeValue(forKey: key) else { return }
            if !gone.name.isEmpty { self.onPeersChanged?() }
        }
        channel.start()
    }

    private func handle(_ message: [String: Any], from peer: Peer) {
        switch message["type"] as? String {
        case "hello":
            let isNew = peer.name.isEmpty
            peer.name = (message["device"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "iPhone"
            peer.revision = message["rev"] as? String ?? ""
            if let state = snapshot?() { send(state, to: peer) }
            if isNew { onPeersChanged?() }
        case "showQR":
            guard !peer.name.isEmpty else { return }
            onShowQR?(message["content"] as? String, peer.name)
        case "catalog":
            guard !peer.name.isEmpty, let devices = message["devices"] as? [[String: Any]] else { return }
            onCatalog?(devices, peer.name)
        case "plan":
            guard !peer.name.isEmpty, let text = message["plan"] as? String else { return }
            let data = Data(text.utf8)
            guard (try? PlanStore.validate(data)) != nil else { return }
            // El móvil ya tiene esta revisión: la difusión que sigue no necesita devolvérsela.
            peer.revision = PlanStore.revision(of: data)
            onPlan?(data, peer.name)
        case "connections":
            guard !peer.name.isEmpty, let shared = message["connections"] as? [String: Any] else { return }
            onConnections?(shared, message["userCode"] as? String ?? "", peer.name)
        default:
            break
        }
    }
}

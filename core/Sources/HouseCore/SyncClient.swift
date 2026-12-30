import Foundation
import Network
import dnssd

/// El lado del iPhone en la sincronización: encuentra el Mac emparejado en la red local, se
/// mantiene conectado mientras la app está abierta y recibe el plano cada vez que cambia.
@MainActor
public final class SyncClient {
    public enum Status: Equatable {
        /// Aún no se ha emparejado ningún Mac.
        case unpaired
        /// Buscando el Mac en esta red.
        case searching
        case connecting
        case connected
        /// Se encontró el Mac, pero no quiso hablar con nosotros; el texto dice por qué.
        case failed(String)
    }

    private let store: SecretStore
    public private(set) var pairing: SyncPairing?
    public private(set) var status: Status = .unpaired
    private var running = false
    private var browser: NWBrowser?
    private var channel: SyncChannel?
    private var retry: DispatchWorkItem?
    /// Lo que el Mac debería estar mostrando para este móvil, y si ya se le ha dicho.
    private var qrContent: String?
    private var qrUnsent = false
    /// Los dispositivos Apple Home de este móvil, esperando enviarse al Mac.
    private var catalog: [[String: Any]]?
    /// Las conexiones de Home Assistant y Hue de este móvil y el User Code de Smart Life,
    /// esperando enviarse al Mac.
    private var connections: (shared: [String: Any], userCode: String)?
    /// Se pone para conectar directamente a un host y puerto en vez de buscar (pruebas).
    var fixedEndpoint: NWEndpoint?

    /// El nombre de este dispositivo tal como lo muestra el Mac.
    public var deviceName = "iPhone"
    /// La revisión del plano que este dispositivo ya tiene, para que el Mac no lo reenvíe.
    public var planRevision: (() -> String?)?
    public var onStatus: (() -> Void)?
    public var onState: ((SyncState) -> Void)?

    public init(store: SecretStore) {
        self.store = store
        pairing = store.read().flatMap { try? JSONDecoder().decode(SyncPairing.self, from: $0) }
        status = pairing == nil ? .unpaired : .searching
        // HOUSE_SYNC_ENDPOINT=host:port salta la búsqueda y conecta ahí (un simulador hablando
        // con un Mac cuyo anuncio Bonjour no está permitido, por ejemplo).
        if let fixed = ProcessInfo.processInfo.environment["HOUSE_SYNC_ENDPOINT"]?.split(separator: ":"), fixed.count == 2,
           let port = NWEndpoint.Port(String(fixed[1])) {
            fixedEndpoint = .hostPort(host: NWEndpoint.Host(String(fixed[0])), port: port)
        }
    }

    public var isPaired: Bool { pairing != nil }
    public var isConnected: Bool { status == .connected }

    public func pair(_ new: SyncPairing) {
        teardown()
        pairing = new
        store.write(try? JSONEncoder().encode(new))
        set(.searching)
        if running { search() }
    }

    public func unpair() {
        qrContent = nil
        qrUnsent = false
        teardown()
        pairing = nil
        store.write(nil)
        set(.unpaired)
    }

    /// Llamar cuando la app pasa a primer plano.
    public func start() {
        guard !running else { return }
        running = true
        if pairing != nil { search() }
    }

    /// Llamar cuando la app pasa a segundo plano.
    public func stop() {
        running = false
        teardown()
        if pairing != nil { set(.searching) }
    }

    /// Pide al Mac su estado actual otra vez.
    public func refresh() {
        guard running, pairing != nil else { return }
        if let channel, status == .connected { hello(on: channel) } else { teardown(); search() }
    }

    /// Pide al Mac que muestre `content` como código QR (nil lo retira). Se usa para el inicio
    /// de sesión de Smart Life, que tiene que escanear la app de Smart Life de este móvil.
    /// Devuelve false cuando el Mac no está conectado ahora mismo; la petición se entrega
    /// entonces en cuanto lo esté. (El código se escanea desde otra app, así que esta está en
    /// segundo plano, y desconectada, casi todo el tiempo que el código está en pantalla.)
    @discardableResult
    public func showQR(_ content: String?) -> Bool {
        qrContent = content
        qrUnsent = true
        return flushQR()
    }

    /// Entrega al Mac los dispositivos Apple Home de este móvil (el Mac no puede ver Apple Home
    /// por sí mismo), ahora o en cuanto esté conectado.
    public func sendCatalog(_ devices: [[String: Any]]) {
        catalog = devices
        flushCatalog()
    }

    /// Entrega al Mac las conexiones de este móvil, ahora o en cuanto esté conectado. El Mac
    /// conserva el lado que cambió una plataforma en último lugar.
    public func sendConnections(_ shared: [String: Any], userCode: String) {
        connections = (shared, userCode)
        flushConnections()
    }

    private func flushConnections() {
        guard let connections, let channel, status == .connected else { return }
        channel.send(["type": "connections", "connections": connections.shared, "userCode": connections.userCode])
        self.connections = nil
    }

    /// Envía al Mac un plano editado en este móvil (el archivo byte a byte, para que ambos
    /// lados calculen la misma revisión). No se encola: false cuando el Mac no está conectado
    /// ahora mismo, y el siguiente estado que envíe decide qué pasa con la edición.
    @discardableResult
    public func sendPlan(_ data: Data) -> Bool {
        guard let channel, status == .connected, let text = String(data: data, encoding: .utf8) else { return false }
        channel.send(["type": "plan", "plan": text])
        return true
    }

    private func flushCatalog() {
        guard let catalog, let channel, status == .connected else { return }
        channel.send(["type": "catalog", "devices": catalog])
        self.catalog = nil
    }

    private func flushQR() -> Bool {
        guard qrUnsent, let channel, status == .connected else { return false }
        var message: [String: Any] = ["type": "showQR"]
        if let qrContent { message["content"] = qrContent }
        channel.send(message)
        qrUnsent = false
        return true
    }

    // MARK: - Conexión

    private func set(_ new: Status) {
        guard new != status else { return }
        status = new
        onStatus?()
    }

    private func teardown() {
        retry?.cancel()
        retry = nil
        browser?.cancel()
        browser = nil
        channel?.onClose = nil
        channel?.close()
        channel = nil
    }

    private func search() {
        guard running, let pairing, channel == nil else { return }
        if let fixedEndpoint {
            connect(to: fixedEndpoint, pairing)
            return
        }
        guard browser == nil else { return }
        if case .failed = status {} else { set(.searching) }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: SyncTransport.serviceType, domain: nil), using: NWParameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                guard let self, self.channel == nil, let pairing = self.pairing else { return }
                let match = results.first { result in
                    if case .bonjour(let txt) = result.metadata, txt["id"] == pairing.id { return true }
                    return false
                }
                if let match { self.connect(to: match.endpoint, pairing) }
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                if case .failed = state { self.scheduleRetry() }
                // Sin permiso para usar la red local: decirlo en vez de buscar para siempre.
                if case .waiting(let error) = state, case .dns(let code) = error, code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) {
                    self.set(.failed("Permite a House Control usar la red local en Ajustes → Privacidad y seguridad → Red local."))
                }
            }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    private func connect(to endpoint: NWEndpoint, _ pairing: SyncPairing) {
        browser?.cancel()
        browser = nil
        set(.connecting)
        let channel = SyncChannel(NWConnection(to: endpoint, using: SyncTransport.parameters(key: pairing.key)))
        self.channel = channel
        channel.onReady = { [weak self, weak channel] in
            guard let self, let channel else { return }
            self.hello(on: channel)
        }
        channel.onMessage = { [weak self] message in
            guard let self, let state = SyncState(message: message) else { return }
            self.set(.connected)
            _ = self.flushQR()
            self.flushCatalog()
            self.flushConnections()
            self.onState?(state)
        }
        channel.onClose = { [weak self] error in
            guard let self else { return }
            self.channel = nil
            // El handshake falla cuando la clave del Mac se restableció desde que este móvil se emparejó.
            if case .some(.tls) = error {
                self.set(.failed("\(pairing.name) no aceptó este emparejamiento. Empareja otra vez en el ordenador: Emparejar móvil… (Emparejar iPhone… en versiones antiguas) en el menú de House Control"))
            } else if self.running {
                self.set(.searching)
            }
            self.scheduleRetry()
        }
        channel.start()
    }

    private func hello(on channel: SyncChannel) {
        channel.send(["type": "hello", "device": deviceName, "rev": planRevision?() ?? ""])
    }

    private func scheduleRetry() {
        guard running, pairing != nil else { return }
        retry?.cancel()
        browser?.cancel()
        browser = nil
        let work = DispatchWorkItem { [weak self] in self?.search() }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }
}

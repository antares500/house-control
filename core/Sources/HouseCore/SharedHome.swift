import Foundation

/// La carpeta que la app comparte con sus widgets (un contenedor App Group): la instantánea
/// de la casa y las acciones que hicieron los widgets y la app aún tiene que ejecutar.
///
/// La app escribe `home.json` desde lo que muestra el panel; un widget aplica su cambio a
/// ese archivo al momento (para poder redibujarse) y encola la acción en `actions.json`. La app
/// toma la cola cuando se le avisa (una notificación Darwin) o la próxima vez que arranca, y
/// ejecuta cada acción a través del panel, que la envía a los dispositivos como haría un toque.
/// Las lecturas y escrituras de ambos archivos ocurren bajo un mismo bloqueo de archivo, para
/// que los procesos nunca vean la mitad del trabajo del otro.
public final class SharedHome: @unchecked Sendable {
    /// La clave de Info.plist que guarda el id del App Group de esta compilación (lleva el
    /// equipo de firma en el Mac, así que se pone al compilar).
    public static let groupKey = "HouseAppGroup"
    /// Publicada por un widget tras encolar una acción, y por la app tras escribir una instantánea nueva.
    public static let actionsPosted = "io.github.0xprobabillity.HouseControl.widget-action"
    public static let snapshotWritten = "io.github.0xprobabillity.HouseControl.snapshot"

    public struct Queued: Codable, Equatable, Sendable {
        public var id: UUID
        public var action: HomeAction
        public var at: Double
        /// Verdadero cuando el widget llegó él mismo a los dispositivos (Home Assistant, Hue y Smart
        /// Life del iPhone): la app entonces solo muestra el resultado en vez de enviarlo otra vez.
        public var delivered: Bool
        /// La casa en la que se hizo («custom», «home»…, más su nombre): una app que muestra otra
        /// casa (una ejecución de prueba, otro plano elegido entretanto) la descarta.
        public var home: String?

        public init(_ action: HomeAction, home: String? = nil, delivered: Bool = false) {
            id = UUID()
            self.action = action
            at = Date().timeIntervalSince1970
            self.delivered = delivered
            self.home = home
        }
    }

    /// Cuánto tiempo sigue mereciendo la pena ejecutar una acción encolada, en segundos.
    public static let patience: TimeInterval = 600

    public let directory: URL
    private var snapshotURL: URL { directory.appendingPathComponent("home.json") }
    private var queueURL: URL { directory.appendingPathComponent("actions.json") }
    private var lockURL: URL { directory.appendingPathComponent(".lock") }

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// El contenedor del App Group de esta compilación, o nil cuando la compilación no tiene
    /// ninguno (o el sistema lo rechaza, como hace con una compilación Mac firmada sin equipo).
    public convenience init?(bundle: Bundle = .main) {
        guard let url = Self.groupContainer(bundle: bundle) else { return nil }
        self.init(directory: url.appendingPathComponent("Widgets", isDirectory: true))
    }

    /// El contenedor App Group en sí, o nil cuando la compilación no tiene ninguno.
    public static func groupContainer(bundle: Bundle = .main) -> URL? {
        guard let group = bundle.object(forInfoDictionaryKey: groupKey) as? String, !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    // MARK: - Instantánea

    public func snapshot() -> HomeSnapshot? {
        locked { readSnapshot() }
    }

    private func readSnapshot() -> HomeSnapshot? {
        guard let data = try? Data(contentsOf: snapshotURL) else { return nil }
        return try? JSONDecoder().decode(HomeSnapshot.self, from: data)
    }

    private func writeSnapshot(_ snapshot: HomeSnapshot) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: snapshotURL, options: .atomic)
    }

    /// Guarda lo que muestra la app. Se salta mientras acciones de widgets esperan a la app: la
    /// instantánea ya tiene su resultado, la vista de la casa en la app todavía no.
    @discardableResult
    public func publish(_ snapshot: HomeSnapshot) -> Bool {
        locked {
            if !readQueue().isEmpty { return false }
            if var current = readSnapshot() {
                current.updated = snapshot.updated
                if current == snapshot { return false } // nada que un widget dibujaría distinto
            }
            writeSnapshot(snapshot)
            return true
        }
    }

    // MARK: - Acciones

    /// Aplica `action` a la instantánea y la encola para la app. Devuelve la instantánea tal
    /// como está ahora, la entrada encolada y lo que cada dispositivo tiene que cambiar; nil cuando
    /// aún no hay instantánea (la app nunca se ejecutó) o la acción no cambia nada.
    public func perform(_ action: HomeAction) -> (snapshot: HomeSnapshot, entry: Queued, changes: [DeviceChange])? {
        locked {
            guard var home = readSnapshot() else { return nil }
            let (resolved, changes) = home.apply(action)
            // Una escena que ya está encendida sigue contando: se aplica otra vez (los dispositivos pueden diferir).
            guard !changes.isEmpty || action.kind == .scene else { return nil }
            writeSnapshot(home)
            let entry = Queued(resolved, home: home.identity)
            var queue = readQueue()
            queue.append(entry)
            writeQueue(queue)
            return (home, entry, changes)
        }
    }

    /// Registra que el widget llegó él mismo a los dispositivos para estas entradas.
    public func markDelivered(_ ids: Set<UUID>) {
        locked {
            var queue = readQueue()
            for i in queue.indices where ids.contains(queue[i].id) { queue[i].delivered = true }
            writeQueue(queue)
        }
    }

    /// Las acciones encoladas, de la más vieja a la más nueva; la cola queda vacía después.
    public func takeActions() -> (actions: [Queued], snapshot: HomeSnapshot?) {
        locked {
            let queue = readQueue()
            if !queue.isEmpty { writeQueue([]) }
            return (queue, readSnapshot())
        }
    }

    public var hasPendingActions: Bool { locked { !readQueue().isEmpty } }

    /// Verdadero cuando la app sacó `id` de la cola.
    public func isTaken(_ id: UUID) -> Bool { locked { !readQueue().contains { $0.id == id } } }

    private func readQueue() -> [Queued] {
        guard let data = try? Data(contentsOf: queueURL) else { return [] }
        // Un toque que la app no pudo ejecutar en unos minutos (no estaba en marcha) se descarta:
        // nadie espera que una lámpara se encienda una hora después de pedirlo.
        let horizon = Date().timeIntervalSince1970 - Self.patience
        // Una que el widget entregó él mismo solo dice a la app qué mostrar: nunca caduca.
        return ((try? JSONDecoder().decode([Queued].self, from: data)) ?? []).filter { $0.delivered || $0.at > horizon }
    }

    private func writeQueue(_ queue: [Queued]) {
        if queue.isEmpty { try? FileManager.default.removeItem(at: queueURL); return }
        guard let data = try? JSONEncoder().encode(queue) else { return }
        try? data.write(to: queueURL, options: .atomic)
    }

    // MARK: - Bloqueo

    private func locked<T>(_ body: () -> T) -> T {
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return body() }
        defer { close(fd) }
        flock(fd, LOCK_EX)
        defer { flock(fd, LOCK_UN) }
        return body()
    }

    // MARK: - Notificaciones Darwin (cruzan procesos, no llevan datos)

    public static func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(name as CFString), nil, nil, true)
    }

    @MainActor private static var observers: [String: () -> Void] = [:]

    /// Llama a `handler` en la cola principal cada vez que se publica `name`, desde cualquier proceso.
    @MainActor
    public static func observe(_ name: String, _ handler: @escaping () -> Void) {
        observers[name] = handler
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, name, _, _ in
            guard let key = name?.rawValue as String? else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { SharedHome.observers[key]?() } }
        }, name as CFString, nil, .deliverImmediately)
    }
}

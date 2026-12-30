import Foundation
import WidgetKit

/// El lado de los widgets en la app: mantiene al día la instantánea compartida con lo que
/// muestra el panel y le entrega lo que los widgets y controles hicieron mientras no miraba.
@MainActor
public final class WidgetBridge {
    public let shared: SharedHome?
    /// Ejecuta las acciones que encolaron los widgets (el panel las envía a los dispositivos) y,
    /// cuando alguna ya la entregó un widget por sí mismo, el estado que mostrar para ellas.
    public var onActions: ((_ run: [[String: Any]], _ adopt: [String: Any]?) -> Void)?
    /// Falso hasta que la página del panel ha arrancado; las acciones esperan a que arranque.
    public var isReady = false {
        didSet { if isReady { takeActions() } else { identity = nil } }
    }
    /// Se le avisa de cada instantánea que publica el panel (de ahí salen las acciones rápidas del iPhone).
    public var onSnapshot: ((HomeSnapshot) -> Void)?
    /// La casa que muestra el panel, de su última instantánea.
    private var identity: String?
    private var reload: DispatchWorkItem?
    private var lastReload = Date.distantPast

    public init(shared: SharedHome? = SharedHome()) {
        self.shared = shared
        guard shared != nil else { return }
        SharedHome.observe(SharedHome.actionsPosted) { [weak self] in self?.takeActions() }
    }

    /// El mensaje `widgets` del panel.
    public func publish(_ message: [String: Any]) {
        guard let object = message["snapshot"],
              let data = try? JSONSerialization.data(withJSONObject: object),
              let snapshot = try? JSONDecoder().decode(HomeSnapshot.self, from: data) else { return }
        onSnapshot?(snapshot)
        let first = identity == nil
        identity = snapshot.identity
        // La cola esperaba saber de qué casa se trata. Cuando guardaba algo, esta instantánea ya
        // está desfasada: el panel publica una nueva en cuanto se pone al día.
        if first, takeActions() { return }
        if shared?.publish(snapshot) == true { scheduleReload() }
    }

    /// Toma la cola (cuando la app pasa a primer plano, o un widget dice que añadió algo).
    /// Verdadero cuando había algo para el panel.
    @discardableResult
    public func takeActions() -> Bool {
        guard isReady, identity != nil, let shared, shared.hasPendingActions else { return false }
        let (all, snapshot) = shared.takeActions()
        // Hecho para otra casa distinta de la que está en pantalla: nunca ejecutarlo aquí.
        let queued = all.filter { $0.home == identity }
        guard !queued.isEmpty else { scheduleReload(); return false }
        let encoder = JSONEncoder()
        let run = queued.filter { !$0.delivered }.compactMap { entry -> [String: Any]? in
            guard let data = try? encoder.encode(entry.action) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }
        let adopt = queued.contains(where: \.delivered) ? snapshot?.panelState : nil
        onActions?(run, adopt)
        return true
    }

    /// Los widgets se redibujan como mucho un par de veces por segundo, por rápido que cambie el panel.
    private func scheduleReload() {
        reload?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.lastReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
            if #available(iOS 18.0, macOS 26.0, *) { ControlCenter.shared.reloadAllControls() }
        }
        reload = work
        let wait = max(0.15, 0.6 - Date().timeIntervalSince(lastReload))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }
}

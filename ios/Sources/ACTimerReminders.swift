import Foundation
@preconcurrency import UserNotifications

/// Los temporizadores de apagado automático del aire acondicionado, hasta donde el iPhone puede mantenerlos.
///
/// El panel ejecuta los temporizadores (web/src/store.js), y solo se ejecuta con la app en primer plano:
/// iOS no da a una app en segundo plano forma de apagar algo a una hora fijada. Así que por
/// cada temporizador en marcha se programa una notificación para el momento en que se agota. Su
/// botón **Apagar** apaga el aire acondicionado desde segundo plano, sin abrir la app;
/// tocar la notificación abre la app, cuyo panel entonces lo apaga al momento. Mientras
/// la app está en primer plano el panel lo hace él mismo y la notificación se queda callada.
@MainActor
final class ACTimerReminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ACTimerReminders()

    nonisolated private static let prefix = "actimer."
    nonisolated private static let category = "acTimer"
    nonisolated private static let switchOff = "switchOff"

    /// Apaga un aire acondicionado desde una notificación: (id del dispositivo, su estado con `on` a false).
    var onSwitchOff: ((String, [String: Any]) async -> Void)?
    private var asked = false

    /// Se llama al arrancar la app, antes de que se pueda responder a ninguna notificación.
    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let action = UNNotificationAction(identifier: Self.switchOff,
                                          title: String(localized: "Switch Off", comment: "Botón de notificación: apaga el aire acondicionado ahora"),
                                          options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [action],
                                                                 intentIdentifiers: [], options: [])])
    }

    /// Los temporizadores en marcha del panel: `[{id, name, end (ms desde 1970), state}]`.
    func update(_ timers: [[String: Any]]) {
        let center = UNUserNotificationCenter.current()
        let now = Date()
        let wanted = timers.compactMap { timer -> UNNotificationRequest? in
            guard let id = timer["id"] as? String, let end = (timer["end"] as? NSNumber)?.doubleValue else { return nil }
            let at = Date(timeIntervalSince1970: end / 1000)
            guard at.timeIntervalSince(now) > 1 else { return nil }
            let content = UNMutableNotificationContent()
            content.title = timer["name"] as? String ?? String(localized: "Air conditioner", comment: "Título de notificación cuando el aire acondicionado no tiene nombre")
            content.body = String(localized: "The timer is up. Tap to switch it off, or touch and hold for Switch Off.",
                                  comment: "Notificación cuando el temporizador de apagado automático de un aire acondicionado se agota mientras la app está cerrada")
            content.sound = .default
            content.categoryIdentifier = Self.category
            content.threadIdentifier = Self.category
            content.userInfo = ["id": id, "state": Self.plist(timer["state"] as? [String: Any] ?? [:])]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: at.timeIntervalSince(now), repeats: false)
            return UNNotificationRequest(identifier: Self.prefix + id, content: content, trigger: trigger)
        }
        center.getPendingNotificationRequests { pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
            Task { @MainActor in
                center.removePendingNotificationRequests(withIdentifiers: stale)
                guard !wanted.isEmpty else { return }
                await self.askOnce()
                for request in wanted { try? await center.add(request) }
            }
        }
    }

    /// El primer temporizador pregunta si la app puede notificar; los siguientes se atienen a esa respuesta.
    private func askOnce() async {
        guard !asked else { return }
        asked = true
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    /// Solo lo que puede guardar el userInfo de una notificación (sin nulos).
    private static func plist(_ state: [String: Any]) -> [String: Any] {
        state.filter { !($0.value is NSNull) && ($0.value is String || $0.value is NSNumber) }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// En primer plano, el panel apaga el aire acondicionado él mismo y lo dice.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let ours = notification.request.identifier.hasPrefix(Self.prefix)
        completionHandler(ours ? [] : [.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let action = response.actionIdentifier
        guard action == Self.switchOff, let id = info["id"] as? String else {
            completionHandler() // basta con abrir la app: el panel lo apaga
            return
        }
        let state = info["state"] as? [String: Any] ?? [:]
        Task { @MainActor in
            // Un arranque en segundo plano puede llegar antes de que la app se haya preparado.
            for _ in 0..<40 where onSwitchOff == nil { try? await Task.sleep(nanoseconds: 50_000_000) }
            await onSwitchOff?(id, state)
            completionHandler()
        }
    }
}

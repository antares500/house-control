import UIKit

/// Los toques que se sienten al usar el panel. La interfaz web los nombra; esto los reproduce.
@MainActor
final class Haptics {
    static let shared = Haptics()

    private let selection = UISelectionFeedbackGenerator()
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .rigid)
    private let notification = UINotificationFeedbackGenerator()
    private var lastTick = Date.distantPast

    func play(_ kind: String) {
        switch kind {
        case "tick":
            // Un deslizador arrastrado deprisa zumbaría en vez de hacer tic.
            guard Date().timeIntervalSince(lastTick) > 0.045 else { return }
            lastTick = Date()
            selection.selectionChanged()
            selection.prepare()
        case "medium": medium.impactOccurred()
        case "heavy": heavy.impactOccurred()
        case "success": notification.notificationOccurred(.success)
        case "error": notification.notificationOccurred(.error)
        default:
            // Igual que el tick: un deslizador no debe zumbar sin parar.
            guard Date().timeIntervalSince(lastTick) > 0.045 else { return }
            lastTick = Date()
            light.impactOccurred()
        }
    }
}

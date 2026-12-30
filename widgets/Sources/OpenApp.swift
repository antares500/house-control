#if os(iOS)
import AppIntents
import Foundation

// Abrir la app desde un control (Centro de control, pantalla de bloqueo, botón de acción) y desde
// Atajos. Este archivo forma parte de la app además de la extensión de widgets: un intent que
// abre la app tiene que ser conocido por ambos, y el sistema lo ejecuta en la app.

/// Dónde se abre la app.
enum AppScreen: String, AppEnum {
    case home, editor, settings

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Screen"
    static let caseDisplayRepresentations: [AppScreen: DisplayRepresentation] = [
        .home: DisplayRepresentation(title: "Home", subtitle: "The home in 3D", image: .init(systemName: "house.fill")),
        .editor: DisplayRepresentation(title: "Floor Plan", subtitle: "The editor", image: .init(systemName: "pencil.and.ruler.fill")),
        .settings: DisplayRepresentation(title: "Settings", subtitle: "Connections, sync, quick actions", image: .init(systemName: "gearshape.fill")),
    ]

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .editor: "pencil.and.ruler.fill"
        case .settings: "gearshape.fill"
        }
    }
}

/// Pasa la pantalla que pide un intent a la app. El intent se ejecuta en el proceso propio de la app
/// (`openAppWhenRun`), así que el modelo de la app lo toma de aquí; uno que llega antes de que el modelo
/// esté listo espera en `pending`.
@MainActor
enum OpenAppRouter {
    static var handler: ((AppScreen) -> Void)? {
        didSet {
            guard let handler, let screen = pending else { return }
            pending = nil
            handler(screen)
        }
    }
    static var pending: AppScreen?

    static func open(_ screen: AppScreen) {
        if let handler { handler(screen) } else { pending = screen }
    }
}

@available(iOS 18.0, *)
struct OpenHouseControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Open House Control"
    static let description = IntentDescription("Opens House Control on the home, the floor plan editor or settings.")
    static let openAppWhenRun = true

    @Parameter(title: "Screen", default: .home) var screen: AppScreen

    init() {}
    init(screen: AppScreen) { self.screen = screen }

    static var parameterSummary: some ParameterSummary { Summary("Open House Control on \(\.$screen)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        OpenAppRouter.open(screen)
        return .result()
    }
}
#endif

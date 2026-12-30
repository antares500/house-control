import SwiftUI

@main
struct HouseControlApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    model.setActive(phase == .active)
                    // Acceso IA solo vive en primer plano: en segundo plano iOS pausa
                    // la app y el enlace dejaría de responder sin decirlo.
                    if phase == .background { model.accesoIA.detenerPorSegundoPlano() }
                }
        }
    }
}

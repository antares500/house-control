import Foundation
import ServiceManagement

/// «Abrir al iniciar sesión»: la app se registra como elemento de inicio de sesión, el que se lista en
/// Ajustes del Sistema → General → Elementos de inicio de sesión, donde también se puede apagar.
@MainActor
enum LoginItem {
    enum State: String { case on, off, needsApproval }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    /// Ejecutada desde la imagen de disco, o desde el sitio temporal desde el que macOS ejecuta una app descargada hasta que se ha
    /// movido (App Translocation): un elemento de inicio apuntaría a una copia que desaparece tras un reinicio.
    static var isTemporaryCopy: Bool {
        let url = Bundle.main.bundleURL
        if url.path.contains("/AppTranslocation/") { return true }
        return (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
    }

    /// En /Applications o ~/Applications, donde una copia debe quedarse.
    private static var isInstalled: Bool {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().path
        return folder == "/Applications" || folder == NSHomeDirectory() + "/Applications"
    }

    /// Dónde estaba la app cuando se registró.
    private static let registeredPathKey = "loginItemPath"

    /// Lo enciende o apaga. Cuando macOS quiere que el usuario lo permita primero, le abre Elementos de inicio de sesión.
    static func set(_ on: Bool) throws {
        let service = SMAppService.mainApp
        if on {
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                return
            }
            // Registrarse otra vez apunta el elemento de inicio a esta copia de la app.
            if service.status == .enabled { try? service.unregister() }
            try service.register()
            UserDefaults.standard.set(Bundle.main.bundlePath, forKey: registeredPathKey)
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }

    /// Al arrancar: cuando la app se ha movido a Aplicaciones desde que se registró, el elemento de inicio
    /// la sigue. Las copias ejecutadas desde cualquier otro sitio (una carpeta de compilación, por ejemplo) lo dejan en paz.
    static func followMove() {
        guard state == .on, isInstalled,
              UserDefaults.standard.string(forKey: registeredPathKey) != Bundle.main.bundlePath else { return }
        try? set(true)
    }
}

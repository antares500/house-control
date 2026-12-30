import Foundation
import WidgetKit
import HouseCore
#if SMART_LIFE
import HouseSmartLife
#endif

/// Lleva a cabo lo que pidió un widget o un control.
///
/// El cambio se aplica primero a la instantánea compartida (para que cada widget pueda redibujarse con él
/// al momento) y se encola para la app. En el Mac la app se ejecuta en la barra de menús: toma
/// la cola al momento y envía el cambio a través del panel, como un clic allí.
/// En el iPhone la app normalmente no se está ejecutando, así que el widget llega a Home Assistant, Hue, Homebridge
/// y Smart Life (donde está integrado) él mismo, con las conexiones que la app guarda en el
/// grupo compartido del llavero; lo que no puede alcanzar desde aquí (Apple Home) espera a que la app se abra.
enum WidgetActions {
    /// Devuelve false cuando la acción no se pudo aplicar (aún sin casa, o nada cambió).
    @discardableResult
    static func run(_ action: HomeAction) async -> Bool {
        guard let shared = SharedHome(), let done = shared.perform(action) else { return false }
        SharedHome.post(SharedHome.actionsPosted)
        #if os(iOS)
        if await deliver(done.changes, home: done.snapshot, shared: shared) {
            shared.markDelivered([done.entry.id])
        }
        #else
        // La app toma la acción en unos milisegundos cuando se ejecuta; su panel entonces
        // publica el estado nuevo. Esperar a eso deja que el widget se redibuje con el resultado real.
        for _ in 0..<25 where !shared.isTaken(done.entry.id) {
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        if shared.isTaken(done.entry.id) { try? await Task.sleep(nanoseconds: 450_000_000) }
        #endif
        reloadEverything()
        return true
    }

    static func reloadEverything() {
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, macOS 26.0, *) { ControlCenter.shared.reloadAllControls() }
    }

    #if os(iOS)
    /// Las plataformas que un widget puede alcanzar sin la app.
    #if SMART_LIFE
    private static let reachable: Set<String> = ["smartlife", "homeassistant", "hue", "homebridge"]
    #else
    private static let reachable: Set<String> = ["homeassistant", "hue", "homebridge"]
    #endif

    /// True cuando cada cambio llegó a su dispositivo (los simulados siempre llegan).
    @MainActor
    private static func deliver(_ changes: [DeviceChange], home: HomeSnapshot, shared: SharedHome) async -> Bool {
        let services = Dictionary(uniqueKeysWithValues: home.lights.map { ($0.id, $0.service) } + home.acs.map { ($0.id, $0.service) })
        let real = changes.filter { services[$0.id] ?? nil != nil }
        guard !real.isEmpty else { return true }
        if real.contains(where: { !reachable.contains((services[$0.id] ?? nil) ?? "") }) { return false }
        let app = appBundleIdentifier
        let directory = shared.directory.appendingPathComponent("Hub", isDirectory: true)
        let group = SharedHome.groupContainer()
        let secret: (String) -> SecretStore = { KeychainSecretStore(service: app, account: $0, lockDirectory: group) }
        #if SMART_LIFE
        let hub = DeviceHub(directory: directory, secret: secret, cloud: SmartLifePlatform.init)
        #else
        let hub = DeviceHub(directory: directory, secret: secret)
        #endif
        hub.setLinks(from: home.linksPlan)
        var ok = true
        for change in real {
            let reply: [String: Any] = await withCheckedContinuation { done in
                hub.command(change.message) { done.resume(returning: $0) }
            }
            if reply["error"] != nil { ok = false }
        }
        return ok
    }

    /// El id de paquete de la app («….HouseControl»): sus elementos del llavero se archivan bajo él.
    private static var appBundleIdentifier: String {
        let own = Bundle.main.bundleIdentifier ?? ""
        return own.components(separatedBy: ".").dropLast().joined(separator: ".")
    }
    #endif
}

import SwiftUI
import UIKit
import HouseCore

/// Una entrada del menú que se abre al mantener pulsado el icono de la app.
struct QuickAction: Identifiable, Hashable {
    enum Group: String, CaseIterable {
        case scenes, home, lights, climate

        /// La cabecera sobre el grupo en Ajustes › Acciones rápidas.
        var title: String {
            switch self {
            case .scenes: String(localized: "Scenes", comment: "Acciones rápidas: cabecera sobre los ambientes")
            case .home: String(localized: "Whole home", comment: "Acciones rápidas: cabecera sobre Encender/apagar todas las luces")
            case .lights: String(localized: "Lights", comment: "Acciones rápidas: cabecera sobre las lámparas")
            case .climate: String(localized: "Air conditioners", comment: "Acciones rápidas: cabecera sobre los aires acondicionados")
            }
        }
    }

    /// «scene:cozy», «lights:off», «lights:on», «light:<id>», «ac:<id>»: guardado, y llevado por el elemento del menú del icono.
    let id: String
    let title: String
    let subtitle: String?
    let symbol: String
    let group: Group

    /// Qué hace; los interruptores siguen siendo interruptores, lo decide el panel cuando la acción se ejecuta.
    static func action(for id: String) -> HomeAction? {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "scene": return .scene(parts[1])
        case "lights": return .allLights(on: parts[1] == "on")
        case "light": return .light(parts[1])
        case "ac": return .acPower(parts[1])
        default: return nil
        }
    }

    /// Todo lo que ofrece la casa, en el orden en que lo lista el editor.
    static func catalog(for home: HomeSnapshot) -> [QuickAction] {
        var out = home.scenes.map {
            QuickAction(id: "scene:\($0.id)", title: $0.name, subtitle: String(localized: "Scene", comment: "Acción rápida en el icono de la app: bajo el nombre de un ambiente"),
                        symbol: $0.symbol, group: .scenes)
        }
        out.append(QuickAction(id: "lights:off", title: String(localized: "All Lights Off", comment: "Acción rápida en el icono de la app"), subtitle: home.name, symbol: "lightbulb.slash", group: .home))
        out.append(QuickAction(id: "lights:on", title: String(localized: "All Lights On", comment: "Acción rápida en el icono de la app"), subtitle: home.name, symbol: "lightbulb.2.fill", group: .home))
        for light in home.lights {
            out.append(QuickAction(id: "light:\(light.id)", title: light.name, subtitle: home.room(light.room)?.name,
                                   symbol: light.symbol, group: .lights))
        }
        for ac in home.acs {
            out.append(QuickAction(id: "ac:\(ac.id)", title: ac.name, subtitle: home.room(ac.room)?.name,
                                   symbol: "air.conditioner.horizontal.fill", group: .climate))
        }
        return out
    }
}

/// Las acciones rápidas del icono de la app: cuáles, en qué orden, para cada casa.
@MainActor
@Observable
final class QuickActions {
    /// iOS muestra cuatro elementos propios de una app.
    static let limit = 4
    static let itemType = "io.github.0xprobabillity.HouseControl.quick"

    private(set) var available: [QuickAction] = []
    /// Los ids en el icono, en orden.
    var chosen: [String] = [] {
        didSet {
            guard chosen != oldValue, let identity else { return }
            UserDefaults.standard.set(chosen, forKey: "quickActions.\(identity)")
            apply()
        }
    }
    @ObservationIgnored private var identity: String?

    func lookup(_ id: String) -> QuickAction? { available.first { $0.id == id } }

    /// Sigue a la casa que muestra el panel: otro plano tiene su propio conjunto.
    func update(home: HomeSnapshot) {
        let catalog = QuickAction.catalog(for: home)
        let changed = catalog != available
        available = catalog
        if identity != home.identity {
            identity = nil // sin guardar mientras se cambia
            let saved = UserDefaults.standard.stringArray(forKey: "quickActions.\(home.identity)")
            chosen = (saved ?? Self.defaults(for: home)).filter { id in catalog.contains { $0.id == id } }
            identity = home.identity
            apply()
        } else if changed {
            apply()
        }
    }

    /// Tres ambientes y «Apagar todas las luces» hasta que la persona elige los suyos.
    private static func defaults(for home: HomeSnapshot) -> [String] {
        let preferred = ["cozy", "movie", "night", "bright"]
        var scenes = preferred.filter { id in home.scenes.contains { $0.id == id } }
        for scene in home.scenes where !scenes.contains(scene.id) { scenes.append(scene.id) }
        return scenes.prefix(3).map { "scene:\($0)" } + ["lights:off"]
    }

    func add(_ id: String) {
        guard chosen.count < Self.limit, !chosen.contains(id) else { return }
        chosen.append(id)
    }

    func remove(_ id: String) { chosen.removeAll { $0 == id } }

    private func apply() {
        UIApplication.shared.shortcutItems = chosen.compactMap(lookup).map {
            UIApplicationShortcutItem(type: Self.itemType, localizedTitle: $0.title, localizedSubtitle: $0.subtitle,
                                      icon: UIApplicationShortcutIcon(systemImageName: $0.symbol),
                                      userInfo: ["id": $0.id as NSString])
        }
    }
}

/// Dónde llega un elemento elegido del menú del icono: al arrancar, o mientras la app se ejecuta.
@MainActor
enum QuickActionCenter {
    static var handler: ((_ id: String, _ title: String) -> Void)? {
        didSet { if handler != nil { flush() } }
    }
    private static var pending: [(String, String)] = []

    static func receive(_ item: UIApplicationShortcutItem) {
        guard item.type == QuickActions.itemType, let id = item.userInfo?["id"] as? String else { return }
        pending.append((id, item.localizedTitle))
        flush()
    }

    private static func flush() {
        guard let handler else { return }
        let items = pending
        pending = []
        for (id, title) in items { handler(id, title) }
    }
}

/// Da a las escenas de SwiftUI un delegado que escucha el menú del icono.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Antes de que termine el arranque, o se perdería la respuesta a la notificación de un temporizador.
        MainActor.assumeIsolated { ACTimerReminders.shared.install() }
        return true
    }

    /// Mientras es true la app se queda vertical (el escaneo LiDAR proyecta sus chinchetas para una pantalla vertical).
    @MainActor static var portraitOnly = false {
        didSet {
            guard portraitOnly != oldValue else { return }
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                if portraitOnly { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
            }
        }
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { Self.portraitOnly ? .portrait : .all }
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { MainActor.assumeIsolated { QuickActionCenter.receive(item) } }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated { QuickActionCenter.receive(shortcutItem) }
        completionHandler(true)
    }
}

// MARK: - Editor

/// Ajustes → Acciones rápidas: qué ofrece el menú del icono, en qué orden.
struct QuickActionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let quick = model.quickActions
        List {
            Section {
                IconPreview(items: quick.chosen.compactMap(quick.lookup))
                    .listRowInsets(EdgeInsets(top: 8, leading: 18,
                                              bottom: 8, trailing: 18))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if quick.chosen.isEmpty {
                    Text("Nothing yet: add up to four below.")
                        .font(.system(size: 14.5)).foregroundStyle(Theme.muted)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fondoTarjeta()
                        .listRowInsets(EdgeInsets(top: 4, leading: 18,
                                                  bottom: 4, trailing: 18))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                ForEach(quick.chosen, id: \.self) { id in
                    if let action = quick.lookup(id) {
                        row(action, chosen: true)
                    }
                }
                .onMove { quick.chosen.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { quick.chosen.remove(atOffsets: $0) }
            } header: {
                header(String(localized: "On the icon · \(quick.chosen.count) of \(QuickActions.limit)", comment: "Acciones rápidas: cabecera sobre las elegidas, p. ej. «En el icono · 3 de 4»"))
            } footer: {
                Text("Press and hold House Control on the Home Screen. Drag to reorder, swipe to remove.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 4)
            }
            ForEach(QuickAction.Group.allCases, id: \.self) { group in
                let items = quick.available.filter { $0.group == group && !quick.chosen.contains($0.id) }
                if !items.isEmpty {
                    Section {
                        ForEach(items) { row($0, chosen: false) }
                    } header: {
                        header(group.title)
                    }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Quick Actions")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.snappy, value: quick.chosen)
    }

    private func header(_ text: String) -> some View {
        SectionTitle(verbatim: text)
            .listRowInsets(EdgeInsets(top: 14, leading: 18,
                                      bottom: 2, trailing: 18))
    }

    private func row(_ action: QuickAction, chosen: Bool) -> some View {
        let quick = model.quickActions
        let full = quick.chosen.count >= QuickActions.limit
        return HStack(spacing: 12) {
            IconBadge(symbol: action.symbol, tint: chosen ? Theme.warm : Theme.accent, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(action.title).font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Theme.text).lineLimit(1)
                if let subtitle = action.subtitle {
                    Text(subtitle).font(.system(size: 13))
                        .foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !chosen {
                Button { quick.add(action.id) } label: {
                    Image(systemName: "plus.circle.fill").font(.system(size: 24))
                        .foregroundStyle(full ? Theme.faint : Theme.green)
                }
                .buttonStyle(.plain)
                .disabled(full)
                .accessibilityLabel("Add \(action.title)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .fondoTarjeta(radio: Theme.radiusControl)
        .listRowInsets(EdgeInsets(top: 4, leading: 18,
                                  bottom: 4, trailing: 18))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .deleteDisabled(!chosen)
        .moveDisabled(!chosen)
    }
}

/// El menú del icono como se verá, encima de la lista.
private struct IconPreview: View {
    let items: [QuickAction]

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image("AppIconPreview")
                .resizable()
                .frame(width: 62, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                            if let subtitle = item.subtitle {
                                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted)
                            }
                        }
                        Spacer()
                        Image(systemName: item.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                }
                if items.isEmpty {
                    Text("No quick actions").font(.system(size: 14)).foregroundStyle(Theme.faint).frame(height: 46)
                }
            }
            .background(Theme.surface,
                        in: RoundedRectangle(cornerRadius: Theme.radiusControl,
                                             style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusControl,
                                      style: .continuous)
                .strokeBorder(Theme.line))
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview: \(items.map(\.title).joined(separator: ", "))")
    }
}

import AppKit
import SwiftUI
import HouseCore
import HouseProviders
import HouseProvidersBridge

/// Lo que muestra la ventana de Ajustes. El delegado de la aplicación lo rellena cuando la ventana aparece
/// o cambia algo de lo que muestra, y lleva a cabo lo que pide.
@MainActor
final class SettingsModel: ObservableObject {
    struct Plan: Identifiable, Hashable {
        let id: String
        let name: String
    }

    struct Connection: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let tint: Color
        let detail: String
        let connected: Bool
        /// Con sesión iniciada, pero la plataforma ya no la acepta (Smart Life): hace falta entrar de nuevo.
        var expired = false
    }

    @Published var openAtLogin: LoginItem.State = .off
    @Published var islandShown = false
    @Published var plans: [Plan] = []
    @Published var activePlan = "home"
    @Published var connections: [Connection] = []
    @Published var phones: [String] = []
    @Published var aiLive = false
    /// Proveedores directos: su hoja nativa se abre desde Conexiones.
    var gestorProveedores: GestorProveedoresDirectos?
    @Published var marcaEnHoja: ProviderID?
    @Published var mostrarCasasProveedores = false
    @Published var mostrarSaludConexiones = false
    var alCambiarProveedores: () -> Void = {}

    var setOpenAtLogin: (Bool) -> Void = { _ in }
    var setIsland: (Bool) -> Void = { _ in }
    var selectPlan: (String) -> Void = { _ in }
    var editHome: () -> Void = {}
    var loadPlan: () -> Void = {}
    var revealPlan: () -> Void = {}
    var openConnection: (String) -> Void = { _ in }
    var pairPhone: () -> Void = {}
    var openAgent: () -> Void = {}
    var stopAgent: () -> Void = {}
    var revealLog: () -> Void = {}
    /// «Eliminar todo»: devuelve la app a como recién instalada.
    var eliminarTodo: () -> Void = {}
    /// Aplica el contorno catastral al plano sin pisar lo dibujado.
    var aplicarContorno: (Catastro.CasaCompleta) -> Bool = { _ in false }
    @Published var mostrarCasaCompleta = false
}

/// House Control → Ajustes… (⌘,): las opciones de la aplicación en una ventana, como en toda aplicación de Mac.
/// El menú del engranaje del panel y el menú con clic derecho del icono también llevan aquí.
@MainActor
final class SettingsWindowController: NSWindowController {
    let model = SettingsModel()
    var onShow: (() -> Void)?

    init() {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        // El nombre en inglés es el id del panel (show(pane:), HOUSE_OPEN_SETTINGS); la pestaña lo muestra traducido.
        let panes: [(String, String, String, AnyView)] = [
            ("General", cadena("General", comment: "Panel de ajustes"), "gearshape", AnyView(GeneralPane())),
            ("Home", cadena("Home", comment: "Panel de ajustes: el plano"), "house", AnyView(HomePane())),
            ("Connections", cadena("Connections", comment: "Panel de ajustes"), "point.3.connected.trianglepath.dotted", AnyView(ConnectionsPane())),
            ("Phone", cadena("Phone", comment: "Panel de ajustes: enlazar un teléfono"), "iphone", AnyView(PhonePane())),
            ("AI Access", cadena("AI Access"), "sparkles", AnyView(AgentPane())),
            ("About", cadena("About", comment: "Panel de ajustes: versión y enlaces"), "info.circle", AnyView(AboutPane())),
        ]
        for (id, title, symbol, view) in panes {
            let host = NSHostingController(rootView: view.environmentObject(model).environment(\.locale, .cadenas))
            host.sizingOptions = .preferredContentSize
            host.title = title // el controlador de pestañas nombra la ventana como el panel al mostrarlo
            let item = NSTabViewItem(viewController: host)
            item.identifier = id
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("HouseControlSettings")
        super.init(window: window)
    }

    /// La ventana como PNG, dibujada sin pantalla (HOUSE_SNAPSHOT_DIR).
    func snapshot(to url: URL) {
        guard let view = window?.contentView?.superview ?? window?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(pane: String? = nil) {
        onShow?()
        if let pane, let tabs = window?.contentViewController as? NSTabViewController,
           let index = tabs.tabViewItems.firstIndex(where: { $0.identifier as? String == pane || $0.label == pane }) {
            tabs.selectedTabViewItemIndex = index
        }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Paneles

/// Un panel: formulario agrupado de ancho fijo y el alto de su contenido.
private struct Pane<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 500)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            Section {
                Toggle(cadena("Open at Login"), isOn: Binding(get: { model.openAtLogin == .on }, set: model.setOpenAtLogin))
                if model.openAtLogin == .needsApproval {
                    LabeledContent {
                        Button(cadena("Open Login Items…")) { model.setOpenAtLogin(true) }
                    } label: {
                        Text(cadena("Waiting for your OK in System Settings → General → Login Items."))
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Footnote("House Control starts with your Mac and waits in the menu bar.")
            }
            Section {
                Toggle(cadena("Show the Island"), isOn: Binding(get: { model.islandShown }, set: model.setIsland))
            } footer: {
                Footnote("Lamps on, the AC and scenes at a glance, in the middle of the menu bar. Click it to open it up.")
            }
            Section {
                Tip(symbol: "cursorarrow.click", text: "Click the house in the menu bar for the panel.")
                Tip(symbol: "contextualmenu.and.cursorarrow", text: "Right-click it for the menu: editor, phone pairing, AI Access.")
                Tip(symbol: "command", text: "⌘, opens these settings from any House Control window.")
            } header: {
                Text(cadena("Getting around"))
            }
        }
    }
}

private struct HomePane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            Section {
                Picker(cadena("Floor plan"), selection: Binding(get: { model.activePlan }, set: model.selectPlan)) {
                    ForEach(model.plans) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.radioGroup)
            } footer: {
                Footnote("Draw your own home in the editor, or load a plan file. The demos are simulated: nothing real switches.")
            }
            Section {
                ActionRow(symbol: "pencil.and.ruler", title: "Edit Home…", detail: "Rooms, lamps, ACs, furniture and scenes", action: model.editHome)
                ActionRow(symbol: "map", title: "Casa completa…", detail: "Parcela y edificio del Catastro, con calles y árboles") { model.mostrarCasaCompleta = true }
                ActionRow(symbol: "square.and.arrow.down", title: "Load Floor Plan…", detail: "A plan file from another Mac or a backup", action: model.loadPlan)
                ActionRow(symbol: "folder", title: "Reveal Plan File", detail: "The plan as JSON, in the Finder", action: model.revealPlan)
            }
        }
        .sheet(isPresented: $model.mostrarCasaCompleta) {
            CasaCompletaMac(aplicar: model.aplicarContorno)
        }
    }
}

private struct ConnectionsPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            Section("Marcas de domótica") {
                ForEach(model.connections.filter {
                    $0.id != "casas-proveedores"
                }) { connection in
                    LabeledContent {
                        Button(connection.expired ? cadena("Reconnect…") : connection.connected ? cadena("Manage…") : cadena("Connect…")) { model.openConnection(connection.id) }
                    } label: {
                        HStack(spacing: 10) {
                            Badge(symbol: connection.symbol, tint: connection.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(connection.name)
                                HStack(spacing: 5) {
                                    Circle().fill(connection.expired ? Color.orange : connection.connected ? Color.green : Color.secondary.opacity(0.5))
                                        .frame(width: 6, height: 6)
                                    Text(connection.detail).foregroundStyle(connection.expired ? Color.orange : .secondary).font(.callout)
                                }
                            }
                        }
                    }
                }
            } footer: {
                Footnote("Connections are set up in the editor, where you also link each lamp, AC and robot vacuum to its real device. Home Assistant, Hue, Homebridge and Roborock are shared with a paired phone.")
            }
            // No son marcas: tu organización y la gestión de la app,
            // en grupos propios.
            Section("Tus casas y dispositivos") {
                ForEach(model.connections.filter {
                    $0.id == "casas-proveedores"
                }) { connection in
                    LabeledContent {
                        Button("Abrir…") {
                            model.openConnection(connection.id)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Badge(symbol: connection.symbol,
                                  tint: connection.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(connection.name)
                                Text("Enlaza casas de tus cuentas a tu "
                                    + "plano y asigna habitaciones")
                                    .foregroundStyle(.secondary)
                                    .font(.callout)
                            }
                        }
                    }
                }
            }
            Section("Gestión de la app") {
                if model.gestorProveedores != nil {
                    Button {
                        model.mostrarSaludConexiones = true
                    } label: {
                        Label("Salud de conexiones…",
                              systemImage: "heart.text.square.fill")
                    }
                }
            } footer: {
                Footnote("Estado por marca, última sincronización y un diagnóstico saneado para copiar y pegar en soporte, sin credenciales ni identificadores.")
            }
        }
        .sheet(isPresented: Binding(
            get: { model.marcaEnHoja != nil },
            set: { if !$0 { model.marcaEnHoja = nil } })
        ) {
            if let marca = model.marcaEnHoja,
               let gestor = model.gestorProveedores {
                VistaMarcaProveedoraMac(
                    marca: marca, gestor: gestor,
                    alCambiar: model.alCambiarProveedores)
            }
        }
        .sheet(isPresented: $model.mostrarCasasProveedores) {
            if let gestor = model.gestorProveedores {
                VistaCasasProveedoresMac(
                    gestor: gestor, alCambiar: model.alCambiarProveedores)
            }
        }
        .sheet(isPresented: $model.mostrarSaludConexiones) {
            if let gestor = model.gestorProveedores {
                VistaSaludConexionesMac(gestor: gestor)
            }
        }
    }
}

private struct PhonePane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            Section {
                if model.phones.isEmpty {
                    Label(cadena("No phone is connected right now"), systemImage: "iphone.slash").foregroundStyle(.secondary)
                } else {
                    ForEach(model.phones, id: \.self) { phone in
                        Label { Text(phone) } icon: { Image(systemName: "iphone").foregroundStyle(.green) }
                    }
                }
                ActionRow(symbol: "qrcode", title: "Pair Phone…", detail: "Show the code to scan with House Control on an Android phone or iPhone", action: model.pairPhone)
            } footer: {
                Footnote("Paired, the phone gets this floor plan and its connections and keeps them in step with the Mac, whichever one you edit. A phone stays connected while its app is open.")
            }
        }
    }
}

private struct AgentPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            Section {
                LabeledContent {
                    if model.aiLive { Button(cadena("Stop"), role: .destructive, action: model.stopAgent) }
                } label: {
                    HStack(spacing: 10) {
                        Badge(symbol: "sparkles", tint: .purple)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cadena("AI Access"))
                            Text(model.aiLive ? cadena("Live: an assistant can run your home") : cadena("Off", comment: "Acceso IA está apagado"))
                                .foregroundStyle(model.aiLive ? .green : .secondary).font(.callout)
                        }
                    }
                }
                ActionRow(symbol: "link", title: "Open AI Access…", detail: "The link and what an assistant may do", action: model.openAgent)
            } footer: {
                Footnote("A private link that lets an AI assistant such as Claude or ChatGPT see and switch your home, with the limits you choose. It ends when you stop it or quit House Control.")
            }
        }
    }
}

private struct AboutPane: View {
    @EnvironmentObject var model: SettingsModel
    @State private var confirmDeleteAll = false
    @State private var confirmDeleteAllAgain = false
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    private let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""

    var body: some View {
        Pane {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "House Control").font(.title3.weight(.semibold))
                        Text(version.isEmpty ? cadena("Development build")
                             : cadena("Version \(build.isEmpty || build == version ? version : "\(version) (\(build))")"))
                            .foregroundStyle(.secondary)
                        Text(cadena("Your home as a live 3D model, in the menu bar.")).foregroundStyle(.secondary).font(.callout)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                LinkRow(symbol: "globe", title: "Website", url: About.website)
                LinkRow(symbol: "questionmark.circle", title: "Support", url: About.support)
                LinkRow(symbol: "hand.raised", title: "Privacy Policy", url: About.privacy)
            }
            Section {
                ActionRow(symbol: "doc.text.magnifyingglass", title: "Reveal Device Log", detail: "What was sent to your devices, for a bug report", action: model.revealLog)
            }
            Section {
                Button(role: .destructive) { confirmDeleteAll = true } label: {
                    Label(cadena("Delete everything"), systemImage: "trash")
                        .foregroundStyle(.red)
                }
            } footer: {
                Footnote("Deletes your homes and floor plans, linked devices, brand sessions and credentials, paired phones and every setting on this Mac, back to a brand-new app. Your brand accounts and their official apps are not touched.")
            }
        }
        .alert(cadena("Delete everything?"), isPresented: $confirmDeleteAll) {
            Button(cadena("Cancel"), role: .cancel) {}
            Button(cadena("Continue"), role: .destructive) { confirmDeleteAllAgain = true }
        } message: {
            Text(cadena("Your homes, floor plans, linked devices, brand sessions and credentials, paired phones and every setting will be deleted from this Mac. This cannot be undone."))
        }
        .alert(cadena("Really delete everything?"), isPresented: $confirmDeleteAllAgain) {
            Button(cadena("Cancel"), role: .cancel) {}
            Button(cadena("Delete everything"), role: .destructive) { model.eliminarTodo() }
        } message: {
            Text(cadena("The app will go back to how it was when first installed. Your brand accounts and their official apps stay as they are."))
        }
    }
}

// MARK: - Piezas

private struct Footnote: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text, bundle: .cadenas).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct Badge: View {
    let symbol: String
    let tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

private struct Tip: View {
    let symbol: String
    let text: LocalizedStringKey

    var body: some View {
        Label { Text(text, bundle: .cadenas) } icon: { Image(systemName: symbol).foregroundStyle(.secondary) }
    }
}

/// Una fila que hace algo: un título, para qué sirve, y toda la fila es el botón.
private struct ActionRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title, bundle: .cadenas)
                    Text(detail, bundle: .cadenas).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct LinkRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(.secondary)
                Text(title, bundle: .cadenas).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

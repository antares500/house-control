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

/// Sistema visual del Mac, el mismo que en el iPhone: fondo tinta sólido,
/// tarjetas de superficie neutra con radio continuo, texto semibold y el
/// color solo en el icono o en la acción principal. Ninguna fila lleva
/// chevron: lo que se puede pulsar se reconoce por el realce al pasar el
/// ratón y, cuando hace falta, por un botón con su verbo.
enum AspectoMac {
    static let tinta = Color(red: 0.043, green: 0.047, blue: 0.059)
    static let superficie = Color.white.opacity(0.055)
    static let superficieAlta = Color.white.opacity(0.10)
    static let borde = Color.white.opacity(0.09)
    static let texto = Color.white
    static let textoSecundario = Color.white.opacity(0.62)
    static let textoTerciario = Color.white.opacity(0.40)
    /// Acción principal.
    static let coral = Color(red: 1.0, green: 0.42, blue: 0.37)
    /// Bien / en línea.
    static let menta = Color(red: 0.35, green: 0.90, blue: 0.68)
    /// Avisos y pasos pendientes.
    static let ambar = Color(red: 1.0, green: 0.72, blue: 0.30)
    /// Solo eliminar o desconectar.
    static let rojo = Color(red: 1.0, green: 0.36, blue: 0.34)
    static let radioTarjeta: CGFloat = 16
    static let radioControl: CGFloat = 10
}

extension View {
    /// Fondo tinta sólido con los controles nativos en su variante oscura
    /// y el coral reservado a la acción principal.
    func fondoTintaMac() -> some View {
        background(AspectoMac.tinta)
            .environment(\.colorScheme, .dark)
            .tint(AspectoMac.coral)
            .foregroundStyle(AspectoMac.texto)
    }
}

/// Tarjeta neutra: agrupa filas sin convertirlas en una lista genérica.
struct TarjetaMac<Contenido: View>: View {
    var relleno: CGFloat = 16
    @ViewBuilder var contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { contenido }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(relleno)
            .background(AspectoMac.superficie,
                        in: RoundedRectangle(cornerRadius: AspectoMac.radioTarjeta,
                                             style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: AspectoMac.radioTarjeta,
                                      style: .continuous)
                .strokeBorder(AspectoMac.borde, lineWidth: 1))
    }
}

/// Título de sección: pequeño, semibold y en mayúsculas, sin adornos.
struct TituloSeccionMac: View {
    let texto: String
    init(_ texto: String) { self.texto = texto }

    var body: some View {
        Text(verbatim: texto.uppercased())
            .font(.caption.weight(.semibold))
            .kerning(0.8)
            .foregroundStyle(AspectoMac.textoTerciario)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SeparadorMac: View {
    var body: some View {
        Rectangle().fill(AspectoMac.borde).frame(height: 1)
    }
}

/// Icono sobre superficie neutra: el color vive solo en el símbolo.
struct IconoMac: View {
    let simbolo: String
    var tinte: Color = AspectoMac.coral
    var lado: CGFloat = 32

    var body: some View {
        Image(systemName: simbolo)
            .font(.system(size: lado * 0.44, weight: .semibold))
            .foregroundStyle(tinte)
            .frame(width: lado, height: lado)
            .background(AspectoMac.superficieAlta,
                        in: RoundedRectangle(cornerRadius: lado * 0.30,
                                             style: .continuous))
    }
}

/// Un panel: tarjetas sobre tinta, con el mismo tamaño en todas las
/// pestañas para que la ventana no salte al cambiar de sección.
private struct Pane<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) { content }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 540, height: 600)
        .fondoTintaMac()
    }
}

/// Sección con su título y, si lo hay, la nota al pie fuera de la tarjeta.
private struct SeccionMac<Contenido: View>: View {
    var titulo: String?
    var nota: LocalizedStringKey?
    @ViewBuilder var contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let titulo { TituloSeccionMac(titulo) }
            TarjetaMac { contenido }
            if let nota { Footnote(nota).padding(.horizontal, 4) }
        }
    }
}

private struct GeneralPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            SeccionMac(nota: "House Control starts with your Mac and waits in the menu bar.") {
                FilaInterruptorMac(titulo: cadena("Open at Login"),
                                  encendido: Binding(get: { model.openAtLogin == .on },
                                                     set: model.setOpenAtLogin))
                if model.openAtLogin == .needsApproval {
                    SeparadorMac()
                    HStack(spacing: 12) {
                        Text(cadena("Waiting for your OK in System Settings → General → Login Items."))
                            .font(.callout)
                            .foregroundStyle(AspectoMac.ambar)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(cadena("Open Login Items…")) { model.setOpenAtLogin(true) }
                            .buttonStyle(.bordered)
                    }
                }
            }
            SeccionMac(nota: "Lamps on, the AC and scenes at a glance, in the middle of the menu bar. Click it to open it up.") {
                FilaInterruptorMac(titulo: cadena("Show the Island"),
                                  encendido: Binding(get: { model.islandShown },
                                                     set: model.setIsland))
            }
            SeccionMac(titulo: cadena("Getting around")) {
                Tip(symbol: "cursorarrow.click", text: "Click the house in the menu bar for the panel.")
                SeparadorMac()
                Tip(symbol: "contextualmenu.and.cursorarrow", text: "Right-click it for the menu: editor, phone pairing, AI Access.")
                SeparadorMac()
                Tip(symbol: "command", text: "⌘, opens these settings from any House Control window.")
            }
        }
    }
}

private struct HomePane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            SeccionMac(titulo: cadena("Floor plan"),
                       nota: "Draw your own home in the editor, or load a plan file. The demos are simulated: nothing real switches.") {
                Picker(cadena("Floor plan"), selection: Binding(get: { model.activePlan }, set: model.selectPlan)) {
                    ForEach(model.plans) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }
            SeccionMac {
                ActionRow(symbol: "pencil.and.ruler", title: "Edit Home…", detail: "Rooms, lamps, ACs, furniture and scenes", action: model.editHome)
                SeparadorMac()
                ActionRow(symbol: "map", title: "Casa completa…", detail: "Parcela y edificio del Catastro, con calles y árboles") { model.mostrarCasaCompleta = true }
                SeparadorMac()
                ActionRow(symbol: "square.and.arrow.down", title: "Load Floor Plan…", detail: "A plan file from another Mac or a backup", action: model.loadPlan)
                SeparadorMac()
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
            SeccionMac(titulo: "Marcas de domótica",
                       nota: "Connections are set up in the editor, where you also link each lamp, AC and robot vacuum to its real device. Home Assistant, Hue, Homebridge and Roborock are shared with a paired phone.") {
                let marcas = model.connections.filter { $0.id != "casas-proveedores" }
                ForEach(Array(marcas.enumerated()), id: \.element.id) { indice, connection in
                    if indice > 0 { SeparadorMac() }
                    FilaConexionMac(connection: connection) {
                        model.openConnection(connection.id)
                    }
                }
            }
            // No son marcas: tu organización y la gestión de la app,
            // en grupos propios.
            SeccionMac(titulo: "Tus casas y dispositivos") {
                ForEach(model.connections.filter { $0.id == "casas-proveedores" }) { connection in
                    FilaConexionMac(connection: connection,
                                    detalle: "Enlaza casas de tus cuentas a tu plano y asigna habitaciones",
                                    verbo: "Abrir…") {
                        model.openConnection(connection.id)
                    }
                }
            }
            if model.gestorProveedores != nil {
                SeccionMac(titulo: "Gestión de la app",
                           nota: "Estado por marca, última sincronización y un diagnóstico saneado para copiar y pegar en soporte, sin credenciales ni identificadores.") {
                    ActionRow(symbol: "heart.text.square.fill", title: "Salud de conexiones…",
                              detail: "Estado por marca y diagnóstico para soporte") {
                        model.mostrarSaludConexiones = true
                    }
                }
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

/// Una marca: icono con su color, estado con su punto y un botón con el
/// verbo que toca. Sin chevron: el botón ya dice que se pulsa.
private struct FilaConexionMac: View {
    let connection: SettingsModel.Connection
    var detalle: String?
    var verbo: String?
    let accion: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconoMac(simbolo: connection.symbol, tinte: connection.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: connection.name).fontWeight(.semibold)
                HStack(spacing: 6) {
                    Circle()
                        .fill(connection.expired ? AspectoMac.ambar
                              : connection.connected ? AspectoMac.menta
                              : AspectoMac.textoTerciario)
                        .frame(width: 6, height: 6)
                    Text(verbatim: detalle ?? connection.detail)
                        .font(.callout)
                        .foregroundStyle(connection.expired ? AspectoMac.ambar
                                         : AspectoMac.textoSecundario)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Button(verbo ?? (connection.expired ? cadena("Reconnect…")
                             : connection.connected ? cadena("Manage…")
                             : cadena("Connect…")), action: accion)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fontWeight(.semibold)
        }
        .padding(.vertical, 2)
    }
}

private struct PhonePane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            SeccionMac(nota: "Paired, the phone gets this floor plan and its connections and keeps them in step with the Mac, whichever one you edit. A phone stays connected while its app is open.") {
                if model.phones.isEmpty {
                    HStack(spacing: 12) {
                        IconoMac(simbolo: "iphone.slash", tinte: AspectoMac.textoTerciario)
                        Text(cadena("No phone is connected right now"))
                            .fontWeight(.semibold)
                            .foregroundStyle(AspectoMac.textoSecundario)
                        Spacer(minLength: 8)
                    }
                } else {
                    ForEach(Array(model.phones.enumerated()), id: \.offset) { indice, phone in
                        if indice > 0 { SeparadorMac() }
                        HStack(spacing: 12) {
                            IconoMac(simbolo: "iphone", tinte: AspectoMac.menta)
                            Text(verbatim: phone).fontWeight(.semibold)
                            Spacer(minLength: 8)
                            Circle().fill(AspectoMac.menta).frame(width: 6, height: 6)
                        }
                    }
                }
                SeparadorMac()
                ActionRow(symbol: "qrcode", title: "Pair Phone…", detail: "Show the code to scan with House Control on an Android phone or iPhone", action: model.pairPhone)
            }
        }
    }
}

private struct AgentPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        Pane {
            SeccionMac(nota: "A private link that lets an AI assistant such as Claude or ChatGPT see and switch your home, with the limits you choose. It ends when you stop it or quit House Control.") {
                HStack(spacing: 12) {
                    IconoMac(simbolo: "sparkles",
                             tinte: model.aiLive ? AspectoMac.menta : AspectoMac.textoTerciario)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cadena("AI Access")).fontWeight(.semibold)
                        HStack(spacing: 6) {
                            Circle().fill(model.aiLive ? AspectoMac.menta : AspectoMac.textoTerciario)
                                .frame(width: 6, height: 6)
                            Text(model.aiLive ? cadena("Live: an assistant can run your home")
                                 : cadena("Off", comment: "Acceso IA está apagado"))
                                .font(.callout)
                                .foregroundStyle(model.aiLive ? AspectoMac.menta
                                                 : AspectoMac.textoSecundario)
                        }
                    }
                    Spacer(minLength: 8)
                    if model.aiLive {
                        Button(cadena("Stop"), role: .destructive, action: model.stopAgent)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fontWeight(.semibold)
                    }
                }
                SeparadorMac()
                ActionRow(symbol: "link", title: "Open AI Access…", detail: "The link and what an assistant may do", action: model.openAgent)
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
            SeccionMac {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "House Control").font(.title3.weight(.semibold))
                        Text(version.isEmpty ? cadena("Development build")
                             : cadena("Version \(build.isEmpty || build == version ? version : "\(version) (\(build))")"))
                            .fontWeight(.semibold)
                            .foregroundStyle(AspectoMac.textoSecundario)
                        Text(cadena("Your home as a live 3D model, in the menu bar."))
                            .font(.callout)
                            .foregroundStyle(AspectoMac.textoSecundario)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                }
            }
            SeccionMac {
                LinkRow(symbol: "globe", title: "Website", url: About.website)
                SeparadorMac()
                LinkRow(symbol: "questionmark.circle", title: "Support", url: About.support)
                SeparadorMac()
                LinkRow(symbol: "hand.raised", title: "Privacy Policy", url: About.privacy)
            }
            SeccionMac {
                ActionRow(symbol: "doc.text.magnifyingglass", title: "Reveal Device Log", detail: "What was sent to your devices, for a bug report", action: model.revealLog)
            }
            SeccionMac(nota: "Deletes your homes and floor plans, linked devices, brand sessions and credentials, paired phones and every setting on this Mac, back to a brand-new app. Your brand accounts and their official apps are not touched.") {
                Button(role: .destructive) { confirmDeleteAll = true } label: {
                    HStack(spacing: 12) {
                        IconoMac(simbolo: "trash", tinte: AspectoMac.rojo)
                        Text(cadena("Delete everything"))
                            .fontWeight(.semibold)
                            .foregroundStyle(AspectoMac.rojo)
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
        Text(text, bundle: .cadenas)
            .font(.callout)
            .foregroundStyle(AspectoMac.textoSecundario)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct Tip: View {
    let symbol: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 12) {
            IconoMac(simbolo: symbol, tinte: AspectoMac.textoSecundario)
            Text(text, bundle: .cadenas)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
        }
    }
}

/// Interruptor con su título semibold a la izquierda, como en el iPhone.
struct FilaInterruptorMac: View {
    let titulo: String
    @Binding var encendido: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: titulo).fontWeight(.semibold)
            Spacer(minLength: 8)
            Toggle("", isOn: $encendido)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

/// Una fila que hace algo: icono, título semibold y para qué sirve. Toda
/// la fila es el botón y se realza al pasar el ratón; sin chevron.
private struct ActionRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let action: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconoMac(simbolo: symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title, bundle: .cadenas).fontWeight(.semibold)
                    Text(detail, bundle: .cadenas)
                        .font(.callout)
                        .foregroundStyle(AspectoMac.textoSecundario)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(encima ? AspectoMac.superficieAlta : Color.clear,
                        in: RoundedRectangle(cornerRadius: AspectoMac.radioControl,
                                             style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
    }
}

private struct LinkRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let url: URL
    @State private var encima = false

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                IconoMac(simbolo: symbol, tinte: AspectoMac.textoSecundario)
                Text(title, bundle: .cadenas).fontWeight(.semibold)
                Spacer(minLength: 8)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(encima ? AspectoMac.superficieAlta : Color.clear,
                        in: RoundedRectangle(cornerRadius: AspectoMac.radioControl,
                                             style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
    }
}

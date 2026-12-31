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
    /// Eliminar la casa propia, tras confirmación en la vista.
    var eliminarCasa: () -> Void = {}
    @Published var tieneCasaPropia = false
    @Published var nombreCasaPropia = ""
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

/// Sistema visual del Mac: el de la app original (web/src/style.css).
/// Cristal azul oscuro sobre fondo #0a0e1a, superficies suaves de cristal
/// sin bordes duros, acento azul #3d8bff y el cálido #ffb46b solo para
/// avisos. Nada de tinta ni coral ajenos. Ninguna fila lleva chevron: lo
/// que se puede pulsar se reconoce por el realce al pasar el ratón y por
/// una única acción tranquila por zona.
enum AspectoMac {
    /// --bg de la web.
    static let fondo = Color(red: 0.039, green: 0.055, blue: 0.102)
    /// --glass: superficie suave, sin borde.
    static let cristal = Color.white.opacity(0.055)
    /// --glass-hi: realce al pasar el ratón.
    static let cristalAlto = Color.white.opacity(0.10)
    /// --text / --muted / --faint.
    static let texto = Color(red: 0.953, green: 0.961, blue: 0.980)
    static let textoSecundario = Color(red: 0.871, green: 0.902, blue: 0.969).opacity(0.58)
    static let textoTerciario = Color(red: 0.871, green: 0.902, blue: 0.969).opacity(0.34)
    /// --accent: la acción principal y el foco.
    static let acento = Color(red: 0.239, green: 0.545, blue: 1.0)
    /// --warm: avisos y pasos pendientes.
    static let calido = Color(red: 1.0, green: 0.706, blue: 0.420)
    /// En línea, como el punto «live» de la cabecera web.
    static let verde = Color(red: 0.290, green: 0.871, blue: 0.502)
    /// Solo eliminar o desconectar.
    static let rojo = Color(red: 1.0, green: 0.490, blue: 0.455)
    static let radioTarjeta: CGFloat = 16
    static let radioControl: CGFloat = 10
    // Alias para las vistas que aún usan los nombres anteriores.
    static let superficie = cristal
    static let superficieAlta = cristalAlto
}

extension View {
    /// Fondo azul oscuro original con su resplandor superior, controles
    /// nativos en oscuro y el acento azul para la acción principal.
    func fondoCristalMac() -> some View {
        background {
            ZStack {
                AspectoMac.fondo
                RadialGradient(
                    colors: [Color(red: 0.141, green: 0.235, blue: 0.471).opacity(0.35),
                             Color.clear],
                    center: .top, startRadius: 0, endRadius: 520)
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .tint(AspectoMac.acento)
        .foregroundStyle(AspectoMac.texto)
    }

    /// Nombre anterior; mismo fondo.
    func fondoTintaMac() -> some View { fondoCristalMac() }
}

/// Tarjeta de cristal: agrupa filas sobre una superficie suave, sin borde.
struct TarjetaMac<Contenido: View>: View {
    var relleno: CGFloat = 16
    @ViewBuilder var contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { contenido }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(relleno)
            .background(AspectoMac.cristal,
                        in: RoundedRectangle(cornerRadius: AspectoMac.radioTarjeta,
                                             style: .continuous))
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

/// Separación suave entre filas: apenas un velo, nunca una línea dura.
struct SeparadorMac: View {
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.045)).frame(height: 1)
    }
}

/// Icono sobre cristal: el color vive solo en el símbolo.
struct IconoMac: View {
    let simbolo: String
    var tinte: Color = AspectoMac.acento
    var lado: CGFloat = 32

    var body: some View {
        Image(systemName: simbolo)
            .font(.system(size: lado * 0.44, weight: .semibold))
            .foregroundStyle(tinte)
            .frame(width: lado, height: lado)
            .background(AspectoMac.cristalAlto,
                        in: RoundedRectangle(cornerRadius: lado * 0.30,
                                             style: .continuous))
    }
}

/// Botón tranquilo: cristal suave sin borde, como el .btn de la web.
/// Es la acción secundaria de cada zona; no compite con la principal.
struct BotonTranquiloMac: ButtonStyle {
    var destructivo = false
    @State private var encima = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(destructivo ? AspectoMac.rojo : AspectoMac.texto)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(encima || configuration.isPressed
                        ? AspectoMac.cristalAlto : AspectoMac.cristal,
                        in: RoundedRectangle(cornerRadius: AspectoMac.radioControl,
                                             style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: AspectoMac.radioControl,
                                           style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
            .onHover { encima = $0 }
    }
}

/// Acción principal de la zona: el degradado azul del .btn.primary web.
/// Una por zona; el resto son botones tranquilos o filas.
struct BotonPrincipalMac: ButtonStyle {
    @State private var encima = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(
                LinearGradient(
                    colors: encima
                        ? [Color(red: 0.384, green: 0.647, blue: 1.0),
                           Color(red: 0.227, green: 0.522, blue: 0.973)]
                        : [Color(red: 0.310, green: 0.592, blue: 1.0),
                           Color(red: 0.184, green: 0.482, blue: 0.949)],
                    startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: AspectoMac.radioControl,
                                     style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: AspectoMac.radioControl,
                                           style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
            .onHover { encima = $0 }
    }
}

/// Desplegable sin chevron: el título y un «Mostrar»/«Ocultar» tranquilo.
struct DesplegableMac<Contenido: View>: View {
    let titulo: String
    @Binding var abierto: Bool
    @ViewBuilder var contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { abierto.toggle() } label: {
                HStack(spacing: 8) {
                    Text(verbatim: titulo)
                        .fontWeight(.semibold)
                        .foregroundStyle(AspectoMac.textoSecundario)
                    Spacer(minLength: 8)
                    Text(verbatim: abierto ? "Ocultar" : "Mostrar")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(AspectoMac.acento)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if abierto { contenido }
        }
    }
}

/// Un panel: tarjetas de cristal, con el mismo tamaño en todas las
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
        .fondoCristalMac()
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
                            .foregroundStyle(AspectoMac.calido)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(cadena("Open Login Items…")) { model.setOpenAtLogin(true) }
                            .buttonStyle(BotonTranquiloMac())
                    }
                }
            }
            SeccionMac(nota: "Lamps on, the AC and scenes at a glance, in the middle of the menu bar. Click it to open it up.") {
                FilaInterruptorMac(titulo: cadena("Show the Island"),
                                  encendido: Binding(get: { model.islandShown },
                                                     set: model.setIsland))
            }
            SeccionMac(titulo: cadena("Language"),
                       nota: "House Control follows the language of your Mac.") {
                HStack(spacing: 12) {
                    IconoMac(simbolo: "globe", tinte: AspectoMac.textoSecundario)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cadena("Language")).fontWeight(.semibold)
                        Text(verbatim: Locale.cadenas.localizedString(
                            forLanguageCode: Localizacion.idioma) ?? Localizacion.idioma)
                            .font(.callout)
                            .foregroundStyle(AspectoMac.textoSecundario)
                    }
                    Spacer(minLength: 8)
                    Button(cadena("Open System Settings…")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(BotonTranquiloMac())
                }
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
    @State private var confirmarEliminar = false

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
                if model.tieneCasaPropia {
                    SeparadorMac()
                    ActionRow(symbol: "trash", title: "Eliminar esta casa", detail: "Borra el plano de tu casa de este Mac y muestra un ejemplo") {
                        confirmarEliminar = true
                    }
                }
            }
        }
        .confirmationDialog(
            "¿Eliminar \(model.nombreCasaPropia)?",
            isPresented: $confirmarEliminar, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { model.eliminarCasa() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: "Se borra el plano de tu casa de este Mac y se muestra un ejemplo. Las casas anteriores guardadas no se tocan.")
        }
        .sheet(isPresented: $model.mostrarCasaCompleta) {
            CasaCompletaMac(aplicar: model.aplicarContorno)
        }
    }
}

private struct ConnectionsPane: View {
    @EnvironmentObject var model: SettingsModel

    var body: some View {
        // Todas las conexiones juntas en una sola lista: marcas, tus
        // casas y la salud. Sin zonas sueltas ni botones tirados; cada
        // fila entera es su única acción.
        Pane {
            SeccionMac(titulo: cadena("Connections"),
                       nota: "Connections are set up in the editor, where you also link each lamp, AC and robot vacuum to its real device. Home Assistant, Hue, Homebridge and Roborock are shared with a paired phone.") {
                ForEach(Array(model.connections.enumerated()),
                        id: \.element.id) { indice, connection in
                    if indice > 0 { SeparadorMac() }
                    FilaConexionMac(
                        connection: connection,
                        detalle: connection.id == "casas-proveedores"
                            ? "Enlaza casas de tus cuentas a tu plano y asigna habitaciones"
                            : nil,
                        verbo: connection.id == "casas-proveedores"
                            ? "Abrir" : nil) {
                        model.openConnection(connection.id)
                    }
                }
                if model.gestorProveedores != nil {
                    SeparadorMac()
                    ActionRow(symbol: "heart.text.square.fill",
                              title: "Salud de conexiones",
                              detail: "Estado por marca y diagnóstico para soporte, sin credenciales ni identificadores") {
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

/// Una conexión: icono con su color, estado con su punto y el verbo en
/// una píldora tranquila. Toda la fila pulsa; sin chevron ni botón suelto.
private struct FilaConexionMac: View {
    let connection: SettingsModel.Connection
    var detalle: String?
    var verbo: String?
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                IconoMac(simbolo: connection.symbol, tinte: connection.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: connection.name).fontWeight(.semibold)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(connection.expired ? AspectoMac.calido
                                  : connection.connected ? AspectoMac.verde
                                  : AspectoMac.textoTerciario)
                            .frame(width: 6, height: 6)
                        Text(verbatim: detalle ?? connection.detail)
                            .font(.callout)
                            .foregroundStyle(connection.expired ? AspectoMac.calido
                                             : AspectoMac.textoSecundario)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Text(verbatim: verbo ?? (connection.expired ? cadena("Reconnect")
                                 : connection.connected ? cadena("Manage")
                                 : cadena("Connect")))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(connection.connected && !connection.expired
                                     ? AspectoMac.textoSecundario
                                     : AspectoMac.acento)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .background(AspectoMac.cristalAlto, in: Capsule())
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(encima ? AspectoMac.cristal : Color.clear,
                        in: RoundedRectangle(cornerRadius: AspectoMac.radioControl,
                                             style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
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
                            IconoMac(simbolo: "iphone", tinte: AspectoMac.verde)
                            Text(verbatim: phone).fontWeight(.semibold)
                            Spacer(minLength: 8)
                            Circle().fill(AspectoMac.verde).frame(width: 6, height: 6)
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
                             tinte: model.aiLive ? AspectoMac.verde : AspectoMac.textoTerciario)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cadena("AI Access")).fontWeight(.semibold)
                        HStack(spacing: 6) {
                            Circle().fill(model.aiLive ? AspectoMac.verde : AspectoMac.textoTerciario)
                                .frame(width: 6, height: 6)
                            Text(model.aiLive ? cadena("Live: an assistant can run your home")
                                 : cadena("Off", comment: "Acceso IA está apagado"))
                                .font(.callout)
                                .foregroundStyle(model.aiLive ? AspectoMac.verde
                                                 : AspectoMac.textoSecundario)
                        }
                    }
                    Spacer(minLength: 8)
                    if model.aiLive {
                        Button(cadena("Stop"), role: .destructive, action: model.stopAgent)
                            .buttonStyle(BotonTranquiloMac(destructivo: true))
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
            .background(encima ? AspectoMac.cristalAlto : Color.clear,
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
            .background(encima ? AspectoMac.cristalAlto : Color.clear,
                        in: RoundedRectangle(cornerRadius: AspectoMac.radioControl,
                                             style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
    }
}

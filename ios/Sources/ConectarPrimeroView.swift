import SwiftUI
import HouseProviders
import HouseProvidersBridge

/// La pantalla de una ruta de ajustes, compartida por Ajustes y por «conectar primero»:
/// una sola pila y un solo tipo de ruta en cada hoja, sin destinos duplicados que se
/// queden viejos cuando una conexión cambie de pantalla.
struct DestinoAjustes: View {
    let ruta: SettingsRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        switch ruta {
        case .pairing: PairingView()
        #if SMART_LIFE
        case .smartLife: SmartLifeView()
        #else
        case .smartLife: EmptyView()
        #endif
        case .quickActions: QuickActionsView()
        case .homeAssistant: HomeAssistantView()
        case .hue: HueView()
        case .homebridge: HomebridgeView()
        case .roborock: RoborockView()
        case .devices: DevicesView()
        case .language: LanguagePage()
        case .proveedor(let marca):
            // Todas las marcas, Tuya incluida, con el mismo flujo de
            // cuenta: usuario y contraseña, casas y enlace opcional.
            VistaMarcaProveedora(
                marca: marca, gestor: model.gestorProveedores)
        case .casasProveedores:
            VistaCasasProveedores(gestor: model.gestorProveedores)
        case .saludConexiones:
            SaludConexionesView(gestor: model.gestorProveedores)
        case .propuestaHabitaciones: PropuestaHabitacionesView()
        case .nuevaCasaManual: NewHomeView(incrustada: true)
        case .accesoIA: AccesoIAView()
        case .casaCompleta: CasaCompletaView()
        }
    }
}

// MARK: - Tarjetas descriptivas (no listas)

/// Pulsar una tarjeta la encoge un poco, como un botón grande.
struct TarjetaBotonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(RoundedRectangle(cornerRadius: Theme.radiusCard,
                                           style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.75),
                       value: configuration.isPressed)
    }
}

/// El contenido de una tarjeta-botón que se explica sola: icono, título y
/// qué consigues o qué hace falta, sin tener que entrar para entenderla.
/// En horizontal sirve para las vías de crear la casa; en vertical, para
/// la rejilla de marcas y las opciones de ajustes e idioma.
struct ContenidoTarjetaDescriptiva: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    var badge: String? = nil
    /// Punto verde de «ya conectado» junto al detalle.
    var on = false
    /// `nil` sin marca de elección; `true`/`false` con círculo de radio.
    /// Sin chevron nunca: la tarjeta se explica sola y el «>» a la
    /// derecha en cada botón es justo lo que se quitó.
    var seleccionado: Bool? = nil
    var horizontal = true
    /// Altura mínima, nunca fija: el contenido manda y nada se recorta
    /// (título a una línea truncada, detalle a dos como máximo).
    var alturaMinima: CGFloat = 84

    var body: some View {
        Group {
            if horizontal { cuerpoHorizontal } else { cuerpoVertical }
        }
        .frame(maxWidth: .infinity, minHeight: alturaMinima,
               alignment: .topLeading)
        .fondoTarjeta(seleccionado: seleccionado == true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(seleccionado == true ? .isSelected : [])
    }

    private var cuerpoHorizontal: some View {
        HStack(alignment: .top, spacing: 12) {
            IconBadge(symbol: symbol, tint: tint, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(verbatim: title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let badge { EtiquetaEstado(texto: badge) }
                }
                detalle
            }
            Spacer(minLength: 0)
            marcaSeleccion
        }
        .padding(14)
    }

    private var cuerpoVertical: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                IconBadge(symbol: symbol, tint: tint, size: 36)
                Spacer(minLength: 0)
                if let badge { EtiquetaEstado(texto: badge) }
                marcaSeleccion
            }
            Text(verbatim: title)
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            detalle
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private var detalle: some View {
        HStack(alignment: .top, spacing: 7) {
            if on { StatusDot(color: Theme.green, pulsing: false).padding(.top, 5) }
            Text(verbatim: detail)
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }

    @ViewBuilder
    private var marcaSeleccion: some View {
        if let seleccionado {
            Image(systemName: seleccionado ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 21))
                .foregroundStyle(seleccionado ? Theme.accent : Theme.faint)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

// MARK: - Vía fácil / vía segura dentro de una marca

/// Las dos formas de conectar una marca, cuando las hay: la de menos
/// pasos y la que menos credenciales expone. Si una marca solo tiene
/// una vía real, las dos tarjetas lo dicen y llevan al mismo formulario:
/// no se inventa un flujo que la marca no ofrece.
enum ViaConexion {
    case facil, segura
}

struct SelectorVia: View {
    @Binding var via: ViaConexion
    let detalleFacil: String
    let detalleSegura: String

    var body: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Cómo conectar")
            HStack(alignment: .top, spacing: 12) {
                opcion(.facil, symbol: "bolt.fill", tint: Theme.warm,
                       titulo: "Vía fácil", detalle: detalleFacil)
                opcion(.segura, symbol: "lock.shield.fill", tint: Theme.green,
                       titulo: "Vía segura", detalle: detalleSegura)
            }
        }
    }

    private func opcion(_ valor: ViaConexion, symbol: String, tint: Color,
                        titulo: String, detalle: String) -> some View {
        Button {
            withAnimation(.snappy) { via = valor }
            Haptics.shared.play("tick")
        } label: {
            ContenidoTarjetaDescriptiva(
                symbol: symbol, tint: tint, title: titulo, detail: detalle,
                seleccionado: via == valor,
                horizontal: false, alturaMinima: 118)
        }
        .buttonStyle(TarjetaBotonStyle())
    }
}

/// Fila de una conexión (icono, nombre y estado, sin chevron), la misma en Ajustes y en
/// «conectar primero». Queda para las pantallas que aún listan; las marcas ya
/// van en tarjetas (`MarcasUnificadas`).
struct FilaConexion: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let on: Bool

    var body: some View {
        HStack(spacing: 14) {
            IconBadge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                HStack(spacing: 7) {
                    if on { StatusDot(color: Theme.green, pulsing: false) }
                    Text(verbatim: detail).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Todas las marcas juntas

/// Añadir conexiones: todas las marcas en una sola rejilla, en orden
/// alfabético y sin dividir por vía (cuenta directa, puente, servidor o
/// sistema). La vía se elige dentro de cada marca, no antes de saber
/// qué marca es. Ninguna marca se repite: Roborock y Tuya/Smart Life
/// aparecen una sola vez, igual en Ajustes y en «nueva casa».
struct MarcasUnificadas: View {
    @ObservedObject var gestor: GestorProveedoresDirectos
    /// Los televisores se enlazan en el editor; quien presenta la rejilla
    /// decide cómo llegar (en Ajustes directo, en el modal cerrando antes).
    let alAbrirTelevisores: () -> Void
    @Environment(AppModel.self) private var model

    private let columnas = [GridItem(.adaptive(minimum: 152), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: columnas, spacing: 10) {
            tarjetaProveedor(.fourHeat)
            TarjetaAppleHome()
            tarjetaProveedor(.aqara)
            tarjetaProveedor(.aristonNet)
            NavigationLink(value: SettingsRoute.homeAssistant) {
                tarjeta(symbol: "server.rack", tint: ConnectionLook.homeAssistant,
                        title: "Home Assistant",
                        detail: model.homeAssistantName
                            ?? String(localized: "Connect your server", comment: "Ajustes: bajo Home Assistant mientras no está conectado"),
                        on: model.homeAssistantName != nil)
            }
            .buttonStyle(TarjetaBotonStyle())
            NavigationLink(value: SettingsRoute.homebridge) {
                tarjeta(symbol: ConnectionLook.symbol("homebridge"),
                        tint: ConnectionLook.homebridge, title: "Homebridge",
                        detail: model.homebridgeExpired
                            ? String(localized: "Sign in again", comment: "Ajustes: bajo Homebridge cuando su sesión se acabó")
                            : model.homebridgeName
                                ?? String(localized: "Plugins for hundreds of brands", comment: "Ajustes: bajo Homebridge mientras no está conectado"),
                        on: model.homebridgeName != nil && !model.homebridgeExpired)
            }
            .buttonStyle(TarjetaBotonStyle())
            NavigationLink(value: SettingsRoute.hue) {
                tarjeta(symbol: "lightbulb.led.fill", tint: ConnectionLook.hue,
                        title: "Philips Hue",
                        detail: model.hueName
                            ?? String(localized: "Pair your Hue Bridge", comment: "Ajustes: bajo Philips Hue mientras no está conectado"),
                        on: model.hueName != nil)
            }
            .buttonStyle(TarjetaBotonStyle())
            tarjetaProveedor(.ring)
            NavigationLink(value: SettingsRoute.roborock) {
                tarjeta(symbol: ConnectionLook.symbol("roborock"),
                        tint: ConnectionLook.roborock, title: "Roborock",
                        detail: model.roborockNeedsSignIn
                            ? String(localized: "Sign in again", comment: "Ajustes: bajo Homebridge cuando su sesión se acabó")
                            : model.roborockName
                                ?? String(localized: "Robot vacuums from your Roborock app", comment: "Ajustes: bajo Roborock mientras no está conectado"),
                        on: model.roborockName != nil && !model.roborockNeedsSignIn)
            }
            .buttonStyle(TarjetaBotonStyle())
            #if SMART_LIFE
            NavigationLink(value: SettingsRoute.smartLife) {
                tarjeta(symbol: ConnectionLook.symbol("smartlife"),
                        tint: ConnectionLook.smartLife, title: "Smart Life",
                        detail: detalleSmartLife,
                        on: model.smartLifeConnected && !model.smartLifeExpired)
            }
            .buttonStyle(TarjetaBotonStyle())
            #else
            // Sin la edición Smart Life, Tuya entra con su cuenta como
            // las demás marcas; con ella, su fila es la de arriba y no
            // se duplica.
            tarjetaProveedor(.tuya)
            #endif
            tarjetaProveedor(.smartThings)
            tarjetaProveedor(.tapo)
            Button { alAbrirTelevisores() } label: {
                tarjeta(symbol: "tv", tint: ConnectionLook.tv,
                        title: String(localized: "TVs", comment: "Ajustes: el título de la conexión de televisores"),
                        detail: model.tvCount > 0
                            ? String(localized: "\(model.tvCount) paired", comment: "Ajustes: bajo Televisores; el marcador es cuántos televisores están enlazados")
                            : String(localized: "Android TV, Samsung, LG, Roku", comment: "Ajustes: bajo Televisores mientras ninguno está enlazado"),
                        on: model.tvCount > 0)
            }
            .buttonStyle(TarjetaBotonStyle())
            tarjetaProveedor(.xiaomi)
        }
    }

    private func tarjeta(symbol: String, tint: Color, title: String,
                         detail: String, on: Bool) -> some View {
        ContenidoTarjetaDescriptiva(
            symbol: symbol, tint: tint, title: title, detail: detail,
            on: on, horizontal: false, alturaMinima: 112)
    }

    /// Una marca directa, si esta compilación la trae.
    @ViewBuilder
    private func tarjetaProveedor(_ marca: ProviderID) -> some View {
        if gestor.marcas.contains(marca) {
            NavigationLink(value: SettingsRoute.proveedor(marca)) {
                TarjetaMarcaProveedora(marca: marca, gestor: gestor)
            }
            .buttonStyle(TarjetaBotonStyle())
        }
    }

    #if SMART_LIFE
    private var detalleSmartLife: String {
        if model.smartLifeConnected && model.smartLifeExpired {
            return String(localized: "Sign in again", comment: "Ajustes: bajo Homebridge cuando su sesión se acabó")
        }
        if model.smartLifeConnected {
            return model.smartLifeAccount.isEmpty
                ? String(localized: "Signed in", comment: "Ajustes: cuenta Smart Life cuando su nombre es desconocido")
                : model.smartLifeAccount
        }
        return String(localized: "Connect Smart Life")
    }
    #endif
}

/// Apple Home no tiene pantalla propia: se conecta en su misma tarjeta,
/// igual en Ajustes y en «nueva casa».
struct TarjetaAppleHome: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                IconBadge(symbol: "homekit", tint: ConnectionLook.homeKit, size: 36)
                Spacer(minLength: 0)
            }
            Text("Apple Home")
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            HStack(alignment: .top, spacing: 7) {
                if case .ready = model.homeKit {
                    StatusDot(color: Theme.green, pulsing: false).padding(.top, 5)
                }
                Text(verbatim: detalle)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
            switch model.homeKit {
            case .off:
                Button("Connect") { model.connectHomeKit() }
                    .buttonStyle(PillButtonStyle())
            case .waiting:
                ProgressView().tint(Theme.muted)
            case .denied:
                Button("Allow") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(PillButtonStyle())
            case .ready:
                Button("Turn off") { model.disconnectHomeKit() }
                    .buttonStyle(PillButtonStyle(tint: Theme.muted))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .fondoTarjeta()
        .animation(.snappy, value: model.homeKit)
    }

    private var detalle: String {
        switch model.homeKit {
        case .off: return String(localized: "Lamps, ACs and sensors from the Home app", comment: "Ajustes: bajo Apple Home mientras no está conectado")
        case .waiting: return String(localized: "Opening your homes…", comment: "Ajustes: bajo Apple Home mientras HomeKit carga")
        case .denied: return String(localized: "Not allowed. Turn on House Control in Settings → Privacy → HomeKit", comment: "Ajustes: bajo Apple Home; la ruta está en Ajustes de iOS")
        case .ready(let homes, let accessories):
            if homes.isEmpty { return String(localized: "No homes yet. Set one up in the Home app") }
            let count = String(localized: "\(accessories) accessories", comment: "Ajustes: bajo Apple Home; cuántos accesorios HomeKit tiene. Siguen los nombres de las casas")
            return ([count] + homes).joined(separator: " · ")
        }
    }
}

// MARK: - Nueva casa (modal de tarjetas)

/// «Nueva casa»: un modal de tarjetas que se explican solas, no una
/// lista. Cada tarjeta dice qué consigues y qué hace falta antes de
/// tocarla: desde tus dispositivos ya conectados, dibujando el plano,
/// desde un ejemplo, escaneando con LiDAR, con tu asistente IA o desde
/// la parcela y el edificio públicos (Casa completa). Nada se crea ni
/// se sustituye hasta confirmar dentro de cada vía.
struct ConectarPrimeroView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var camino: [SettingsRoute] = []
    /// La tarjeta de dispositivos abre la ventana de añadir
    /// conexión; nada se despliega abajo en este modal.
    @State private var nuevaConexion = false

    var body: some View {
        NavigationStack(path: $camino) {
            ScrollView {
                VStack(spacing: 10) {
                    cabecera
                    tarjetaDispositivos
                    NavigationLink(value: SettingsRoute.propuestaHabitaciones) {
                        Label("See suggested rooms", systemImage: "square.grid.2x2.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    NavigationLink {
                        NewHomeView(incrustada: true)
                    } label: {
                        ContenidoTarjetaDescriptiva(
                            symbol: "pencil.and.ruler.fill", tint: Theme.accent,
                            title: "Dibujar el plano",
                            detail: "Empieza con una habitación vacía y dibuja el resto con el dedo: habitaciones, lámparas, aires y muebles. Sin cuentas y sin salir de este teléfono.")
                    }
                    .buttonStyle(TarjetaBotonStyle())
                    NavigationLink {
                        NewHomeView(incrustada: true, plantillaInicial: "home")
                    } label: {
                        ContenidoTarjetaDescriptiva(
                            symbol: "square.grid.2x2.fill", tint: Theme.warm,
                            title: "Desde un ejemplo",
                            detail: "Un estudio, un piso o una casa de dos plantas ya amueblados, para adaptarlos a la tuya en vez de empezar de cero. Los dispositivos del ejemplo son simulados hasta que los enlaces a los tuyos.")
                    }
                    .buttonStyle(TarjetaBotonStyle())
                    #if ROOM_SCAN
                    // La entrada se ve siempre: sin LiDAR dice qué hace falta en
                    // vez de esconder que el escaneo existe.
                    Button { model.openScan() } label: {
                        ContenidoTarjetaDescriptiva(
                            symbol: "cube.transparent.fill", tint: Theme.green,
                            title: String(localized: "Scan with LiDAR"),
                            detail: model.canScan
                                ? "Recorre tu casa con la cámara y las habitaciones se miden solas; de camino marcas dónde están las lámparas y los aires."
                                : Device.isPad ? String(localized: "Needs an iPad with a LiDAR camera")
                                : String(localized: "Needs an iPhone with a LiDAR camera"),
                            badge: "Beta")
                    }
                    .buttonStyle(TarjetaBotonStyle())
                    .disabled(!model.canScan)
                    .opacity(model.canScan ? 1 : 0.55)
                    #endif
                    NavigationLink(value: SettingsRoute.accesoIA) {
                        ContenidoTarjetaDescriptiva(
                            symbol: "sparkles", tint: Theme.accent,
                            title: String(localized: "AI Access"),
                            detail: model.accesoIA.isLive
                                ? "Encendido: tu asistente ya puede editar el plano por el enlace privado de esta Wi-Fi. Enséñale fotos de una habitación en su app y pídele que la reconstruya."
                                : "Tu propio asistente (Claude, ChatGPT…) reconstruye las habitaciones desde las fotos que le enseñes en su app, por un enlace privado en esta Wi-Fi. House Control no tiene IA propia y viene apagado.",
                            on: model.accesoIA.isLive)
                    }
                    .buttonStyle(TarjetaBotonStyle())
                    NavigationLink(value: SettingsRoute.casaCompleta) {
                        ContenidoTarjetaDescriptiva(
                            symbol: "map.fill", tint: Theme.green,
                            title: "Casa completa",
                            detail: "Busca tu inmueble en el mapa y parte de su parcela y su edificio del Catastro, con calles y árboles alrededor. Solo consulta cartografía pública cuando buscas.")
                    }
                    .buttonStyle(TarjetaBotonStyle())
                    Footnote(text: model.hasCustomPlan
                        ? "Tu casa actual no se toca hasta que confirmes la nueva dentro de cada vía; si la sustituyes, la de ahora queda guardada entre las casas anteriores de Ajustes."
                        : "Nada se crea hasta que lo confirmes dentro de cada vía. Puedes conectar las cuentas también después, en Ajustes.")
                        .padding(.top, 4)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .readableWidth()
            }
            .background(Theme.background)
            .navigationTitle("New home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .navigationDestination(for: SettingsRoute.self) { ruta in
                DestinoAjustes(ruta: ruta)
            }
        }
        .sheet(isPresented: $nuevaConexion) {
            VistaNuevaConexion().environment(model)
        }
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(Theme.esquema)
    }

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "¿Cómo quieres crear tu casa?")
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "Elige la vía que encaje con lo que ya tienes. Todas acaban en el mismo plano editable, y ninguna borra nada sin tu confirmación.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.bottom, 4)
    }

    /// La vía recomendada si ya hay cuentas: saben en qué habitación
    /// está cada dispositivo, así que la casa nace con esas habitaciones.
    /// Tocar abre la ventana de añadir conexión, no despliega nada abajo.
    private var tarjetaDispositivos: some View {
        Button { nuevaConexion = true } label: {
            ContenidoTarjetaDescriptiva(
                symbol: "lightbulb.2.fill", tint: Theme.warm,
                title: "Desde tus dispositivos",
                detail: "Conecta tus cuentas y la casa empieza con las habitaciones que ya conocen, con sus luces y aires enlazados de verdad. Se abre una ventana con todas las marcas juntas.",
                badge: "Recomendado")
        }
        .buttonStyle(TarjetaBotonStyle())
    }

    private func abrirTelevisores() {
        // Los televisores se enlazan en las conexiones del editor: esta
        // hoja se cierra y el editor se abre en su pantalla, sin dejar
        // dos hojas peleándose.
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            model.openEditor(section: "service:tv")
        }
    }
}

// MARK: - Añadir conexión (ventana nueva)

// «Añadir conexión» es una ventana propia, nunca un desplegado abajo
// en Ajustes: dentro están todas las marcas juntas, tocar una lleva
// a su pantalla de cuenta y, si se añade con éxito, la ventana pasa
// a enseñar solo el dispositivo añadido con sus opciones de
// «Añadir a…» (una casa o una habitación). Salir cierra la ventana
// y se vuelve al listado de conexiones, ya con la nueva dentro y
// el botón de añadir otra.

struct VistaNuevaConexion: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var camino: [SettingsRoute] = []
    /// Marca directa recién añadida: la ventana enseña solo su
    /// dispositivo y el «Añadir a…».
    @State private var marcaAnadida: ProviderID?
    /// Conexión clásica recién añadida (Home Assistant, Hue,
    /// Homebridge, Roborock, Smart Life, Apple Home): mismo modal,
    /// con su nombre; sus dispositivos se asignan en el plano.
    @State private var nombreAnadido: String?
    /// Qué ya estaba conectado al abrir, para no celebrar como
    /// nuevo lo que ya estaba.
    @State private var yaConectadas: Set<String> = []

    var body: some View {
        NavigationStack(path: $camino) {
            Group {
                if let marcaAnadida {
                    VistaConexionAnadida(
                        marca: marcaAnadida,
                        gestor: model.gestorProveedores) { dismiss() }
                } else if let nombreAnadido {
                    VistaConexionAnadida(
                        nombre: nombreAnadido) { dismiss() }
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            MarcasUnificadas(gestor: model.gestorProveedores) {
                                abrirTelevisores()
                            }
                            Footnote(text: "Todas las marcas juntas, sin repetir ninguna: toca una para conectarla y dentro eliges la vía fácil o la segura. Las credenciales quedan en el llavero de este dispositivo.")
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                        .readableWidth()
                    }
                }
            }
            .background(Theme.background)
            .navigationTitle(marcaAnadida == nil && nombreAnadido == nil
                ? "Añadir conexión" : "Conexión añadida")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(marcaAnadida == nil && nombreAnadido == nil
                        ? "Cancel" : "Salir") { dismiss() }
                }
            }
            .navigationDestination(for: SettingsRoute.self) { ruta in
                if case .proveedor(let marca) = ruta {
                    VistaMarcaProveedora(
                        marca: marca, gestor: model.gestorProveedores) {
                        // Éxito: fuera el formulario, solo el
                        // dispositivo añadido y su «Añadir a…».
                        camino = []
                        withAnimation(.snappy) { marcaAnadida = marca }
                    }
                } else {
                    DestinoAjustes(ruta: ruta)
                }
            }
        }
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(Theme.esquema)
        .onAppear { yaConectadas = conexionesActuales }
        .onChange(of: model.homeAssistantName) { _, _ in revisarClasicas() }
        .onChange(of: model.hueName) { _, _ in revisarClasicas() }
        .onChange(of: model.homebridgeName) { _, _ in revisarClasicas() }
        .onChange(of: model.roborockName) { _, _ in revisarClasicas() }
        .onChange(of: model.smartLifeConnected) { _, _ in revisarClasicas() }
        .onChange(of: model.homeKit) { _, _ in revisarClasicas() }
    }

    private var conexionesActuales: Set<String> {
        var actuales: Set<String> = []
        if model.homeAssistantName != nil { actuales.insert("homeAssistant") }
        if model.hueName != nil { actuales.insert("hue") }
        if model.homebridgeName != nil { actuales.insert("homebridge") }
        if model.roborockName != nil { actuales.insert("roborock") }
        if model.smartLifeConnected { actuales.insert("smartLife") }
        if case .ready = model.homeKit { actuales.insert("appleHome") }
        return actuales
    }

    /// Una conexión clásica que no estaba al abrir y ahora sí: el
    /// mismo modal de éxito, solo con ella y salir al listado.
    private func revisarClasicas() {
        guard marcaAnadida == nil, nombreAnadido == nil else { return }
        let nuevas = conexionesActuales.subtracting(yaConectadas)
        guard let nueva = nuevas.first else { return }
        camino = []
        withAnimation(.snappy) {
            switch nueva {
            case "homeAssistant": nombreAnadido = "Home Assistant"
            case "hue": nombreAnadido = "Philips Hue"
            case "homebridge": nombreAnadido = "Homebridge"
            case "roborock": nombreAnadido = "Roborock"
            case "smartLife": nombreAnadido = "Smart Life"
            default: nombreAnadido = "Apple Home"
            }
        }
    }

    private func abrirTelevisores() {
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            model.openEditor(section: "service:tv")
        }
    }
}

/// El modal de éxito: solo el dispositivo añadido (o los de la
/// cuenta, si trae varios) y, en cada uno, «Añadir a…» para ponerlo
/// en una casa o una habitación, crearlas si no existen, o dejarlo
/// sin asignar. Salir vuelve al listado de conexiones.
struct VistaConexionAnadida: View {
    var marca: ProviderID? = nil
    var nombre: String? = nil
    var gestor: GestorProveedoresDirectos? = nil
    let alSalir: () -> Void

    @State private var textoAlerta = ""
    @State private var alerta: AlertaAnadir?
    @State private var asignado: [String: String] = [:]

    private enum AlertaAnadir: Identifiable {
        case nuevaCasa(ProviderDevice)
        case nuevaHabitacion(ProviderDevice, Casa)

        var id: String {
            switch self {
            case .nuevaCasa(let d): return "casa-\(d.id)"
            case .nuevaHabitacion(let d, let c): return "hab-\(d.id)-\(c.id)"
            }
        }
        var titulo: String {
            switch self {
            case .nuevaCasa: return "Nueva casa"
            case .nuevaHabitacion: return "Nueva habitación"
            }
        }
    }

    private var titulo: String { marca?.displayName ?? nombre ?? "" }
    private var dispositivos: [ProviderDevice] {
        guard let marca, let gestor else { return [] }
        return gestor.dispositivos(de: marca)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                cabecera
                if let gestor, !dispositivos.isEmpty {
                    Card {
                        ForEach(Array(dispositivos.enumerated()),
                                id: \.element.id) { indice, dispositivo in
                            if indice > 0 { RowDivider() }
                            filaDispositivo(dispositivo, gestor: gestor)
                        }
                    }
                    Footnote(text: "Añádelo a una casa o a una habitación ahora, o sal y hazlo cuando quieras en «Casas y dispositivos». Nada se mueve en la cuenta de la marca.")
                } else if marca != nil {
                    Card(padding: 16) {
                        Text(verbatim: "La cuenta está conectada, pero aún no ha devuelto dispositivos. Aparecerán en el listado de conexiones en cuanto la marca los entregue.")
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Card(padding: 16) {
                        Text(verbatim: "Ya aparece en tu listado de conexiones. Sus dispositivos se enlazan en el plano y en «Casas y dispositivos».")
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button { alSalir() } label: {
                    Label("Salir", systemImage: "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .alert(alerta?.titulo ?? "",
               isPresented: Binding(get: { alerta != nil },
                                    set: { if !$0 { alerta = nil } })) {
            TextField("Nombre", text: $textoAlerta)
            Button("Guardar") { guardarAlerta() }
            Button("Cancelar", role: .cancel) { alerta = nil }
        }
    }

    private var cabecera: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Theme.green)
            Text(verbatim: titulo)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text(verbatim: dispositivos.count == 1
                ? "Dispositivo añadido. ¿Dónde lo ponemos?"
                : "Conexión añadida.")
                .font(.system(size: 15)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func filaDispositivo(
        _ dispositivo: ProviderDevice,
        gestor: GestorProveedoresDirectos
    ) -> some View {
        HStack(spacing: 4) {
            FilaDispositivoProveedor(dispositivo: dispositivo)
            VStack(alignment: .trailing, spacing: 4) {
                Menu {
                    menuAnadirA(dispositivo, gestor: gestor)
                } label: {
                    Label("Añadir a…", systemImage: "plus.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Theme.accent.opacity(0.14),
                                    in: Capsule())
                }
                if let donde = asignado[dispositivo.id]
                    ?? dondeEsta(dispositivo, gestor: gestor) {
                    Text(verbatim: donde)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.green)
                        .lineLimit(1)
                }
            }
            .padding(.trailing, 12)
        }
    }

    @ViewBuilder
    private func menuAnadirA(
        _ dispositivo: ProviderDevice,
        gestor: GestorProveedoresDirectos
    ) -> some View {
        ForEach(gestor.organizacion.casas) { casa in
            Menu {
                Button {
                    gestor.asignar(dispositivo, aCasa: casa.id)
                    asignado[dispositivo.id] = casa.nombre
                } label: {
                    Label { Text(verbatim: "Sin habitación") }
                        icon: { Image(systemName: "house") }
                }
                ForEach(gestor.organizacion.habitaciones(de: casa.id)) { habitacion in
                    Button(habitacion.nombre) {
                        gestor.asignar(dispositivo, aCasa: casa.id,
                                       habitacionID: habitacion.id)
                        asignado[dispositivo.id] =
                            "\(casa.nombre) · \(habitacion.nombre)"
                    }
                }
                Button {
                    textoAlerta = ""
                    alerta = .nuevaHabitacion(dispositivo, casa)
                } label: {
                    Label { Text(verbatim: "Nueva habitación…") }
                        icon: { Image(systemName: "plus") }
                }
            } label: {
                Label { Text(verbatim: casa.nombre) }
                    icon: { Image(systemName: "house.fill") }
            }
        }
        Button {
            textoAlerta = ""
            alerta = .nuevaCasa(dispositivo)
        } label: {
            Label { Text(verbatim: "Nueva casa…") }
                icon: { Image(systemName: "house.badge.plus") }
        }
        Divider()
        Button {
            gestor.asignar(dispositivo, aCasa: nil)
            asignado[dispositivo.id] = OrganizacionCasas.sinAsignar
        } label: {
            Label { Text(verbatim: OrganizacionCasas.sinAsignar) }
                icon: { Image(systemName: "tray") }
        }
    }

    private func dondeEsta(
        _ dispositivo: ProviderDevice,
        gestor: GestorProveedoresDirectos
    ) -> String? {
        guard let asignacion = gestor.organizacion.asignacion(de: dispositivo),
              let casa = gestor.organizacion.casas
                .first(where: { $0.id == asignacion.casaID })
        else { return nil }
        if let habitacionID = asignacion.habitacionID,
           let habitacion = gestor.organizacion.habitaciones(de: casa.id)
            .first(where: { $0.id == habitacionID }) {
            return "\(casa.nombre) · \(habitacion.nombre)"
        }
        return casa.nombre
    }

    private func guardarAlerta() {
        guard let alerta, let gestor else { return }
        let nombre = textoAlerta.trimmingCharacters(in: .whitespaces)
        guard !nombre.isEmpty else { self.alerta = nil; return }
        switch alerta {
        case .nuevaCasa(let dispositivo):
            gestor.crearCasa(nombre: nombre)
            if let casa = gestor.organizacion.casas
                .first(where: { $0.nombre == nombre }) {
                gestor.asignar(dispositivo, aCasa: casa.id)
                asignado[dispositivo.id] = casa.nombre
            }
        case .nuevaHabitacion(let dispositivo, let casa):
            gestor.crearHabitacion(casaID: casa.id, nombre: nombre)
            if let habitacion = gestor.organizacion.habitaciones(de: casa.id)
                .first(where: { $0.nombre == nombre }) {
                gestor.asignar(dispositivo, aCasa: casa.id,
                               habitacionID: habitacion.id)
                asignado[dispositivo.id] = "\(casa.nombre) · \(habitacion.nombre)"
            }
        }
        self.alerta = nil
        textoAlerta = ""
    }
}

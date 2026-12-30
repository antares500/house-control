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
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .opacity(configuration.isPressed ? 0.82 : 1)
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
    var seleccionado: Bool? = nil
    var chevron = true
    var horizontal = true
    var alturaMinima: CGFloat = 96

    var body: some View {
        Group {
            if horizontal { cuerpoHorizontal } else { cuerpoVertical }
        }
        .frame(maxWidth: .infinity, minHeight: alturaMinima,
               alignment: .leading)
        .background(Theme.surface,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(seleccionado == true ? Theme.accent : Theme.line,
                              lineWidth: seleccionado == true ? 2 : 1))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(seleccionado == true ? .isSelected : [])
    }

    private var cuerpoHorizontal: some View {
        HStack(alignment: .top, spacing: 14) {
            IconBadge(symbol: symbol, tint: tint, size: 46)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(verbatim: title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let badge { etiqueta(badge) }
                }
                detalle
            }
            Spacer(minLength: 4)
            marcaDerecha
        }
        .padding(16)
    }

    private var cuerpoVertical: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                IconBadge(symbol: symbol, tint: tint, size: 42)
                Spacer(minLength: 4)
                if let badge { etiqueta(badge) }
                marcaDerecha
            }
            Text(verbatim: title)
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            detalle
            Spacer(minLength: 0)
        }
        .padding(14)
    }

    private var detalle: some View {
        HStack(alignment: .top, spacing: 7) {
            if on { StatusDot(color: Theme.green, pulsing: false).padding(.top, 5) }
            Text(verbatim: detail)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
        }
    }

    @ViewBuilder
    private var marcaDerecha: some View {
        if let seleccionado {
            Image(systemName: seleccionado ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 22))
                .foregroundStyle(seleccionado ? Theme.accent : Theme.faint)
                .contentTransition(.symbolEffect(.replace))
        } else if chevron {
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.faint)
                .padding(.top, 4)
        }
    }

    private func etiqueta(_ texto: String) -> some View {
        Text(verbatim: texto)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Theme.warm)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.warm.opacity(0.16), in: Capsule())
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
                seleccionado: via == valor, chevron: false,
                horizontal: false, alturaMinima: 132)
        }
        .buttonStyle(TarjetaBotonStyle())
    }
}

/// Fila de una conexión (icono, nombre, estado y chevron), la misma en Ajustes y en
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
                Text(verbatim: title).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                HStack(spacing: 7) {
                    if on { StatusDot(color: Theme.green, pulsing: false) }
                    Text(verbatim: detail).font(.system(size: 13.5)).foregroundStyle(Theme.muted).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 70)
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

    private let columnas = [GridItem(.adaptive(minimum: 152), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columnas, spacing: 12) {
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
            on: on, horizontal: false, alturaMinima: 138)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                IconBadge(symbol: "homekit", tint: ConnectionLook.homeKit, size: 42)
                Spacer(minLength: 4)
            }
            Text("Apple Home")
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(Theme.text)
            HStack(alignment: .top, spacing: 7) {
                if case .ready = model.homeKit {
                    StatusDot(color: Theme.green, pulsing: false).padding(.top, 5)
                }
                Text(verbatim: detalle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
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
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .leading)
        .background(Theme.surface,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Theme.line))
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
    /// La tarjeta de dispositivos despliega las marcas dentro del modal:
    /// conectar primero y ver las habitaciones sugeridas sin salir.
    @State private var mostrarMarcas = false

    var body: some View {
        NavigationStack(path: $camino) {
            ScrollView {
                VStack(spacing: 14) {
                    cabecera
                    tarjetaDispositivos
                    if mostrarMarcas { marcasDesplegadas }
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
                .animation(.snappy, value: mostrarMarcas)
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
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "¿Cómo quieres crear tu casa?")
                .font(.system(size: 24, weight: .bold))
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
    private var tarjetaDispositivos: some View {
        Button {
            withAnimation(.snappy) { mostrarMarcas.toggle() }
        } label: {
            ContenidoTarjetaDescriptiva(
                symbol: "lightbulb.2.fill", tint: Theme.warm,
                title: "Desde tus dispositivos",
                detail: "Conecta tus cuentas y la casa empieza con las habitaciones que ya conocen, con sus luces y aires enlazados de verdad. Toca para ver todas las marcas juntas.",
                badge: "Recomendado", chevron: false)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: mostrarMarcas ? "chevron.up" : "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.faint)
                        .padding(16)
                }
        }
        .buttonStyle(TarjetaBotonStyle())
        .accessibilityAddTraits(mostrarMarcas ? .isSelected : [])
    }

    private var marcasDesplegadas: some View {
        VStack(spacing: 12) {
            MarcasUnificadas(gestor: model.gestorProveedores) {
                abrirTelevisores()
            }
            NavigationLink(value: SettingsRoute.propuestaHabitaciones) {
                Label("See suggested rooms", systemImage: "square.grid.2x2.fill")
            }
            .buttonStyle(PrimaryButtonStyle())
            Footnote(text: "Conecta las que tengas —dentro de cada marca eliges la vía fácil o la segura— y después revisa las habitaciones sugeridas antes de crear nada.")
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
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

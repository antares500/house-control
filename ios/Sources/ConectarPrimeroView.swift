import SwiftUI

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
            // Tuya se conecta en su pantalla QR de Smart Life de siempre.
            if marca == .tuya {
                #if SMART_LIFE
                SmartLifeView()
                #else
                EmptyView()
                #endif
            } else {
                VistaMarcaProveedora(
                    marca: marca, gestor: model.gestorProveedores)
            }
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

/// Fila de una conexión (icono, nombre, estado y chevron), la misma en Ajustes y en
/// «conectar primero».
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

/// Apple Home no tiene pantalla propia: se conecta en la misma fila, igual en Ajustes y
/// en «conectar primero».
struct FilaAppleHome: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            IconBadge(symbol: "homekit", tint: ConnectionLook.homeKit)
            VStack(alignment: .leading, spacing: 3) {
                Text("Apple Home").font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                HStack(spacing: 7) {
                    if case .ready = model.homeKit { StatusDot(color: Theme.green, pulsing: false) }
                    Text(verbatim: detalle).font(.system(size: 13.5)).foregroundStyle(Theme.muted).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            switch model.homeKit {
            case .off:
                Button("Connect") { model.connectHomeKit() }.buttonStyle(PillButtonStyle())
            case .waiting:
                ProgressView().tint(Theme.muted)
            case .denied:
                Button("Allow") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }.buttonStyle(PillButtonStyle())
            case .ready:
                Button("Turn off") { model.disconnectHomeKit() }.buttonStyle(PillButtonStyle(tint: Theme.muted))
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 70)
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

/// «Conectar primero»: el orden correcto para crear la casa. Primero se conectan las
/// cuentas, que ya saben en qué habitación está cada dispositivo; después se ven las
/// habitaciones propuestas y se crea la casa desde ellas. La casa a mano de siempre queda
/// como alternativa clara, sin esconderla: quien no tenga cuentas (o no quiera conectarlas)
/// dibuja su casa igual que antes.
struct ConectarPrimeroView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var camino: [SettingsRoute] = []

    var body: some View {
        NavigationStack(path: $camino) {
            ScrollView {
                VStack(spacing: 26) {
                    cabecera
                    VStack(spacing: 10) {
                        SectionTitle("Connections")
                        Card { conexiones }
                        Footnote(text: String(localized: "Connect the ones you have. You can also connect them later, in Settings; nothing is created until you confirm the rooms.",
                                              comment: "Conectar primero: bajo la lista de conexiones"))
                    }
                    VStack(spacing: 10) {
                        NavigationLink(value: SettingsRoute.propuestaHabitaciones) {
                            Label("See suggested rooms", systemImage: "square.grid.2x2.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        NavigationLink(value: SettingsRoute.nuevaCasaManual) {
                            Label("Create home by hand", systemImage: "pencil.and.ruler.fill")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Footnote(text: String(localized: "By hand starts from one room or a layout to adapt, as before. The suggested rooms start from your connected accounts, with their lights and air conditioners already linked.",
                                              comment: "Conectar primero: bajo las dos formas de crear la casa"))
                    }
                    VStack(spacing: 10) {
                        SectionTitle("More ways")
                        Card {
                            #if ROOM_SCAN
                            // Medir la casa con LiDAR, también en la edición principal:
                            // sin LiDAR la fila se ve igual y dice qué hace falta.
                            Button { model.openScan() } label: {
                                FilaConexion(symbol: "cube.transparent.fill", tint: Theme.green,
                                             title: String(localized: "Scan with LiDAR"),
                                             detail: model.canScan
                                                 ? String(localized: "Walk through your home, pin lamps and ACs as you go", comment: "Settings: under Scan with LiDAR")
                                                 : Device.isPad ? String(localized: "Needs an iPad with a LiDAR camera")
                                                 : String(localized: "Needs an iPhone with a LiDAR camera"),
                                             on: false)
                            }
                            .buttonStyle(RowButtonStyle())
                            .disabled(!model.canScan)
                            RowDivider()
                            #endif
                            // El asistente externo edita el plano (también desde las fotos
                            // que la persona le enseña en su app); aquí solo se enciende
                            // el enlace local, apagado por defecto.
                            NavigationLink(value: SettingsRoute.accesoIA) {
                                FilaConexion(symbol: "sparkles", tint: Theme.accent,
                                             title: String(localized: "AI Access"),
                                             detail: model.accesoIA.isLive
                                                 ? String(localized: "On — link live on this Wi-Fi", comment: "Settings: under AI Access while live")
                                                 : String(localized: "Off — your assistant cannot reach this home", comment: "Settings: under AI Access while off"),
                                             on: model.accesoIA.isLive)
                            }
                            .buttonStyle(RowButtonStyle())
                            RowDivider()
                            NavigationLink(value: SettingsRoute.casaCompleta) {
                                FilaConexion(symbol: "map.fill", tint: Theme.warm,
                                             title: "Casa completa",
                                             detail: "Parcela y edificio del Catastro, con calles y árboles",
                                             on: false)
                            }
                            .buttonStyle(RowButtonStyle())
                        }
                        Footnote(text: String(localized: "Scanning measures your rooms with the camera. AI Access lets your own assistant (Claude, ChatGPT…) edit the floor plan through a private link on this Wi-Fi — show it the photos in its app and ask it to rebuild a room.",
                                              comment: "Connect first: under Scan with LiDAR and AI Access"))
                    }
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
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connect your accounts first")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your accounts already know which room each device is in. Connect them first and the home can start with those rooms, instead of drawing them from scratch.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }

    /// Las conexiones de hoy, en el mismo orden que en Ajustes y reutilizando sus pantallas.
    /// Los proveedores directos (Aqara, Tapo…) entran aquí igual y sus
    /// dispositivos llegan a la propuesta con `room`/`homeName`.
    @ViewBuilder
    private var conexiones: some View {
        #if SMART_LIFE
        NavigationLink(value: SettingsRoute.smartLife) {
            FilaConexion(symbol: ConnectionLook.symbol("smartlife"), tint: ConnectionLook.smartLife, title: "Smart Life",
                         detail: detalleSmartLife, on: model.smartLifeConnected && !model.smartLifeExpired)
        }
        .buttonStyle(RowButtonStyle())
        RowDivider()
        #endif
        NavigationLink(value: SettingsRoute.homeAssistant) {
            FilaConexion(symbol: "server.rack", tint: ConnectionLook.homeAssistant, title: "Home Assistant",
                         detail: model.homeAssistantName ?? String(localized: "Connect your server", comment: "Ajustes: bajo Home Assistant mientras no está conectado"),
                         on: model.homeAssistantName != nil)
        }
        .buttonStyle(RowButtonStyle())
        RowDivider()
        NavigationLink(value: SettingsRoute.hue) {
            FilaConexion(symbol: "lightbulb.led.fill", tint: ConnectionLook.hue, title: "Philips Hue",
                         detail: model.hueName ?? String(localized: "Pair your Hue Bridge", comment: "Ajustes: bajo Philips Hue mientras no está conectado"),
                         on: model.hueName != nil)
        }
        .buttonStyle(RowButtonStyle())
        RowDivider()
        NavigationLink(value: SettingsRoute.homebridge) {
            FilaConexion(symbol: ConnectionLook.symbol("homebridge"), tint: ConnectionLook.homebridge, title: "Homebridge",
                         detail: model.homebridgeExpired ? String(localized: "Sign in again", comment: "Ajustes: bajo Homebridge cuando su sesión se acabó")
                             : model.homebridgeName ?? String(localized: "Plugins for hundreds of brands", comment: "Ajustes: bajo Homebridge mientras no está conectado"),
                         on: model.homebridgeName != nil && !model.homebridgeExpired)
        }
        .buttonStyle(RowButtonStyle())
        RowDivider()
        NavigationLink(value: SettingsRoute.roborock) {
            FilaConexion(symbol: ConnectionLook.symbol("roborock"), tint: ConnectionLook.roborock, title: "Roborock",
                         detail: model.roborockNeedsSignIn ? String(localized: "Sign in again", comment: "Ajustes: bajo Homebridge cuando su sesión se acabó")
                             : model.roborockName ?? String(localized: "Robot vacuums from your Roborock app", comment: "Ajustes: bajo Roborock mientras no está conectado"),
                         on: model.roborockName != nil && !model.roborockNeedsSignIn)
        }
        .buttonStyle(RowButtonStyle())
        RowDivider()
        // Los televisores se enlazan en las conexiones del editor, como en Ajustes: esta hoja
        // se cierra y el editor se abre en su pantalla, sin dejar dos hojas peleándose.
        Button { abrirTelevisores() } label: {
            FilaConexion(symbol: "tv", tint: ConnectionLook.tv, title: String(localized: "TVs", comment: "Ajustes: el título de la conexión de televisores"),
                         detail: model.tvCount > 0
                             ? String(localized: "\(model.tvCount) paired", comment: "Ajustes: bajo Televisores; el marcador es cuántos televisores están enlazados")
                             : String(localized: "Android TV, Samsung, LG, Roku", comment: "Ajustes: bajo Televisores mientras ninguno está enlazado"),
                         on: model.tvCount > 0)
        }
        .buttonStyle(RowButtonStyle())
        RowDivider()
        FilaAppleHome()
        RowDivider()
        FilasMarcasDirectas(gestor: model.gestorProveedores)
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

    private func abrirTelevisores() {
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            model.openEditor(section: "service:tv")
        }
    }
}

import SwiftUI
import UniformTypeIdentifiers
import HouseCore

/// Qué casa se muestra, el enlace con el Mac y la cuenta de Smart Life.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var problem: String?
    @State private var confirmUnpair = false
    @State private var confirmSignOut = false
    @State private var newHome = false
    @State private var restoring: PlanStore.Earlier?
    @State private var confirmDeleteAll = false
    @State private var confirmDeleteAllAgain = false
    @State private var confirmDeleteCustom = false
    @State private var editandoCasa = false
    @State private var avisoEditarCasa = false
    /// Orden de «Tus casas» tal como lo dejó la persona con Editar. Solo
    /// ordena este listado; qué casa se muestra lo decide tocarla.
    @AppStorage("ordenCasasAjustes") private var ordenCasas = ""
    /// Apariencia: tema, estilo de la casa 3D y acento (Theme.swift).
    @AppStorage("apariencia.tema") private var temaApariencia = "oscuro"
    @AppStorage("apariencia.estiloCasa") private var estiloCasa = "realista"
    @AppStorage("apariencia.acento") private var acento = "#3d8bff"
    /// «Añadir conexión» abre su propia ventana; nada se despliega
    /// abajo en Ajustes.
    @State private var nuevaConexion = false
    /// Deslizamiento lateral de la fila de tu casa (swipe para eliminar).
    @State private var desplazamientoCasa: CGFloat = 0

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.settingsPath) {
            // Configuración limpia: cada zona es título, un solo
            // contenedor de cristal con filas tranquilas y, cuando
            // hace falta, un único botón principal. Nada de rejillas
            // de tarjetas tiradas: las tarjetas descriptivas viven
            // dentro de los flujos (nueva casa, añadir conexión).
            ScrollView {
                VStack(spacing: 30) {
                    casasSection
                    connectionsSection
                    macSection
                    #if SMART_LIFE
                    smartLifeSection
                    #endif
                    appSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .readableWidth()
            }
            .background(Theme.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .navigationDestination(for: SettingsRoute.self) { route in
                DestinoAjustes(ruta: route)
            }
            .confirmationDialog("Bring back \(restoring?.name ?? "")?", isPresented: Binding(
            get: { restoring != nil }, set: { if !$0 { restoring = nil } }), titleVisibility: .visible) {
            Button("Bring back") { if let home = restoring { model.restoreEarlier(home) }; restoring = nil }
        } message: {
                Text(restoreMessage)
            }
        }
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(Theme.esquema)
        // «Nueva casa» abre su ventana: tarjetas descriptivas con
        // cada vía (dispositivos, plano, ejemplos, LiDAR, IA).
        .sheet(isPresented: $newHome) { ConectarPrimeroView().environment(model) }
        .sheet(isPresented: $nuevaConexion) {
            VistaNuevaConexion().environment(model)
        }
        .sheet(isPresented: $editandoCasa) {
            EditarCasaView(
                nombre: model.customPlanName
                    ?? String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno"),
                direccion: model.customPlanDireccion ?? "",
                modo: model.customPlanModoEntorno)
            .environment(model)
        }
        .alert("Selecciona tu casa primero", isPresented: $avisoEditarCasa) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: "El nombre y la ubicación se editan sobre la casa que se está mostrando. Toca tu casa en el listado y vuelve a deslizarla.")
        }
        .confirmationDialog(
            "¿Eliminar \(model.customPlanName ?? "tu casa")?",
            isPresented: $confirmDeleteCustom, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { model.removeCustomPlan() }
        } message: {
            Text(verbatim: "Se borra el plano de tu casa de este teléfono y se muestra un ejemplo. Las casas anteriores guardadas no se tocan.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do { try model.importPlan(from: try result.get()) }
            catch { problem = error.localizedDescription }
        }
        .alert("Could not open this floor plan", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    // MARK: - Tus casas

    /// Una casa del listado: la propia (si la hay) y los ejemplos.
    private struct CasaListada: Identifiable {
        let id: String
        let name: String
        let detail: String
        let symbol: String
        let tint: Color
        var esPropia: Bool { id == "custom" }
    }

    /// La misma lista que el desplegable de casas: una sola
    /// fuente (AppModel.listaCasasUnica), mismos nombres y orden.
    private var casasListadas: [CasaListada] {
        model.listaCasasUnica().map { casa in
            let esPropia = casa.id == "custom"
            let esProveedor = casa.id.hasPrefix("proveedor:")
            let esAnterior = casa.id.hasPrefix("anterior:")
            return CasaListada(
                id: casa.id, name: casa.nombre,
                detail: esPropia
                    ? [ubicacionCasaPropia, customPlanDetail]
                        .compactMap { $0 }.joined(separator: " · ")
                    : casa.detalle,
                symbol: esPropia ? "house.fill"
                    : esProveedor ? "link"
                    : esAnterior ? "clock.arrow.circlepath"
                    : casa.id == "home" ? "building.2.fill"
                    : casa.id == "studio"
                        ? "square.split.bottomrightquarter.fill" : "stairs",
                tint: esPropia ? Theme.warm : Theme.accent)
        }
    }

    /// La ubicación escrita en el plano propio. Solo se puede leer cuando
    /// es la casa mostrada: el modelo no expone el plano guardado si se
    /// está viendo un ejemplo, y no se inventa el dato.
    private var ubicacionCasaPropia: String? {
        if model.activePlan == "custom",
           let texto = model.currentPlan?["location"] as? String,
           !texto.trimmingCharacters(in: .whitespaces).isEmpty {
            return texto
        }
        return model.customPlanDireccion
    }

    /// Tus casas: la lista compacta en un solo contenedor y un
    /// único botón, «Nueva casa». Importar y las casas anteriores
    /// son enlaces tranquilos bajo el botón, no más tarjetas.
    private var casasSection: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Tus casas")
            Card {
                ForEach(Array(casasListadas.enumerated()), id: \.element.id) { indice, casa in
                    if indice > 0 { RowDivider() }
                    filaCasa(casa)
                }
            }
            Button { newHome = true } label: { Label("New home", systemImage: "plus") }
                .buttonStyle(PrimaryButtonStyle())
            HStack(spacing: 18) {
                Button { importing = true } label: {
                    Label("Import file", systemImage: "square.and.arrow.down")
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 6)
            footnote(model.hasCustomPlan
                ? "Toca una casa para mostrarla. En el menú de tu casa editas su nombre y ubicación, la reordenas o la eliminas; también puedes deslizarla a la izquierda para eliminarla. Los ejemplos vienen con la app y no se pueden borrar."
                : "Toca un ejemplo para verlo, o crea tu casa con el botón. También puedes enlazar un Mac o PC y la dibujada allí llega sola.")
        }
    }

    /// Reordena «Tus casas» desde el menú de una casa; el orden
    /// guardado es el que se enseña al volver.
    private func moverCasa(_ casa: CasaListada, pasos: Int) {
        var ids = casasListadas.map(\.id)
        guard let desde = ids.firstIndex(of: casa.id) else { return }
        let hasta = min(max(desde + pasos, 0), ids.count - 1)
        guard hasta != desde else { return }
        ids.move(fromOffsets: IndexSet(integer: desde),
                 toOffset: hasta > desde ? hasta + 1 : hasta)
        withAnimation(.snappy) { ordenCasas = ids.joined(separator: ",") }
    }

    /// Una fila de la lista: tocar muestra la casa; el menú edita,
    /// reordena y elimina; tu casa además se desliza a la izquierda
    /// para eliminar (con la misma confirmación que el menú).
    private func filaCasa(_ casa: CasaListada) -> some View {
        let activa = model.activePlan == casa.id
        return ZStack(alignment: .trailing) {
            if casa.esPropia {
                Button(role: .destructive) {
                    withAnimation(.snappy) { desplazamientoCasa = 0 }
                    confirmDeleteCustom = true
                } label: {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 76)
                        .frame(maxHeight: .infinity)
                        .background(Theme.red)
                }
                .accessibilityLabel("Eliminar mi casa")
                .opacity(desplazamientoCasa < -8 ? 1 : 0)
            }
            HStack(spacing: 12) {
                Button {
                    if casa.id.hasPrefix("proveedor:") {
                        model.settingsPath = [.casasProveedores]
                    } else if casa.id.hasPrefix("anterior:") {
                        restoring = model.earlierHomes.first {
                            "anterior:\($0.id)" == casa.id
                        }
                    } else {
                        model.selectPlan(casa.id)
                    }
                } label: {
                    HStack(spacing: 14) {
                        IconBadge(symbol: casa.symbol, tint: casa.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 7) {
                                Text(verbatim: casa.name)
                                    .font(.system(size: 16.5, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                if activa {
                                    EtiquetaEstado(texto: "En pantalla",
                                                   tint: Theme.green)
                                }
                            }
                            Text(verbatim: casa.detail)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.muted)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: activa ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(activa ? Theme.accent : Theme.faint)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(activa ? .isSelected : [])
                Menu {
                    if casa.esPropia {
                        Button { abrirEditorCasa() } label: {
                            Label("Nombre y ubicación", systemImage: "pencil")
                        }
                    }
                    Button { moverCasa(casa, pasos: -1) } label: {
                        Label("Subir", systemImage: "arrow.up")
                    }
                    Button { moverCasa(casa, pasos: 1) } label: {
                        Label("Bajar", systemImage: "arrow.down")
                    }
                    if casa.esPropia {
                        Divider()
                        Button(role: .destructive) {
                            confirmDeleteCustom = true
                        } label: {
                            Label("Eliminar mi casa", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Opciones de \(casa.name)")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(minHeight: 66)
            .background(activa ? Theme.accent.opacity(0.10) : Color.clear)
            .offset(x: casa.esPropia ? desplazamientoCasa : 0)
            .gesture(casa.esPropia ? gestoDeslizarCasa : nil)
        }
        .clipped()
        .contextMenu {
            if casa.esPropia {
                Button { abrirEditorCasa() } label: {
                    Label("Nombre y ubicación", systemImage: "pencil")
                }
                Button(role: .destructive) { confirmDeleteCustom = true } label: {
                    Label("Eliminar mi casa", systemImage: "trash")
                }
            } else {
                Text(verbatim: "Ejemplo incluido en la app: no se puede renombrar ni borrar.")
            }
        }
    }

    /// Swipe a la izquierda sobre tu casa: revela Eliminar y se
    /// queda abierto; deslizar de vuelta o tocar fuera de él lo cierra.
    private var gestoDeslizarCasa: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { valor in
                guard abs(valor.translation.width) > abs(valor.translation.height)
                else { return }
                desplazamientoCasa = min(0, max(-76, valor.translation.width))
            }
            .onEnded { valor in
                withAnimation(.snappy) {
                    desplazamientoCasa = valor.translation.width < -38 ? -76 : 0
                }
            }
    }

    private func abrirEditorCasa() {
        // Nombre y ubicación viven en el plano mostrado; si se está
        // viendo un ejemplo, primero hay que mostrar la casa propia.
        if model.activePlan == "custom" { editandoCasa = true }
        else { avisoEditarCasa = true }
    }


    private var restoreMessage: String {
        guard let mac = model.macName else {
            return Device.isPad
                ? String(localized: "It becomes this iPad's home again. The one here now is kept among the earlier homes.")
                : String(localized: "It becomes this iPhone's home again. The one here now is kept among the earlier homes.")
        }
        return Device.isPad
            ? String(localized: "It becomes the home on this iPad and on \(mac). The one here now is kept among the earlier homes.", comment: "El marcador es el nombre del ordenador enlazado")
            : String(localized: "It becomes the home on this iPhone and on \(mac). The one here now is kept among the earlier homes.", comment: "El marcador es el nombre del ordenador enlazado")
    }

    private var customPlanDetail: String {
        let devices = model.linkedDevices == 0 ? String(localized: "No real devices linked", comment: "Ajustes: bajo la casa propia del usuario")
            : String(localized: "\(model.linkedDevices) real devices linked", comment: "Ajustes: bajo la casa propia del usuario")
        return model.activePlan == "custom" ? devices : String(localized: "Your home", comment: "Ajustes: bajo la casa propia del usuario mientras se muestra una demostración")
    }

    /// La fila tranquila de un contenedor: icono, título y detalle,
    /// sin chevron y sin marco propio.
    private func filaTranquila(symbol: String, tint: Color, title: String,
                               detail: String, badge: String? = nil,
                               valor: String? = nil, on: Bool = false) -> some View {
        HStack(spacing: 14) {
            IconBadge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(verbatim: title)
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let badge { EtiquetaEstado(texto: badge) }
                }
                if !detail.isEmpty {
                    HStack(spacing: 7) {
                        if on { StatusDot(color: Theme.green) }
                        Text(verbatim: detail)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            Spacer(minLength: 8)
            if let valor {
                Text(verbatim: valor)
                    .font(.system(size: 14.5))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 66)
        .contentShape(Rectangle())
    }

    private var quickActionsDetail: String {
        let names = model.quickActions.chosen.compactMap(model.quickActions.lookup).map(\.title)
        return names.isEmpty ? String(localized: "None", comment: "Ajustes: ninguna acción rápida elegida") : names.joined(separator: " · ")
    }

    // MARK: - Mac

    private var macSection: some View {
        VStack(spacing: 10) {
            SectionTitle("Mac or PC")
            if let name = model.macName {
                Card {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "laptopcomputer", tint: Theme.accent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                            HStack(spacing: 7) {
                                StatusDot(color: syncColor, pulsing: syncPulsing)
                                Text(syncText).font(.system(size: 13)).foregroundStyle(Theme.muted)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 64)
                    if case .failed(let reason) = model.syncStatus {
                        RowDivider()
                        Text(reason)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                }
                Button { model.syncNow() } label: { Label("Sync now", systemImage: "arrow.triangle.2.circlepath") }
                    .buttonStyle(SecondaryButtonStyle())
                Button { confirmUnpair = true } label: { Text("Unpair") }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                .confirmationDialog("Unpair from \(name)?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                    Button("Unpair", role: .destructive) { model.unpair() }
                } message: {
                    Text(Device.isPad ? String(localized: "The floor plan stays on this iPad but no longer follows the computer.")
                         : String(localized: "The floor plan stays on this iPhone but no longer follows the computer."))
                }
                footnote(String(localized: "Changes saved on either one reach the other while both are on the same Wi-Fi: the floor plan, device links, Home Assistant, Hue, Homebridge and Roborock."))
            } else {
                Card(padding: 16) {
                    HStack(alignment: .top, spacing: 14) {
                        IconBadge(symbol: "laptopcomputer.and.iphone", tint: Theme.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Optional: a Mac or PC").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                            Text("Pair with House Control on a Mac or PC and your home — rooms, lamps, device links, connections — stays the same on both, whichever one you edit.")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                NavigationLink(value: SettingsRoute.pairing) {
                    Label("Pair with Mac or PC", systemImage: "qrcode.viewfinder")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private var syncColor: Color {
        switch model.syncStatus {
        case .connected: Theme.green
        case .failed: Theme.red
        default: Theme.warm
        }
    }

    private var syncPulsing: Bool {
        switch model.syncStatus {
        case .searching, .connecting: true
        default: false
        }
    }

    private var syncText: String {
        switch model.syncStatus {
        case .connected: return String(localized: "Connected · up to date", comment: "Ajustes: el estado de sincronización del ordenador enlazado")
        case .connecting: return String(localized: "Connecting…", comment: "Ajustes: el estado de sincronización del ordenador enlazado")
        case .failed: return String(localized: "Not syncing", comment: "Ajustes: el estado de sincronización del ordenador enlazado")
        default:
            guard let last = model.lastSync else { return String(localized: "Looking for it on this Wi-Fi…", comment: "Ajustes: buscando el ordenador enlazado") }
            return String(localized: "Last synced \(last.formatted(.relative(presentation: .named)))", comment: "Ajustes: el estado de sincronización del ordenador enlazado; el marcador es un tiempo relativo como «hace 5 minutos» o «ayer»")
        }
    }

    // MARK: - Smart Life

    #if SMART_LIFE
    private var smartLifeSection: some View {
        VStack(spacing: 10) {
            SectionTitle("Smart Life")
            if model.smartLifeConnected && model.smartLifeExpired {
                Card(padding: 16) {
                    HStack(alignment: .top, spacing: 14) {
                        IconBadge(symbol: "exclamationmark.triangle.fill", tint: Theme.red)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Sign-in expired").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                            Text(Device.isPad
                                 ? String(localized: "Smart Life no longer accepts this iPad's sign-in, so lights and air conditioners can't be switched. Scan the QR code again to reconnect; your floor plan and links stay as they are.")
                                 : String(localized: "Smart Life no longer accepts this iPhone's sign-in, so lights and air conditioners can't be switched. Scan the QR code again to reconnect; your floor plan and links stay as they are."))
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                NavigationLink(value: SettingsRoute.smartLife) {
                    Label("Reconnect Smart Life", systemImage: "qrcode")
                }
                .buttonStyle(SecondaryButtonStyle())
            } else if model.smartLifeConnected {
                Card {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "checkmark.seal.fill", tint: Theme.green)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.smartLifeAccount.isEmpty ? String(localized: "Signed in", comment: "Ajustes: cuenta Smart Life cuando su nombre es desconocido") : model.smartLifeAccount)
                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Text(model.linkedDevices == 0 ? String(localized: "No devices linked in this floor plan")
                                 : String(localized: "Controlling \(model.linkedDevices) devices", comment: "Ajustes: bajo la cuenta Smart Life; cuántos dispositivos del plano conmuta"))
                                .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 64)
                }
                Button { confirmSignOut = true } label: { Text("Sign out") }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.red))
                    .confirmationDialog("Sign out of Smart Life?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                        Button("Sign out", role: .destructive) { model.signOut() }
                    } message: {
                        Text(Device.isPad ? String(localized: "Lights and air conditioners go back to being simulated on this iPad.")
                             : String(localized: "Lights and air conditioners go back to being simulated on this iPhone."))
                    }
            } else {
                Card(padding: 16) {
                    HStack(alignment: .top, spacing: 14) {
                        IconBadge(symbol: "lightbulb.2.fill", tint: Theme.warm)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Not signed in").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                            Text("Sign in with your Smart Life or Tuya Smart account and the lamps and air conditioners linked to it in your floor plan become the real ones.")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                NavigationLink(value: SettingsRoute.smartLife) {
                    Label("Connect Smart Life", systemImage: "link")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }
    #endif

    // MARK: - Conexiones

    /// Conexiones: el listado de las que ya hay y un único botón,
    /// «Añadir conexión», que abre una ventana nueva con todas las
    /// marcas juntas. Nada se despliega abajo: al salir de la
    /// ventana se vuelve a este listado, ya con la nueva dentro.
    private var connectionsSection: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Conexiones")
            Card {
                NavigationLink(value: SettingsRoute.casasProveedores) {
                    filaTranquila(symbol: "house.fill", tint: Theme.warm,
                                  title: "Casas y dispositivos",
                                  detail: "Enlaza casas de tus cuentas a tu plano y asigna habitaciones",
                                  on: model.gestorProveedores.algunaConectada)
                }
                .buttonStyle(RowButtonStyle())
                ForEach(conexionesListadas) { conexion in
                    RowDivider()
                    NavigationLink(value: conexion.ruta) {
                        filaTranquila(symbol: conexion.symbol, tint: conexion.tint,
                                      title: conexion.title,
                                      detail: conexion.detail, on: conexion.on)
                    }
                    .buttonStyle(RowButtonStyle())
                }
                if conexionesListadas.isEmpty {
                    RowDivider()
                    filaTranquila(symbol: "link", tint: Theme.muted,
                                  title: "Sin conexiones todavía",
                                  detail: "Añade la primera con el botón de abajo")
                }
            }
            Button { nuevaConexion = true } label: {
                Label("Añadir conexión", systemImage: "plus")
            }
            .buttonStyle(PrimaryButtonStyle())
            footnote(homeKitFootnote)
        }
    }

    /// Una conexión ya existente del listado de Ajustes.
    private struct ConexionListada: Identifiable {
        let id: String
        let ruta: SettingsRoute
        let symbol: String
        let tint: Color
        let title: String
        let detail: String
        let on: Bool
    }

    /// Las conexiones que ya hay: marcas directas conectadas o
    /// configuradas y los servicios clásicos enlazados. Las que no
    /// están solo aparecen dentro de la ventana de añadir.
    private var conexionesListadas: [ConexionListada] {
        var lista: [ConexionListada] = []
        for marca in model.gestorProveedores.marcas
        where model.gestorProveedores.estaConectada(marca)
            || model.gestorProveedores.estaConfigurada(marca) {
            lista.append(ConexionListada(
                id: "proveedor-\(marca.rawValue)",
                ruta: .proveedor(marca),
                symbol: AspectoMarca.simbolo(marca),
                tint: AspectoMarca.tinte(marca),
                title: marca.displayName,
                detail: model.gestorProveedores.textoEstado(marca),
                on: model.gestorProveedores.estaConectada(marca)))
        }
        if let nombre = model.homeAssistantName {
            lista.append(ConexionListada(
                id: "homeAssistant", ruta: .homeAssistant,
                symbol: "server.rack", tint: ConnectionLook.homeAssistant,
                title: "Home Assistant", detail: nombre, on: true))
        }
        if let nombre = model.hueName {
            lista.append(ConexionListada(
                id: "hue", ruta: .hue, symbol: "lightbulb.led.fill",
                tint: ConnectionLook.hue, title: "Philips Hue",
                detail: nombre, on: true))
        }
        if let nombre = model.homebridgeName {
            lista.append(ConexionListada(
                id: "homebridge", ruta: .homebridge,
                symbol: ConnectionLook.symbol("homebridge"),
                tint: ConnectionLook.homebridge, title: "Homebridge",
                detail: model.homebridgeExpired
                    ? String(localized: "Sign in again", comment: "Ajustes: bajo Homebridge cuando su sesión se acabó")
                    : nombre,
                on: !model.homebridgeExpired))
        }
        if let nombre = model.roborockName {
            lista.append(ConexionListada(
                id: "roborock", ruta: .roborock,
                symbol: ConnectionLook.symbol("roborock"),
                tint: ConnectionLook.roborock, title: "Roborock",
                detail: model.roborockNeedsSignIn
                    ? String(localized: "Sign in again", comment: "Ajustes: bajo Homebridge cuando su sesión se acabó")
                    : nombre,
                on: !model.roborockNeedsSignIn))
        }
        #if SMART_LIFE
        if model.smartLifeConnected {
            lista.append(ConexionListada(
                id: "smartLife", ruta: .smartLife,
                symbol: ConnectionLook.symbol("smartlife"),
                tint: ConnectionLook.smartLife, title: "Smart Life",
                detail: model.smartLifeExpired
                    ? String(localized: "Sign in again", comment: "Ajustes: bajo Homebridge cuando su sesión se acabó")
                    : model.smartLifeAccount,
                on: !model.smartLifeExpired))
        }
        #endif
        return lista
    }

    private var homeKitFootnote: String {
        if case .ready = model.homeKit, model.macName != nil {
            return Device.isPad
                ? String(localized: "This iPad switches your Apple Home devices; your paired computer lists them for its editor, but only the iPad app may use HomeKit.")
                : String(localized: "This iPhone switches your Apple Home devices; your paired computer lists them for its editor, but only the iPhone app may use HomeKit.")
        }
        return String(localized: "Home Assistant, Hue, Homebridge and Roborock set up here or on your paired computer work on both, shared over your encrypted link.")
    }

    /// Una fila de Apariencia: título y opciones en cápsulas; al
    /// tocar una se guarda y la casa 3D se recarga con ella.
    private func selectorApariencia(symbol: String, titulo: String,
                                    opciones: [(String, String)],
                                    valor: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                IconBadge(symbol: symbol, tint: Theme.accent)
                Text(verbatim: titulo)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
            }
            // Scroll horizontal: las cápsulas nunca se aplastan ni
            // parten la palabra («Realist/a»); cada una mide lo que
            // mide su texto en una línea y el resto desplaza.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(opciones, id: \.0) { opcion in
                        Button {
                            valor.wrappedValue = opcion.0
                            model.aplicarApariencia()
                        } label: {
                            Text(verbatim: opcion.1)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(valor.wrappedValue == opcion.0
                                                 ? Theme.onAccent : Theme.text)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .background(valor.wrappedValue == opcion.0
                                            ? AnyShapeStyle(Theme.accentStrong)
                                            : AnyShapeStyle(Theme.surfaceHigh),
                                            in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(valor.wrappedValue == opcion.0
                                                ? .isSelected : [])
                    }
                }
                .padding(.leading, 66)
                .padding(.trailing, 14)
            }
            .padding(.horizontal, -14)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - App

    /// La app en un solo contenedor de filas tranquilas: idioma,
    /// acciones rápidas, acceso IA, salud de conexiones, versión,
    /// privacidad, enlaces y, al final, eliminar todo. Sin rejilla
    /// de tarjetas ni botones sueltos.
    private var appSection: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "App")
            Card {
                selectorApariencia(
                    symbol: "circle.lefthalf.filled", titulo: "Tema",
                    opciones: [("oscuro", "Oscuro"), ("sepia", "Sepia"), ("claro", "Claro")],
                    valor: $temaApariencia)
                RowDivider()
                selectorApariencia(
                    symbol: "house.fill", titulo: "Casa 3D",
                    opciones: [("arcilla", "Arcilla blanca"), ("realista", "Realista"),
                               ("original", "Original cálido"), ("contraste", "Alto contraste")],
                    valor: $estiloCasa)
                RowDivider()
                // Título en su fila y círculos debajo: en una sola
                // fila el título se partía («Color/de/acento»).
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "paintpalette.fill", tint: Theme.accent)
                        Text(verbatim: "Color de acento")
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                    }
                    HStack(spacing: 12) {
                        ForEach(["#3d8bff", "#ff7a59", "#ffb46b", "#4ade80",
                                 "#c084fc", "#f472b6"], id: \.self) { hex in
                            Button {
                                acento = hex
                                model.aplicarApariencia()
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex) ?? Theme.accent)
                                    .frame(width: 28, height: 28)
                                    .overlay(Circle().strokeBorder(
                                        Theme.text.opacity(acento == hex ? 0.9 : 0),
                                        lineWidth: 2))
                                    .frame(width: 36, height: 36)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: "Acento \(hex)"))
                            .accessibilityAddTraits(acento == hex
                                                    ? .isSelected : [])
                        }
                    }
                    .padding(.leading, 52)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                RowDivider()
                NavigationLink(value: SettingsRoute.language) {
                    LanguageRow { detalle in
                        filaTranquila(symbol: "character.bubble.fill", tint: Theme.accent,
                                      title: String(localized: "Language", comment: "Ajustes: el idioma de la app"),
                                      detail: "", valor: detalle)
                    }
                }
                .buttonStyle(RowButtonStyle())
                RowDivider()
                NavigationLink(value: SettingsRoute.quickActions) {
                    filaTranquila(symbol: "hand.tap.fill", tint: Theme.warm,
                                  title: String(localized: "Quick Actions"),
                                  detail: quickActionsDetail)
                }
                .buttonStyle(RowButtonStyle())
                RowDivider()
                NavigationLink(value: SettingsRoute.accesoIA) {
                    filaTranquila(symbol: "sparkles", tint: Theme.accent,
                                  title: String(localized: "AI Access"),
                                  detail: model.accesoIA.isLive
                                      ? String(localized: "On — link live on this Wi-Fi", comment: "Settings: under AI Access while live")
                                      : String(localized: "Off — your assistant cannot reach this home", comment: "Settings: under AI Access while off"),
                                  on: model.accesoIA.isLive)
                }
                .buttonStyle(RowButtonStyle())
                RowDivider()
                NavigationLink(value: SettingsRoute.saludConexiones) {
                    filaTranquila(symbol: "heart.text.square.fill", tint: Theme.green,
                                  title: "Salud de conexiones",
                                  detail: model.gestorProveedores.saludPorMarca.isEmpty
                                      ? "Estado por marca y diagnóstico para soporte"
                                      : model.gestorProveedores.informeSalud(
                                          plataforma: "", versionApp: "").resumen,
                                  on: model.gestorProveedores.algunaConectada)
                }
                .buttonStyle(RowButtonStyle())
                RowDivider()
                filaTranquila(symbol: "info.circle.fill", tint: Theme.muted,
                              title: String(localized: "Version"),
                              detail: "", valor: version)
                RowDivider()
                filaTranquila(symbol: "hand.raised.fill", tint: Theme.green,
                              title: String(localized: "Privacy"),
                              detail: String(localized: "No account, no analytics", comment: "Ajustes › Acerca de: junto a Privacidad"))
                RowDivider()
                webRow(About.website, symbol: "globe", tint: Theme.accent,
                       title: String(localized: "Website", comment: "Ajustes › Acerca de: enlace a la web de la app"),
                       detail: String(localized: "Features, help and the Mac app", comment: "Ajustes › Acerca de: bajo Web"))
                RowDivider()
                webRow(About.privacy, symbol: "lock.shield.fill", tint: Theme.green,
                       title: String(localized: "Privacy Policy"),
                       detail: String(localized: "Nothing is collected", comment: "Ajustes › Acerca de: bajo Política de privacidad"))
                RowDivider()
                webRow(About.support, symbol: "questionmark.circle.fill", tint: Theme.warm,
                       title: String(localized: "Support", comment: "Ajustes › Acerca de: enlace a la página de soporte"),
                       detail: String(localized: "Questions and problems", comment: "Ajustes › Acerca de: bajo Soporte"))
                RowDivider()
                Button(role: .destructive) { confirmDeleteAll = true } label: {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "trash.fill", tint: Theme.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Delete everything", comment: "Ajustes: botón que devuelve la app a como recién instalada"))
                                .font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.red)
                            Text(String(localized: "Back to a brand-new app", comment: "Ajustes: bajo Eliminar todo"))
                                .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                        }
                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 66)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
            }
            footnote(String(localized: "Press and hold the app icon for Quick Actions. Widgets and Control Center buttons are added from the Home Screen and Control Center."))
            footnote(String(localized: "Show your assistant (Claude, ChatGPT…) photos of a room in its own app and it can rebuild the room here through a private link on this Wi-Fi. House Control has no AI of its own.",
                            comment: "Settings: under AI Access"))
            footnote(privacyFootnote)
            footnote(String(localized: "Deletes your homes and floor plans, linked devices, brand sessions and credentials, the link with your Mac and every setting on this iPhone. Your brand accounts and their official apps are not touched.", comment: "Ajustes: bajo Eliminar todo, qué se pierde"))
        }
        .alert(String(localized: "Delete everything?", comment: "Confirmación de Eliminar todo"),
               isPresented: $confirmDeleteAll) {
            Button(String(localized: "Cancel", comment: "Cancelar"), role: .cancel) {}
            Button(String(localized: "Continue", comment: "Seguir con Eliminar todo"), role: .destructive) {
                confirmDeleteAllAgain = true
            }
        } message: {
            Text(String(localized: "Your homes, floor plans, linked devices, brand sessions and credentials, the link with your Mac and every setting will be deleted from this iPhone. This cannot be undone.", comment: "Confirmación de Eliminar todo: qué se pierde"))
        }
        .alert(String(localized: "Really delete everything?", comment: "Segunda confirmación de Eliminar todo"),
               isPresented: $confirmDeleteAllAgain) {
            Button(String(localized: "Cancel", comment: "Cancelar"), role: .cancel) {}
            Button(String(localized: "Delete everything", comment: "Ajustes: botón que devuelve la app a como recién instalada"), role: .destructive) {
                Task { await model.eliminarTodo() }
            }
        } message: {
            Text(String(localized: "The app will go back to how it was when first installed. Your brand accounts and their official apps stay as they are.", comment: "Segunda confirmación de Eliminar todo"))
        }
    }

    private var privacyFootnote: String {
        switch (AppModel.includesSmartLife, Device.isPad) {
        case (true, false): String(localized: "House Control talks to your own devices: Tuya's servers for Smart Life, your Home Assistant, your Hue Bridge, your Homebridge, Roborock's servers for your robot vacuums, Apple Home, the clouds of the direct brands you connect (Aqara, Tapo, Xiaomi, Ring, SmartThings, 4HEAT and Ariston NET), and your paired computer. Casa completa queries public mapping (Catastro, CartoCiudad and OpenStreetMap) only when you search, and AI Access only listens on your Wi-Fi while you keep it on. Nothing else leaves this iPhone.")
        case (true, true): String(localized: "House Control talks to your own devices: Tuya's servers for Smart Life, your Home Assistant, your Hue Bridge, your Homebridge, Roborock's servers for your robot vacuums, Apple Home, the clouds of the direct brands you connect (Aqara, Tapo, Xiaomi, Ring, SmartThings, 4HEAT and Ariston NET), and your paired computer. Casa completa queries public mapping (Catastro, CartoCiudad and OpenStreetMap) only when you search, and AI Access only listens on your Wi-Fi while you keep it on. Nothing else leaves this iPad.")
        case (false, false): String(localized: "House Control talks to your own devices: your Home Assistant, your Hue Bridge, your Homebridge, Roborock's servers for your robot vacuums, Apple Home, the clouds of the direct brands you connect (Aqara, Tapo, Xiaomi, Ring, SmartThings, 4HEAT and Ariston NET), and your paired computer. Casa completa queries public mapping (Catastro, CartoCiudad and OpenStreetMap) only when you search, and AI Access only listens on your Wi-Fi while you keep it on. Nothing else leaves this iPhone.")
        case (false, true): String(localized: "House Control talks to your own devices: your Home Assistant, your Hue Bridge, your Homebridge, Roborock's servers for your robot vacuums, Apple Home, the clouds of the direct brands you connect (Aqara, Tapo, Xiaomi, Ring, SmartThings, 4HEAT and Ariston NET), and your paired computer. Casa completa queries public mapping (Catastro, CartoCiudad and OpenStreetMap) only when you search, and AI Access only listens on your Wi-Fi while you keep it on. Nothing else leaves this iPad.")
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"
    }

    /// Una fila tranquila que abre una página web en el navegador.
    private func webRow(_ url: URL, symbol: String, tint: Color, title: String, detail: String) -> some View {
        Link(destination: url) {
            filaTranquila(symbol: symbol, tint: tint, title: title, detail: detail)
                .overlay(alignment: .trailing) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.faint)
                        .padding(.trailing, 14)
                }
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityHint("Opens in Safari")
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Editar tu casa: el nombre es tuyo y la dirección un campo
/// secundario bajo él. Con la dirección se busca en CartoCiudad y
/// el Catastro devuelve la referencia, el modelo 3D bruto exterior
/// con los locales que componen el inmueble y la calle real; tú
/// eliges si la casa se ve en su edificio sobre esa calle o a ras
/// de tierra como siempre. Lo dibujado no se toca.
struct EditarCasaView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var nombre: String
    @State private var direccion: String
    @State private var modo: Catastro.ModoEntorno
    @State private var candidatos: [Catastro.Candidato] = []
    @State private var casa: Catastro.CasaCompleta?
    @State private var vivienda: Catastro.Vivienda?
    @State private var buscando = false
    @State private var problema: String?
    @State private var confirmarEliminar = false
    @FocusState private var foco: Bool

    init(nombre: String, direccion: String,
         modo: Catastro.ModoEntorno) {
        _nombre = State(initialValue: nombre)
        _direccion = State(initialValue: direccion)
        _modo = State(initialValue: modo)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Card(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            InputField(title: "Nombre", text: $nombre,
                                       prompt: String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno"),
                                       focused: foco) {
                                TextField("", text: $nombre)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.words)
                                    .focused($foco)
                                    .submitLabel(.next)
                            }
                            InputField(title: "Dirección (opcional)",
                                       text: $direccion,
                                       prompt: "Calle, número, municipio…",
                                       focused: false) {
                                TextField("", text: $direccion)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.words)
                                    .submitLabel(.search)
                                    .onSubmit(buscar)
                                    .onChange(of: direccion) { _, nueva in
                                        // Otra dirección, otro inmueble:
                                        // lo resuelto ya no vale. La que
                                        // devuelve el Catastro al elegir
                                        // un candidato sí vale.
                                        if nueva != casa?.direccion {
                                            casa = nil
                                            vivienda = nil
                                            candidatos = []
                                        }
                                    }
                            }
                            if !direccion.trimmingCharacters(
                                in: .whitespaces).isEmpty {
                                Button { buscar() } label: {
                                    Label("Buscar en el Catastro",
                                          systemImage: "magnifyingglass")
                                }
                                .buttonStyle(.bordered)
                                .disabled(buscando)
                            }
                            if buscando {
                                ProgressView(
                                    "Buscando en la cartografía pública…")
                            }
                            if let problema {
                                Text(problema)
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.red)
                            }
                        }
                    }
                    if !candidatos.isEmpty { listaCandidatos }
                    if let casa { resumen(casa) }
                    if let casa, casa.viviendas.count > 1 {
                        listaViviendas(casa)
                    }
                    Card(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Cómo se ve tu casa")
                                .font(.system(size: 15.5,
                                              weight: .semibold))
                                .foregroundStyle(Theme.text)
                            Picker("Cómo se ve tu casa", selection: $modo) {
                                ForEach(Catastro.ModoEntorno.allCases,
                                        id: \.self) { opcion in
                                    Text(opcion.etiqueta).tag(opcion)
                                }
                            }
                            .pickerStyle(.segmented)
                            Text(modo == .realista
                                ? "En su planta, dentro del edificio del Catastro, con la calle real, los vecinos y los árboles alrededor."
                                : "A ras de tierra, como hasta ahora, sin edificio ni calle aunque pongas la dirección.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    Footnote(text: "La dirección se guarda en tu plano como dato secundario, nunca como nombre, y viaja con él a tu ordenador enlazado. Solo se envía a CartoCiudad y al Catastro cuando pulsas Buscar. \(Catastro.CasaCompleta.atribucion)")
                    Button { guardar() } label: {
                        Label("Guardar", systemImage: "checkmark")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(nombre.trimmingCharacters(
                        in: .whitespaces).isEmpty || buscando)
                    Button(role: .destructive) {
                        Haptics.shared.play("medium")
                        confirmarEliminar = true
                    } label: {
                        Label("Eliminar esta casa", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .tint(Theme.red)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .readableWidth()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("Tu casa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .confirmationDialog(
            "¿Eliminar \(nombre)?",
            isPresented: $confirmarEliminar, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                model.removeCustomPlan()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: "Se borra el plano de tu casa de este teléfono y se muestra un ejemplo. Las casas anteriores guardadas no se tocan.")
        }
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
        .preferredColorScheme(Theme.esquema)
    }

    private var listaCandidatos: some View {
        Card {
            ForEach(Array(candidatos.enumerated()),
                    id: \.element.id) { indice, candidato in
                if indice > 0 { RowDivider() }
                Button { elegir(candidato) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(candidato.direccion)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text([candidato.codigoPostal, candidato.municipio]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
            }
        }
    }

    /// Lo que el Catastro devuelve de esa dirección, de un vistazo.
    private func resumen(_ casa: Catastro.CasaCompleta) -> some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Encontrado en el Catastro",
                      systemImage: "checkmark.circle.fill")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Theme.green)
                Text("Referencia \(casa.referencia)")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.muted)
                if let edificio = casa.edificios.first,
                   let plantas = edificio.plantas {
                    Text("Edificio de " + textoCantidad(plantas, singular: "planta", plural: "plantas")
                        + (edificio.uso.map { " · \($0)" } ?? "")
                        + (edificio.ano.map { " · \($0)" } ?? ""))
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.muted)
                }
                if !casa.viviendas.isEmpty {
                    Text(casa.viviendas.count == 1
                        ? "1 local compone el inmueble"
                        : "\(casa.viviendas.count) locales componen el inmueble")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.muted)
                }
                if let calle = Catastro.calleDeDireccion(casa.direccion) {
                    Text("Calle real: \(calle), con "
                        + textoCantidad(casa.vecinos.count,
                                        singular: "edificio vecino",
                                        plural: "edificios vecinos")
                        + " y "
                        + textoCantidad(casa.arboles.count,
                                        singular: "árbol",
                                        plural: "árboles")
                        + " alrededor")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.muted)
                }
                ForEach(casa.avisos, id: \.self) { aviso in
                    Text(aviso)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.warm)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Piso y puerta entre los locales del inmueble.
    private func listaViviendas(_ casa: Catastro.CasaCompleta) -> some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "¿Cuál es tu vivienda?")
            Card {
                ForEach(Array(casa.viviendas.enumerated()),
                        id: \.element.id) { indice, local in
                    if indice > 0 { RowDivider() }
                    Button { vivienda = local } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(local.etiqueta)
                                    .font(.system(size: 15.5,
                                                  weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                Text([local.uso,
                                      local.superficie.map {
                                          "\(Int($0)) m²"
                                      }]
                                    .compactMap { $0 }
                                    .joined(separator: " · "))
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: vivienda?.id == local.id
                                ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22))
                                .foregroundStyle(vivienda?.id == local.id
                                    ? Theme.accent : Theme.faint)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
        }
    }

    private func buscar() {
        let texto = direccion.trimmingCharacters(in: .whitespaces)
        guard !texto.isEmpty, !buscando else { return }
        buscando = true
        problema = nil
        Task { @MainActor in
            defer { buscando = false }
            do {
                if Catastro.pareceReferencia(texto) {
                    casa = try await Catastro.casaCompleta(
                        referencia: texto)
                    direccion = casa?.direccion ?? texto
                    candidatos = []
                } else {
                    candidatos = try await Catastro.buscarDireccion(texto)
                    if candidatos.count == 1, let unico = candidatos.first {
                        elegir(unico)
                    }
                }
                vivienda = casa?.viviendas.count == 1
                    ? casa?.viviendas.first : vivienda
            } catch {
                problema = error.localizedDescription
            }
        }
    }

    private func elegir(_ candidato: Catastro.Candidato) {
        guard !buscando else { return }
        buscando = true
        problema = nil
        Task { @MainActor in
            defer { buscando = false }
            do {
                casa = try await Catastro.casaDeCandidato(candidato)
                direccion = casa?.direccion ?? candidato.direccion
                candidatos = []
                vivienda = casa?.viviendas.count == 1
                    ? casa?.viviendas.first : nil
            } catch {
                problema = error.localizedDescription
            }
        }
    }

    private func guardar() {
        do {
            try model.guardarCasaDireccion(
                nombre: nombre.trimmingCharacters(in: .whitespaces),
                direccion: casa?.direccion ?? direccion,
                casa: casa, vivienda: vivienda, modo: modo)
            dismiss()
        } catch {
            problema = error.localizedDescription
        }
    }
}

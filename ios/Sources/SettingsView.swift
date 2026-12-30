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

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.settingsPath) {
            // ScrollView, no List: dentro de una List cada
            // NavigationLink de las rejillas añade su «>» de
            // disclosure fuera de la tarjeta, suelto entre columnas.
            // Reordenar, editar y eliminar «Tus casas» va por el menú
            // de cada casa, sin deslizar ni modo Editar.
            ScrollView {
                VStack(spacing: 26) {
                    casasSection
                    if !model.earlierHomes.isEmpty { anterioresSection }
                    accionesCasaSection
                    shortcutsSection
                    macSection
                    #if SMART_LIFE
                    smartLifeSection
                    #endif
                    connectionsSection
                    accesoIASection
                    aboutSection
                    eliminarTodoSection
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
        .preferredColorScheme(.dark)
        // «Casa nueva» abre el modal de tarjetas: dispositivos, plano,
        // ejemplos, LiDAR, IA y Casa completa, cada vía explicada.
        .sheet(isPresented: $newHome) { ConectarPrimeroView().environment(model) }
        .sheet(isPresented: $editandoCasa) {
            EditarCasaView(
                nombre: model.customPlanName
                    ?? String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno"),
                ubicacion: ubicacionCasaPropia ?? "") { nombre, ubicacion in
                guardarCasaPropia(nombre: nombre, ubicacion: ubicacion)
            }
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

    private var casasListadas: [CasaListada] {
        var todas: [CasaListada] = []
        if model.hasCustomPlan {
            let ubicacion = ubicacionCasaPropia.map { "\($0) · " } ?? ""
            todas.append(CasaListada(
                id: "custom",
                name: model.customPlanName ?? String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno"),
                detail: ubicacion + customPlanDetail,
                symbol: "house.fill", tint: Theme.warm))
        }
        todas += [
            CasaListada(id: "home", name: String(localized: "Apartment", comment: "Ajustes: nombre de una casa de demostración"),
                        detail: String(localized: "Demo · 5 rooms, simulated devices", comment: "Ajustes: bajo el nombre de una casa de demostración"),
                        symbol: "building.2.fill", tint: Theme.accent),
            CasaListada(id: "studio", name: String(localized: "Studio", comment: "Ajustes: nombre de una casa de demostración, un estudio"),
                        detail: String(localized: "Demo · 3 rooms, simulated devices", comment: "Ajustes: bajo el nombre de una casa de demostración"),
                        symbol: "square.split.bottomrightquarter.fill", tint: Theme.accent),
            CasaListada(id: "house", name: String(localized: "House", comment: "Ajustes: nombre de una casa de demostración, una casa de dos plantas"),
                        detail: String(localized: "Demo · 2 floors, 10 rooms, simulated devices", comment: "Ajustes: bajo el nombre de una casa de demostración"),
                        symbol: "stairs", tint: Theme.accent),
        ]
        // El orden guardado manda; lo nuevo entra al final.
        let guardado = ordenCasas.split(separator: ",").map(String.init)
        return todas.sorted {
            (guardado.firstIndex(of: $0.id) ?? Int.max)
                < (guardado.firstIndex(of: $1.id) ?? Int.max)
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

    private var casasSection: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Tus casas")
            ForEach(casasListadas) { casa in
                filaCasa(casa)
            }
            footnote(model.hasCustomPlan
                ? "Toca una casa para mostrarla. En el menú de tu casa editas su nombre y ubicación, la reordenas o la eliminas. Los ejemplos vienen con la app y no se pueden borrar."
                : "Toca un ejemplo para verlo, o crea tu casa con el botón de abajo. También puedes enlazar un Mac o PC y la dibujada allí llega sola.")
        }
    }

    /// Reordena «Tus casas» desde el menú de una casa (sin List no
    /// hay arrastre; el orden guardado es el mismo de antes).
    private func moverCasa(_ casa: CasaListada, pasos: Int) {
        var ids = casasListadas.map(\.id)
        guard let desde = ids.firstIndex(of: casa.id) else { return }
        let hasta = min(max(desde + pasos, 0), ids.count - 1)
        guard hasta != desde else { return }
        ids.move(fromOffsets: IndexSet(integer: desde),
                 toOffset: hasta > desde ? hasta + 1 : hasta)
        withAnimation(.snappy) { ordenCasas = ids.joined(separator: ",") }
    }

    private func filaCasa(_ casa: CasaListada) -> some View {
        let activa = model.activePlan == casa.id
        return HStack(spacing: 12) {
            Button { model.selectPlan(casa.id) } label: {
                HStack(spacing: 12) {
                    IconBadge(symbol: casa.symbol, tint: casa.tint, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text(verbatim: casa.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            if activa {
                                EtiquetaEstado(texto: "En pantalla",
                                               tint: Theme.green)
                            }
                        }
                        Text(verbatim: casa.detail)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: activa ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 21))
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
                    .frame(width: 32, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Opciones de \(casa.name)")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .fondoTarjeta(seleccionado: activa)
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

    private func abrirEditorCasa() {
        // Nombre y ubicación viven en el plano mostrado; si se está
        // viendo un ejemplo, primero hay que mostrar la casa propia.
        if model.activePlan == "custom" { editandoCasa = true }
        else { avisoEditarCasa = true }
    }

    private func guardarCasaPropia(nombre: String, ubicacion: String) {
        guard model.activePlan == "custom", var plan = model.currentPlan else { return }
        plan["name"] = nombre
        let limpia = ubicacion.trimmingCharacters(in: .whitespaces)
        if limpia.isEmpty { plan.removeValue(forKey: "location") }
        else { plan["location"] = limpia }
        do { try model.savePlan(plan) }
        catch { problem = error.localizedDescription }
    }

    /// Las copias guardadas antes de que algo sustituyera tu casa:
    /// tocarlas las trae de vuelta (la de ahora se guarda a su vez).
    private var anterioresSection: some View {
        VStack(spacing: 10) {
            SectionTitle("Earlier homes")
            ForEach(model.earlierHomes.prefix(12)) { home in
                Button { restoring = home } label: {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "clock.arrow.circlepath",
                                  tint: Theme.muted, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: home.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Text(verbatim: detalleAnterior(home))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.system(size: 20))
                            .foregroundStyle(Theme.faint)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 64)
                    .contentShape(Rectangle())
                    .fondoTarjeta()
                }
                .buttonStyle(TarjetaBotonStyle())
            }
            footnote("Copias de tu casa tal como era antes de ser sustituida. Al traer una de vuelta, la de ahora se guarda aquí.")
        }
    }

    private func detalleAnterior(_ home: PlanStore.Earlier) -> String {
        [String(localized: "\(home.rooms) rooms", comment: "Menú de casas anteriores: cuántas habitaciones tiene una casa guardada"),
         String(localized: "\(home.devices) devices", comment: "Menú de casas anteriores: cuántos dispositivos tiene una casa guardada")]
            .formatted(.list(type: .and, width: .narrow))
            + " · " + home.date.formatted(date: .abbreviated, time: .shortened)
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

    /// Qué hacer con la casa, como botones-tarjeta en rejilla.
    private var accionesCasaSection: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 10)],
                      spacing: 10) {
                NavigationLink(value: SettingsRoute.casaCompleta) {
                    ContenidoTarjetaDescriptiva(
                        symbol: "map.fill", tint: Theme.green, title: "Casa completa",
                        detail: "Parcela y edificio del Catastro, con calles y árboles",
                        horizontal: false, alturaMinima: 112)
                }
                .buttonStyle(TarjetaBotonStyle())
                Button { model.openEditor() } label: {
                    ContenidoTarjetaDescriptiva(
                        symbol: "pencil.and.ruler.fill", tint: Theme.accent,
                        title: String(localized: "Edit floor plan"),
                        detail: String(localized: "Rooms, lamps, air conditioners, furniture", comment: "Ajustes: bajo Editar plano"),
                        horizontal: false, alturaMinima: 112)
                }
                .buttonStyle(TarjetaBotonStyle())
                NavigationLink(value: SettingsRoute.devices) {
                    ContenidoTarjetaDescriptiva(
                        symbol: "link", tint: Theme.green,
                        title: String(localized: "Devices", comment: "Fila de ajustes: enlaza las lámparas y aires acondicionados del plano a dispositivos reales"),
                        detail: model.linkedDevices == 0 ? String(localized: "Link the plan to your real devices")
                            : String(localized: "\(model.linkedDevices) linked to real devices", comment: "Ajustes: bajo Dispositivos; el número de lámparas y aires acondicionados del plano enlazados a un dispositivo real"),
                        horizontal: false, alturaMinima: 112)
                }
                .buttonStyle(TarjetaBotonStyle())
                #if ROOM_SCAN
                Button { model.openScan() } label: {
                    ContenidoTarjetaDescriptiva(
                        symbol: "cube.transparent.fill", tint: Theme.warm,
                        title: String(localized: "Scan with LiDAR"),
                        detail: model.canScan ? String(localized: "Walk through your home, pin lamps and ACs as you go", comment: "Ajustes: bajo Escanear con LiDAR")
                            : Device.isPad ? String(localized: "Needs an iPad with a LiDAR camera")
                            : String(localized: "Needs an iPhone with a LiDAR camera"),
                        badge: "Beta", horizontal: false, alturaMinima: 112)
                }
                .buttonStyle(TarjetaBotonStyle())
                .disabled(!model.canScan)
                .opacity(model.canScan ? 1 : 0.55)
                #endif
            }
            HStack(spacing: 10) {
                Button { newHome = true } label: { Label("New home", systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle())
                Button { importing = true } label: { Label("Import file", systemImage: "square.and.arrow.down") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    // MARK: - Acciones rápidas

    private var shortcutsSection: some View {
        VStack(spacing: 10) {
            SectionTitle("Shortcuts")
            NavigationLink(value: SettingsRoute.quickActions) {
                ContenidoTarjetaDescriptiva(
                    symbol: "hand.tap.fill", tint: Theme.warm,
                    title: String(localized: "Quick Actions"),
                    detail: quickActionsDetail)
            }
            .buttonStyle(TarjetaBotonStyle())
            footnote(String(localized: "Press and hold the app icon for these. Widgets and Control Center buttons are added from the Home Screen and Control Center."))
        }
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
                HStack(spacing: 10) {
                    Button { model.syncNow() } label: { Label("Sync now", systemImage: "arrow.triangle.2.circlepath") }
                        .buttonStyle(SecondaryButtonStyle())
                    Button { confirmUnpair = true } label: { Text("Unpair") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.red))
                        .frame(maxWidth: 120)
                }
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

    // MARK: - Marcas de domótica (todas juntas)

    /// Añadir conexiones sin dividir por vía: la misma rejilla alfabética
    /// que en «nueva casa», con cada marca una sola vez. Dentro de cada
    /// marca se elige la vía fácil o la segura. Lo que no es una marca
    /// (tus casas, la salud de las conexiones) va como botones aparte,
    /// sin mezclarse con los proveedores.
    private var connectionsSection: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Marcas de domótica")
            MarcasUnificadas(gestor: model.gestorProveedores) {
                model.openEditor(section: "service:tv")
            }
            footnote(homeKitFootnote)
            footnote("Toca una marca para conectarla: dentro eliges la vía fácil o la segura. Las credenciales quedan en el llavero de este dispositivo.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 10)],
                      spacing: 10) {
                NavigationLink(value: SettingsRoute.casasProveedores) {
                    ContenidoTarjetaDescriptiva(
                        symbol: "house.fill", tint: Theme.warm,
                        title: "Casas y dispositivos",
                        detail: "Enlaza casas de tus cuentas a tu plano y asigna habitaciones",
                        on: model.gestorProveedores.algunaConectada,
                        horizontal: false, alturaMinima: 112)
                }
                .buttonStyle(TarjetaBotonStyle())
                NavigationLink(value: SettingsRoute.saludConexiones) {
                    ContenidoTarjetaDescriptiva(
                        symbol: "heart.text.square.fill", tint: Theme.green,
                        title: "Salud de conexiones",
                        detail: model.gestorProveedores.saludPorMarca.isEmpty
                            ? "Estado por marca y diagnóstico para soporte"
                            : model.gestorProveedores.informeSalud(
                                plataforma: "", versionApp: "").resumen,
                        on: model.gestorProveedores.algunaConectada,
                        horizontal: false, alturaMinima: 112)
                }
                .buttonStyle(TarjetaBotonStyle())
            }
        }
    }

    private var homeKitFootnote: String {
        if case .ready = model.homeKit, model.macName != nil {
            return Device.isPad
                ? String(localized: "This iPad switches your Apple Home devices; your paired computer lists them for its editor, but only the iPad app may use HomeKit.")
                : String(localized: "This iPhone switches your Apple Home devices; your paired computer lists them for its editor, but only the iPhone app may use HomeKit.")
        }
        return String(localized: "Home Assistant, Hue, Homebridge and Roborock set up here or on your paired computer work on both, shared over your encrypted link.")
    }

    // MARK: - Acceso IA

    /// El asistente externo de la persona, con enlace local y apagado por defecto:
    /// la pantalla explica el consentimiento, el límite de la Wi-Fi y lo de las fotos.
    private var accesoIASection: some View {
        VStack(spacing: 10) {
            SectionTitle("AI Access")
            NavigationLink(value: SettingsRoute.accesoIA) {
                ContenidoTarjetaDescriptiva(
                    symbol: "sparkles", tint: Theme.accent,
                    title: String(localized: "AI Access"),
                    detail: model.accesoIA.isLive
                        ? String(localized: "On — link live on this Wi-Fi", comment: "Settings: under AI Access while live")
                        : String(localized: "Off — your assistant cannot reach this home", comment: "Settings: under AI Access while off"),
                    on: model.accesoIA.isLive)
            }
            .buttonStyle(TarjetaBotonStyle())
            footnote(String(localized: "Show your assistant (Claude, ChatGPT…) photos of a room in its own app and it can rebuild the room here through a private link on this Wi-Fi. House Control has no AI of its own.",
                            comment: "Settings: under AI Access"))
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        VStack(spacing: 10) {
            SectionTitle("About")
            NavigationLink(value: SettingsRoute.language) {
                LanguageRow { detalle in
                    ContenidoTarjetaDescriptiva(
                        symbol: "character.bubble.fill", tint: Theme.accent,
                        title: String(localized: "Language", comment: "Ajustes: el idioma de la app"),
                        detail: detalle)
                }
            }
            .buttonStyle(TarjetaBotonStyle())
            Card {
                infoRow("Version", value: version)
                RowDivider().padding(.leading, -52)
                infoRow("Privacy", value: String(localized: "No account, no analytics", comment: "Ajustes › Acerca de: junto a Privacidad"))
            }
            footnote(privacyFootnote)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 10)],
                      spacing: 10) {
                webButton(About.website, symbol: "globe", tint: Theme.accent,
                          title: String(localized: "Website", comment: "Ajustes › Acerca de: enlace a la web de la app"),
                          detail: String(localized: "Features, help and the Mac app", comment: "Ajustes › Acerca de: bajo Web"))
                webButton(About.privacy, symbol: "hand.raised.fill", tint: Theme.green,
                          title: String(localized: "Privacy Policy"),
                          detail: String(localized: "Nothing is collected", comment: "Ajustes › Acerca de: bajo Política de privacidad"))
                webButton(About.support, symbol: "questionmark.circle.fill", tint: Theme.warm,
                          title: String(localized: "Support", comment: "Ajustes › Acerca de: enlace a la página de soporte"),
                          detail: String(localized: "Questions and problems", comment: "Ajustes › Acerca de: bajo Soporte"))
            }
        }
    }

    // MARK: - Eliminar todo

    /// Devolver la app a como recién instalada, con doble confirmación.
    private var eliminarTodoSection: some View {
        VStack(spacing: 10) {
            Card {
                Button(role: .destructive) { confirmDeleteAll = true } label: {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "trash.fill", tint: Theme.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Delete everything", comment: "Ajustes: botón que devuelve la app a como recién instalada"))
                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.red)
                            Text(String(localized: "Back to a brand-new app", comment: "Ajustes: bajo Eliminar todo"))
                                .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        }
                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 62)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
            }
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

    private func infoRow(_ title: LocalizedStringKey, value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(Theme.text).lineLimit(1)
            Spacer(minLength: 12)
            Text(value).font(.system(size: 14.5)).foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
    }

    /// Un botón-tarjeta que abre una página web en el navegador.
    private func webButton(_ url: URL, symbol: String, tint: Color, title: String, detail: String) -> some View {
        Link(destination: url) {
            ContenidoTarjetaDescriptiva(
                symbol: symbol, tint: tint, title: title, detail: detail,
                badge: nil, horizontal: false, alturaMinima: 112)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.faint)
                        .padding(14)
                }
        }
        .buttonStyle(TarjetaBotonStyle())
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

/// Editar el nombre y la ubicación de tu casa. La ubicación es una nota
/// tuya en el plano («Calle Mayor 3, 2º»): viaja con la casa al
/// ordenador enlazado y no se usa para buscar nada.
struct EditarCasaView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var nombre: String
    @State private var ubicacion: String
    let alGuardar: (String, String) -> Void
    @FocusState private var foco: Bool

    init(nombre: String, ubicacion: String,
         alGuardar: @escaping (String, String) -> Void) {
        _nombre = State(initialValue: nombre)
        _ubicacion = State(initialValue: ubicacion)
        self.alGuardar = alGuardar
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
                                    .textInputAutocapitalization(.words)
                                    .focused($foco)
                                    .submitLabel(.next)
                            }
                            InputField(title: "Ubicación (opcional)", text: $ubicacion,
                                       prompt: "Calle, barrio o ciudad",
                                       focused: false) {
                                TextField("", text: $ubicacion)
                                    .textInputAutocapitalization(.words)
                                    .submitLabel(.done)
                                    .onSubmit(guardar)
                            }
                        }
                    }
                    Footnote(text: "La ubicación se guarda en tu plano y viaja con él a tu ordenador enlazado. No se envía a ningún servicio de mapas.")
                    Button { guardar() } label: {
                        Label("Guardar", systemImage: "checkmark")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty)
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
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func guardar() {
        alGuardar(nombre.trimmingCharacters(in: .whitespaces), ubicacion)
        dismiss()
    }
}

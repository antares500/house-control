import SwiftUI
import HouseCore

/// Las habitaciones que ya conocen las cuentas conectadas, para crear la casa desde ellas:
/// cada una se puede desmarcar y renombrar, los dispositivos sin habitación se ven en
/// «Sin asignar» y nada se crea hasta confirmar. La agrupación es la lógica pura de
/// `PropuestaHabitaciones` en HouseCore; aquí solo se enseña y se recoge la elección.
struct PropuestaHabitacionesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var propuesta: PropuestaHabitaciones?
    @State private var errores: [String: String] = [:]
    @State private var cargando = true
    /// Habitaciones aceptadas, por su clave normalizada.
    @State private var marcadas: Set<String> = []
    /// Nombre editado de cada habitación, por su clave; sin entrada manda el propuesto.
    @State private var nombres: [String: String] = [:]
    @State private var nombreCasa = String(localized: "My home", comment: "Name of the user's own home while it has none")
    @State private var confirmarSustitucion = false
    @FocusState private var escribiendo: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                if cargando && propuesta == nil {
                    VStack(spacing: 14) {
                        ProgressView().tint(Theme.muted)
                        Text("Looking at your connected accounts…")
                            .font(.system(size: 15)).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else if let propuesta {
                    contenido(propuesta)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle("Suggested rooms")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if cargando {
                    ProgressView().tint(Theme.muted)
                } else {
                    Button { Task { await cargar() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Look again")
                }
            }
        }
        .refreshable { await cargar() }
        .task { if propuesta == nil { await cargar() } }
    }

    @ViewBuilder
    private func contenido(_ propuesta: PropuestaHabitaciones) -> some View {
        if let errores = textoErrores {
            ProblemLabel(text: errores)
        }
        if propuesta.habitaciones.isEmpty {
            sinHabitaciones
        } else {
            nombreDeLaCasa
            VStack(spacing: 10) {
                SectionTitle("Rooms")
                Card {
                    ForEach(Array(propuesta.habitaciones.enumerated()), id: \.element.id) { indice, habitacion in
                        if indice > 0 { RowDivider() }
                        fila(habitacion)
                    }
                }
                Footnote(text: String(localized: "These are the rooms your connected accounts know. Untick the ones you don't want and rename any of them; the home is created only when you confirm.",
                                      comment: "Suggested rooms: under the rooms list"))
            }
        }
        if !propuesta.sinAsignar.isEmpty {
            sinAsignar(propuesta.sinAsignar)
        }
        if !propuesta.habitaciones.isEmpty {
            VStack(spacing: 10) {
                Button {
                    if model.hasCustomPlan { confirmarSustitucion = true } else { crear() }
                } label: {
                    Label("Create home with these rooms", systemImage: "house.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!propuesta.habitaciones.contains { marcadas.contains($0.id) && !nombreDe($0).isEmpty }
                          || nombreCasa.trimmingCharacters(in: .whitespaces).isEmpty)
                .confirmationDialog(model.customPlanName.map { String(localized: "Replace \($0)?", comment: "New home: replace the user's own home; the placeholder is its name") }
                                    ?? String(localized: "Replace your home?"),
                                    isPresented: $confirmarSustitucion, titleVisibility: .visible) {
                    Button("Replace", role: .destructive) { crear() }
                } message: {
                    Text(mensajeSustitucion)
                }
                Footnote(text: String(localized: "Lights and air conditioners of the ticked rooms are placed already linked. Sensors, cameras, TVs and robot vacuums are not placed yet; add them from the editor.",
                                      comment: "Suggested rooms: under the create button"))
            }
        }
    }

    private var nombreDeLaCasa: some View {
        VStack(spacing: 10) {
            SectionTitle("Name")
            Card(padding: 16) {
                InputField(title: String(localized: "What do you call it?", comment: "New home: label of the name field"), text: $nombreCasa,
                           prompt: String(localized: "My home", comment: "Name of the user's own home while it has none"), focused: escribiendo) {
                    TextField("", text: $nombreCasa)
                        .textInputAutocapitalization(.words)
                        .focused($escribiendo)
                        .submitLabel(.done)
                }
            }
        }
    }

    /// Una habitación propuesta: casilla para aceptarla, nombre editable y de dónde viene.
    private func fila(_ habitacion: PropuestaHabitaciones.Habitacion) -> some View {
        let marcada = marcadas.contains(habitacion.id)
        return HStack(spacing: 12) {
            Button {
                if marcada { marcadas.remove(habitacion.id) } else { marcadas.insert(habitacion.id) }
            } label: {
                Image(systemName: marcada ? "checkmark.square.fill" : "square")
                    .font(.system(size: 24))
                    .foregroundStyle(marcada ? Theme.accent : Theme.faint)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityLabel(Text(verbatim: nombreDe(habitacion)))
            .accessibilityAddTraits(marcada ? .isSelected : [])
            VStack(alignment: .leading, spacing: 3) {
                TextField(String(localized: "Room name", comment: "Suggested rooms: placeholder of a room's name field"),
                          text: Binding(get: { nombres[habitacion.id] ?? habitacion.nombre },
                                        set: { nombres[habitacion.id] = $0 }))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(marcada ? Theme.text : Theme.muted)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                Text(verbatim: detalle(habitacion))
                    .font(.system(size: 13.5)).foregroundStyle(Theme.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 66)
        .opacity(marcada ? 1 : 0.55)
    }

    private func detalle(_ habitacion: PropuestaHabitaciones.Habitacion) -> String {
        let cuantos = habitacion.dispositivos.isEmpty
            ? String(localized: "No devices yet", comment: "Suggested rooms: a room a robot vacuum knows but no device is in yet")
            : String(localized: "\(habitacion.dispositivos.count) devices", comment: "Earlier homes menu: how many devices a kept home has")
        let servicios = habitacion.servicios.map(nombreServicio).joined(separator: ", ")
        return servicios.isEmpty ? cuantos : "\(cuantos) · \(servicios)"
    }

    /// Los dispositivos sin habitación conocida: visibles, con su servicio, sin colocar.
    private func sinAsignar(_ dispositivos: [[String: Any]]) -> some View {
        VStack(spacing: 10) {
            SectionTitle("Unassigned")
            Card {
                ForEach(Array(dispositivos.enumerated()), id: \.offset) { indice, dispositivo in
                    if indice > 0 { RowDivider() }
                    HStack(spacing: 14) {
                        IconBadge(symbol: simbolo(dispositivo), tint: Theme.muted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: dispositivo["name"] as? String ?? dispositivo["id"] as? String ?? "")
                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                            Text(verbatim: detalleSinAsignar(dispositivo))
                                .font(.system(size: 13.5)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 60)
                }
            }
            Footnote(text: String(localized: "These devices don't say which room they are in, so they are not placed. You can link them later, in Settings → Devices or in the editor.",
                                  comment: "Suggested rooms: under the unassigned devices"))
        }
    }

    /// Sin habitaciones que proponer: se dice tal cual y la salida a mano queda a la vista.
    private var sinHabitaciones: some View {
        VStack(spacing: 10) {
            Card(padding: 16) {
                HStack(alignment: .top, spacing: 14) {
                    IconBadge(symbol: "square.grid.2x2", tint: Theme.warm)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No rooms found yet").font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("None of your connected accounts says which room its devices are in, so there is nothing to suggest. Connect an account that knows its rooms, or create the home by hand.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            NavigationLink(value: SettingsRoute.nuevaCasaManual) {
                Label("Create home by hand", systemImage: "pencil.and.ruler.fill")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    private var textoErrores: String? {
        let lista = errores.map { "\(nombreServicio($0.key)): \($0.value)" }
        return lista.isEmpty ? nil : lista.sorted().joined(separator: "\n")
    }

    private var mensajeSustitucion: String {
        guard let mac = model.macName else {
            return Device.isPad
                ? String(localized: "This iPad keeps one home of your own. Export the current one from the editor first if you want to keep it.")
                : String(localized: "This iPhone keeps one home of your own. Export the current one from the editor first if you want to keep it.")
        }
        return Device.isPad
            ? String(localized: "This iPad keeps one home of your own, and \(mac) gets the new one too.", comment: "The placeholder is the paired computer's name")
            : String(localized: "This iPhone keeps one home of your own, and \(mac) gets the new one too.", comment: "The placeholder is the paired computer's name")
    }

    private func nombreDe(_ habitacion: PropuestaHabitaciones.Habitacion) -> String {
        (nombres[habitacion.id] ?? habitacion.nombre).trimmingCharacters(in: .whitespaces)
    }

    private func crear() {
        guard let propuesta else { return }
        let aceptadas = propuesta.habitaciones
            .filter { marcadas.contains($0.id) && !nombreDe($0).isEmpty }
            .map { (nombre: nombreDe($0), dispositivos: $0.dispositivos) }
        guard !aceptadas.isEmpty else { return }
        if model.crearCasaDesdePropuesta(nombre: nombreCasa.trimmingCharacters(in: .whitespaces),
                                         habitaciones: aceptadas) {
            dismiss()
        }
    }

    /// Lee los dispositivos de todas las cuentas conectadas y agrupa la propuesta. Al volver
    /// a mirar se conservan las casillas y los nombres ya editados de las habitaciones que
    /// sigan ahí; las nuevas entran marcadas.
    private func cargar() async {
        cargando = true
        let (dispositivos, problemas) = await model.allDevices()
        let nueva = PropuestaHabitaciones.agrupar(dispositivos: dispositivos)
        let conocidas = Set(propuesta?.habitaciones.map(\.id) ?? [])
        marcadas = Set(nueva.habitaciones.map(\.id).filter { !conocidas.contains($0) || marcadas.contains($0) })
        nombres = nombres.filter { clave, _ in nueva.habitaciones.contains { $0.id == clave } }
        if propuesta == nil, let sugerido = nueva.nombreCasaSugerido, !sugerido.isEmpty {
            nombreCasa = sugerido
        }
        propuesta = nueva
        errores = problemas
        cargando = false
    }

    /// Nombre enseñable de un servicio; uno futuro que aún no tenga fila se enseña tal cual.
    private func nombreServicio(_ servicio: String) -> String {
        switch servicio {
        case "smartlife", "homeassistant", "hue", "homebridge", "roborock", "homekit":
            return ConnectionLook.title(servicio)
        case "tv":
            return String(localized: "TVs", comment: "Settings: the TV connection's title")
        default:
            return servicio
        }
    }

    private func detalleSinAsignar(_ dispositivo: [String: Any]) -> String {
        let servicio = nombreServicio(dispositivo["service"] as? String ?? "")
        let detalle = (dispositivo["detail"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return [servicio.isEmpty ? nil : servicio, detalle].compactMap { $0 }.joined(separator: " · ")
    }

    private func simbolo(_ dispositivo: [String: Any]) -> String {
        switch dispositivo["kind"] as? String {
        case "ac": return "snowflake"
        case "sensor": return "thermometer.medium"
        case "camera": return "video.fill"
        case "vacuum": return ConnectionLook.robotVacuum
        case "tv": return "tv"
        default: return "lightbulb.fill"
        }
    }
}

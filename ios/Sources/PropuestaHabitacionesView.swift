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
    @State private var nombreCasa = String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno")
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
        if model.roborockName != nil {
            seccionRoborock(propuesta)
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
                                      comment: "Habitaciones sugeridas: bajo la lista de habitaciones"))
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
                .confirmationDialog(model.customPlanName.map { String(localized: "Replace \($0)?", comment: "Casa nueva: sustituir la casa propia del usuario; el marcador es su nombre") }
                                    ?? String(localized: "Replace your home?"),
                                    isPresented: $confirmarSustitucion, titleVisibility: .visible) {
                    Button("Replace", role: .destructive) { crear() }
                } message: {
                    Text(mensajeSustitucion)
                }
                Footnote(text: String(localized: "Lights and air conditioners of the ticked rooms are placed already linked. Sensors, cameras, TVs and robot vacuums are not placed yet; add them from the editor.",
                                      comment: "Habitaciones sugeridas: bajo el botón de crear"))
            }
        }
    }

    /// El plano de Roborock como otra salida, cuando la cuenta está conectada: se pide
    /// solo al pulsar, nunca al abrir esta pantalla.
    private func seccionRoborock(_ propuesta: PropuestaHabitaciones) -> some View {
        VStack(spacing: 10) {
            SectionTitle("Roborock")
            NavigationLink {
                RoborockPlanoView(propuesta: propuesta, nombreCasaInicial: nombreCasa)
            } label: {
                Label("Import Roborock floor plan", systemImage: "map.fill")
            }
            .buttonStyle(SecondaryButtonStyle())
            Footnote(text: String(localized: "Ask your robot vacuum for its current map and create the home with the rooms where they really are.",
                                  comment: "Habitaciones sugeridas: bajo el botón del plano de Roborock"))
        }
    }

    private var nombreDeLaCasa: some View {
        VStack(spacing: 10) {
            SectionTitle("Name")
            Card(padding: 16) {
                InputField(title: String(localized: "What do you call it?", comment: "Casa nueva: etiqueta del campo del nombre"), text: $nombreCasa,
                           prompt: String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno"), focused: escribiendo) {
                    TextField("", text: $nombreCasa)
                        .autocorrectionDisabled()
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
                TextField(String(localized: "Room name", comment: "Habitaciones sugeridas: marcador del campo del nombre de una habitación"),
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
            ? String(localized: "No devices yet", comment: "Habitaciones sugeridas: una habitación que un robot aspirador conoce pero en la que aún no hay dispositivo")
            : String(localized: "\(habitacion.dispositivos.count) devices", comment: "Menú de casas anteriores: cuántos dispositivos tiene una casa guardada")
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
                                  comment: "Habitaciones sugeridas: bajo los dispositivos sin asignar"))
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
            ? String(localized: "This iPad keeps one home of your own, and \(mac) gets the new one too.", comment: "El marcador es el nombre del ordenador enlazado")
            : String(localized: "This iPhone keeps one home of your own, and \(mac) gets the new one too.", comment: "El marcador es el nombre del ordenador enlazado")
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
            return String(localized: "TVs", comment: "Ajustes: el título de la conexión de televisores")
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

/// El plano actual de Roborock, para crear la casa con la disposición real de sus
/// estancias: se pide al entrar en esta pantalla (solo bajo demanda), se enseñan las
/// estancias segmentadas con su forma y su superficie, cada una se desmarca y se
/// renombra, y nada se crea hasta confirmar. Si el mapa no está segmentado o el robot
/// no contesta, se dice tal cual y queda la salida a la propuesta por nombres o a mano.
struct RoborockPlanoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// La propuesta por nombres, para que cada estancia nazca con las luces y aires
    /// que las demás cuentas ya sitúan en ella.
    let propuesta: PropuestaHabitaciones
    let nombreCasaInicial: String

    @State private var importado: RoborockService.MapaImportado?
    @State private var problema: String?
    @State private var cargando = true
    @State private var marcadas: Set<Int> = []
    @State private var nombres: [Int: String] = [:]
    @State private var nombreCasa = ""
    @State private var confirmarSustitucion = false
    /// Geometría simple (por defecto: rectas y curvas, muebles fuera
    /// de la pared) o el contorno tal cual lo vio el lidar.
    @State private var paredesRectas = true
    @FocusState private var escribiendo: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                if cargando && importado == nil {
                    VStack(spacing: 14) {
                        ProgressView().tint(Theme.muted)
                        Text("Asking your robot vacuum for its map…")
                            .font(.system(size: 15)).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else if let importado {
                    contenido(importado)
                } else if let problema {
                    sinPlano(problema)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle("Roborock floor plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .task {
            if nombreCasa.isEmpty { nombreCasa = nombreCasaInicial }
            if importado == nil && problema == nil { await cargar() }
        }
    }

    @ViewBuilder
    private func contenido(_ importado: RoborockService.MapaImportado) -> some View {
        if importado.mapa.segmentos.isEmpty {
            sinSegmentar
        } else {
            VStack(spacing: 10) {
                SectionTitle("Layout")
                Card(padding: 14) { plano(importado) }
                Picker("Walls", selection: $paredesRectas) {
                    Text(verbatim: "Geometría simple").tag(true)
                    Text(verbatim: "Como lo vio el robot").tag(false)
                }
                .pickerStyle(.segmented)
                Footnote(text: "El robot ve a ras de suelo: un sofá, la cocina, un armario o una cama pegados a la pared le parecen pared, y una pared en chaflán o curva le sale como una escalera. Geometría simple deja cada estancia en tramos rectos y curvas con pocos puntos, con los muebles fuera de la pared y conservando columnas y formas grandes en L o T. Compara y quédate con la que se parece a tu casa; luego se puede ajustar en el editor.")
            }
            ubicacionInmueble(importado)
            nombreDeLaCasa
            VStack(spacing: 10) {
                SectionTitle("Rooms in the map")
                Card {
                    ForEach(Array(importado.mapa.segmentos.enumerated()), id: \.element.id) { indice, segmento in
                        if indice > 0 { RowDivider() }
                        fila(segmento, de: importado)
                    }
                }
                Footnote(text: String(localized: "Untick the rooms you don't want and rename any of them; the home is created only when you confirm.",
                                      comment: "Plano de Roborock: bajo la lista de habitaciones"))
            }
            VStack(spacing: 10) {
                Button {
                    if model.hasCustomPlan { confirmarSustitucion = true } else { crear(importado) }
                } label: {
                    Label("Create home with this layout", systemImage: "house.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!importado.mapa.segmentos.contains { marcadas.contains($0.id) && !nombreDe($0, de: importado).isEmpty }
                          || nombreCasa.trimmingCharacters(in: .whitespaces).isEmpty)
                .confirmationDialog(model.customPlanName.map { String(localized: "Replace \($0)?", comment: "Casa nueva: sustituir la casa propia del usuario; el marcador es su nombre") }
                                    ?? String(localized: "Replace your home?"),
                                    isPresented: $confirmarSustitucion, titleVisibility: .visible) {
                    Button("Replace", role: .destructive) { crear(importado) }
                } message: {
                    Text(mensajeSustitucion)
                }
                Footnote(text: String(localized: "Lights and air conditioners of the ticked rooms are placed already linked. Sensors, cameras, TVs and robot vacuums are not placed yet; add them from the editor.",
                                      comment: "Habitaciones sugeridas: bajo el botón de crear"))
            }
        }
    }


    /// Dónde está este mapa, siempre visible: la dirección del
    /// inmueble (CartoCiudad/Catastro, dato secundario, nunca el
    /// nombre de la casa), el inmueble y sus alrededores reales,
    /// y el cruce con el suelo del robot. Sin dirección puesta
    /// se dice y se ofrece indicarla; con ella, editarla. Nada
    /// de lo que la cartografía no trae se rellena.
    private func ubicacionInmueble(_ importado: RoborockService.MapaImportado) -> some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Ubicación del inmueble")
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    if let casa = model.casaCompletaGuardada {
                        Label(casa.direccion ?? "Dirección sin indicar",
                              systemImage: "mappin.and.ellipse")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text("Referencia catastral \(casa.referencia)"
                             + (casa.direccionFuente.map {
                                 " · dirección de \($0)" } ?? ""))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                        if let inmueble = casa.resumenInmueble {
                            Text(inmueble)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                        }
                        if let alrededores = casa.resumenAlrededores {
                            Text(alrededores)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                        }
                        if !casa.locales.isEmpty {
                            cruceRoborock(importado, casa: casa)
                        } else if let orientacion =
                            Catastro.orientacionPortal(casa) {
                            Text(orientacion.explicacion)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                        }
                    } else {
                        Text("Este mapa aún no tiene dirección: el robot no sabe dónde está. Indícala y cruzamos su suelo con el inmueble del Catastro y el portal de CartoCiudad para situarlo.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.text)
                    }
                    NavigationLink {
                        CasaCompletaView()
                    } label: {
                        Label(model.casaCompletaGuardada == nil
                              ? "Indicar dirección"
                              : "Editar ubicación",
                              systemImage: "pencil")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Footnote(text: "Catastro (parcela, edificios y locales por planta) + CartoCiudad (dirección y portal) + alrededores de OpenStreetMap. Solo aparece lo que consta; confirma piso y puerta en Casa completa.")
        }
    }

    /// Qué vivienda del inmueble es probablemente la del robot
    /// (superficies), qué zonas comunes de su planta quedan fuera
    /// del mapa y hacia qué calle da el portal.
    @ViewBuilder
    private func cruceRoborock(_ importado: RoborockService.MapaImportado,
                               casa: Catastro.CasaCompleta) -> some View {
        let cruce = Catastro.cruceConRoborock(
            mapa: importado.mapa, casa: casa)
        Text(cruce.resumen)
            .font(.system(size: 15))
            .foregroundStyle(Theme.text)
        ForEach(Array(cruce.candidatas.prefix(3).enumerated()),
                id: \.offset) { _, candidata in
            HStack(alignment: .top, spacing: 8) {
                Text(candidata.vivienda.etiquetaCorta)
                    .font(.system(size: 14, weight: .semibold))
                Text("\(Int((candidata.confianza * 100).rounded())) %")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                Text(candidata.motivos.first ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
        }
        if !cruce.comunesDeSuPlanta.isEmpty {
            Text("En su planta, fuera del mapa del robot: "
                + cruce.comunesDeSuPlanta
                    .map(\.etiquetaCorta)
                    .joined(separator: ", ")
                + " (escalera y patio orientan la entrada).")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
        }
        if let orientacion = cruce.orientacion {
            Text(orientacion.explicacion)
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
        }
    }

    /// La disposición real: cada estancia en su sitio y con su forma, a escala.
    private func plano(_ importado: RoborockService.MapaImportado) -> some View {
        let segmentos = importado.mapa.segmentos
        let rects = segmentos.map { $0.rect(altoRejilla: importado.mapa.alto) }
        let minX = rects.map { $0[0] }.min() ?? 0
        let minZ = rects.map { $0[1] }.min() ?? 0
        let ancho = max(0.1, (rects.map { $0[0] + $0[2] }.max() ?? 0) - minX)
        let fondo = max(0.1, (rects.map { $0[1] + $0[3] }.max() ?? 0) - minZ)
        return GeometryReader { geometria in
            let escala = min(Double(geometria.size.width) / ancho, Double(geometria.size.height) / fondo)
            let desplazamientoX = (Double(geometria.size.width) - ancho * escala) / 2
            let desplazamientoY = (Double(geometria.size.height) - fondo * escala) / 2
            // Del plano (x, z en metros, z hacia el fondo) a la pantalla (y hacia abajo):
            // el fondo de la casa queda arriba, como en el editor.
            // Cierre, no función: dentro del constructor de vistas no caben declaraciones.
            let punto: (Double, Double) -> CGPoint = { x, z in
                CGPoint(x: CGFloat(desplazamientoX + (x - minX) * escala),
                        y: CGFloat(desplazamientoY + (fondo - (z - minZ)) * escala))
            }
            ZStack {
                ForEach(segmentos) { segmento in
                    let marcada = marcadas.contains(segmento.id)
                    Path { camino in
                        if contornoDe(segmento).count >= 3 {
                            camino.move(to: punto(contornoDe(segmento)[0][0], contornoDe(segmento)[0][1]))
                            for vertice in contornoDe(segmento).dropFirst() {
                                camino.addLine(to: punto(vertice[0], vertice[1]))
                            }
                            camino.closeSubpath()
                        } else {
                            let rect = segmento.rect(altoRejilla: importado.mapa.alto)
                            camino.addRect(CGRect(origin: punto(rect[0], rect[1] + rect[3]),
                                                  size: CGSize(width: CGFloat(rect[2] * escala),
                                                               height: CGFloat(rect[3] * escala))))
                        }
                    }
                    .fill(Theme.accent.opacity(marcada ? 0.28 : 0.08))
                    .overlay {
                        Path { camino in
                            if contornoDe(segmento).count >= 3 {
                                camino.move(to: punto(contornoDe(segmento)[0][0], contornoDe(segmento)[0][1]))
                                for vertice in contornoDe(segmento).dropFirst() {
                                    camino.addLine(to: punto(vertice[0], vertice[1]))
                                }
                                camino.closeSubpath()
                            } else {
                                let rect = segmento.rect(altoRejilla: importado.mapa.alto)
                                camino.addRect(CGRect(origin: punto(rect[0], rect[1] + rect[3]),
                                                      size: CGSize(width: CGFloat(rect[2] * escala),
                                                                   height: CGFloat(rect[3] * escala))))
                            }
                        }
                        .stroke(Theme.accent.opacity(marcada ? 0.9 : 0.35), lineWidth: 1.5)
                    }
                    Text(verbatim: nombreDe(segmento, de: importado))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(marcada ? Theme.text : Theme.muted)
                        .lineLimit(1)
                        .position(punto(segmento.centroideColumna * RoborockMapa.celda,
                                        Double(importado.mapa.alto) * RoborockMapa.celda
                                            - segmento.centroideFila * RoborockMapa.celda))
                }
            }
        }
        .frame(height: 280)
        .accessibilityLabel(Text("Layout"))
    }

    private var nombreDeLaCasa: some View {
        VStack(spacing: 10) {
            SectionTitle("Name")
            Card(padding: 16) {
                InputField(title: String(localized: "What do you call it?", comment: "Casa nueva: etiqueta del campo del nombre"), text: $nombreCasa,
                           prompt: String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno"), focused: escribiendo) {
                    TextField("", text: $nombreCasa)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.words)
                        .focused($escribiendo)
                        .submitLabel(.done)
                }
            }
        }
    }

    /// Una estancia del mapa: casilla, nombre editable y su superficie de suelo.
    private func fila(_ segmento: RoborockMapa.Segmento,
                      de importado: RoborockService.MapaImportado) -> some View {
        let marcada = marcadas.contains(segmento.id)
        return HStack(spacing: 12) {
            Button {
                if marcada { marcadas.remove(segmento.id) } else { marcadas.insert(segmento.id) }
            } label: {
                Image(systemName: marcada ? "checkmark.square.fill" : "square")
                    .font(.system(size: 24))
                    .foregroundStyle(marcada ? Theme.accent : Theme.faint)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityLabel(Text(verbatim: nombreDe(segmento, de: importado)))
            .accessibilityAddTraits(marcada ? .isSelected : [])
            VStack(alignment: .leading, spacing: 3) {
                TextField(String(localized: "Room name", comment: "Habitaciones sugeridas: marcador del campo del nombre de una habitación"),
                          text: Binding(get: { nombres[segmento.id] ?? nombreOriginal(segmento, de: importado) },
                                        set: { nombres[segmento.id] = $0 }))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(marcada ? Theme.text : Theme.muted)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                Text(verbatim: String(localized: "\(segmento.area.formatted(.number.precision(.fractionLength(1)))) m²",
                                      comment: "Plano de Roborock: superficie de suelo segmentado de una habitación"))
                    .font(.system(size: 13.5)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 66)
        .opacity(marcada ? 1 : 0.55)
    }

    /// El mapa no divide el suelo en estancias: se dice y no se inventa ninguna.
    private var sinSegmentar: some View {
        VStack(spacing: 10) {
            Card(padding: 16) {
                HStack(alignment: .top, spacing: 14) {
                    IconBadge(symbol: "map", tint: Theme.warm)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("This map has no segmented rooms")
                            .font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("Your robot's current map doesn't divide the floor into rooms, so there is no layout to import. Segment the rooms in the Roborock app first, or create the home from the suggested rooms or by hand.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Button {
                dismiss()
            } label: {
                Label("Back to suggested rooms", systemImage: "square.grid.2x2.fill")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    /// El robot no envió su plano: el motivo tal cual y la salida de vuelta.
    private func sinPlano(_ problema: String) -> some View {
        VStack(spacing: 10) {
            ProblemLabel(text: problema)
            Button {
                Task { await cargar() }
            } label: {
                Label("Try again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(PrimaryButtonStyle())
            Button {
                dismiss()
            } label: {
                Label("Back to suggested rooms", systemImage: "square.grid.2x2.fill")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var mensajeSustitucion: String {
        guard let mac = model.macName else {
            return Device.isPad
                ? String(localized: "This iPad keeps one home of your own. Export the current one from the editor first if you want to keep it.")
                : String(localized: "This iPhone keeps one home of your own. Export the current one from the editor first if you want to keep it.")
        }
        return Device.isPad
            ? String(localized: "This iPad keeps one home of your own, and \(mac) gets the new one too.", comment: "El marcador es el nombre del ordenador enlazado")
            : String(localized: "This iPhone keeps one home of your own, and \(mac) gets the new one too.", comment: "El marcador es el nombre del ordenador enlazado")
    }

    /// El nombre que la cuenta da al segmento; sin nombre en la cuenta, uno neutro
    /// con su número, editable como los demás.
    private func nombreOriginal(_ segmento: RoborockMapa.Segmento,
                                de importado: RoborockService.MapaImportado) -> String {
        importado.nombres[segmento.id]
            ?? String(localized: "Room \(segmento.id)", comment: "Plano de Roborock: una habitación segmentada que la cuenta no ha nombrado; el marcador es su número de segmento")
    }

    private func nombreDe(_ segmento: RoborockMapa.Segmento,
                          de importado: RoborockService.MapaImportado) -> String {
        (nombres[segmento.id] ?? nombreOriginal(segmento, de: importado))
            .trimmingCharacters(in: .whitespaces)
    }

    private func contornoDe(_ segmento: RoborockMapa.Segmento) -> [[Double]] {
        paredesRectas ? segmento.contornoNormalizado : segmento.contorno
    }

    private func crear(_ importado: RoborockService.MapaImportado) {
        let aceptadas = importado.mapa.segmentos
            .filter { marcadas.contains($0.id) && !nombreDe($0, de: importado).isEmpty }
            .map { segmento in
                PropuestaHabitaciones.HabitacionConPlano(
                    nombre: nombreDe(segmento, de: importado),
                    dispositivos: propuesta.dispositivos(enHabitacion: nombreOriginal(segmento, de: importado)),
                    rect: segmento.rect(altoRejilla: importado.mapa.alto),
                    poligono: contornoDe(segmento),
                    origen: ["service": "roborock", "duid": importado.duid, "segment": segmento.id])
            }
        guard !aceptadas.isEmpty else { return }
        if model.crearCasaDesdePlanoRoborock(nombre: nombreCasa.trimmingCharacters(in: .whitespaces),
                                             habitaciones: aceptadas) {
            dismiss()
        }
    }

    private func cargar() async {
        cargando = true
        problema = nil
        do {
            let nuevo = try await model.importarPlanoRoborock()
            marcadas = Set(nuevo.mapa.segmentos.map(\.id))
            importado = nuevo
        } catch {
            problema = error.localizedDescription
        }
        cargando = false
    }
}

import SwiftUI
import HouseProviders
import HouseProvidersBridge

// Listado unificado y casas multifabricante: en una casa de House Control
// conviven dispositivos de marcas distintas. Las casas y habitaciones que
// trae cada proveedor entran solo como propuesta inicial editable; unir,
// mover y reasignar no toca la cuenta de ningún proveedor. Lo no asignado
// queda en «Sin asignar».

/// Casas, habitaciones y todos los dispositivos conectados, con asignación
/// por dispositivo y acciones rápidas de encendido e histórico.
struct VistaCasasProveedores: View {
    @ObservedObject var gestor: GestorProveedoresDirectos

    @State private var problema: String?
    @State private var ocupado = false
    @State private var textoAlerta = ""
    @State private var alerta: AlertaCasa?
    @State private var dispositivoHistorico: ProviderDevice?
    @State private var encendidoPorConfirmar: ProviderDevice?

    private enum AlertaCasa: Identifiable {
        case nuevaCasa
        case renombrarCasa(Casa)
        case nuevaHabitacion(Casa)
        case renombrarHabitacion(Habitacion)

        var id: String {
            switch self {
            case .nuevaCasa: return "nuevaCasa"
            case .renombrarCasa(let casa): return "renombrarCasa-\(casa.id)"
            case .nuevaHabitacion(let casa): return "nuevaHabitacion-\(casa.id)"
            case .renombrarHabitacion(let habitacion):
                return "renombrarHabitacion-\(habitacion.id)"
            }
        }

        var titulo: String {
            switch self {
            case .nuevaCasa: return "Nueva casa"
            case .renombrarCasa: return "Renombrar casa"
            case .nuevaHabitacion: return "Nueva habitación"
            case .renombrarHabitacion: return "Renombrar habitación"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                if let problema {
                    ProblemLabel(text: problema)
                }
                // Con una cuenta conectada sus casas se enseñan
                // aunque no traiga dispositivos; el aviso de «conecta
                // una marca» solo sale si no hay ninguna conectada.
                if gestor.dispositivosTodos.isEmpty,
                   !gestor.algunaConectada {
                    sinDispositivos
                }
                ForEach(gestor.marcas.filter { gestor.estaConectada($0) },
                        id: \.self) { marca in
                    SeccionEnlazarCasasMarca(gestor: gestor, marca: marca)
                }
                ForEach(gestor.organizacion.casas) { casa in
                    seccionCasa(casa)
                }
                seccionSinAsignar
                accionesCasas
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .background(Theme.background)
        .task {
            // Al abrir, las marcas conectadas se refrescan una vez:
            // sus casas deben verse tras conectar, sin esperar al
            // sondeo de cada minuto ni reiniciar la app.
            _ = await gestor.actualizarMarcasConectadas()
        }
        .navigationTitle("Casas y dispositivos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if ocupado { ProgressView().tint(Theme.muted) }
            }
        }
        .alert(
            alerta?.titulo ?? "",
            isPresented: Binding(
                get: { alerta != nil },
                set: { if !$0 { alerta = nil } })
        ) {
            TextField("Nombre", text: $textoAlerta)
            Button("Guardar") { guardarAlerta() }
            Button("Cancelar", role: .cancel) { alerta = nil }
        }
        .sheet(item: $dispositivoHistorico) { dispositivo in
            VistaHistoricoProveedor(
                dispositivo: dispositivo, gestor: gestor)
        }
        .confirmationDialog(
            "¿Encender la caldera?",
            isPresented: Binding(
                get: { encendidoPorConfirmar != nil },
                set: { if !$0 { encendidoPorConfirmar = nil } }),
            titleVisibility: .visible
        ) {
            Button("Encender", role: .destructive) {
                if let dispositivo = encendidoPorConfirmar {
                    cambiarEncendido(dispositivo, encendido: true,
                                     confirmada: true)
                }
                encendidoPorConfirmar = nil
            }
        } message: {
            Text(verbatim: "Es un aparato de combustión: solo se enciende "
                + "con tu confirmación explícita.")
        }
    }

    private var sinDispositivos: some View {
        Card(padding: 16) {
            HStack(alignment: .top, spacing: 14) {
                IconBadge(symbol: "house.fill", tint: Theme.warm)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Aún no hay dispositivos directos")
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: "Conecta Aqara, Tapo, Xiaomi, Ring, "
                        + "SmartThings, 4HEAT, Ariston NET o Smart Life en "
                        + "Ajustes y sus dispositivos aparecerán aquí, "
                        + "juntos y asignables a tus casas.")
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Secciones

    private func seccionCasa(_ casa: Casa) -> some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    SectionTitle(verbatim: casa.nombre)
                    if let direccion = casa.direccion, !direccion.isEmpty {
                        Text(verbatim: direccion)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    } else if let origen = casa.nombreOrigen,
                              origen != casa.nombre {
                        Text(verbatim: origen)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                }
                Spacer()
                Menu {
                    Button { abrirAlerta(.renombrarCasa(casa), texto: casa.nombre) } label: {
                        Label { Text(verbatim: "Renombrar casa") }
                            icon: { Image(systemName: "pencil") }
                    }
                    Button { abrirAlerta(.nuevaHabitacion(casa), texto: "") } label: {
                        Label { Text(verbatim: "Añadir habitación") }
                            icon: { Image(systemName: "plus") }
                    }
                    let otras = gestor.organizacion.casas.filter { $0.id != casa.id }
                    if !otras.isEmpty {
                        Menu {
                            ForEach(otras) { otra in
                                Button(otra.nombre) {
                                    gestor.unirCasas(
                                        destinoID: otra.id, absorbidaID: casa.id)
                                }
                            }
                        } label: {
                            Label { Text(verbatim: "Unir con otra casa") }
                                icon: { Image(systemName: "arrow.triangle.merge") }
                        }
                    }
                    Button(role: .destructive) {
                        gestor.borrarCasa(id: casa.id)
                    } label: {
                        Label { Text(verbatim: "Borrar casa") }
                            icon: { Image(systemName: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 6)
            }
            let habitaciones = gestor.organizacion.habitaciones(de: casa.id)
            let sinHabitacion = gestor.organizacion
                .dispositivos(enCasa: casa.id, de: gestor.dispositivosTodos)
                .filter {
                    gestor.organizacion.asignacion(de: $0)?.habitacionID == nil
                }
            if habitaciones.isEmpty && sinHabitacion.isEmpty {
                Card(padding: 16) {
                    Text(verbatim: "Sin dispositivos asignados todavía. "
                        + "Asigna alguno desde «Sin asignar» o desde otra casa.")
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(habitaciones) { habitacion in
                VStack(spacing: 8) {
                    HStack {
                        Text(verbatim: habitacion.nombre)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                        Spacer()
                        Menu {
                            Button {
                                abrirAlerta(.renombrarHabitacion(habitacion),
                                            texto: habitacion.nombre)
                            } label: {
                                Label { Text(verbatim: "Renombrar habitación") }
                                    icon: { Image(systemName: "pencil") }
                            }
                            Button(role: .destructive) {
                                gestor.borrarHabitacion(id: habitacion.id)
                            } label: {
                                Label { Text(verbatim: "Borrar habitación") }
                                    icon: { Image(systemName: "trash") }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.faint)
                        }
                    }
                    .padding(.horizontal, 6)
                    listaDispositivos(
                        gestor.organizacion.dispositivos(
                            enHabitacion: habitacion.id,
                            de: gestor.dispositivosTodos),
                        vacio: "Sin dispositivos en esta habitación.")
                }
            }
            if !sinHabitacion.isEmpty {
                listaDispositivos(sinHabitacion, vacio: "")
            }
        }
    }

    private var seccionSinAsignar: some View {
        let lista = gestor.organizacion.sinAsignar(de: gestor.dispositivosTodos)
        return VStack(spacing: 10) {
            SectionTitle(verbatim: OrganizacionCasas.sinAsignar)
            listaDispositivos(
                lista,
                vacio: "Todo está asignado a una casa.")
            Footnote(text: "La casa y la habitación son tuyas, no del "
                + "fabricante: en una misma casa conviven marcas distintas "
                + "y mover un dispositivo no cambia nada en su cuenta.")
        }
    }

    private var accionesCasas: some View {
        VStack(spacing: 10) {
            Button { abrirAlerta(.nuevaCasa, texto: "") } label: {
                Label { Text(verbatim: "Nueva casa") }
                    icon: { Image(systemName: "plus") }
            }
            .buttonStyle(SecondaryButtonStyle())
            Button {
                gestor.importarPropuestaDeCasas()
            } label: {
                Label { Text(verbatim: "Importar casas de los proveedores") }
                    icon: { Image(systemName: "square.and.arrow.down") }
            }
            .buttonStyle(SecondaryButtonStyle())
            Footnote(text: "Importar solo asigna lo que aún está sin "
                + "asignar, con las casas y habitaciones que declara cada "
                + "proveedor como propuesta editable.")
        }
    }

    @ViewBuilder
    private func listaDispositivos(
        _ lista: [ProviderDevice], vacio: String
    ) -> some View {
        Card {
            if lista.isEmpty {
                Text(verbatim: vacio)
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            } else {
                ForEach(Array(lista.enumerated()), id: \.offset) { indice, dispositivo in
                    if indice > 0 { RowDivider() }
                    HStack(spacing: 4) {
                        FilaDispositivoProveedor(
                            dispositivo: dispositivo,
                            alCambiarEncendido: { encendido in
                                pedirEncendido(dispositivo, encendido: encendido)
                            })
                        Menu {
                            menuAsignacion(dispositivo)
                            if tieneHistorico(dispositivo) {
                                Divider()
                                Button {
                                    dispositivoHistorico = dispositivo
                                } label: {
                                    Label { Text(verbatim: "Ver histórico") }
                                        icon: { Image(systemName: "chart.xyaxis.line") }
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Theme.muted)
                                .padding(.trailing, 12)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func menuAsignacion(_ dispositivo: ProviderDevice) -> some View {
        ForEach(gestor.organizacion.casas) { casa in
            Menu {
                Button {
                    gestor.asignar(dispositivo, aCasa: casa.id)
                } label: {
                    Label { Text(verbatim: "Sin habitación") }
                        icon: { Image(systemName: "house") }
                }
                ForEach(gestor.organizacion.habitaciones(de: casa.id)) { habitacion in
                    Button(habitacion.nombre) {
                        gestor.asignar(
                            dispositivo, aCasa: casa.id,
                            habitacionID: habitacion.id)
                    }
                }
                Button {
                    abrirAlerta(.nuevaHabitacion(casa), texto: "")
                } label: {
                    Label { Text(verbatim: "Nueva habitación…") }
                        icon: { Image(systemName: "plus") }
                }
            } label: {
                Label { Text(verbatim: casa.nombre) }
                    icon: { Image(systemName: "house.fill") }
            }
        }
        Divider()
        Button {
            gestor.asignar(dispositivo, aCasa: nil)
        } label: {
            Label { Text(verbatim: OrganizacionCasas.sinAsignar) }
                icon: { Image(systemName: "tray") }
        }
    }

    private func tieneHistorico(_ dispositivo: ProviderDevice) -> Bool {
        dispositivo.capabilities.contains { capacidad in
            switch capacidad {
            case .energy, .energyHistory, .sensorHistory,
                 .temperature, .humidity, .presence:
                return true
            default:
                return false
            }
        }
    }

    // MARK: - Acciones

    private func abrirAlerta(_ nueva: AlertaCasa, texto: String) {
        textoAlerta = texto
        alerta = nueva
    }

    private func guardarAlerta() {
        guard let alerta else { return }
        switch alerta {
        case .nuevaCasa:
            gestor.crearCasa(nombre: textoAlerta)
        case .renombrarCasa(let casa):
            gestor.renombrarCasa(id: casa.id, nombre: textoAlerta)
        case .nuevaHabitacion(let casa):
            gestor.crearHabitacion(casaID: casa.id, nombre: textoAlerta)
        case .renombrarHabitacion(let habitacion):
            gestor.renombrarHabitacion(id: habitacion.id, nombre: textoAlerta)
        }
        self.alerta = nil
        textoAlerta = ""
    }

    private func pedirEncendido(
        _ dispositivo: ProviderDevice, encendido: Bool
    ) {
        if dispositivo.provider == .fourHeat, encendido {
            encendidoPorConfirmar = dispositivo
            return
        }
        cambiarEncendido(dispositivo, encendido: encendido, confirmada: false)
    }

    private func cambiarEncendido(
        _ dispositivo: ProviderDevice, encendido: Bool, confirmada: Bool
    ) {
        guard let canal = FilaDispositivoProveedor.canal(dispositivo) else {
            return
        }
        ocupado = true
        problema = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                try await gestor.accion(
                    .setPower(channel: canal, isOn: encendido),
                    marca: dispositivo.provider,
                    dispositivoID: dispositivo.id,
                    confirmada: confirmada)
            } catch {
                problema = error.localizedDescription
                Haptics.shared.play("error")
            }
        }
    }
}


/// Casas que devuelve una cuenta, con enlace opcional a un plano:
/// conectar no enlaza ni crea nada; la persona elige una casa, varias
/// o ninguna, y puede quedarse con una sola.
struct SeccionEnlazarCasasMarca: View {
    @ObservedObject var gestor: GestorProveedoresDirectos
    let marca: ProviderID
    @Environment(AppModel.self) private var model
    /// Nombre propio editable al crear el plano desde una casa de
    /// la cuenta; por defecto el que la casa tiene en su cuenta,
    /// nunca una dirección ni una referencia.
    @State private var nombresEditados: [String: String] = [:]
    @State private var actualizando = false

    var body: some View {
        let casas = gestor.casasDeMarca(marca)
        // Tras conectar, la sección se ve siempre: si la cuenta no
        // devuelve dispositivos (y por tanto ninguna casa), se dice
        // y se puede actualizar, en vez de desaparecer en silencio
        // como si no hubiera conectado.
        if gestor.estaConectada(marca) {
            VStack(spacing: 10) {
                SectionTitle(verbatim: "Casas de tu cuenta \(marca.displayName)")
                if casas.isEmpty {
                    Card(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(verbatim: "Tu cuenta de \(marca.displayName) está conectada, pero aún no ha devuelto dispositivos, así que no hay casas que enseñar. Si acabas de conectar, actualiza; si la cuenta tiene casas sin dispositivos, aquí no saldrán hasta que tengan alguno.")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            Button {
                                actualizando = true
                                Task { @MainActor in
                                    _ = try? await gestor.refrescar(marca: marca)
                                    actualizando = false
                                }
                            } label: {
                                Label {
                                    Text(verbatim: actualizando
                                        ? "Actualizando…" : "Actualizar")
                                } icon: {
                                    Image(systemName: "arrow.clockwise")
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(actualizando)
                        }
                    }
                } else {
                Card {
                    ForEach(Array(casas.enumerated()), id: \.element.id) { indice, casa in
                        if indice > 0 { RowDivider() }
                        fila(casa)
                    }
                }
                }
                Footnote(text: "Enlazar es opcional: elige una casa y "
                    + "deja las demás fuera, o no enlaces ninguna. "
                    + "Puedes quedarte con una sola casa. Al enlazar, "
                    + "sus dispositivos caen en ese plano y en sus "
                    + "habitaciones, junto a los de otras marcas; en "
                    + "«Casas y dispositivos» puedes moverlos o "
                    + "crear habitaciones cuando quieras.")
            }
        }
    }

    @ViewBuilder
    private func fila(_ casa: GestorProveedoresDirectos.CasaDeMarca) -> some View {
        let enlazada = gestor.casaEnlazada(casa)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                IconBadge(symbol: "house.fill", tint: Theme.warm)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: casa.nombre)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: detalle(casa, enlazada: enlazada))
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if enlazada?.planoID == nil, !model.plans.hasCustomPlan {
                TextField("Nombre de tu casa", text: Binding(
                    get: { nombresEditados[casa.id] ?? casa.nombre },
                    set: { nombresEditados[casa.id] = $0 }))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .textFieldStyle(.roundedBorder)
            }
            if enlazada?.planoID != nil {
                Button {
                    gestor.enlazarCasaDeMarca(casa, planoID: nil)
                } label: {
                    Label { Text(verbatim: "Desenlazar del plano") }
                        icon: { Image(systemName: "link.badge.minus") }
                }
                .buttonStyle(SecondaryButtonStyle())
            } else if model.plans.hasCustomPlan {
                Button {
                    gestor.enlazarCasaDeMarca(casa, planoID: "custom")
                } label: {
                    Label {
                        Text(verbatim: "Enlazar a mi plano"
                            + (model.customPlanName.map { " «\($0)»" } ?? ""))
                    } icon: { Image(systemName: "link") }
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                Button {
                    let habitaciones = casa.habitaciones.map {
                        (nombre: $0, dispositivos: [[String: Any]]())
                    }
                    if model.crearCasaDesdePropuesta(
                        nombre: nombresEditados[casa.id] ?? casa.nombre,
                        habitaciones: habitaciones.isEmpty
                            ? [(nombre: "Salón", dispositivos: [])]
                            : habitaciones) {
                        gestor.enlazarCasaDeMarca(casa, planoID: "custom")
                    }
                } label: {
                    Label {
                        Text(verbatim: "Crear plano con sus habitaciones")
                    } icon: { Image(systemName: "house.badge.plus") }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(14)
    }

    private func detalle(
        _ casa: GestorProveedoresDirectos.CasaDeMarca,
        enlazada: Casa?
    ) -> String {
        var partes = ["\(casa.dispositivos.count) dispositivos"]
        if !casa.habitaciones.isEmpty {
            partes.append(casa.habitaciones.joined(separator: ", "))
        }
        partes.append(enlazada?.planoID != nil
            ? "enlazada a tu plano" : "sin enlazar")
        return partes.joined(separator: " · ")
    }
}

/// Histórico de energía o sensor de un dispositivo, si su marca lo expone.
/// Sin serie declarada se dice, no se inventa una gráfica.
struct VistaHistoricoProveedor: View {
    let dispositivo: ProviderDevice
    @ObservedObject var gestor: GestorProveedoresDirectos
    @Environment(\.dismiss) private var dismiss

    @State private var serie: HistorySeries?
    @State private var problema: String?
    @State private var cargando = true
    @State private var dias = 1

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("Rango", selection: $dias) {
                        Text(verbatim: "24 horas").tag(1)
                        Text(verbatim: "7 días").tag(7)
                        Text(verbatim: "30 días").tag(30)
                    }
                    .pickerStyle(.segmented)
                    if cargando {
                        ProgressView().tint(Theme.muted)
                    } else if let problema {
                        ProblemLabel(text: problema)
                    } else if let serie, !serie.samples.isEmpty {
                        Card(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(verbatim: resumen(serie))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                ForEach(
                                    Array(serie.samples.suffix(24).enumerated()),
                                    id: \.offset
                                ) { _, muestra in
                                    HStack {
                                        Text(verbatim: muestra.date.formatted(
                                            date: .abbreviated, time: .shortened))
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(Theme.muted)
                                        Spacer()
                                        Text(verbatim: "\(muestra.value.formatted(.number.precision(.fractionLength(0...2)))) \(serie.unit ?? "")")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(Theme.text)
                                    }
                                }
                            }
                        }
                    } else {
                        Card(padding: 16) {
                            Text(verbatim: "Esta marca no ha devuelto "
                                + "histórico para este dispositivo en el "
                                + "rango elegido. El valor actual sí se ve "
                                + "en su fila; no se inventa ninguna serie.")
                                .font(.system(size: 14)).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 32)
                .readableWidth()
            }
            .background(Theme.background)
            .navigationTitle(dispositivo.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }.fontWeight(.semibold)
                }
            }
            .task(id: dias) { await cargar() }
        }
        .presentationBackground(Theme.background)
        .preferredColorScheme(.dark)
    }

    private func resumen(_ serie: HistorySeries) -> String {
        let valores = serie.samples.map(\.value)
        let unidad = serie.unit ?? ""
        return "\(serie.samples.count) muestras · mínimo "
            + "\((valores.min() ?? 0).formatted(.number.precision(.fractionLength(0...2)))) \(unidad)"
            + " · máximo "
            + "\((valores.max() ?? 0).formatted(.number.precision(.fractionLength(0...2)))) \(unidad)"
    }

    private func cargar() async {
        cargando = true
        problema = nil
        let hasta = Date()
        let desde = hasta.addingTimeInterval(-Double(dias) * 86_400)
        let resolucion: HistoryResolution = dias == 1 ? .hour
            : dias == 7 ? .day : .day
        do {
            serie = try await gestor.historico(
                marca: dispositivo.provider,
                dispositivoID: dispositivo.id,
                codigo: codigoHistorico,
                consulta: HistoryQuery(
                    from: desde, to: hasta, resolution: resolucion))
        } catch {
            problema = error.localizedDescription
        }
        cargando = false
    }

    private var codigoHistorico: String? {
        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .energyHistory(let estado): return estado.code
            case .sensorHistory(let estado): return estado.code
            case .energy(let codigo, .totalConsumption, _, _): return codigo
            case .energy(let codigo, .power, _, _): return codigo
            case .temperature(let codigo, _, _): return codigo
            default: continue
            }
        }
        return nil
    }
}

import SwiftUI
import HouseProviders
import HouseProvidersBridge

// Casas y dispositivos, simple: una lista de las casas que devuelve
// cada cuenta (la casa 123 de Ariston, la 456 de Ring…), dentro sus
// habitaciones y dentro sus dispositivos. Esas casas de marca no son
// el plano: desde cualquiera de los tres niveles —casa entera,
// habitación o dispositivo— se asigna a tu casa, y desde la
// habitación o el dispositivo también a una habitación tuya
// (habitación a habitación, dispositivo a habitación). Asignar solo
// cambia esta organización; no toca la cuenta de ninguna marca.

/// Lista casas de marca → habitaciones → dispositivos, con el mismo
/// menú «Asignar a…» en los tres niveles.
struct VistaCasasProveedores: View {
    @ObservedObject var gestor: GestorProveedoresDirectos

    @State private var problema: String?
    @State private var ocupado = false
    @State private var textoAlerta = ""
    @State private var alerta: AlertaCasa?
    @State private var dispositivoHistorico: ProviderDevice?
    @State private var dispositivoAbierto: ProviderDevice?
    @State private var encendidoPorConfirmar: ProviderDevice?
    /// Borrar nunca es de un toque: primero se confirma qué pasa con
    /// los dispositivos asignados.
    @State private var casaPorBorrar: Casa?
    @State private var habitacionPorBorrar: Habitacion?

    private enum AlertaCasa: Identifiable {
        case nuevaCasa
        /// Crear tu casa y asignarle estos dispositivos de golpe.
        case nuevaCasaPara([ProviderDevice])
        case renombrarCasa(Casa)
        case nuevaHabitacion(Casa)
        /// Crear una habitación en tu casa y asignarle estos
        /// dispositivos (una habitación de marca entera, o uno solo).
        case nuevaHabitacionPara(Casa, [ProviderDevice])
        case renombrarHabitacion(Habitacion)

        var id: String {
            switch self {
            case .nuevaCasa: return "nuevaCasa"
            case .nuevaCasaPara: return "nuevaCasaPara"
            case .renombrarCasa(let casa): return "renombrarCasa-\(casa.id)"
            case .nuevaHabitacion(let casa):
                return "nuevaHabitacion-\(casa.id)"
            case .nuevaHabitacionPara(let casa, _):
                return "nuevaHabitacionPara-\(casa.id)"
            case .renombrarHabitacion(let habitacion):
                return "renombrarHabitacion-\(habitacion.id)"
            }
        }

        var titulo: String {
            switch self {
            case .nuevaCasa, .nuevaCasaPara: return "Nueva casa"
            case .renombrarCasa: return "Renombrar casa"
            case .nuevaHabitacion, .nuevaHabitacionPara:
                return "Nueva habitación"
            case .renombrarHabitacion: return "Renombrar habitación"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if let problema {
                    ProblemLabel(text: problema)
                }
                if !gestor.algunaConectada {
                    sinDispositivos
                } else {
                    Footnote(text: "Estas son las casas de cada cuenta, "
                        + "no tu plano. Asigna una casa entera, una "
                        + "habitación o un dispositivo a tu casa con "
                        + "su botón «Asignar».")
                    ForEach(
                        gestor.marcas.filter { gestor.estaConectada($0) },
                        id: \.self
                    ) { marca in
                        ForEach(gestor.casasDeMarca(marca)) { casa in
                            seccionCasaDeMarca(casa)
                        }
                    }
                }
                seccionMisCasas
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
                .autocorrectionDisabled()
            Button("Guardar") { guardarAlerta() }
            Button("Cancelar", role: .cancel) { alerta = nil }
        }
        .sheet(item: $dispositivoAbierto) { dispositivo in
            VistaFamiliaDispositivo(dispositivo: dispositivo, gestor: gestor)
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
        .confirmationDialog(
            "¿Borrar \(casaPorBorrar?.nombre ?? "esta casa")?",
            isPresented: Binding(
                get: { casaPorBorrar != nil },
                set: { if !$0 { casaPorBorrar = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar casa", role: .destructive) {
                if let casa = casaPorBorrar {
                    gestor.borrarCasa(id: casa.id)
                }
                casaPorBorrar = nil
            }
            Button("Cancelar", role: .cancel) { casaPorBorrar = nil }
        } message: {
            Text(verbatim: "Se borran la casa y sus habitaciones de tu "
                + "organización. Los dispositivos no se borran de "
                + "ninguna cuenta: quedan sin asignar.")
        }
        .confirmationDialog(
            "¿Borrar \(habitacionPorBorrar?.nombre ?? "esta habitación")?",
            isPresented: Binding(
                get: { habitacionPorBorrar != nil },
                set: { if !$0 { habitacionPorBorrar = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar habitación", role: .destructive) {
                if let habitacion = habitacionPorBorrar {
                    gestor.borrarHabitacion(id: habitacion.id)
                }
                habitacionPorBorrar = nil
            }
            Button("Cancelar", role: .cancel) {
                habitacionPorBorrar = nil
            }
        } message: {
            Text(verbatim: "Sus dispositivos quedan en la casa, sin "
                + "habitación. No se borra nada de ninguna cuenta.")
        }
    }

    private var sinDispositivos: some View {
        Card(padding: 16) {
            HStack(alignment: .top, spacing: 14) {
                IconBadge(symbol: "house.fill", tint: Theme.warm)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Aún no hay dispositivos directos")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: "Conecta Aqara, Tapo, Xiaomi, Ring, "
                        + "SmartThings, 4HEAT, Ariston NET o Smart Life en "
                        + "Ajustes y sus casas aparecerán aquí, con sus "
                        + "habitaciones y dispositivos.")
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Nivel 1: casa de marca

    private func seccionCasaDeMarca(
        _ casa: GestorProveedoresDirectos.CasaDeMarca
    ) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                IconBadge(symbol: "house.fill", tint: Theme.warm)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: casa.nombre)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: detalleCasaDeMarca(casa))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                botonAsignar(casa.dispositivos)
            }
            ForEach(
                habitacionesDeMarca(casa.dispositivos), id: \.nombre
            ) { habitacion in
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Text(verbatim: habitacion.nombre)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                        if let resumen = resumenAsignacion(
                            habitacion.dispositivos) {
                            Text(verbatim: resumen)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.faint)
                        }
                        Spacer(minLength: 0)
                        botonAsignar(habitacion.dispositivos)
                    }
                    .padding(.horizontal, 6)
                    listaDispositivos(habitacion.dispositivos)
                }
            }
        }
    }

    private func detalleCasaDeMarca(
        _ casa: GestorProveedoresDirectos.CasaDeMarca
    ) -> String {
        var partes = [
            casa.marca.displayName,
            textoCantidadDispositivos(casa.dispositivos.count),
        ]
        if let resumen = resumenAsignacion(casa.dispositivos) {
            partes.append(resumen)
        }
        return partes.joined(separator: " · ")
    }

    /// Habitaciones tal como las declara la marca; los dispositivos
    /// sin habitación van juntos al final.
    private func habitacionesDeMarca(
        _ dispositivos: [ProviderDevice]
    ) -> [(nombre: String, dispositivos: [ProviderDevice])] {
        var orden: [String] = []
        var grupos: [String: [ProviderDevice]] = [:]
        for dispositivo in dispositivos {
            let nombre = dispositivo.roomName.flatMap {
                $0.isEmpty ? nil : $0
            } ?? "Sin habitación"
            if grupos[nombre] == nil { orden.append(nombre) }
            grupos[nombre, default: []].append(dispositivo)
        }
        return orden
            .sorted {
                if $0 == "Sin habitación" { return false }
                if $1 == "Sin habitación" { return true }
                return $0.localizedStandardCompare($1) == .orderedAscending
            }
            .map { (nombre: $0, dispositivos: grupos[$0] ?? []) }
    }

    /// A dónde está asignado un conjunto: «→ Mi casa · Salón» si todo
    /// va al mismo sitio, «→ varias casas» si está repartido y nada
    /// si aún no está asignado.
    private func resumenAsignacion(
        _ dispositivos: [ProviderDevice]
    ) -> String? {
        let destinos = Set(dispositivos.compactMap { dispositivo in
            gestor.organizacion.asignacion(de: dispositivo).map {
                "\($0.casaID)|\($0.habitacionID ?? "")"
            }
        })
        let asignados = dispositivos.filter {
            gestor.organizacion.asignacion(de: $0) != nil
        }.count
        guard asignados > 0 else { return nil }
        if destinos.count > 1 || asignados < dispositivos.count {
            return "→ varias casas"
        }
        guard let asignacion = dispositivos.first.flatMap({
            gestor.organizacion.asignacion(de: $0)
        }), let casa = gestor.organizacion.casa(id: asignacion.casaID)
        else { return nil }
        if let habitacionID = asignacion.habitacionID,
           let habitacion = gestor.organizacion.habitacion(
               id: habitacionID) {
            return "→ \(casa.nombre) · \(habitacion.nombre)"
        }
        return "→ \(casa.nombre)"
    }

    // MARK: - Nivel 3: dispositivos

    private func listaDispositivos(
        _ lista: [ProviderDevice]
    ) -> some View {
        Card {
            ForEach(Array(lista.enumerated()), id: \.offset) {
                indice, dispositivo in
                if indice > 0 { RowDivider() }
                HStack(spacing: 4) {
                    FilaDispositivoProveedor(
                        dispositivo: dispositivo,
                        alCambiarEncendido: { encendido in
                            pedirEncendido(dispositivo, encendido: encendido)
                        })
                    .contentShape(Rectangle())
                    .onTapGesture { dispositivoAbierto = dispositivo }
                    Menu {
                        menuAsignar([dispositivo])
                        if tieneHistorico(dispositivo) {
                            Divider()
                            Button {
                                dispositivoHistorico = dispositivo
                            } label: {
                                Label { Text(verbatim: "Ver histórico") }
                                    icon: {
                                        Image(systemName: "chart.xyaxis.line")
                                    }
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

    // MARK: - Asignar (el mismo menú en los tres niveles)

    private func botonAsignar(
        _ dispositivos: [ProviderDevice]
    ) -> some View {
        Menu {
            menuAsignar(dispositivos)
        } label: {
            Text(verbatim: "Asignar")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Theme.surface, in: Capsule())
        }
    }

    /// Asignar a tu casa, y si quieres a una habitación tuya. Vale
    /// igual para una casa de marca entera, una habitación suya o un
    /// solo dispositivo.
    @ViewBuilder
    private func menuAsignar(_ dispositivos: [ProviderDevice]) -> some View {
        ForEach(gestor.organizacion.casas) { casa in
            Menu {
                Button {
                    asignarTodos(dispositivos, aCasa: casa.id)
                } label: {
                    Label { Text(verbatim: "Sin habitación") }
                        icon: { Image(systemName: "house") }
                }
                ForEach(gestor.organizacion.habitaciones(de: casa.id)) {
                    habitacion in
                    Button(habitacion.nombre) {
                        asignarTodos(
                            dispositivos, aCasa: casa.id,
                            habitacionID: habitacion.id)
                    }
                }
                Button {
                    abrirAlerta(
                        .nuevaHabitacionPara(casa, dispositivos), texto: "")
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
            abrirAlerta(.nuevaCasaPara(dispositivos), texto: "")
        } label: {
            Label { Text(verbatim: "Nueva casa…") }
                icon: { Image(systemName: "plus") }
        }
        Divider()
        Button {
            asignarTodos(dispositivos, aCasa: nil)
        } label: {
            Label { Text(verbatim: OrganizacionCasas.sinAsignar) }
                icon: { Image(systemName: "tray") }
        }
    }

    private func asignarTodos(
        _ dispositivos: [ProviderDevice], aCasa casaID: String?,
        habitacionID: String? = nil
    ) {
        for dispositivo in dispositivos {
            gestor.asignar(
                dispositivo, aCasa: casaID, habitacionID: habitacionID)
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

    // MARK: - Tus casas (destino de las asignaciones)

    private var seccionMisCasas: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Tus casas")
            if gestor.organizacion.casas.isEmpty {
                Card(padding: 16) {
                    Text(verbatim: "Aún no tienes ninguna casa aquí. "
                        + "Crea una o asígnala al vuelo desde el botón "
                        + "«Asignar» de cualquier casa, habitación o "
                        + "dispositivo.")
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(gestor.organizacion.casas) { casa in
                tarjetaMiCasa(casa)
            }
            Button { abrirAlerta(.nuevaCasa, texto: "") } label: {
                Label { Text(verbatim: "Nueva casa") }
                    icon: { Image(systemName: "plus") }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func tarjetaMiCasa(_ casa: Casa) -> some View {
        let habitaciones = gestor.organizacion.habitaciones(de: casa.id)
        let asignados = gestor.organizacion.dispositivos(
            enCasa: casa.id, de: gestor.dispositivosTodos).count
        return Card(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    IconBadge(symbol: "house.fill", tint: Theme.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: casa.nombre)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text(verbatim: textoCantidadDispositivos(
                            asignados, asignados: true))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                    Menu {
                        Button {
                            abrirAlerta(
                                .renombrarCasa(casa), texto: casa.nombre)
                        } label: {
                            Label { Text(verbatim: "Renombrar casa") }
                                icon: { Image(systemName: "pencil") }
                        }
                        Button {
                            abrirAlerta(.nuevaHabitacion(casa), texto: "")
                        } label: {
                            Label { Text(verbatim: "Añadir habitación") }
                                icon: { Image(systemName: "plus") }
                        }
                        Button(role: .destructive) {
                            casaPorBorrar = casa
                        } label: {
                            Label { Text(verbatim: "Borrar casa") }
                                icon: { Image(systemName: "trash") }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                    }
                    .accessibilityLabel("Editar casa \(casa.nombre)")
                }
                ForEach(habitaciones) { habitacion in
                    HStack(spacing: 8) {
                        Text(verbatim: habitacion.nombre)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.text)
                        Text(verbatim: "\(gestor.organizacion.dispositivos(enHabitacion: habitacion.id, de: gestor.dispositivosTodos).count)")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.faint)
                        Spacer(minLength: 0)
                        Menu {
                            Button {
                                abrirAlerta(
                                    .renombrarHabitacion(habitacion),
                                    texto: habitacion.nombre)
                            } label: {
                                Label {
                                    Text(verbatim: "Renombrar habitación")
                                } icon: { Image(systemName: "pencil") }
                            }
                            Button(role: .destructive) {
                                habitacionPorBorrar = habitacion
                            } label: {
                                Label {
                                    Text(verbatim: "Borrar habitación")
                                } icon: { Image(systemName: "trash") }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.faint)
                        }
                        .accessibilityLabel(
                            "Editar habitación \(habitacion.nombre)")
                    }
                    .padding(.leading, 52)
                }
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
        let nombre = textoAlerta.trimmingCharacters(in: .whitespaces)
        switch alerta {
        case .nuevaCasa:
            gestor.crearCasa(nombre: nombre)
        case .nuevaCasaPara(let dispositivos):
            gestor.crearCasa(nombre: nombre)
            if let casa = gestor.organizacion.casas.last(
                where: { $0.nombre == nombre }) {
                asignarTodos(dispositivos, aCasa: casa.id)
            }
        case .renombrarCasa(let casa):
            gestor.renombrarCasa(id: casa.id, nombre: nombre)
        case .nuevaHabitacion(let casa):
            gestor.crearHabitacion(casaID: casa.id, nombre: nombre)
        case .nuevaHabitacionPara(let casa, let dispositivos):
            gestor.crearHabitacion(casaID: casa.id, nombre: nombre)
            if let habitacion = gestor.organizacion
                .habitaciones(de: casa.id)
                .last(where: { $0.nombre == nombre }) {
                asignarTodos(
                    dispositivos, aCasa: casa.id,
                    habitacionID: habitacion.id)
            }
        case .renombrarHabitacion(let habitacion):
            gestor.renombrarHabitacion(id: habitacion.id, nombre: nombre)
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
        var partes = [textoCantidadDispositivos(casa.dispositivos.count)]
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
        .preferredColorScheme(Theme.esquema)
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

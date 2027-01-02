import SwiftUI
import UIKit
import AVKit
import HouseProviders
import HouseProvidersBridge

/// Supercomponente de familia: la misma pantalla para una cámara, un
/// enchufe o una luz sea de la marca que sea. Muestra solo las
/// capacidades que el dispositivo declara (perfil unificado); lo que
/// una marca no da, simplemente no aparece. Los controles escriben por
/// el gestor común, que traduce la acción a cada protocolo.
struct VistaFamiliaDispositivo: View {
    let dispositivo: ProviderDevice
    @ObservedObject var gestor: GestorProveedoresDirectos
    @Environment(\.dismiss) private var cerrar
    @State private var ocupado = false
    @State private var problema: String?
    @State private var confirmarSensible: DeviceAction?
    @State private var reproductor: AVPlayer?
    @State private var cargandoVideo = false
    @State private var problemaVideo: String?
    @State private var instantanea: Data?
    @State private var horaInstantanea: Date?
    @State private var cargandoInstantanea = false
    @State private var problemaInstantanea: String?
    @State private var eventos: [DoorEvent]?
    @State private var cargandoEventos = false
    @State private var problemaEventos: String?
    @State private var eventosActivos: [DoorEvent]?
    @State private var cargandoEventosActivos = false
    @State private var problemaEventosActivos: String?
    @State private var reproductorGrabacion: AVPlayer?
    /// Fecha del evento cuya grabación suena, si se eligió del
    /// historial; nil para la última grabación, cuya fecha la
    /// cuenta no devuelve a esta pantalla.
    @State private var fechaGrabacion: Date?
    @State private var cargandoGrabacion = false
    @State private var problemaGrabacion: String?
    @State private var periodoHistorialDias = 7
    /// Serie de energía por periodo, separada de la del historial
    /// genérico: rangos distintos no comparten estado ni se
    /// presentan el uno con la etiqueta del otro.
    @State private var seriesHistorialEnergia: [String: HistorySeries] = [:]
    @State private var cargandoHistorialEnergia = false
    @State private var problemaHistorialEnergia: String?
    /// Ya se pidió la serie del periodo: sin serie tras pedirla es
    /// «sin dato», no una sección a medias.
    @State private var historialEnergiaConsultado = false
    @State private var seriesHistorial: [String: HistorySeries] = [:]
    @State private var cargandoHistorial: Set<String> = []
    @State private var problemaHistorial: [String: String] = [:]
    @State private var sinDatoHistorial: Set<String> = []
    @State private var colorElegido = Color.white
    @State private var colorInicializado = false

    private var perfil: PerfilDispositivo { dispositivo.perfil }
    private var marca: ProviderID { dispositivo.provider }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    cabecera
                    directo
                    instantaneaYEventos
                    historialCamaraTapo
                    datos
                    if let problema {
                        Text(verbatim: problema)
                            .font(.system(size: 14)).foregroundStyle(Theme.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    encendido
                    enchufe
                    caldera
                    luz
                    camara
                    camaraSinDatos
                    clima
                    aspirador
                    alarmaYMedia
                    historialEnergia
                    resto
                    historial
                    genericos
                    capacidadesExtra
                }
                .padding(16)
            }
            .onAppear { Haptics.shared.play("tick") }
            .navigationTitle(dispositivo.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { cerrar() }
                }
            }
            .confirmationDialog(
                "¿Seguro?", isPresented: Binding(
                    get: { confirmarSensible != nil },
                    set: { if !$0 { confirmarSensible = nil } })
            ) {
                Button("Confirmar") {
                    if let accion = confirmarSensible {
                        ejecutar(accion, confirmada: true)
                    }
                    confirmarSensible = nil
                }
                Button("Cancelar", role: .cancel) { confirmarSensible = nil }
            } message: {
                Text(verbatim: "Esta acción se ejecuta una sola vez "
                    + "en el dispositivo.")
            }
        }
    }

    private var cabecera: some View {
        Card(padding: 16) {
            HStack(spacing: 14) {
                IconBadge(
                    symbol: perfil.subtipoSensor?.simbolo
                        ?? perfil.familia.simbolo,
                    tint: AspectoMarca.tinte(marca))
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: perfil.subtipoSensor?.nombre
                        ?? perfil.familia.nombre)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: detalle)
                        .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                }
                Spacer()
                if ocupado { ProgressView() }
            }
        }
    }

    private var detalle: String {
        var partes = [marca.displayName]
        if let habitacion = dispositivo.roomName, !habitacion.isEmpty {
            partes.append(habitacion)
        }
        if dispositivo.isOnline == false { partes.append("sin conexión") }
        if let leido = textoLeido { partes.append(leido) }
        if let bateria = perfil.bateria {
            partes.append("batería \(formato(bateria)) %")
        } else if perfil.bateriaDeclarada {
            partes.append("batería sin dato")
        }
        if let lectura = perfil.fechaLectura {
            partes.append("lectura de "
                + lectura.formatted(
                    date: .abbreviated, time: .shortened))
        }
        return partes.joined(separator: " · ")
    }

    /// Qué es la temperatura actual si el proveedor lo declara en
    /// `raw` (acumulador, agua del termo, ambiente de la zona…):
    /// sin eso, dos «Temperatura» en la misma pantalla no dicen
    /// cuál es cuál. Sin declaración, el título genérico de siempre.
    private var tituloTemperaturaActual: String {
        dispositivo.raw["temperaturaActualTitulo"]?.stringValue
            ?? "Temperatura"
    }

    /// Qué es la temperatura del sensor suelto (p. ej. la exterior
    /// de Ariston NET), si el proveedor lo declara.
    private var tituloTemperaturaSensor: String {
        dispositivo.raw["temperaturaSensorTitulo"]?.stringValue
            ?? "Temperatura"
    }

    /// Planta Ariston GALEVO: su interruptor de encendido es el
    /// modo de la instalación (apagado frente a verano, invierno,
    /// vacaciones…), declarado por el proveedor en `raw`.
    private var esModoDePlanta: Bool {
        dispositivo.raw["encendidoEsModoDePlanta"] == .bool(true)
    }

    /// Cuándo se leyeron estos datos de la cuenta, si el proveedor
    /// lo declara (`leidaEl`): es la hora de lectura, no la de la
    /// medición, y evita presentar como «ahora» un dato espaciado
    /// por el límite de peticiones de la marca.
    private var textoLeido: String? {
        guard let texto = dispositivo.raw["leidaEl"]?.stringValue,
              let fecha = ISO8601DateFormatter().date(from: texto)
        else { return nil }
        let hora = fecha.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(fecha) {
            return "datos de las \(hora)"
        }
        return "datos del "
            + fecha.formatted(date: .abbreviated, time: .shortened)
    }

    /// Directo de cámara/mirilla: se pide la URL temporal a la
    /// marca y se reproduce aquí. Si la marca exige sesión P2P
    /// (Xiaomi MISS, Aqara) se dice claro, no se finge imagen.
    @ViewBuilder private var directo: some View {
        if perfil.familia == .camara || perfil.familia == .mirilla {
            seccion("Vídeo en directo") {
                if marca == .tapo {
                    // Sin vía de directo constatada para Tapo en
                    // este cliente: «sin dato» y ningún botón que
                    // siempre falle al tocarlo.
                    filaDato(titulo: "Directo", valor: "sin dato")
                } else if let reproductor {
                    VideoPlayer(player: reproductor)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Button("Detener") {
                        reproductor.pause(); self.reproductor = nil
                    }
                } else {
                    Button {
                        cargarVideo()
                    } label: {
                        if cargandoVideo { ProgressView() }
                        else {
                            Label { Text(verbatim: "Ver en directo") }
                                icon: { Image(systemName: "play.fill") }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(cargandoVideo || dispositivo.isOnline == false)
                }
                if let problemaVideo {
                    Text(verbatim: problemaVideo)
                        .font(.system(size: 13.5)).foregroundStyle(Theme.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .onDisappear { reproductor?.pause(); reproductor = nil }
        }
    }

    private func cargarVideo() {
        Haptics.shared.play("light")
        cargandoVideo = true; problemaVideo = nil
        Task { @MainActor in
            defer { cargandoVideo = false }
            do {
                guard let url = try await gestor.videoURL(
                    marca: marca, dispositivoID: dispositivo.id)
                else {
                    problemaVideo = "Esta cámara no ofrece vídeo "
                        + "reproducible desde su cuenta todavía."
                    return
                }
                let player = AVPlayer(url: url)
                reproductor = player
                player.play()
            } catch {
                problemaVideo = error.localizedDescription
            }
        }
    }

    /// Instantánea y eventos recientes, solo si la cuenta declara
    /// alguna de las dos cosas en la capacidad de mirilla. La imagen
    /// puede ser la última guardada por la marca: se enseña la hora
    /// de carga y se dice, sin fingir que es el directo.
    @ViewBuilder private var instantaneaYEventos: some View {
        if let mirilla = perfil.mirilla,
           mirilla.hasSnapshot || mirilla.hasEventHistory
            || mirilla.hasActiveEvents {
            seccion("Instantánea y eventos") {
                if mirilla.hasActiveEvents {
                    HStack {
                        Text(verbatim: "Ahora mismo")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Spacer()
                        if cargandoEventosActivos { ProgressView() }
                        Button("Actualizar") { cargarEventosActivos() }
                            .disabled(cargandoEventosActivos)
                    }
                    if let problemaEventosActivos {
                        Text(verbatim: problemaEventosActivos)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.red)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let eventosActivos {
                        if eventosActivos.isEmpty {
                            Text(verbatim: "La cuenta no ha devuelto "
                                + "llamada ni movimiento activo con "
                                + "fecha legible en este dispositivo "
                                + "ahora. Esto se consulta al abrir y "
                                + "al actualizar; no es un aviso en el "
                                + "teléfono.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            ForEach(eventosActivos, id: \.id) { evento in
                                HStack {
                                    Text(verbatim: nombreEvento(evento.kind))
                                        .font(.system(size: 15, weight: .semibold))
                                    Spacer()
                                    Text(verbatim: evento.date.formatted(
                                        date: .omitted, time: .shortened))
                                        .foregroundStyle(Theme.muted)
                                }
                            }
                        }
                    }
                }
                if mirilla.hasSnapshot {
                    if let instantanea,
                       let imagen = UIImage(data: instantanea) {
                        Image(uiImage: imagen)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        if let horaInstantanea {
                            Text(verbatim: "Cargada a las "
                                + horaInstantanea.formatted(
                                    date: .omitted, time: .standard)
                                + ". Puede ser la última imagen guardada "
                                + "por la cuenta, no necesariamente de ahora.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button {
                        cargarInstantanea()
                    } label: {
                        if cargandoInstantanea { ProgressView() }
                        else {
                            Label {
                                Text(verbatim: instantanea == nil
                                    ? "Ver instantánea"
                                    : "Actualizar instantánea")
                            } icon: {
                                Image(systemName: "camera.fill")
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(cargandoInstantanea
                        || dispositivo.isOnline == false)
                    if let problemaInstantanea {
                        Text(verbatim: problemaInstantanea)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if mirilla.hasEventHistory {
                    HStack {
                        Text(verbatim: "Eventos recientes")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Spacer()
                        if cargandoEventos { ProgressView() }
                        Button("Actualizar") { cargarEventos() }
                            .disabled(cargandoEventos)
                    }
                    if let problemaEventos {
                        Text(verbatim: problemaEventos)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.red)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let eventos {
                        if eventos.isEmpty {
                            Text(verbatim: "Sin dato: la cuenta no ha "
                                + "devuelto eventos de los últimos "
                                + "30 días. Sin "
                                + "plan de grabación de la marca puede no "
                                + "haber historial guardado, o no haberse "
                                + "podido leer la fecha de los eventos.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            ForEach(eventos, id: \.id) { evento in
                                HStack {
                                    Text(verbatim: nombreEvento(evento.kind))
                                    Spacer()
                                    Text(verbatim: evento.date.formatted(
                                        date: .abbreviated,
                                        time: .shortened))
                                        .foregroundStyle(Theme.muted)
                                    // Grabación de este evento, solo
                                    // si la cuenta declara grabación
                                    // o grabaciones disponibles.
                                    if perfil.estadoCamara?.grabacion == true
                                        || perfil.estadoCamara?
                                            .control(.grabacion)?
                                            .valorBool == true
                                        || perfil.estadoCamara?
                                            .control(
                                                .grabacionesDisponibles)?
                                            .valorBool == true {
                                        Button {
                                            cargarGrabacion(evento: evento)
                                        } label: {
                                            Image(systemName:
                                                "play.circle.fill")
                                        }
                                        .buttonStyle(.borderless)
                                        .disabled(cargandoGrabacion)
                                        .accessibilityLabel(
                                            "Ver grabación de este evento")
                                    }
                                }
                            }
                        }
                    }
                    // Reproductor común: la grabación elegida del
                    // historial o la última, solo si la cuenta
                    // declara grabación o grabaciones
                    // disponibles de este dispositivo.
                    if perfil.estadoCamara?.grabacion == true
                                        || perfil.estadoCamara?
                                            .control(.grabacion)?
                                            .valorBool == true
                                        || perfil.estadoCamara?
                                            .control(
                                                .grabacionesDisponibles)?
                                            .valorBool == true {
                        if let reproductorGrabacion {
                            VideoPlayer(player: reproductorGrabacion)
                                .frame(height: 220)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            if let fechaGrabacion {
                                Text(verbatim: "Grabación del evento del "
                                    + fechaGrabacion.formatted(
                                        date: .abbreviated,
                                        time: .shortened) + ".")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(Theme.muted)
                            }
                            Button("Detener") {
                                reproductorGrabacion.pause()
                                self.reproductorGrabacion = nil
                                fechaGrabacion = nil
                            }
                        } else {
                            Button {
                                cargarUltimaGrabacion()
                            } label: {
                                if cargandoGrabacion { ProgressView() }
                                else {
                                    Label {
                                        Text(verbatim: "Ver última grabación")
                                    } icon: {
                                        Image(systemName: "play.rectangle.fill")
                                    }
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(cargandoGrabacion)
                        }
                        if let problemaGrabacion {
                            Text(verbatim: problemaGrabacion)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .task {
                if mirilla.hasActiveEvents, eventosActivos == nil {
                    cargarEventosActivos()
                }
                if mirilla.hasEventHistory, eventos == nil {
                    cargarEventos()
                }
            }
            .onDisappear {
                reproductorGrabacion?.pause()
                reproductorGrabacion = nil
                fechaGrabacion = nil
            }
        }
    }

    /// Tapo sin vía constatada de eventos, grabaciones ni
    /// instantánea en este cliente: se dice «sin dato», sin fecha
    /// inventada y sin botón que prometa lo que la cuenta no da
    /// aquí. Se consultan en la app oficial, donde también se
    /// hacen las altas.
    @ViewBuilder private var historialCamaraTapo: some View {
        if marca == .tapo, perfil.mirilla == nil,
           perfil.familia == .camara || perfil.familia == .mirilla
            || perfil.estadoCamara != nil {
            seccion("Eventos y grabaciones") {
                filaDato(titulo: "Eventos", valor: "sin dato")
                filaDato(titulo: "Grabaciones", valor: "sin dato")
                filaDato(titulo: "Instantánea", valor: "sin dato")
                Text(verbatim: "La cuenta Tapo no ha dado aquí "
                    + "eventos, grabaciones ni instantánea con "
                    + "fecha; se consultan en la app oficial, "
                    + "donde también se hacen las altas.")
                    .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func cargarInstantanea() {
        Haptics.shared.play("light")
        cargandoInstantanea = true; problemaInstantanea = nil
        Task { @MainActor in
            defer { cargandoInstantanea = false }
            do {
                guard let datos = try await gestor.instantanea(
                    marca: marca, dispositivoID: dispositivo.id),
                    UIImage(data: datos) != nil
                else {
                    problemaInstantanea = "La cuenta no ha devuelto "
                        + "una instantánea legible ahora mismo."
                    return
                }
                instantanea = datos
                horaInstantanea = Date()
            } catch {
                problemaInstantanea = error.localizedDescription
            }
        }
    }

    private func cargarEventos() {
        cargandoEventos = true; problemaEventos = nil
        Task { @MainActor in
            defer { cargandoEventos = false }
            let hasta = Date()
            do {
                eventos = try await gestor.eventosPuerta(
                    marca: marca, dispositivoID: dispositivo.id,
                    consulta: HistoryQuery(
                        from: hasta.addingTimeInterval(-30 * 86_400),
                        to: hasta, resolution: .day))
            } catch {
                problemaEventos = error.localizedDescription
            }
        }
    }

    private func cargarEventosActivos() {
        cargandoEventosActivos = true; problemaEventosActivos = nil
        Task { @MainActor in
            defer { cargandoEventosActivos = false }
            do {
                eventosActivos = try await gestor.eventosActivosPuerta(
                    marca: marca, dispositivoID: dispositivo.id)
            } catch {
                problemaEventosActivos = error.localizedDescription
            }
        }
    }

    private func cargarUltimaGrabacion() {
        Haptics.shared.play("light")
        cargandoGrabacion = true; problemaGrabacion = nil
        Task { @MainActor in
            defer { cargandoGrabacion = false }
            do {
                guard let url = try await gestor.ultimaGrabacionURL(
                    marca: marca, dispositivoID: dispositivo.id)
                else {
                    problemaGrabacion = "La cuenta no ha devuelto una "
                        + "grabación reproducible. Puede faltar el plan "
                        + "de grabación de la marca, no haber eventos "
                        + "grabados o no haberse podido leer la fecha "
                        + "del evento más reciente."
                    return
                }
                let player = AVPlayer(url: url)
                reproductorGrabacion = player
                fechaGrabacion = nil
                player.play()
            } catch {
                problemaGrabacion = error.localizedDescription
            }
        }
    }

    /// Grabación de un evento concreto del historial, con su
    /// fecha real enseñada junto al reproductor.
    private func cargarGrabacion(evento: DoorEvent) {
        cargandoGrabacion = true; problemaGrabacion = nil
        Task { @MainActor in
            defer { cargandoGrabacion = false }
            do {
                guard let url = try await gestor.grabacionURL(
                    marca: marca, dispositivoID: dispositivo.id,
                    eventoID: evento.id)
                else {
                    problemaGrabacion = "La cuenta no ha devuelto una "
                        + "grabación reproducible de este evento. "
                        + "Puede faltar el plan de grabación de la "
                        + "marca o no haberse guardado su vídeo."
                    return
                }
                let player = AVPlayer(url: url)
                reproductorGrabacion = player
                fechaGrabacion = evento.date
                player.play()
            } catch {
                problemaGrabacion = error.localizedDescription
            }
        }
    }

    /// Tipo de evento en español; lo no conocido no enseña el código
    /// crudo de la marca.
    private func nombreEvento(_ tipo: String) -> String {
        EstadoCamara.textoEvento(tipo)
    }

    /// Qué es y sus datos, tal como los declara su cuenta.
    private var datos: some View {
        seccion("Datos") {
            filaDato(titulo: "Qué es", valor: perfil.familia.nombre)
            filaDato(titulo: "Marca", valor: marca.displayName)
            if let producto = dispositivo.productName, !producto.isEmpty {
                filaDato(titulo: "Modelo", valor: producto)
            }
            if let categoria = dispositivo.category, !categoria.isEmpty {
                filaDato(titulo: "Categoría", valor: categoria)
            }
            // Solo si la cuenta la declara en el listado; sin
            // declaración no hay fila ni versión inventada.
            if let firmware = perfil.firmware {
                filaDato(titulo: "Firmware", valor: firmware)
            }
            if let casa = dispositivo.homeName, !casa.isEmpty {
                filaDato(titulo: "Casa", valor: casa)
            }
            if let habitacion = dispositivo.roomName, !habitacion.isEmpty {
                filaDato(titulo: "Habitación", valor: habitacion)
            }
            // Sin dato de conexión no se finge «en línea»: en
            // 4HEAT la cuenta no lo declara y valía nil siempre.
            filaDato(titulo: "Estado", valor: dispositivo.isOnline == true
                ? "en línea"
                : dispositivo.isOnline == false
                    ? "sin conexión" : "no consta")
            if let bateria = perfil.bateria {
                filaDato(titulo: "Batería", valor: "\(formato(bateria)) %")
            } else if perfil.bateriaDeclarada {
                filaDato(titulo: "Batería", valor: "sin dato")
            }
            if let lectura = perfil.fechaLectura {
                filaDato(
                    titulo: "Última lectura",
                    valor: lectura
                        .formatted(date: .abbreviated, time: .shortened))
            }
            filaDato(titulo: "Capacidades",
                     valor: "\(dispositivo.capabilities.count)")
        }
    }

    @ViewBuilder private var encendido: some View {
        if !perfil.canales.isEmpty {
            // Planta Ariston GALEVO: el interruptor es su modo
            // (apagado frente a verano/invierno/vacaciones…), no
            // un encendido eléctrico. Confirma en ambos sentidos
            // y se explica a qué modo vuelve al encender.
            seccion("Encendido") {
                ForEach(Array(perfil.canales.enumerated()), id: \.offset) {
                    _, canal in
                    filaInterruptor(
                        titulo: canal.canal.map { "Canal \($0)" } ?? "Encendido",
                        encendido: canal.encendido
                    ) { valor in
                        pedir(.setPower(channel: canal.canal, isOn: valor),
                              sensible: esModoDePlanta
                                  || (perfil.familia == .caldera && valor))
                    }
                }
                if esModoDePlanta {
                    Text(verbatim: "Apagar pone la instalación en «apagado». "
                            + "Al encender desde aquí vuelve al modo "
                            + "que tenía al apagarla en esta sesión; "
                            + "si ya estaba apagada, enciende en "
                            + "«invierno». El modo exacto (verano, "
                            + "vacaciones…) se elige en «Modo de la "
                            + "instalación», en Más controles.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
    }

    /// Enchufe/regleta como tipo completo, sea de la marca que
    /// sea: canales, potencia ahora, consumos e histórico solo
    /// con datos declarados y cuenta atrás por canal solo si la
    /// cuenta la declara. Las filas fijas de la familia (potencia
    /// ahora, consumo de hoy, del mes y total e historial por
    /// periodo) salen con valor o «sin dato», nunca omitidas ni
    /// con un cero fingido; tensión y corriente solo si se
    /// declaran. El
    /// encendido por canal va en «Encendido», como el resto de
    /// familias, y el histórico declarado se consulta en
    /// «Historial de energía».
    @ViewBuilder private var enchufe: some View {
        if let enchufe = perfil.enchufe {
            seccion(perfil.familia.nombre) {
                // Actual narrativo como el de la cámara: solo lo
                // que consta; sin dato conocido, «sin dato».
                filaDato(titulo: "Ahora",
                         valor: enchufe.resumenActual ?? "sin dato")
                if enchufe.canales.count > 1 {
                    filaDato(titulo: "Canales",
                             valor: enchufe.textoCanales)
                }
                filaDato(titulo: "Potencia ahora",
                         valor: textoMedidaEnchufe(enchufe.potenciaAhora))
                // Hoy, mes y total siempre: el que no se declare
                // o no tenga valor sale «sin dato», no se omite.
                ForEach(Array(EstadoEnchufe.magnitudesConsumo
                    .enumerated()), id: \.offset) { _, magnitud in
                    filaDato(
                        titulo: MedidaEnchufe.nombre(magnitud),
                        valor: textoMedidaEnchufe(
                            enchufe.medida(magnitud)))
                }
                ForEach(Array(enchufe.medidas.filter {
                    $0.magnitud == .voltage || $0.magnitud == .current
                }.enumerated()), id: \.offset) { _, medida in
                    filaDato(titulo: medida.nombre,
                             valor: textoMedidaEnchufe(medida))
                }
                // Con histórico declarado se nombran sus
                // magnitudes aquí y la serie se consulta en
                // «Historial de energía»; sin él, «sin dato».
                filaDato(titulo: "Historial por periodo",
                         valor: enchufe.textoHistorial)
                ForEach(Array(enchufe.cuentasAtras.enumerated()),
                        id: \.offset) { _, cuenta in
                    filaCuentaAtras(
                        codigo: cuenta.codigo, valor: cuenta.valor,
                        rango: cuenta.rango, unidad: cuenta.unidad,
                        escribible: cuenta.escribible)
                }
            }
        }
    }

    /// Medida de enchufe en palabras: sin declaración o sin valor
    /// es «sin dato», nunca cero; el consumo va con tres decimales
    /// para que 40 Wh en kWh no salga «0 kWh».
    private func textoMedidaEnchufe(_ medida: MedidaEnchufe?) -> String {
        guard let medida, let valor = medida.valor
        else { return "sin dato" }
        switch medida.magnitud {
        case .todayConsumption, .monthConsumption, .totalConsumption:
            return EstadoEnchufe.numeroConsumo(
                valor, unidad: medida.unidad)
        case .power, .voltage, .current:
            return EstadoEnchufe.numero(valor, unidad: medida.unidad)
        }
    }

    @ViewBuilder private var luz: some View {
        if perfil.brillo != nil || perfil.temperaturaColor != nil
            || perfil.admiteColor {
            seccion("Luz") {
                if let brillo = perfil.brillo {
                    filaDeslizador(titulo: "Brillo", valor: brillo.valor,
                                   rango: brillo.rango) {
                        ejecutar(.setBrightness($0))
                    }
                }
                if let temperatura = perfil.temperaturaColor {
                    filaDeslizador(titulo: "Temperatura de color",
                                   valor: temperatura.valor,
                                   rango: temperatura.rango) {
                        ejecutar(.setColorTemperature($0))
                    }
                }
                if perfil.admiteColor {
                    // Selector solo si el dispositivo declara color.
                    // Se aplica con botón, no al arrastrar: cada
                    // envío es una llamada a la nube de la marca y
                    // TP-Link bloquea por exceso de llamadas.
                    HStack(spacing: 12) {
                        ColorPicker("Color", selection: $colorElegido,
                                    supportsOpacity: false)
                        Button("Aplicar color") {
                            ejecutar(.setColor(hexDeColorElegido))
                        }
                        .buttonStyle(.bordered)
                        .disabled(ocupado)
                    }
                    .onAppear {
                        if !colorInicializado {
                            colorInicializado = true
                            if let actual = perfil.color,
                               let color = colorDesdeHex(actual) {
                                colorElegido = color
                            }
                        }
                    }
                }
            }
        }
    }

    /// Cámara/mirilla como tipo completo: la misma sección sea la
    /// marca que sea, solo con las capacidades presentes en
    /// `estadoCamara` y con su rango o valores declarados. Lo que
    /// una marca no declara no aparece; lo declarado sin valor es
    /// «sin dato», nunca un interruptor apagado inventado.
    @ViewBuilder private var camara: some View {
        if let estado = perfil.estadoCamara {
            seccion(perfil.familia.nombre) {
                filaDato(titulo: "Ahora",
                         valor: estado.resumenActual ?? "sin dato")
                if let ultimo = estado.ultimoEvento {
                    filaDato(
                        titulo: "Último evento",
                        valor: EstadoCamara.textoEvento(ultimo.kind)
                            + " · " + ultimo.date.formatted(
                                date: .abbreviated, time: .shortened))
                }
                // Historial solo si la cuenta lo declara o ya dio
                // eventos: declarado sin eventos leídos es «sin
                // dato», no «sin eventos».
                if let historial = estado.textoHistorial {
                    filaDato(titulo: "Historial", valor: historial)
                }
                if let presencia = estado.presencia,
                   let desde = presencia.since {
                    filaDato(
                        titulo: presencia.occupied == true
                            ? "Hay alguien desde"
                            : "Sin nadie desde",
                        valor: desde.formatted(
                            date: .abbreviated, time: .shortened))
                }
                if let fecha = estado.fechaLectura {
                    filaDato(
                        titulo: "Datos leídos",
                        valor: fecha.formatted(
                            date: .abbreviated, time: .shortened))
                }
                if estado.privacidadDeclarada {
                    if let control = estado.control(.privacidad),
                       !control.escribible {
                        // Declarada de solo lectura: dato legible,
                        // no un interruptor que escribiría contra
                        // lo que la cuenta declara.
                        filaDato(
                            titulo: "Privacidad",
                            valor: estado.privacidad.map {
                                $0 ? "sí" : "no"
                            } ?? "sin dato")
                    } else {
                        filaInterruptor(titulo: "Privacidad",
                                        encendido: estado.privacidad) {
                            pedir(.setCameraPrivacy($0), sensible: true)
                        }
                    }
                }
                if let control = estado.control(.visionNocturna),
                   !control.valores.isEmpty, control.escribible {
                    // Modo enumerado declarado (auto/on/off): se
                    // elige entre sus valores, con su código. Sin
                    // valor consta «sin dato» y elegirlo no envía
                    // un valor vacío que la marca rechazaría.
                    Picker("Visión nocturna", selection: Binding(
                        get: { control.valorTexto ?? "" },
                        set: {
                            if !$0.isEmpty {
                                pedir(.genericEnum(
                                    code: control.codigo, value: $0),
                                    sensible: true)
                            }
                        })) {
                        if control.valorTexto == nil {
                            Text(verbatim: "sin dato").tag("")
                        }
                        ForEach(control.valores, id: \.self) {
                            Text(verbatim: etiquetaValorGenerico(
                                codigo: control.codigo,
                                valor: $0)).tag($0)
                        }
                    }
                    .disabled(ocupado)
                } else if let control = estado.control(.visionNocturna),
                          !control.valores.isEmpty {
                    // Declarada pero no escribible: dato legible,
                    // no un selector deshabilitado que parezca
                    // editable.
                    filaDato(
                        titulo: "Visión nocturna",
                        valor: control.valorTexto.map {
                            etiquetaValorGenerico(
                                codigo: control.codigo, valor: $0)
                        } ?? "sin dato")
                } else if let control = estado.control(.visionNocturna),
                          control.valorTexto != nil {
                    // Modo declarado sin valores enumerados que
                    // ofrecer (p. ej. automática Tuya): dato
                    // legible, no «sin dato» ni selector inventado.
                    filaDato(
                        titulo: "Visión nocturna",
                        valor: etiquetaValorGenerico(
                            codigo: control.codigo,
                            valor: control.valorTexto ?? ""))
                } else if let nocturna = estado.visionNocturna {
                    filaInterruptor(titulo: "Visión nocturna",
                                    encendido: nocturna) {
                        pedir(.setCameraNightVision($0), sensible: true)
                    }
                }
                if let control = estado.control(.deteccionMovimiento),
                   !control.escribible {
                    filaDato(
                        titulo: "Detección de movimiento",
                        valor: estado.deteccionMovimiento.map {
                            $0 ? "sí" : "no"
                        } ?? "sin dato")
                } else if let movimiento = estado.deteccionMovimiento {
                    filaInterruptor(titulo: "Detección de movimiento",
                                    encendido: movimiento) {
                        pedir(.setCameraMotionDetection($0),
                              sensible: true)
                    }
                }
                if let control = estado.control(.grabacion) {
                    filaControlCamara(control)
                } else if let grabacion = estado.grabacion {
                    filaDato(titulo: "Grabación",
                             valor: grabacion ? "grabando" : "no graba")
                }
                if let control = estado.control(.seguimiento),
                   !control.escribible {
                    filaDato(
                        titulo: "Seguimiento",
                        valor: estado.seguimiento.map {
                            $0 ? "sí" : "no"
                        } ?? "sin dato")
                } else if let seguimiento = estado.seguimiento {
                    filaInterruptor(titulo: "Seguimiento",
                                    encendido: seguimiento) {
                        pedir(.setCameraTracking($0), sensible: true)
                    }
                }
                // Resto de controles agrupados por papel (patrulla,
                // imagen invertida, LED, sonido, sensibilidades
                // con su rango o valores, almacenamiento…), ya
                // fuera de «Más controles».
                ForEach(Array(estado.controles.filter {
                    ![.privacidad, .visionNocturna,
                      .deteccionMovimiento, .grabacion,
                      .seguimiento].contains($0.papel)
                }.enumerated()), id: \.offset) { _, control in
                    filaControlCamara(control)
                }
                if !estado.detecciones.isEmpty {
                    filaDato(titulo: "Detecta",
                             valor: estado.deteccionesTexto
                                .joined(separator: ", "))
                }
                ForEach(estado.automatizaciones, id: \.id) { auto in
                    filaDato(
                        titulo: auto.name ?? "Automatización",
                        valor: auto.enabled.map {
                            $0 ? "activada" : "desactivada"
                        } ?? "sin dato")
                }
                // PTZ por ejes declarados: una cámara solo
                // horizontal no enseña botones verticales que
                // fallarían; los rangos solo si se declaran.
                if let ptz = dispositivo.variantesCamara.ptz {
                    HStack(spacing: 10) {
                        if ptz.canPan {
                            botonPTZ("chevron.left", pan: -1, tilt: 0)
                            botonPTZ("chevron.right", pan: 1, tilt: 0)
                        }
                        if ptz.canTilt {
                            botonPTZ("chevron.up", pan: 0, tilt: 1)
                            botonPTZ("chevron.down", pan: 0, tilt: -1)
                        }
                        if ptz.canZoom {
                            botonPTZ("minus.magnifyingglass",
                                     pan: 0, tilt: 0, zoom: -1)
                            botonPTZ("plus.magnifyingglass",
                                     pan: 0, tilt: 0, zoom: 1)
                        }
                    }
                    if let rangos = estado.textoRecorridoPTZ {
                        filaDato(titulo: "Recorrido", valor: rangos)
                    }
                    ForEach(ptz.presets, id: \.id) { preset in
                        Button(preset.name ?? preset.id) {
                            ejecutar(.ptzGoToPreset(preset.id))
                        }
                        .disabled(ocupado)
                    }
                }
                if dispositivo.variantesCamara.ptz == nil,
                   let giro = estado.textoGiro {
                    // Giro declarado sin ejes detallados: se dice
                    // y no aparecen botones que fallarían.
                    filaDato(titulo: "Giro", valor: giro)
                }
                if dispositivo.variantesCamara.formatoVideo
                    != .desconocido {
                    filaDato(
                        titulo: "Vídeo",
                        valor: dispositivo.variantesCamara
                            .formatoVideo.nombre)
                }
                if estado.control(.almacenamiento) == nil,
                   dispositivo.variantesCamara.almacenamiento
                    != .desconocido {
                    filaDato(
                        titulo: "Grabación en",
                        valor: textoAlmacenamiento(
                            dispositivo.variantesCamara.almacenamiento))
                }
                if let intercom = estado.textoIntercomunicacion {
                    filaDato(titulo: "Intercomunicación",
                             valor: intercom)
                } else if dispositivo.variantesCamara
                    .intercomunicacion != .desconocida {
                    filaDato(
                        titulo: "Intercomunicación",
                        valor: textoIntercom(
                            dispositivo.variantesCamara
                                .intercomunicacion))
                }
            }
        }
    }

    /// Cámara/mirilla sin ninguna capacidad declarada que
    /// enseñar: su identidad no desaparece ni se rellena con
    /// interruptores supuestos; actual e historial constan como
    /// «sin dato», igual que las filas fijas del enchufe.
    @ViewBuilder private var camaraSinDatos: some View {
        // Sin repetir el «sin dato» de eventos que ya enseña la
        // sección específica de esa marca.
        if perfil.estadoCamara == nil, marca != .tapo,
           perfil.familia == .camara || perfil.familia == .mirilla {
            seccion(perfil.familia.nombre) {
                filaDato(titulo: "Ahora", valor: "sin dato")
                filaDato(titulo: "Historial", valor: "sin dato")
            }
        }
    }

    /// Un control de cámara agrupado por papel: interruptor,
    /// deslizador con su rango declarado o selector entre sus
    /// valores declarados; sin rango/valores o sin escritura,
    /// dato legible. Escribe con el código de la marca y confirma,
    /// como el resto de interruptores de cámara.
    @ViewBuilder private func filaControlCamara(
        _ control: ControlCamara
    ) -> some View {
        if control.valorBool != nil || control.valores.isEmpty
            && control.valorNumero == nil
            && control.valorTexto == nil {
            if control.escribible {
                filaInterruptor(titulo: control.papel.titulo,
                                encendido: control.valorBool) {
                    pedir(.genericBool(
                        code: control.codigo, value: $0),
                        sensible: true)
                }
            } else {
                filaDato(titulo: control.papel.titulo,
                         valor: control.valorBool.map {
                             $0 ? "sí" : "no"
                         } ?? "sin dato")
            }
        } else if control.valorNumero != nil || control.rango != nil {
            if control.escribible, let rango = control.rango,
               control.valorNumero != nil {
                VStack(alignment: .leading, spacing: 2) {
                    filaDeslizador(titulo: control.papel.titulo,
                                   valor: control.valorNumero,
                                   rango: rango,
                                   unidad: control.unidad) {
                        pedir(.genericNumber(
                            code: control.codigo, value: $0),
                            sensible: true)
                    }
                    if let recorrido = control.textoRango {
                        Text(verbatim: "Recorrido declarado: "
                            + recorrido)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.muted)
                    }
                }
            } else {
                // Sin valor no se pinta un deslizador en el
                // mínimo como si constara; el recorrido, si se
                // declara, acompaña al «sin dato».
                filaDato(
                    titulo: control.papel.titulo,
                    valor: textoNumero(control.valorNumero,
                                       unidad: control.unidad)
                        + (control.textoRango.map {
                            " · recorrido " + $0
                        } ?? ""))
            }
        } else if !control.valores.isEmpty, control.escribible {
            Picker(control.papel.titulo, selection: Binding(
                get: { control.valorTexto ?? "" },
                set: {
                    if !$0.isEmpty {
                        pedir(.genericEnum(
                            code: control.codigo, value: $0),
                            sensible: true)
                    }
                })) {
                if control.valorTexto == nil {
                    Text(verbatim: "sin dato").tag("")
                }
                ForEach(control.valores, id: \.self) {
                    Text(verbatim: etiquetaValorGenerico(
                        codigo: control.codigo, valor: $0)).tag($0)
                }
            }
            .disabled(ocupado)
        } else if !control.valores.isEmpty {
            filaDato(
                titulo: control.papel.titulo,
                valor: control.valorTexto.map {
                    etiquetaValorGenerico(
                        codigo: control.codigo, valor: $0)
                } ?? "sin dato")
        } else {
            filaDato(titulo: control.papel.titulo,
                     valor: control.valorTexto.map {
                         etiquetaValorGenerico(
                             codigo: control.codigo, valor: $0)
                     } ?? "sin dato")
        }
    }

    private func botonPTZ(_ simbolo: String, pan: Double,
                          tilt: Double, zoom: Double = 0) -> some View {
        Button {
            ejecutar(.ptzMove(pan: pan, tilt: tilt, zoom: zoom))
        } label: {
            Image(systemName: simbolo)
                .frame(maxWidth: .infinity).padding(.vertical, 8)
        }
        .buttonStyle(.bordered)
        .disabled(ocupado)
    }

    @ViewBuilder private var clima: some View {
        if perfil.caldera == nil, let termostato = perfil.termostato {
            seccion("Clima") {
                if let actual = termostato.actual {
                    filaDato(titulo: tituloTemperaturaActual,
                             valor: textoNumero(
                                actual, unidad: unidadClima))
                }
                if let consigna = termostato.consigna {
                    if marca == .aqara || marca == .xiaomi,
                       termostato.rango == nil {
                        // Sin rango declarado: dato legible,
                        // sin stepper con recorrido inventado.
                        filaDato(titulo: "Consigna",
                                 valor: textoNumero(consigna,
                                                    unidad: unidadClima))
                    } else {
                        Stepper(value: Binding(
                            get: { consigna },
                            set: { ejecutar(.setThermostatTarget($0)) }),
                            in: termostato.rango
                                ?? rangoConsignaSinDeclarar(consigna),
                            step: 0.5) {
                            Text(verbatim: "Consigna "
                                + textoNumero(consigna,
                                              unidad: unidadClima))
                        }
                        .disabled(ocupado)
                    }
                }
                if !termostato.modos.isEmpty {
                    Picker("Modo", selection: Binding(
                        get: { termostato.modo ?? "" },
                        set: { ejecutar(.setThermostatMode($0)) })) {
                        ForEach(termostato.modos, id: \.self) { modo in
                            Text(verbatim: EstadoClima.nombreModo(modo))
                                .tag(modo)
                        }
                    }
                    .disabled(ocupado)
                }
            }
        }
        if perfil.caldera == nil, let clima = perfil.clima,
           perfil.termostato == nil
               || perfil.termostato?.modos.isEmpty == true
               || clima.codigoModoVentilador != nil {
            // Aire sin termostato tipado (o sin modos en él), o
            // con ventilador declarado junto al termostato:
            // modo y ventilador agrupados en Clima, no genéricos
            // crudos en «Más controles» ni perdidos por agrupar.
            // Solo valores declarados; el enviado no se traduce.
            seccion("Clima") {
                if perfil.termostato == nil,
                   let temperatura = perfil.temperatura,
                   let valor = temperatura.valor {
                    filaDato(titulo: tituloTemperaturaActual,
                             valor: textoNumero(
                                valor, unidad: temperatura.unidad))
                }
                if perfil.termostato?.modos.isEmpty != false,
                   let codigo = clima.codigoModo,
                   clima.modoEscribible, clima.modos.count > 1 {
                    Picker("Modo", selection: Binding(
                        get: { clima.modo ?? "" },
                        set: {
                            ejecutar(.genericEnum(code: codigo, value: $0))
                        })) {
                        ForEach(clima.modos, id: \.self) { modo in
                            Text(verbatim: EstadoClima.nombreModo(modo))
                                .tag(modo)
                        }
                    }
                    .disabled(ocupado)
                } else if perfil.termostato?.modos.isEmpty != false,
                          let modo = clima.modo {
                    filaDato(titulo: "Modo",
                             valor: EstadoClima.nombreModo(modo))
                }
                if let codigo = clima.codigoModoVentilador,
                   clima.modoVentiladorEscribible,
                   clima.modosVentilador.count > 1 {
                    Picker("Ventilador", selection: Binding(
                        get: { clima.modoVentilador ?? "" },
                        set: {
                            ejecutar(.genericEnum(code: codigo, value: $0))
                        })) {
                        ForEach(clima.modosVentilador, id: \.self) { modo in
                            Text(verbatim: EstadoClima.nombreModo(modo))
                                .tag(modo)
                        }
                    }
                    .disabled(ocupado)
                } else if let modo = clima.modoVentilador {
                    filaDato(titulo: "Ventilador",
                             valor: EstadoClima.nombreModo(modo))
                }
            }
        }
        if perfil.caldera == nil, !perfil.circuitos.isEmpty {
            seccion("Circuitos") {
                ForEach(perfil.circuitos, id: \.id) { circuito in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: circuito.name ?? circuito.id)
                            .font(.system(size: 15, weight: .semibold))
                        if let actual = circuito.currentTemperature {
                            filaDato(titulo: "Temperatura",
                                     valor: "\(formato(actual)) °C")
                        }
                        // Solo lo declarado: tipo, modo y curva se
                        // enseñan si la cuenta los da; la consigna se
                        // edita solo si es escribible y trae su rango
                        // (sin rango no se inventa uno), y el modo solo
                        // se elige entre los modos declarados.
                        if let tipo = circuito.kind {
                            filaDato(titulo: "Tipo", valor: tipo)
                        }
                        if let consigna = circuito.targetTemperature {
                            if circuito.writable,
                               let rango = circuito.targetRange {
                                Stepper(value: Binding(
                                    get: { consigna },
                                    set: {
                                        ejecutar(.setCircuitTarget(
                                            circuit: circuito.id,
                                            value: $0))
                                    }),
                                    in: rango, step: 0.5) {
                                    Text(verbatim: "Consigna \(formato(consigna)) °C")
                                }
                                .disabled(ocupado)
                            } else {
                                filaDato(
                                    titulo: "Consigna",
                                    valor: "\(formato(consigna)) °C")
                            }
                        }
                        if circuito.writable,
                           !circuito.availableModes.isEmpty {
                            Picker("Modo", selection: Binding(
                                get: { circuito.mode ?? "" },
                                set: {
                                    ejecutar(.setCircuitMode(
                                        circuit: circuito.id, mode: $0))
                                })) {
                                ForEach(circuito.availableModes,
                                        id: \.self) {
                                    Text(verbatim: $0).tag($0)
                                }
                            }
                            .disabled(ocupado)
                        } else if let modo = circuito.mode {
                            filaDato(titulo: "Modo", valor: modo)
                        }
                        if let pendiente = circuito.curveSlope {
                            filaDato(titulo: "Curva de calefacción",
                                     valor: formato(pendiente))
                        }
                        if let desplazamiento = circuito.curveOffset {
                            filaDato(
                                titulo: "Desplazamiento de curva",
                                valor: formato(desplazamiento))
                        }
                    }
                }
            }
        }
    }

    /// Caldera como tipo completo: combustión, consigna, potencia,
    /// alarma, circuitos de agua y medidas técnicas, solo lo que la
    /// cuenta declara y con sus rangos declarados. Sin rango no hay
    /// ajuste: se enseña el valor y se dice por qué, nunca un rango
    /// inventado. El encendido sigue en su sección, con confirmación.
    @ViewBuilder private var caldera: some View {
        if let caldera = perfil.caldera {
            seccion("Caldera") {
                if caldera.sinMapaConfirmado {
                    Text(verbatim: "Sin mapa de parámetros confirmado "
                        + "de esta placa: solo lectura. No se ofrece "
                        + "encendido ni ajustes hasta que la cuenta "
                        + "declare qué significa cada valor; los "
                        + "valores sin mapear se conservan abajo.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
                if let encendida = caldera.encendida {
                    filaDato(titulo: "Encendido",
                             valor: encendida ? "encendida" : "apagada")
                }
                if let estado = caldera.estado {
                    filaDato(titulo: "Estado", valor: estado)
                }
                // Una sola fila de alarma: el sí/no declarado y,
                // si la cuenta da además código o texto, ese dato
                // tal cual, sin duplicar la fila ni traducirlo a
                // un significado que no consta.
                if caldera.alarma == true {
                    filaDato(titulo: "Alarma",
                             valor: caldera.alarmaTexto.map {
                                 "bloqueada o en alarma · \($0)"
                             } ?? "bloqueada o en alarma")
                } else if caldera.alarma == false {
                    filaDato(titulo: "Alarma", valor: "sin alarma")
                } else if let alarmaTexto = caldera.alarmaTexto {
                    filaDato(titulo: "Alarma", valor: alarmaTexto)
                }
                if let actual = caldera.temperaturaActual {
                    filaDato(
                        titulo: "Temperatura",
                        valor: textoNumero(
                            actual, unidad: caldera.unidadTemperatura))
                }
                if let consigna = caldera.consigna,
                   let rango = caldera.rangoConsigna {
                    Stepper(value: Binding(
                        get: { consigna },
                        set: { ejecutar(.setThermostatTarget($0)) }),
                        in: rango, step: 0.5) {
                        Text(verbatim: "Consigna "
                            + textoNumero(
                                consigna, unidad: caldera.unidadConsigna))
                    }
                    .disabled(ocupado)
                } else if let consigna = caldera.consigna {
                    filaDato(titulo: "Consigna",
                             valor: textoNumero(
                                 consigna, unidad: caldera.unidadConsigna))
                    Text(verbatim: "La cuenta no declara el rango de "
                        + "la consigna: no se ofrece ajuste para no "
                        + "inventarlo.")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                if !caldera.modos.isEmpty {
                    Picker("Modo", selection: Binding(
                        get: { caldera.modo ?? "" },
                        set: { ejecutar(.setThermostatMode($0)) })) {
                        ForEach(caldera.modos, id: \.self) {
                            Text(verbatim: $0).tag($0)
                        }
                    }
                    .disabled(ocupado)
                } else if let modo = caldera.modo {
                    filaDato(titulo: "Modo", valor: modo)
                }
                if let codigo = caldera.potenciaCodigo {
                    if caldera.potenciaEscribible,
                       !caldera.potenciaValores.isEmpty {
                        Picker("Potencia", selection: Binding(
                            get: { caldera.potenciaTexto ?? "" },
                            set: {
                                ejecutar(.genericEnum(
                                    code: codigo, value: $0))
                            })) {
                            ForEach(caldera.potenciaValores, id: \.self) {
                                Text(verbatim: $0).tag($0)
                            }
                        }
                        .disabled(ocupado)
                    } else if caldera.potenciaEscribible,
                              let valor = caldera.potenciaValor,
                              let rango = caldera.potenciaRango {
                        Stepper(value: Binding(
                            get: { valor },
                            set: {
                                ejecutar(.genericNumber(
                                    code: codigo, value: $0))
                            }),
                            in: rango, step: 1) {
                            Text(verbatim: "Potencia \(formato(valor))")
                        }
                        .disabled(ocupado)
                    } else {
                        filaDato(
                            titulo: "Potencia",
                            valor: caldera.potenciaTexto
                                ?? caldera.potenciaValor.map(formato)
                                ?? "sin dato")
                        if caldera.potenciaRango == nil,
                           caldera.potenciaValores.isEmpty {
                            Text(verbatim: "La cuenta no declara el "
                                + "rango ni los niveles de potencia: "
                                + "no se ofrece ajuste para no "
                                + "inventarlo.")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                        } else if !caldera.potenciaEscribible {
                            Text(verbatim: "Potencia en solo "
                                + "lectura según lo que declara la "
                                + "cuenta.")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
                ForEach(caldera.circuitos, id: \.id) { circuito in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: circuito.name ?? circuito.id)
                            .font(.system(size: 15, weight: .semibold))
                        if let tipo = circuito.kind {
                            filaDato(titulo: "Tipo", valor: tipo)
                        }
                        if let actual = circuito.currentTemperature {
                            filaDato(titulo: "Temperatura",
                                     valor: formato(actual))
                        }
                        if let consigna = circuito.targetTemperature,
                           circuito.writable,
                           let rango = circuito.targetRange {
                            Stepper(value: Binding(
                                get: { consigna },
                                set: {
                                    ejecutar(.setCircuitTarget(
                                        circuit: circuito.id, value: $0))
                                }),
                                in: rango, step: 0.5) {
                                Text(verbatim: "Consigna "
                                    + formato(consigna))
                            }
                            .disabled(ocupado)
                        } else if let consigna =
                            circuito.targetTemperature {
                            filaDato(titulo: "Consigna",
                                     valor: formato(consigna))
                        }
                        if circuito.writable,
                           !circuito.availableModes.isEmpty {
                            Picker("Modo", selection: Binding(
                                get: { circuito.mode ?? "" },
                                set: {
                                    ejecutar(.setCircuitMode(
                                        circuit: circuito.id, mode: $0))
                                })) {
                                ForEach(circuito.availableModes,
                                        id: \.self) {
                                    Text(verbatim: $0).tag($0)
                                }
                            }
                            .disabled(ocupado)
                        } else if let modo = circuito.mode {
                            filaDato(titulo: "Modo", valor: modo)
                        }
                    }
                }
                ForEach(Array(caldera.medidasTecnicas.enumerated()),
                        id: \.offset) { _, medida in
                    // Medida declarada sin valor: se dice «sin
                    // dato», no se omite en silencio como si la
                    // placa no la declarara.
                    filaDato(titulo: tituloGenerico(medida.codigo),
                             valor: medida.valor.map {
                                 textoNumero($0, unidad: medida.unidad)
                             } ?? "sin dato")
                }
                // Fecha de la última lectura con éxito de la
                // cuenta, solo si el proveedor la declara: es
                // cuándo se leyó este estado, no una fecha de la
                // placa ni prueba de que siga en línea.
                if let fecha = caldera.fechaLectura {
                    filaDato(
                        titulo: "Estado leído",
                        valor: fecha.formatted(
                            date: .abbreviated, time: .shortened))
                }
                // Historial 4HEAT: la oficial enseña gráficos,
                // pero no consta una vía de la cuenta para leer
                // las series de la placa. Se dice y no se dibuja
                // ningún gráfico con datos inventados ni con el
                // estado actual repetido.
                if marca == .fourHeat {
                    Text(verbatim: "Sin historial aquí: aún no "
                        + "consta una vía de la cuenta 4HEAT para "
                        + "leer las series de la placa, así que no "
                        + "se dibuja ningún gráfico. Los gráficos "
                        + "de la app oficial siguen en la oficial.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
    }

    /// Aviso de capacidades extra: lo que la cuenta declara y aún no
    /// se sabe manejar se enseña con su código, en solo lectura, en
    /// vez de desaparecer.
    @ViewBuilder private var capacidadesExtra: some View {
        if !perfil.capacidadesExtra.isEmpty {
            seccion("Capacidades extra") {
                Text(verbatim: "La cuenta declara estas capacidades "
                    + "y House Control aún no sabe manejarlas. Se "
                    + "conservan en solo lectura; el resto del "
                    + "dispositivo funciona con lo declarado arriba.")
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
                ForEach(Array(perfil.capacidadesExtra.enumerated()),
                        id: \.offset) { _, extra in
                    filaDato(
                        titulo: tituloGenerico(extra.codigo),
                        valor: extra.valor.map {
                            "\($0) · \(extra.tipo)"
                        } ?? extra.tipo)
                }
            }
        }
    }

    @ViewBuilder private var aspirador: some View {
        if let aspirador = perfil.aspirador {
            seccion("Aspirador") {
                if let estado = aspirador.estado {
                    filaDato(titulo: "Estado", valor: estado)
                }
                HStack(spacing: 10) {
                    if let codigo = aspirador.codigoEmpezar {
                        Button("Empezar") {
                            ejecutar(.genericBool(code: codigo, value: true))
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(ocupado)
                    }
                    if let codigo = aspirador.codigoPausar {
                        Button("Pausar") {
                            ejecutar(.genericBool(code: codigo, value: true))
                        }
                        .buttonStyle(.bordered)
                        .disabled(ocupado)
                    }
                    if let codigo = aspirador.codigoBase {
                        Button("A la base") {
                            ejecutar(.genericBool(code: codigo, value: true))
                        }
                        .buttonStyle(.bordered)
                        .disabled(ocupado)
                    }
                }
                if let codigo = aspirador.codigoSuccion,
                   !aspirador.succiones.isEmpty {
                    Picker("Succión", selection: Binding(
                        get: { aspirador.succion ?? "" },
                        set: {
                            ejecutar(.genericEnum(code: codigo, value: $0))
                        })) {
                        ForEach(aspirador.succiones, id: \.self) {
                            Text(verbatim: $0).tag($0)
                        }
                    }
                    .disabled(ocupado)
                }
                if let agua = aspirador.agua {
                    filaDato(titulo: "Agua de fregado", valor: agua)
                }
            }
        }
    }

    @ViewBuilder private var alarmaYMedia: some View {
        if let alarma = perfil.alarma {
            seccion("Alarma") {
                if let estado = alarma.estado {
                    filaDato(titulo: "Estado", valor: estado)
                }
                if let codigo = alarma.codigoModo, !alarma.modos.isEmpty {
                    Picker("Modo", selection: Binding(
                        get: { alarma.estado ?? "" },
                        set: {
                            pedir(.genericEnum(code: codigo, value: $0),
                                  sensible: true)
                        })) {
                        ForEach(alarma.modos, id: \.self) {
                            Text(verbatim: $0).tag($0)
                        }
                    }
                    .disabled(ocupado)
                }
            }
        }
        if let reproductor = perfil.reproductor {
            // Televisión o altavoz como tipo completo, venga de la
            // marca que venga: fuente, canal, reproducción, pista,
            // volumen y silencio, solo lo que la cuenta declara y
            // escribible solo si lo declara así. Sin mando completo
            // inventado: teclas que la cuenta no declara no salen.
            seccion(perfil.familia == .television
                    || perfil.familia == .altavoz
                    ? perfil.familia.nombre : "Reproductor") {
                if let codigo = reproductor.codigoFuente,
                   reproductor.fuenteEscribible,
                   reproductor.fuentes.count > 1 {
                    Picker("Fuente", selection: Binding(
                        get: { reproductor.fuente ?? "" },
                        set: {
                            ejecutar(.genericEnum(code: codigo, value: $0))
                        })) {
                        ForEach(reproductor.fuentes, id: \.self) { fuente in
                            Text(verbatim: fuente == "digitalTv"
                                 ? "TV digital" : fuente).tag(fuente)
                        }
                    }
                    .disabled(ocupado)
                } else if let fuente = reproductor.textoFuente {
                    filaDato(titulo: "Fuente", valor: fuente)
                }
                if let canal = reproductor.canal {
                    filaDato(titulo: "Canal", valor: canal)
                }
                if let codigo = reproductor.codigoCanal {
                    HStack(spacing: 10) {
                        Button("Canal −") {
                            ejecutar(.genericEnum(
                                code: codigo, value: "down"))
                        }
                        Button("Canal +") {
                            ejecutar(.genericEnum(
                                code: codigo, value: "up"))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(ocupado)
                }
                if let estado = reproductor.textoReproduccion {
                    filaDato(titulo: "Reproducción", valor: estado)
                }
                if let codigo = reproductor.codigoReproduccion,
                   !reproductor.reproducciones.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(reproductor.reproducciones,
                                id: \.self) { accion in
                            Button(botonReproduccion(accion)) {
                                ejecutar(.genericEnum(
                                    code: codigo, value: accion))
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(ocupado)
                }
                if let codigo = reproductor.codigoPista {
                    HStack(spacing: 10) {
                        Button("Pista anterior") {
                            ejecutar(.genericEnum(
                                code: codigo, value: "previous"))
                        }
                        Button("Pista siguiente") {
                            ejecutar(.genericEnum(
                                code: codigo, value: "next"))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(ocupado)
                }
                if let codigo = reproductor.codigoVolumen {
                    if let rango = reproductor.rangoVolumen {
                        filaDeslizador(
                            titulo: "Volumen",
                            valor: reproductor.volumen,
                            rango: rango,
                            unidad: rango == 0...100 ? "%" : nil) {
                            ejecutar(.genericNumber(code: codigo, value: $0))
                        }
                        .disabled(!reproductor.volumenEscribible)
                    } else {
                        // Sin rango declarado no se inventa un
                        // deslizador: valor en solo lectura.
                        filaDato(titulo: "Volumen",
                                 valor: textoNumero(reproductor.volumen,
                                                    unidad: nil))
                    }
                }
                if let codigo = reproductor.codigoSilencio {
                    filaInterruptor(titulo: "Silencio",
                                    encendido: reproductor.silencio) {
                        ejecutar(.genericBool(code: codigo, value: $0))
                    }
                    .disabled(!reproductor.silencioEscribible)
                }
            }
        }
        if let sirena = perfil.sirena {
            seccion("Sirena") {
                if let codigo = sirena.codigo {
                    filaInterruptor(titulo: "Sirena",
                                    encendido: sirena.encendida) {
                        pedir(.genericBool(code: codigo, value: $0),
                              sensible: true)
                    }
                } else {
                    // Declarada sin estado que conste: «sin
                    // dato» en solo lectura, no interruptor.
                    filaDato(titulo: "Sirena", valor: "sin dato")
                }
            }
        }
    }

    /// Histórico de energía por periodo, solo magnitudes con
    /// histórico y unidad declarados. En Tuya es local: muestras
    /// registradas en esta app desde que se abrió, no el historial
    /// de la cuenta de la marca ni un coste estimado.
    @ViewBuilder private var historialEnergia: some View {
        if !perfil.historialEnergia.isEmpty {
            seccion("Historial de energía") {
                Picker("Periodo", selection: $periodoHistorialDias) {
                    Text(verbatim: "24 horas").tag(1)
                    Text(verbatim: "7 días").tag(7)
                    Text(verbatim: "30 días").tag(30)
                }
                .pickerStyle(.segmented)
                if cargandoHistorialEnergia { ProgressView() }
                if let problemaHistorialEnergia {
                    Text(verbatim: problemaHistorialEnergia)
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(perfil.historialEnergia.enumerated()),
                        id: \.offset) { _, magnitud in
                    if let serie = seriesHistorialEnergia[magnitud.codigo] {
                        if serie.samples.isEmpty {
                            filaDato(
                                titulo: nombreHistorialEnergia(
                                    magnitud.magnitud),
                                valor: "sin dato")
                        } else {
                            filaDato(
                                titulo: nombreHistorialEnergia(
                                    magnitud.magnitud),
                                valor: resumenHistorial(
                                    serie, unidadDeclarada: magnitud.unidad))
                            if let primera = serie.samples.first,
                               let ultima = serie.samples.last {
                                Text(verbatim: "De "
                                    + primera.date.formatted(
                                        date: .abbreviated,
                                        time: .shortened)
                                    + " a "
                                    + ultima.date.formatted(
                                        date: .abbreviated,
                                        time: .shortened)
                                    + ".")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Theme.muted)
                                    .fixedSize(horizontal: false,
                                               vertical: true)
                            }
                            // Últimas muestras tal cual, con su
                            // fecha real: sin serie inventada ni
                            // agregación que la cuenta no declara.
                            ForEach(Array(serie.samples.suffix(5)
                                .enumerated()), id: \.offset) {
                                _, muestra in
                                filaDato(
                                    titulo: muestra.date.formatted(
                                        date: .abbreviated,
                                        time: .shortened),
                                    valor: textoNumero(
                                        muestra.value,
                                        unidad: (serie.unit?
                                            .isEmpty == false)
                                            ? serie.unit
                                            : magnitud.unidad))
                            }
                        }
                    } else if historialEnergiaConsultado,
                              problemaHistorialEnergia == nil {
                        // La cuenta no devolvió serie para esta
                        // magnitud en el periodo: «sin dato».
                        filaDato(
                            titulo: nombreHistorialEnergia(
                                magnitud.magnitud),
                            valor: "sin dato")
                    }
                }
                if marca == .tuya {
                    Text(verbatim: "Muestras registradas en esta "
                        + "aplicación desde que se abrió; no es el "
                        + "historial de la cuenta de la marca.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .task(id: periodoHistorialDias) {
                await cargarHistorialEnergia()
            }
        }
    }

    private func resumenHistorial(
        _ serie: HistorySeries, unidadDeclarada: String
    ) -> String {
        let valores = serie.samples.map(\.value)
        guard let minimo = valores.min(), let maximo = valores.max()
        else { return "sin dato" }
        // La unidad de la serie manda; si no trae, la declarada por
        // el punto. Nunca una supuesta.
        let unidad = (serie.unit?.isEmpty == false)
            ? serie.unit : unidadDeclarada
        let cantidad = serie.samples.count == 1
            ? "1 muestra" : "\(serie.samples.count) muestras"
        return cantidad + " · " + textoNumero(minimo, unidad: unidad)
            + " a " + textoNumero(maximo, unidad: unidad)
    }

    private func cargarHistorialEnergia() async {
        cargandoHistorialEnergia = true
        problemaHistorialEnergia = nil
        historialEnergiaConsultado = false
        defer { cargandoHistorialEnergia = false }
        let hasta = Date()
        let desde = hasta.addingTimeInterval(
            -Double(periodoHistorialDias) * 86_400)
        var series: [String: HistorySeries] = [:]
        for magnitud in perfil.historialEnergia {
            do {
                if let serie = try await gestor.historico(
                    marca: marca, dispositivoID: dispositivo.id,
                    codigo: magnitud.codigo,
                    consulta: HistoryQuery(
                        from: desde, to: hasta, resolution: .hour)) {
                    series[magnitud.codigo] = serie
                }
            } catch {
                problemaHistorialEnergia = error.localizedDescription
            }
        }
        seriesHistorialEnergia = series
        historialEnergiaConsultado = true
    }

    /// Nombre de la magnitud en el historial: la potencia histórica
    /// no es «Potencia ahora».
    private func nombreHistorialEnergia(
        _ magnitud: EnergyKind
    ) -> String {
        magnitud == .power ? "Potencia" : nombreEnergia(magnitud)
    }

    @ViewBuilder private var resto: some View {
        if perfil.cerradura != nil || perfil.persiana != nil
            || perfil.ventilador != nil || perfil.volumen != nil
            || (perfil.enchufe == nil && !perfil.energia.isEmpty)
            || perfil.temperatura != nil || perfil.contactoDeclarado
            || perfil.humedad != nil || perfil.electrodomestico != nil
            || perfil.presencia != nil || !perfil.sensores.isEmpty {
            // Termómetro y/o contacto: su identidad manda en el
            // título, sea de la marca que sea; el resto, su familia.
            seccion(perfil.subtipoSensor?.nombre
                ?? perfil.familia.nombre) {
                if let cerradura = perfil.cerradura {
                    if cerradura.cerrada == nil {
                        // Sin estado declarado (p. ej. el intercom
                        // Ring, que solo abre): «sin dato» y botón
                        // de abrir, no un interruptor apagado que
                        // finge que la puerta está abierta.
                        filaDato(titulo: "Cerradura", valor: "sin dato")
                        if cerradura.escribible {
                            Button("Abrir puerta") {
                                pedir(.setLock(isLocked: false),
                                      sensible: true)
                            }
                            .disabled(ocupado)
                        }
                    } else {
                        filaInterruptor(titulo: "Cerrada",
                                        encendido: cerradura.cerrada) {
                            pedir(.setLock(isLocked: $0), sensible: true)
                        }
                        .disabled(!cerradura.escribible)
                    }
                }
                if let persiana = perfil.persiana {
                    if let texto = perfil.textoPersiana {
                        filaDato(titulo: "Estado", valor: texto)
                    }
                    filaDeslizador(titulo: "Posición",
                                   valor: persiana.posicion,
                                   rango: persiana.rango,
                                   unidad: persiana.rango == 0...100
                                       ? "%" : nil) {
                        ejecutar(.setCoverPosition($0))
                    }
                    .disabled(!persiana.escribible)
                    if persiana.escribible {
                        HStack(spacing: 10) {
                            Button("Cerrar") {
                                ejecutar(.setCoverPosition(
                                    persiana.rango.lowerBound))
                            }
                            Button("Abrir") {
                                ejecutar(.setCoverPosition(
                                    persiana.rango.upperBound))
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(ocupado)
                    }
                }
                if let ventilador = perfil.ventilador {
                    if let encendido = ventilador.encendido {
                        filaInterruptor(titulo: "Ventilador",
                                        encendido: encendido) {
                            ejecutar(.setFanPower(isOn: $0))
                        }
                    }
                    if let velocidad = ventilador.velocidad,
                       let rango = ventilador.rango {
                        filaDeslizador(titulo: "Velocidad",
                                       valor: velocidad, rango: rango) {
                            ejecutar(.setFanSpeed($0))
                        }
                    }
                }
                if let volumen = perfil.volumen {
                    if let rango = volumen.rango {
                        filaDeslizador(titulo: "Volumen", valor: volumen.valor,
                                       rango: rango) {
                            ejecutar(.genericNumber(code: volumen.codigo,
                                                    value: $0))
                        }
                        .disabled(!volumen.escribible)
                    } else {
                        // Sin rango declarado no se inventa un
                        // deslizador 0–100 (p. ej. el volumen del
                        // timbre Ring, cuyo rango no consta): valor
                        // en solo lectura, como en «Más controles».
                        filaDato(titulo: "Volumen",
                                 valor: textoNumero(volumen.valor,
                                                    unidad: nil))
                    }
                }
                if perfil.enchufe == nil {
                    ForEach(Array(perfil.energia.enumerated()),
                            id: \.offset) { _, energia in
                        if let valor = energia.valor {
                            filaDato(
                                titulo: nombreEnergia(energia.magnitud),
                                valor: textoNumero(
                                    valor, unidad: energia.unidad))
                        }
                    }
                }
                if perfil.contactoDeclarado {
                    filaDato(
                        titulo: "Puerta / ventana",
                        valor: perfil.contactoAbierta.map {
                            $0 ? "abierta" : "cerrada"
                        } ?? "sin dato")
                    // Contactos declarados además del principal
                    // (segundo endpoint/componente): visibles con
                    // su código, no se pierden por no ser el
                    // primero.
                    ForEach(Array(perfil.contactosExtra.enumerated()),
                            id: \.offset) { _, contacto in
                        filaDato(
                            titulo: "Puerta / ventana (\(contacto.codigo))",
                            valor: contacto.abierta.map {
                                $0 ? "abierta" : "cerrada"
                            } ?? "sin dato")
                    }
                }
                // Sin repetir la temperatura que la sección Clima
                // ya enseña en un aire sin termostato tipado.
                if perfil.caldera == nil,
                   !(perfil.clima != nil && perfil.termostato == nil),
                   let temperatura = perfil.temperatura {
                    // Declarada sin valor: «sin dato», no ocultar la
                    // medida del termómetro como si no existiera.
                    filaDato(titulo: tituloTemperaturaSensor,
                             valor: temperatura.valor.map { valor in
                                 temperatura.unidad.map { "\(formato(valor)) \($0)" }
                                     ?? formato(valor)
                             } ?? "sin dato")
                }
                if perfil.humedadDeclarada {
                    filaDato(titulo: "Humedad",
                             valor: perfil.humedad.map {
                                 "\(formato($0)) %"
                             } ?? "sin dato")
                }
                if let presencia = perfil.presencia {
                    filaDato(
                        titulo: "Presencia",
                        valor: presencia.occupied.map {
                            $0 ? "hay alguien" : "sin nadie"
                        } ?? "sin dato")
                }
                if let aparato = perfil.electrodomestico {
                    if let programa = aparato.program {
                        filaDato(titulo: "Programa", valor: programa)
                    }
                    if let estado = aparato.textoEstado {
                        filaDato(titulo: "Estado", valor: estado)
                    }
                    if let restante = aparato.textoRestante {
                        filaDato(titulo: "Tiempo restante",
                                 valor: restante)
                    }
                    if let puerta = aparato.doorOpen {
                        filaDato(titulo: "Puerta",
                                 valor: puerta ? "abierta" : "cerrada")
                    }
                    ForEach(aparato.compartments, id: \.id) { compartimento in
                        if let actual = compartimento.current {
                            filaDato(
                                titulo: compartimento.name
                                    ?? compartimento.id,
                                valor: textoNumero(
                                    actual,
                                    unidad: compartimento.unit))
                        }
                        if let consigna = compartimento.target {
                            // Consigna declarada en solo lectura: no
                            // consta acción común para escribirla y
                            // no se ofrece un ajuste que fallaría.
                            filaDato(
                                titulo: (compartimento.name
                                    ?? compartimento.id) + " · consigna",
                                valor: textoNumero(
                                    consigna,
                                    unidad: compartimento.unit))
                        }
                    }
                    if let consumo = aparato.consumption {
                        filaDato(titulo: "Consumo",
                                 valor: textoNumero(
                                    consumo,
                                    unidad: aparato.consumptionUnit))
                    }
                    if aparato.canPause || aparato.canResume {
                        HStack(spacing: 10) {
                            if aparato.canPause {
                                Button("Pausar") {
                                    ejecutar(.pauseAppliance)
                                }
                            }
                            if aparato.canResume {
                                Button("Reanudar") {
                                    // Reanudar pone la máquina en
                                    // marcha: se confirma antes.
                                    pedir(.resumeAppliance,
                                          sensible: true)
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(ocupado)
                    }
                }
                ForEach(Array((perfil.caldera == nil
                    ? perfil.sensores : []).enumerated()),
                        id: \.offset) { _, sensor in
                    if let valor = sensor.valor {
                        filaDato(titulo: tituloGenerico(sensor.codigo),
                                 valor: "\(formato(valor)) \(sensor.unidad ?? "")")
                    } else {
                        filaDato(titulo: tituloGenerico(sensor.codigo),
                                 valor: "sin dato")
                    }
                }
            }
        }
    }


    /// Gráfico del día de las magnitudes que la marca declara con
    /// serie (temperatura/humedad del termómetro, contacto de la
    /// puerta/ventana). Se pide al tocar, desde la medianoche de
    /// hoy; si la cuenta no devuelve serie es «sin dato», sin
    /// gráfica de relleno ni muestras inventadas. En el modelo 3D
    /// estos mismos datos van en su sitio (la puerta, la ventana,
    /// el termómetro) al acercarse; aquí, en la ficha.
    @ViewBuilder private var historial: some View {
        if !perfil.historiales.isEmpty {
            seccion("Hoy") {
                ForEach(Array(perfil.historiales.enumerated()),
                        id: \.offset) { _, magnitud in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(verbatim: tituloGenerico(magnitud.codigo))
                                .font(.system(size: 15, weight: .semibold))
                            Spacer()
                            if cargandoHistorial.contains(magnitud.codigo) {
                                ProgressView()
                            }
                            Button(
                                seriesHistorial[magnitud.codigo] == nil
                                    && !sinDatoHistorial
                                        .contains(magnitud.codigo)
                                    ? "Ver hoy" : "Actualizar"
                            ) {
                                cargarHistorial(magnitud.codigo)
                            }
                            .disabled(cargandoHistorial
                                .contains(magnitud.codigo))
                        }
                        if let problema = problemaHistorial[magnitud.codigo] {
                            Text(verbatim: problema)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.red)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if sinDatoHistorial.contains(magnitud.codigo) {
                            Text(verbatim: "Sin dato: la cuenta no ha "
                                + "devuelto historial de hoy "
                                + "para esta magnitud.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if let serie = seriesHistorial[magnitud.codigo] {
                            graficoDia(serie: serie,
                                       codigo: magnitud.codigo)
                            if ContactoPuertaVentana
                                .esCodigo(magnitud.codigo) {
                                // Apertura y cierre emparejados como
                                // inicio y fin de la misma línea, con
                                // la polaridad de su código; un
                                // extremo sin fecha es «sin dato».
                                let intervalos = intervalosDeHoy(
                                    serie: serie,
                                    codigo: magnitud.codigo)
                                if intervalos.isEmpty {
                                    Text(verbatim: "Sin dato de "
                                        + "aperturas hoy.")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(Theme.muted)
                                }
                                ForEach(Array(intervalos.suffix(10)
                                    .enumerated()), id: \.offset) {
                                    _, intervalo in
                                    filaDato(
                                        titulo: "Abierta",
                                        valor: textoIntervalo(intervalo))
                                }
                            } else {
                                filaDato(
                                    titulo: "Hoy",
                                    valor: serie.textoResumen(
                                        desde: Calendar.current
                                            .startOfDay(for: Date()),
                                        hasta: Date()
                                            .addingTimeInterval(1)))
                                ForEach(Array(muestrasDeHoy(serie)
                                    .suffix(5)
                                    .enumerated()), id: \.offset) {
                                    _, muestra in
                                    filaDato(
                                        titulo: muestra.date.formatted(
                                            date: .abbreviated,
                                            time: .shortened),
                                        valor: "\(formato(muestra.value))"
                                            + (serie.unit.map { " \($0)" }
                                                ?? ""))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func textoIntervalo(_ intervalo: IntervaloApertura) -> String {
        let apertura = intervalo.apertura?.formatted(
            date: .abbreviated, time: .shortened) ?? "sin dato"
        let cierre = intervalo.cierre?.formatted(
            date: .abbreviated, time: .shortened) ?? "sin cierre"
        return "\(apertura) → \(cierre)"
    }

    /// Intervalos apertura-cierre de hoy desde la serie del
    /// contacto, sea de la marca que sea: cada muestra se pasa a
    /// la forma común (1 = cerrada, 0 = abierta) con la polaridad
    /// de su código antes de emparejar. Una muestra que no es 0/1
    /// no es un estado y se descarta, no se redondea a apertura.
    private func intervalosContacto(
        serie: HistorySeries, codigo: String
    ) -> [IntervaloApertura] {
        let muestras = serie.samples.compactMap {
            muestra -> HistorySample? in
            guard let abierta = ContactoPuertaVentana.abierta(
                codigo: codigo, valorNumerico: muestra.value)
            else { return nil }
            return HistorySample(
                date: muestra.date, value: abierta ? 0 : 1)
        }
        return IntervaloApertura.intervalos(desde: muestras)
    }

    /// Intervalos que solapan hoy: la serie del contacto se pide
    /// desde ayer para emparejar una apertura de anoche, pero un
    /// intervalo cerrado ayer no es una apertura de hoy ni se
    /// dibuja como una marca en la medianoche.
    private func intervalosDeHoy(
        serie: HistorySeries, codigo: String
    ) -> [IntervaloApertura] {
        let inicioDia = Calendar.current.startOfDay(for: Date())
        let finDia = Calendar.current.date(
            byAdding: .day, value: 1, to: inicioDia) ?? inicioDia
        return intervalosContacto(serie: serie, codigo: codigo)
            .filter { intervalo in
                let desde = intervalo.apertura ?? inicioDia
                let hasta = intervalo.cierre ?? Date()
                return desde < finDia && hasta > inicioDia
            }
    }

    /// Muestras de hoy hasta ahora, ordenadas y sin duplicados:
    /// una muestra futura o de ayer no entra en el resumen.
    private func muestrasDeHoy(
        _ serie: HistorySeries
    ) -> [HistorySample] {
        serie.muestras(
            desde: Calendar.current.startOfDay(for: Date()),
            hasta: Date().addingTimeInterval(1))
    }

    /// Gráfico del día (0–24 h): la serie real del termómetro como
    /// línea entre sus muestras, o los intervalos apertura-cierre
    /// del contacto como trazos. Solo se dibuja lo que la cuenta
    /// devolvió con fecha de hoy; un intervalo sin cierre llega
    /// hasta ahora en discontinuo, sin fingir el cierre, y uno que
    /// ya venía abierto se recorta a la medianoche en el dibujo
    /// (su texto sigue diciendo «sin dato» de apertura).
    @ViewBuilder private func graficoDia(
        serie: HistorySeries, codigo: String
    ) -> some View {
        let inicioDia = Calendar.current.startOfDay(for: Date())
        let finDia = Calendar.current.date(
            byAdding: .day, value: 1, to: inicioDia) ?? inicioDia
        let duracion = max(finDia.timeIntervalSince(inicioDia), 1)
        let esContacto = ContactoPuertaVentana.esCodigo(codigo)
        let intervalos = esContacto
            ? intervalosDeHoy(serie: serie, codigo: codigo) : []
        let muestras = serie.muestras(
            desde: inicioDia,
            hasta: min(finDia, Date().addingTimeInterval(1)))
        if esContacto ? !intervalos.isEmpty : !muestras.isEmpty {
            VStack(spacing: 2) {
                Canvas { contexto, tamano in
                    func x(_ fecha: Date) -> CGFloat {
                        tamano.width * CGFloat(min(max(
                            fecha.timeIntervalSince(inicioDia)
                                / duracion, 0), 1))
                    }
                    for hora in [0, 6, 12, 18, 24] {
                        let fecha = inicioDia.addingTimeInterval(
                            duracion * Double(hora) / 24)
                        var eje = Path()
                        eje.move(to: CGPoint(x: x(fecha), y: 0))
                        eje.addLine(to: CGPoint(
                            x: x(fecha), y: tamano.height))
                        contexto.stroke(
                            eje, with: .color(.secondary.opacity(0.25)),
                            lineWidth: 1)
                    }
                    if esContacto {
                        let y = tamano.height / 2
                        for intervalo in intervalos {
                            let desde = intervalo.apertura ?? inicioDia
                            let hasta = intervalo.cierre ?? Date()
                            var trazo = Path()
                            trazo.move(to: CGPoint(x: x(desde), y: y))
                            trazo.addLine(to: CGPoint(
                                x: max(x(hasta), x(desde) + 2), y: y))
                            contexto.stroke(
                                trazo, with: .color(.accentColor),
                                style: StrokeStyle(
                                    lineWidth: 6, lineCap: .round,
                                    dash: intervalo.cierre == nil
                                        ? [2, 4] : []))
                        }
                    } else {
                        let valores = muestras.map(\.value)
                        let minimo = valores.min() ?? 0
                        let maximo = valores.max() ?? 0
                        func punto(_ muestra: HistorySample)
                            -> CGPoint {
                            // Serie plana o de una muestra: centrada,
                            // sin escala inventada.
                            let fraccion = maximo == minimo ? 0.5
                                : 1 - (muestra.value - minimo)
                                    / (maximo - minimo)
                            return CGPoint(
                                x: x(muestra.date),
                                y: 4 + CGFloat(fraccion)
                                    * (tamano.height - 8))
                        }
                        // Un hueco largo entre muestras no se
                        // interpola: la línea se corta y quedan
                        // los puntos reales. Hueco es más de una
                        // hora y más de cuatro veces el intervalo
                        // típico de la propia serie.
                        if muestras.count > 1 {
                            let huecos = zip(
                                muestras.dropFirst(), muestras
                            ).map { par in
                                par.0.date.timeIntervalSince(par.1.date)
                            }.sorted()
                            let tipico = huecos[huecos.count / 2]
                            let limite = max(3600, tipico * 4)
                            var linea = Path()
                            linea.move(to: punto(muestras[0]))
                            for (muestra, anterior) in zip(
                                muestras.dropFirst(), muestras) {
                                if muestra.date.timeIntervalSince(
                                    anterior.date) > limite {
                                    linea.move(to: punto(muestra))
                                } else {
                                    linea.addLine(to: punto(muestra))
                                }
                            }
                            contexto.stroke(
                                linea, with: .color(.accentColor),
                                lineWidth: 2)
                        }
                        for muestra in muestras {
                            let centro = punto(muestra)
                            contexto.fill(
                                Path(ellipseIn: CGRect(
                                    x: centro.x - 2.5,
                                    y: centro.y - 2.5,
                                    width: 5, height: 5)),
                                with: .color(.accentColor))
                        }
                    }
                }
                .frame(height: 64)
                HStack {
                    ForEach([0, 6, 12, 18, 24], id: \.self) { hora in
                        Text(verbatim: "\(hora) h")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        if hora < 24 { Spacer() }
                    }
                }
            }
            .accessibilityLabel(
                esContacto
                    ? "Intervalos de apertura de hoy"
                    : "Gráfico de hoy")
        }
    }

    private func cargarHistorial(_ codigo: String) {
        cargandoHistorial.insert(codigo)
        problemaHistorial[codigo] = nil
        Task { @MainActor in
            defer { cargandoHistorial.remove(codigo) }
            let hasta = Date()
            // Contacto: desde ayer, para que una apertura de
            // anoche cerrada hoy empareje con su apertura real;
            // gráfico y lista recortan a hoy.
            let inicioDia = Calendar.current.startOfDay(for: hasta)
            let desde = ContactoPuertaVentana.esCodigo(codigo)
                ? Calendar.current.date(
                    byAdding: .day, value: -1, to: inicioDia)
                    ?? inicioDia
                : inicioDia
            do {
                let serie = try await gestor.historico(
                    marca: marca, dispositivoID: dispositivo.id,
                    codigo: codigo,
                    consulta: HistoryQuery(
                        from: desde,
                        to: hasta, resolution: .minute))
                // Solo cuenta si hay muestras del rango pedido:
                // una serie de otro día es «sin dato» de hoy.
                if let serie, !serie.muestras(
                    desde: desde,
                    hasta: hasta.addingTimeInterval(1)).isEmpty {
                    seriesHistorial[codigo] = serie
                    sinDatoHistorial.remove(codigo)
                } else {
                    seriesHistorial[codigo] = nil
                    sinDatoHistorial.insert(codigo)
                }
            } catch {
                problemaHistorial[codigo] = error.localizedDescription
            }
        }
    }

    @ViewBuilder private var genericos: some View {
        if !perfil.genericos.isEmpty {
            seccion("Más controles") {
                ForEach(Array(perfil.genericos.enumerated()), id: \.offset) {
                    _, capacidad in
                    switch capacidad {
                    case .genericBool(let codigo, let valor, let escribible):
                        if escribible {
                            filaInterruptor(titulo: tituloGenerico(codigo),
                                            encendido: valor) {
                                pedir(.genericBool(code: codigo, value: $0),
                                      sensible: esSensible(codigo))
                            }
                        } else {
                            // Solo lectura (sensor de puerta, fuga,
                            // humo…): dato legible, no un interruptor
                            // deshabilitado que parezca accionable.
                            filaDato(titulo: tituloGenerico(codigo),
                                     valor: textoBooleano(codigo, valor))
                        }
                    case .genericNumber(let codigo, let valor, let rango,
                                        let unidad, let escribible):
                        if esCuentaAtras(codigo) {
                            filaCuentaAtras(
                                codigo: codigo, valor: valor,
                                rango: rango, unidad: unidad,
                                escribible: escribible)
                        } else if escribible, let rango {
                            filaDeslizador(titulo: tituloGenerico(codigo),
                                           valor: valor,
                                           rango: rango,
                                           unidad: unidad) {
                                pedir(.genericNumber(code: codigo,
                                                     value: $0),
                                      sensible: esSensible(codigo))
                            }
                        } else {
                            // Solo lectura (medida declarada: presión,
                            // humedad con otra unidad…) o sin rango
                            // declarado: dato legible con su unidad,
                            // no un deslizador deshabilitado.
                            filaDato(
                                titulo: tituloGenerico(codigo),
                                valor: textoNumero(valor, unidad: unidad))
                        }
                    case .genericEnum(let codigo, let valor, let valores,
                                      let escribible):
                        Picker(tituloGenerico(codigo), selection: Binding(
                            get: { valor ?? "" },
                            set: {
                                pedir(.genericEnum(code: codigo,
                                                   value: $0),
                                      sensible: esSensible(codigo))
                            })) {
                            if valor == nil {
                                Text(verbatim: "sin dato").tag("")
                            }
                            ForEach(valores, id: \.self) {
                                Text(verbatim: etiquetaValorGenerico(
                                    codigo: codigo, valor: $0)).tag($0)
                            }
                        }
                        .disabled(!escribible || ocupado)
                    case .genericText(let codigo, let valor, let escribible):
                        if escribible, codigo.hasPrefix("action:") {
                            // Acción declarada por el dispositivo (p. ej.
                            // MIoT de Xiaomi: iniciar limpieza, alimentar):
                            // botón con confirmación, porque una acción se
                            // ejecuta una vez y puede ser sensible.
                            Button {
                                pedir(.genericText(code: codigo,
                                                   value: valor ?? ""),
                                      sensible: true)
                            } label: {
                                Text(verbatim: tituloGenerico(
                                    valor ?? codigo))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(ocupado)
                        } else {
                            filaDato(titulo: tituloGenerico(codigo),
                                     valor: valor.map {
                                         etiquetaValorGenerico(
                                             codigo: codigo, valor: $0)
                                     } ?? "sin dato")
                        }
                    default:
                        EmptyView()
                    }
                }
            }
        }
    }

    // MARK: - Piezas


    /// Botón de reproducción con el nombre de la acción declarada;
    /// el valor enviado sigue siendo el declarado por la cuenta.
    private func botonReproduccion(_ accion: String) -> String {
        switch accion.lowercased() {
        case "playing", "play": return "Reproducir"
        case "paused", "pause": return "Pausar"
        case "stopped", "stop": return "Detener"
        case "fast forwarding", "fastforward": return "Avance rápido"
        case "rewinding", "rewind": return "Retroceso"
        default: return accion
        }
    }

    private func seccion<Contenido: View>(
        _ titulo: String, @ViewBuilder contenido: () -> Contenido
    ) -> some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: titulo)
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 12) { contenido() }
            }
        }
    }

    @ViewBuilder private func filaInterruptor(
        titulo: String, encendido: Bool?,
        alCambiar: @escaping (Bool) -> Void
    ) -> some View {
        // Sin estado consta «sin dato»: un interruptor apagado y
        // deshabilitado afirmaría un apagado que nadie ha leído.
        if let encendido {
            Toggle(isOn: Binding(
                get: { encendido }, set: alCambiar)) {
                Text(verbatim: titulo)
            }
            .disabled(ocupado)
        } else {
            // Sin dato no se pinta un interruptor apagado.
            filaDato(titulo: titulo, valor: "sin dato")
        }
    }

    private func filaDeslizador(
        titulo: String, valor: Double?, rango: ClosedRange<Double>,
        unidad: String? = nil,
        alCambiar: @escaping (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: titulo)
                Spacer()
                Text(verbatim: textoNumero(valor, unidad: unidad))
                    .foregroundStyle(Theme.muted)
            }
            Slider(value: Binding(
                get: { valor ?? rango.lowerBound }, set: alCambiar),
                in: rango)
                .disabled(ocupado || valor == nil)
        }
    }

    private func filaDato(titulo: String, valor: String) -> some View {
        HStack {
            Text(verbatim: titulo)
            Spacer()
            Text(verbatim: valor).foregroundStyle(Theme.muted)
        }
    }

    private func textoAlmacenamiento(
        _ valor: AlmacenamientoCamara
    ) -> String {
        switch valor {
        case .tarjetaSD: return "tarjeta SD"
        case .nube: return "nube"
        case .ambos: return "SD y nube"
        case .sinGrabacion: return "sin grabación"
        case .desconocido: return "por declarar"
        }
    }

    private func textoIntercom(_ valor: Intercomunicacion) -> String {
        switch valor {
        case .bidireccional: return "hablar y escuchar"
        case .soloEscuchar: return "solo escuchar"
        case .sinIntercomunicacion: return "sin intercomunicación"
        case .desconocida: return "por declarar"
        }
    }

    private func nombreEnergia(_ magnitud: EnergyKind) -> String {
        switch magnitud {
        case .power: return "Potencia ahora"
        case .voltage: return "Tensión"
        case .current: return "Corriente"
        case .totalConsumption: return "Consumo total"
        case .todayConsumption: return "Consumo de hoy"
        case .monthConsumption: return "Consumo del mes"
        }
    }

    /// Unidad de clima: en Aqara y Xiaomi solo la que declare
    /// la temperatura actual; sin declaración no se inventa
    /// «°C». En el resto de marcas la consigna del contrato
    /// común va en °C.
    private var unidadClima: String? {
        marca == .aqara || marca == .xiaomi
            ? perfil.temperatura?.unidad : "°C"
    }

    /// Límites del stepper cuando la marca no declara rango de consigna.
    /// No es el rango del aparato y no se enseña como tal: solo evita
    /// imponer el de ambiente (5...35), que dejaba fuera la consigna de
    /// un termo o del agua caliente (p. ej. Ariston NET VELIS, cuya nube
    /// no declara mínimo ni máximo) y el stepper no podía subirla. Se
    /// abre alrededor de la consigna actual y la nube de la marca
    /// rechaza lo que el aparato no admita.
    private func rangoConsignaSinDeclarar(
        _ consigna: Double
    ) -> ClosedRange<Double> {
        min(5, consigna - 30)...max(35, consigna + 30)
    }

    private func formato(_ valor: Double) -> String {
        valor.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// Número con su unidad declarada; sin unidad, solo el número.
    private func textoNumero(_ valor: Double?,
                             unidad: String?) -> String {
        guard let valor else { return "sin dato" }
        guard let unidad, !unidad.isEmpty else { return formato(valor) }
        return "\(formato(valor)) \(unidad)"
    }

    /// Cuenta atrás declarada por canal (`countdown_1`, `countdown_2`…),
    /// típica de enchufes, regletas y luces Tuya. `countdown` a secas
    /// es tiempo restante de electrodoméstico y no entra aquí.
    private func esCuentaAtras(_ codigo: String) -> Bool {
        guard codigo.hasPrefix("countdown_") else { return false }
        let sufijo = codigo.dropFirst("countdown_".count)
        return !sufijo.isEmpty && sufijo.allSatisfy(\.isNumber)
    }

    private func tituloCuentaAtras(_ codigo: String) -> String {
        let canal = codigo.dropFirst("countdown_".count)
        // El canal se nombra solo cuando hay varios o no es el primero:
        // en el enchufe simple sobra, en la regleta distingue.
        if perfil.canales.count > 1 || canal != "1" {
            return "Cuenta atrás · canal \(canal)"
        }
        return "Cuenta atrás"
    }

    /// Segundos tal como los declara el descriptor (`s` en la
    /// especificación Tuya). Sin unidad declarada no se supone: la
    /// cuenta atrás queda en solo lectura, sin atajos inventados.
    private func unidadEsSegundos(_ unidad: String?) -> Bool {
        guard let unidad else { return false }
        return ["s", "seg", "segs", "segundo", "segundos", "second",
                "seconds", "sec", "secs"]
            .contains(unidad.lowercased())
    }

    private func textoDuracion(_ segundos: Double) -> String {
        let total = Int(segundos.rounded())
        if total <= 0 { return "sin cuenta atrás" }
        let horas = total / 3600
        let minutos = (total % 3600) / 60
        let resto = total % 60
        if horas > 0 {
            return minutos > 0 ? "\(horas) h \(minutos) min"
                : "\(horas) h"
        }
        if minutos > 0 {
            return resto > 0 ? "\(minutos) min \(resto) s"
                : "\(minutos) min"
        }
        return "\(resto) s"
    }

    /// Temporizador sobre el punto declarado: estado legible y atajos
    /// que solo se ofrecen dentro del rango que el dispositivo
    /// declara, en segundos declarados y si es escribible. Cada atajo
    /// confirma antes de enviarse, porque al cumplirse enciende o
    /// apaga el enchufe o la luz.
    private func filaCuentaAtras(
        codigo: String, valor: Double?,
        rango: ClosedRange<Double>?, unidad: String?,
        escribible: Bool
    ) -> some View {
        let atajos: [(segundos: Double, titulo: String)] = [
            (0, "Cancelar"), (60, "1 min"), (300, "5 min"),
            (900, "15 min"), (1800, "30 min"), (3600, "1 h"),
            (7200, "2 h"),
        ].filter { rango?.contains($0.segundos) == true }
        let programable = escribible && rango != nil
            && unidadEsSegundos(unidad) && !atajos.isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            filaDato(
                titulo: tituloCuentaAtras(codigo),
                valor: unidadEsSegundos(unidad)
                    ? (valor.map(textoDuracion) ?? "—")
                    : textoNumero(valor, unidad: unidad))
            if programable {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(atajos, id: \.segundos) { atajo in
                            Button(atajo.titulo) {
                                pedir(.genericNumber(
                                        code: codigo,
                                        value: atajo.segundos),
                                      sensible: true)
                            }
                            .buttonStyle(.bordered)
                            .disabled(ocupado)
                        }
                    }
                }
            } else if escribible {
                Text(verbatim: "Sin rango o unidad declarados: "
                    + "aquí solo se enseña, no se programa.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    /// Controles que la marca declara sensibles (p. ej. el desbloqueo
    /// remoto o la captura de una cámara Aqara, en `accionesSensibles`):
    /// exigen la misma confirmación que cerradura y cámara, porque el
    /// proveedor rechaza la escritura sin ella.
    private func esSensible(_ codigo: String) -> Bool {
        // Grabación y patrulla de cámara confirman como el resto de
        // interruptores de cámara (privacidad, movimiento, seguimiento).
        if codigo == "record_switch" || codigo == "cruise_switch"
            || codigo == "basic_flip" || codigo == "basic_indicator" {
            return true
        }
        // Detección de la cámara (sonido y sensibilidades de
        // movimiento y sonido): cambiarla decide qué avisos llegan,
        // así que confirma como el resto de interruptores de cámara.
        if codigo == "decibel_switch"
            || codigo == "motion_sensitivity"
            || codigo == "decibel_sensitivity" {
            return true
        }
        // Qué hace el enchufe al volver la corriente decide si algo
        // se enciende solo tras un corte: confirma antes de cambiarlo.
        if codigo == "relay_status" { return true }
        // Boost del termo Ariston lleva el agua a la temperatura
        // máxima: confirma antes de enviarlo.
        if codigo == "boostOn" { return true }
        // Cambiar el modo de la planta Ariston (a «apagado» o
        // desde «apagado») afecta a calefacción y agua caliente
        // de toda la instalación: confirma antes de enviarlo.
        if codigo == "PlantMode" { return true }

        // Programar la cuenta atrás enciende o apaga el enchufe o la
        // luz al cumplirse: confirma como el resto de acciones que
        // cortan la corriente.
        if esCuentaAtras(codigo) { return true }
        guard case .array(let codigos)? =
            dispositivo.raw["accionesSensibles"] else { return false }
        return codigos.contains { $0.stringValue == codigo }
    }

    /// Título legible de un control genérico: fuera el prefijo técnico
    /// «siid:piid:» o «action:siid:aiid:» de Xiaomi y guiones a espacios.
    /// El código original no cambia; solo se enseña mejor.
    private func tituloGenerico(_ codigo: String) -> String {
        var texto = codigo
        let partes = codigo.split(separator: ":").map(String.init)
        if partes.count >= 3, Int(partes[0]) != nil, Int(partes[1]) != nil {
            texto = partes.dropFirst(2).joined(separator: ":")
        } else if partes.count >= 3, Int(partes[0]) != nil {
            // Código Aqara «endpoint:función:trait»: se enseña el
            // trait, no el código entero; el enviado no cambia.
            texto = partes.dropFirst(2).joined(separator: ":")
        } else if partes.count >= 4, partes[0] == "action" {
            texto = partes.dropFirst(3).joined(separator: ":")
        }
        // Nombres de trait conocidos con título legible en español;
        // el código que se envía no cambia.
        switch texto.split(separator: ":").last.map(String.init) ?? texto {
        case "RemoteUnlock": return "Desbloquear a distancia"
        case "ContactSensorState", "contact-state", "contact",
             "doorcontact_state", "door_state", "contact_state":
            return "Puerta / ventana"
        case "battery-level": return "Batería"
        case "electric-power": return "Potencia ahora"
        case "power-consumption": return "Consumo acumulado"
        case "voltage": return "Tensión"
        case "electric-current": return "Corriente"
        case "temperature": return "Temperatura"
        case "relative-humidity", "humidity": return "Humedad"
        case "not-closed-duration": return "Tiempo sin cerrar"
        case "Occupancy": return "Presencia"
        case "MotionDetected", "motion": return "Movimiento"
        // Sensores SmartThings: el código es
        // «componente:capacidad:atributo» y se enseña el atributo
        // principal en español; el código no cambia.
        case "water": return "Agua"
        case "smoke": return "Humo"
        case "carbonMonoxide": return "Monóxido de carbono"
        case "LeakState": return "Fuga de agua"
        // Sensores hijos de hub Tapo (código tapo:<campo nativo>).
        case "open": return "Puerta / ventana"
        case "detected": return "Movimiento"
        case "in_alarm": return "Alarma de fuga"
        case "at_low_battery": return "Batería baja"
        case "SmokeDetected": return "Humo"
        case "CODetected": return "Monóxido de carbono"
        case "Reachable": return "Alcanzable"
        case "CurrentTemperature": return "Temperatura"
        case "CurrentHumidity", "Humidity": return "Humedad"
        case "BatteryPercentage", "RemainingBattery", "BatteryLevel":
            return "Batería"
        case "CurrentPower", "ActivePower": return "Potencia"
        case "CurrentVoltage", "Voltage": return "Tensión"
        case "CurrentCurrent", "Current": return "Corriente"
        case "TotalEnergy", "EnergyConsumed": return "Energía total"
        case "CameraActiveStatus": return "Cámara activa"
        case "P2PCaptureEnabled": return "Captura de la cámara"
        case "record_switch": return "Grabación de la cámara"
        case "cruise_switch": return "Patrulla de la cámara"
        // PTZ declarado de solo lectura: dato legible en «Más
        // controles», sin botones que escribirían contra lo
        // declarado; el código no cambia.
        case "ptz_control": return "Giro e inclinación"
        case "zoom_control": return "Zoom de la cámara"
        case "ptz_preset", "preset_position", "cruise_point":
            return "Posición de la cámara"
        case "ptz_calibration": return "Calibración PTZ"
        case "ptz_stop": return "Parada PTZ"
        case "zoom_stop": return "Parada del zoom"
        case "basic_flip": return "Girar la imagen de la cámara"
        case "basic_indicator": return "LED de estado de la cámara"
        case "decibel_switch":
            return "Detección de sonido de la cámara"
        case "motion_sensitivity":
            return "Sensibilidad de detección de movimiento"
        case "decibel_sensitivity":
            return "Sensibilidad de detección de sonido"
        case "relay_status": return "Al volver la corriente"
        // Interruptor de enchufe/regleta declarado de solo lectura:
        // se enseña como dato «Encendido» sí/no, sin código crudo.
        case "switch", "switch_led", "switch_power":
            return "Encendido"
        case "deltaEnergy":
            return "Consumo del periodo informado"
        case "lens_mask": return "Tapa física de la lente"
        // Cámara y enchufe Xiaomi (MIoT): títulos legibles de lo
        // declarado que queda genérico; el código enviado y las
        // opciones declaradas no cambian ni se traducen, porque
        // la etiqueta elegida es la que casa con el valor.
        case "default-power-on-state":
            return "Al volver la corriente"
        case "night-shot": return "Visión nocturna"
        case "recording-mode": return "Modo de grabación"
        case "detection-sensitivity":
            return "Sensibilidad de detección"
        case "motion-detection": return "Detección de movimiento"
        case "human-tracking", "motion-tracking":
            return "Seguimiento"
        case "alarm-interval": return "Intervalo entre avisos"
        case "motion-detection-start-time":
            return "Detección desde"
        case "motion-detection-end-time": return "Detección hasta"
        case "image-rollover": return "Girar la imagen"
        case "image-distortion-correction":
            return "Corrección de distorsión"
        case "wdr-mode": return "Rango dinámico amplio"
        case "time-watermark": return "Marca de hora en la imagen"
        case "indicator-light": return "Luz indicadora"
        case "physical-mask": return "Tapa física de la lente"
        case "region-privacy-switch":
            return "Zona de privacidad"
        case "remaining-recording-duration":
            return "Grabación restante en la tarjeta"
        case "fault": return "Fallo declarado"
        case "ptz": return "Giro e inclinación"
        // Encendido Tapo declarado sin valor válido: fila «sin
        // dato» en solo lectura con su nombre, no el código crudo.
        case "device_on", "relay_state": return "Encendido"
        // Genéricos Ring con nombre legible; el código enviado no
        // cambia (`ring_volume` ya sale como «Volumen» tipado).
        case "wifi_rssi": return "Señal wifi"
        case "ring_light": return "Luz de la cámara"
        case "ring_in_home_chime": return "Timbre interior de la casa"
        case "ring_chime_sound": return "Probar sonido del Chime"
        case "ring_motion_detection": return "Detección de movimiento"
        case "ring_motion_events": return "Avisos de movimiento"
        case "ring_advanced_motion_detection":
            return "Detección avanzada de movimiento"
        case "ring_people_only_motion": return "Detectar solo personas"
        case "ring_motion_sensitivity":
            return "Sensibilidad de movimiento"
        case "ring_audio_recording":
            return "Grabación de audio"
        case "ring_motion_warning":
            return "Aviso de voz al detectar movimiento"
        case "ring_live_view_disabled":
            return "Directo desactivado"
        // Ariston NET: títulos legibles; el código enviado no cambia.
        case "PlantMode": return "Modo de la instalación"
        case "ChFlowTemp": return "Temperatura de impulsión"
        case "ZoneEconomyTemp", "chRedTemp", "reducedTemp":
            return "Consigna reducida"
        case "dhwReduTemp": return "Consigna reducida de agua caliente"
        case "ZoneHeatRequest": return "Pidiendo calor"
        case "IsFlameOn", "flame": return "Llama"
        case "IsHeatingPumpOn", "hpOn": return "Bomba de calefacción"
        case "HeatingCircuitPressure": return "Presión del circuito"
        case "eco": return "Eco"
        case "boostOn": return "Boost"
        case "antiLeg": return "Antilegionela"
        case "avShw": return "Duchas disponibles"
        // Códigos Ariston leídos sin enumerado constatado: el
        // título traduce el nombre del código y dice que el valor
        // va sin interpretar; no se afirma qué significa cada número.
        case "DhwMode":
            return "Modo de agua caliente (código sin interpretar)"
        case "Holiday":
            return "Vacaciones (código sin interpretar)"
        case "ZoneMode":
            return "Modo de la zona (código sin interpretar)"
        case "DhwTemp":
            return "Consigna de agua caliente (sin interpretar)"
        case "DhwStorageTemperature":
            return "Agua caliente del acumulador (sin interpretar)"

        default: break
        }
        if esCuentaAtras(texto) {
            return tituloCuentaAtras(texto)
        }
        if texto.hasPrefix("switch_") {
            let sufijo = texto.dropFirst("switch_".count)
            if !sufijo.isEmpty, sufijo.allSatisfy(\.isNumber) {
                return "Encendido · canal \(sufijo)"
            }
        }
        texto = texto.replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        // Trait en CamelCase sin título conocido: palabras separadas,
        // sin inventar el significado («Atmospheric Pressure»).
        var separado = ""
        for caracter in texto {
            if caracter.isUppercase, let anterior = separado.last,
               anterior.isLowercase {
                separado.append(" ")
            }
            separado.append(caracter)
        }
        texto = separado
        guard let primera = texto.first else { return codigo }
        return primera.uppercased() + texto.dropFirst()
    }

    /// Valor de un enum genérico en español cuando se conoce su
    /// significado; el valor que se envía sigue siendo el declarado
    /// por el dispositivo, sin traducir. `relay_status` (enchufes,
    /// regletas e interruptores Tuya) llega en dos dialectos según
    /// el modelo —`power_on`/`power_off`/`last` o
    /// `on`/`off`/`memory`— y solo se ofrecen los valores que cada
    /// dispositivo declara: sin declaración escribible queda en
    /// solo lectura con su estado legible, sin inventar el resto.
    /// Las sensibilidades de cámara Tuya declaran sus valores como
    /// «0»/«1»/«2» (movimiento: baja/media/alta) y «0»/«1» (sonido:
    /// baja/alta) en el conjunto estándar de cámara; solo se ofrecen
    /// los que cada dispositivo declara y un valor no conocido se
    /// enseña tal cual, sin traducir el que se envía.
    private func etiquetaValorGenerico(
        codigo: String, valor: String
    ) -> String {
        if codigo == "ring_chime_sound" {
            switch valor {
            case "ding": return "Sonido de timbre"
            case "motion": return "Sonido de movimiento"
            default: return valor
            }
        }
        if codigo == "basic_nightvision" {
            // Enum Tuya 0/1/2: solo se nombra el modo declarado;
            // el valor que se envía no cambia y la automática no
            // se disfraza de encendida.
            switch valor {
            case "0": return "Automática"
            case "1": return "Apagada"
            case "2": return "Encendida"
            default: return valor
            }
        }
        if codigo == "nightvision_mode" {
            switch valor {
            case "auto": return "Automática"
            case "on": return "Encendida"
            case "off": return "Apagada"
            default: return valor
            }
        }
        if codigo == "record_storage" {
            switch valor {
            case "sd": return "Tarjeta SD"
            case "cloud": return "Nube"
            default: return valor
            }
        }
        if codigo == "motion_sensitivity" {
            switch valor {
            case "0": return "Baja"
            case "1": return "Media"
            case "2": return "Alta"
            default: return valor
            }
        }
        if codigo == "decibel_sensitivity" {
            switch valor {
            case "0": return "Baja"
            case "1": return "Alta"
            default: return valor
            }
        }
        guard codigo == "relay_status" else { return valor }
        switch valor.lowercased() {
        case "power_on", "on": return "Encendido"
        case "power_off", "off": return "Apagado"
        case "last", "memory": return "Como estaba antes del corte"
        default: return valor
        }
    }

    /// Valor legible de un booleano de solo lectura. La polaridad
    /// sale del nombre declarado (detectado, fuga, contacto); sin
    /// valor no se finge un estado. El código no cambia.
    private func textoBooleano(_ codigo: String, _ valor: Bool?) -> String {
        guard let valor else { return "sin dato" }
        switch codigo.split(separator: ":").last.map(String.init) ?? codigo {
        case "ContactSensorState":
            return valor ? "cerrada" : "abierta"
        case "contact-state":
            // MIoT `magnet-sensor`: hay contacto = puerta cerrada.
            return valor ? "cerrado" : "abierto"
        case "Occupancy":
            return valor ? "hay alguien" : "sin nadie"
        case "MotionDetected", "motion":
            return valor ? "detectado" : "sin movimiento"
        case "open":
            // Hijo de hub Tapo: el campo nativo ya dice abierta.
            return valor ? "abierta" : "cerrada"
        case "detected":
            return valor ? "detectado" : "sin movimiento"
        case "in_alarm":
            return valor ? "en alarma" : "sin alarma"
        case "contact" where codigo.contains(":contactSensor:contact"):
            // SmartThings: afirmativo es «open», al contrario que
            // el contacto MIoT de arriba.
            return valor ? "abierta" : "cerrada"
        case "water":
            return valor ? "agua detectada" : "sin agua"
        case "smoke":
            return valor ? "humo detectado" : "sin humo"
        case "carbonMonoxide":
            return valor ? "detectado" : "sin detección"
        case "LeakState":
            return valor ? "fuga detectada" : "sin fuga"
        case "SmokeDetected":
            return valor ? "humo detectado" : "sin humo"
        case "CODetected":
            return valor ? "detectado" : "sin detección"
        default:
            return valor ? "sí" : "no"
        }
    }

    /// Color elegido como #RRGGBB, que es lo que entiende la acción
    /// común de color de cada proveedor.
    private var hexDeColorElegido: String {
        let r: CGFloat, g: CGFloat, b: CGFloat
        var rr: CGFloat = 1, gg: CGFloat = 1, bb: CGFloat = 1, aa: CGFloat = 1
        UIColor(colorElegido).getRed(&rr, green: &gg, blue: &bb, alpha: &aa)
        r = rr; g = gg; b = bb
        func byte(_ v: CGFloat) -> Int {
            min(max(Int((v * 255).rounded()), 0), 255)
        }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// #RRGGBB a color del selector; nil si la marca da otra cosa
    /// (p. ej. el JSON de colour_data de Tuya), sin fingir un color.
    private func colorDesdeHex(_ hex: String) -> Color? {
        var texto = hex.trimmingCharacters(in: .whitespaces)
        if texto.hasPrefix("#") { texto.removeFirst() }
        guard texto.count == 6, let valor = UInt32(texto, radix: 16)
        else { return nil }
        return Color(
            red: Double((valor >> 16) & 0xFF) / 255,
            green: Double((valor >> 8) & 0xFF) / 255,
            blue: Double(valor & 0xFF) / 255)
    }

    private func pedir(_ accion: DeviceAction, sensible: Bool) {
        if sensible {
            Haptics.shared.play("medium")
            confirmarSensible = accion
        } else {
            ejecutar(accion)
        }
    }

    private func ejecutar(_ accion: DeviceAction,
                          confirmada: Bool = false) {
        Haptics.shared.play("light")
        ocupado = true
        problema = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                try await gestor.accion(
                    accion, marca: marca, dispositivoID: dispositivo.id,
                    confirmada: confirmada)
            } catch {
                Haptics.shared.play("error")
                problema = error.localizedDescription
            }
        }
    }
}

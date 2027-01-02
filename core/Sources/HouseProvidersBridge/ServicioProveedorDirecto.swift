import Foundation
import HouseCore
import HouseProviders

/// Una marca directa como servicio del hub: así sus dispositivos entran en
/// el listado unificado (`allDevices`), en la propuesta de habitaciones
/// (con casa y habitación de origen) y se pueden enlazar en el plano igual
/// que Home Assistant o Hue.
///
/// El plano solo sabe pintar luces, aires, sensores, cámaras, aspiradoras y
/// televisores: un enchufe, un interruptor o cada canal de una regleta se
/// enlaza como luz (encendido, y brillo/color si los declara), pero el
/// enchufe/regleta viaja marcado `outlet` con su familia, canales y
/// energía en `features`, para que su objeto 3D conserve su identidad
/// de enchufe y no se pinte como lámpara, sea de la marca que sea;
/// un termostato o circuito de clima como aire, y lo demás con solo lectura como sensor.
/// El detalle y las capacidades completas viajan en `features`, sin fingir
/// que el plano los pinta todos.
///
/// Leer no toca la red: devuelve lo último que el coordinador descubrió o
/// sondeó a su ritmo prudente por marca. Sondear aquí cada pocos segundos
/// agotaría la cuota de Aqara/SmartThings o bloquearía Ariston NET.
@MainActor
public final class ServicioProveedorDirecto: DeviceService, CameraSource {
    public let marca: ProviderID
    private weak var gestor: GestorProveedoresDirectos?

    public init(marca: ProviderID, gestor: GestorProveedoresDirectos) {
        self.marca = marca
        self.gestor = gestor
    }

    public var id: String { marca.rawValue }
    public var title: String { marca.displayName }
    public var isConnected: Bool { gestor?.estaConectada(marca) ?? false }
    public var onChange: (() -> Void)?
    /// Histórico de hoy ya consultado por dispositivo (serie/eventos del
    /// contrato de datos) y cuándo: consultar la cuenta en cada sondeo
    /// agotaría su cuota, así que se refresca como mucho cada 5 minutos
    /// y entre tanto se sirve lo último que la cuenta dio.
    private var historicoEnCache: [String: (fecha: Date, datos: [String: Any])] = [:]
    private var historicoEnCurso: Set<String> = []

    public var info: [String: Any] {
        guard let gestor else {
            return ["connected": false, "name": title]
        }
        return [
            "connected": isConnected,
            "name": title,
            "devices": gestor.dispositivos(de: marca).count,
            "state": gestor.textoEstado(marca),
        ]
    }

    func notificarCambio() { onChange?() }

    public func devices() async throws -> [ServiceDevice] {
        guard let gestor, isConnected else {
            throw ServiceFailure(gestor?.textoEstado(marca)
                ?? "\(title) no está conectado.")
        }
        return gestor.dispositivos(de: marca).map {
            Self.dispositivoServicio($0)
        }
    }

    public func read(_ ids: Set<String>) async throws -> [String: DeviceReading] {
        guard let gestor else { return [:] }
        var lecturas: [String: DeviceReading] = [:]
        for dispositivo in gestor.dispositivos(de: marca)
        where ids.contains(dispositivo.id) {
            var lectura = Self.lectura(dispositivo)
            // El histórico en caché se suma al actual; si toca
            // refrescarlo se pide en segundo plano y al llegar se avisa
            // (onChange -> nuevo sondeo), sin bloquear esta lectura.
            if let cache = historicoEnCache[dispositivo.id] {
                lectura.datos = Self.fusionar(
                    actual: lectura.datos, historico: cache.datos)
            }
            lecturas[dispositivo.id] = lectura
            refrescarHistoricoSiToca(dispositivo)
        }
        return lecturas
    }

    /// Pide el histórico de hoy si el dispositivo declara tenerlo y la
    /// caché tiene más de 5 minutos. Sin histórico declarado no se
    /// consulta nada: sin dato no se enseña bloque alguno.
    private func refrescarHistoricoSiToca(_ dispositivo: ProviderDevice) {
        guard Self.declaraHistorico(dispositivo),
              !historicoEnCurso.contains(dispositivo.id) else { return }
        if let cache = historicoEnCache[dispositivo.id],
           Date().timeIntervalSince(cache.fecha) < 300 { return }
        historicoEnCurso.insert(dispositivo.id)
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.historicoEnCurso.remove(dispositivo.id) }
            let datos = await self.historicoDeHoy(dispositivo)
            self.historicoEnCache[dispositivo.id] = (Date(), datos)
            if !datos.isEmpty { self.onChange?() }
        }
    }

    /// Serie, eventos y sucesos de hoy desde los historiales
    /// declarados (sensorHistory/energyHistory/presencia/mirilla),
    /// ya en el contrato de
    /// datos-en-su-sitio. Un error de la cuenta deja el histórico fuera
    /// y se reintenta a los 5 minutos; el actual sigue enseñándose.
    private func historicoDeHoy(
        _ dispositivo: ProviderDevice
    ) async -> [String: Any] {
        guard let gestor else { return [:] }
        let ahora = Date()
        let inicioDia = Calendar.current.startOfDay(for: ahora)
        var salida: [String: Any] = [:]
        var eventos: [[String: Any]] = []
        var sucesos: [[String: Any]] = []

        // Cámara/mirilla: los eventos de hoy con fecha van como
        // sucesos puntuales en su sitio 3D (timbre, movimiento,
        // persona…), no como intervalos inventados. Solo si la
        // cuenta declara historial; los activos, si los declara,
        // mandan como actual con su hora real.
        if let estado = dispositivo.perfil.estadoCamara {
            if estado.historialEventos {
                let consulta = HistoryQuery(
                    from: inicioDia, to: ahora, resolution: .minute)
                let lista = (try? await gestor.eventosPuerta(
                    marca: marca, dispositivoID: dispositivo.id,
                    consulta: consulta)) ?? []
                sucesos += lista
                    .filter { $0.date >= inicioDia && $0.date <= ahora }
                    .map {
                        ["at": Self.ms($0.date),
                         "texto": EstadoCamara.textoEvento($0.kind)]
                    }
            }
            if estado.eventosActivos {
                let activos = (try? await gestor
                    .eventosActivosPuerta(
                        marca: marca,
                        dispositivoID: dispositivo.id)) ?? []
                if let ultimo = activos.max(by: { $0.date < $1.date }) {
                    salida["actual"] = [
                        "texto": EstadoCamara.textoEvento(ultimo.kind)
                            + " ahora mismo",
                        "at": Self.ms(ultimo.date),
                        "activo": true,
                    ] as [String: Any]
                }
            }
        }

        // En el objeto 3D manda la serie de potencia si se declara
        // (la de hoy en W); la de consumo acumulado queda para la
        // ficha por periodo. Sin este orden ganaba la primera que
        // declarara la marca, fuese la que fuese.
        let ordenadas = dispositivo.capabilities.sorted { a, b in
            func esPotencia(_ capacidad: Capability) -> Bool {
                if case .energyHistory(let estado) = capacidad {
                    return estado.kinds.contains(.power)
                }
                return false
            }
            return esPotencia(a) && !esPotencia(b)
        }
        for capacidad in ordenadas {
            switch capacidad {
            case .presence(let estado) where estado.hasHistory:
                let consulta = HistoryQuery(
                    from: inicioDia, to: ahora, resolution: .minute)
                let lista = (try? await gestor.eventosPresencia(
                    marca: marca, dispositivoID: dispositivo.id,
                    consulta: consulta)) ?? []
                eventos += lista.map {
                    ["at": Self.ms($0.date), "activo": $0.occupied]
                }
            case .sensorHistory(let estado):
                await anadirSerie(
                    codigo: estado.code, unidad: estado.unit,
                    resoluciones: estado.resolutions,
                    dispositivo: dispositivo, desde: inicioDia,
                    hasta: ahora, salida: &salida, eventos: &eventos)
            case .energyHistory(let estado):
                // Unidad declarada de esa magnitud en el perfil: la
                // serie no viaja sin unidad si la cuenta la declaró
                // junto al valor actual.
                let unidad = dispositivo.perfil.historialEnergia
                    .first { $0.codigo == estado.code }?.unidad
                await anadirSerie(
                    codigo: estado.code, unidad: unidad,
                    resoluciones: estado.resolutions,
                    dispositivo: dispositivo, desde: inicioDia,
                    hasta: ahora, salida: &salida, eventos: &eventos)
            case .doorViewer(let estado) where estado.hasEventHistory:
                // Historial de cámara/timbre (Ring): cada evento es
                // un suceso con su tipo, no un intervalo abierto:
                // un timbre no «sigue sonando» hasta el siguiente
                // evento. Viaja como `sucesos`, con la fecha que
                // declara la cuenta; sin fecha legible el proveedor
                // ya lo descarta y aquí no se inventa ninguna.
                let consulta = HistoryQuery(
                    from: inicioDia, to: ahora, resolution: .minute)
                let lista = (try? await gestor.eventosPuerta(
                    marca: marca, dispositivoID: dispositivo.id,
                    consulta: consulta)) ?? []
                sucesos += lista.map {
                    ["at": Self.ms($0.date),
                     "texto": EstadoCamara.textoEvento($0.kind)]
                }
            default:
                break
            }
        }
        if !eventos.isEmpty { salida["eventos"] = eventos }
        var vistosSucesos: Set<String> = []
        let sucesosUnicos = sucesos.filter {
            vistosSucesos.insert(
                "\($0["at"] as? Double ?? 0)"
                    + "|\($0["texto"] as? String ?? "")").inserted
        }
        if !sucesosUnicos.isEmpty {
            salida["sucesos"] = sucesosUnicos
        }
        return salida
    }

    private func anadirSerie(
        codigo: String?, unidad: String?,
        resoluciones: [HistoryResolution],
        dispositivo: ProviderDevice, desde: Date, hasta: Date,
        salida: inout [String: Any], eventos: inout [[String: Any]]
    ) async {
        guard let gestor, salida["serie"] == nil || eventos.isEmpty else {
            return
        }
        let resolucion = resoluciones.contains(.minute) ? .minute
            : resoluciones.first ?? .minute
        let consulta = HistoryQuery(
            from: desde, to: hasta, resolution: resolucion)
        guard let serie = try? await gestor.historico(
            marca: marca, dispositivoID: dispositivo.id,
            codigo: codigo, consulta: consulta),
              !serie.samples.isEmpty else { return }
        // Una serie 0/1 del propio contacto de puerta/ventana son
        // aperturas y cierres con fecha, no una medida: van como
        // intervalos, con la polaridad de su código (Xiaomi/Aqara
        // 1 = cerrada; Tuya/SmartThings 1 = abierta). Igual la
        // ducha declarada en uso (1 = en uso). Cualquier otra
        // serie es medida con su unidad declarada.
        let esContacto = codigo.map(ContactoPuertaVentana.esCodigo)
            ?? false
        let esDucha = codigo.map(Self.esCodigoDucha) ?? false
        let binaria = serie.samples.allSatisfy {
            $0.value == 0 || $0.value == 1
        }
        if binaria, esContacto || esDucha {
            eventos += serie.samples.compactMap { muestra in
                let activo = esContacto
                    ? codigo.flatMap {
                        ContactoPuertaVentana.abierta(
                            codigo: $0, valorNumerico: muestra.value)
                    }
                    : muestra.value == 1
                guard let activo else { return nil }
                return ["at": Self.ms(muestra.date),
                        "activo": activo]
            }
            return
        }
        var bloque: [String: Any] = [
            "muestras": serie.samples.map {
                ["at": Self.ms($0.date), "valor": $0.value]
            },
        ]
        if let unidadSerie = serie.unit ?? unidad, !unidadSerie.isEmpty {
            bloque["unidad"] = unidadSerie
        }
        salida["serie"] = bloque
    }

    public func send(
        kind: DeviceKind, id: String, patch: [String: Any],
        state: [String: Any]
    ) async throws {
        guard let gestor,
              let dispositivo = gestor.dispositivos(de: marca)
                .first(where: { $0.id == id }) else {
            throw ServiceFailure("\(title) no conoce ese dispositivo.")
        }
        for accion in Self.acciones(patch: patch, dispositivo: dispositivo) {
            try await gestor.accion(
                accion, marca: marca, dispositivoID: id)
        }
    }

    public func disconnect() {
        guard let gestor else { return }
        Task { @MainActor in await gestor.desconectar(marca: marca) }
    }

    // MARK: - Cámara en el plano (CameraSource)

    /// Instantánea de una cámara directa enlazada en el plano, por
    /// la misma vía que la pantalla de familia (`gestor.instantanea`):
    /// sin esto el objeto 3D de una Ring/SmartThings enlazada pedía
    /// la foto a un servicio que no era `CameraSource` y fallaba
    /// aunque la cuenta sí la diera. Sin instantánea declarada se
    /// dice claro, no se finge una imagen.
    public func cameraSnapshot(_ id: String) async throws -> Data {
        guard let gestor, isConnected else {
            throw ServiceFailure("Conecta \(title) para ver esta cámara")
        }
        guard let datos = try await gestor.instantanea(
            marca: marca, dispositivoID: id), !datos.isEmpty else {
            throw ServiceFailure(
                "La cuenta de \(title) no ha devuelto una instantánea "
                    + "de esta cámara.")
        }
        return datos
    }

    /// Directo reproducible en la página solo si la marca da una
    /// dirección HLS/MJPEG; otra cosa (WebRTC, P2P, MP4 suelto) no
    /// se disfraza de emisión que el panel no sabe reproducir.
    public func cameraStream(_ id: String) async throws -> CameraStream? {
        guard let gestor, isConnected,
              let url = try await gestor.videoURL(
                marca: marca, dispositivoID: id) else { return nil }
        let texto = url.absoluteString.lowercased()
        if texto.contains(".m3u8") {
            return CameraStream(kind: "hls", url: url.absoluteString)
        }
        if texto.contains(".mjpeg") || texto.contains(".mjpg") {
            return CameraStream(kind: "mjpeg", url: url.absoluteString)
        }
        return nil
    }

    // MARK: - Correspondencia con el vocabulario del plano

    /// Tipo del plano para un dispositivo según sus capacidades.
    public static func tipoServicio(_ dispositivo: ProviderDevice) -> DeviceKind {
        var tieneCamara = false
        var tieneClima = false
        var tieneEncendido = false
        var tieneSensor = false
        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .camera, .doorViewer, .cameraControl:
                tieneCamara = true
            case .thermostat, .climateCircuit:
                tieneClima = true
            case .power, .brightness, .color, .colorTemperature, .fan, .cover:
                tieneEncendido = true
            case .temperature, .humidity, .presence, .sensor,
                 .sensorHistory, .battery, .energy, .energyHistory:
                tieneSensor = true
            default:
                break
            }
        }
        if tieneCamara { return .camera }
        if tieneClima { return .ac }
        if tieneEncendido { return .light }
        if tieneSensor { return .sensor }
        return .sensor
    }

    public static func dispositivoServicio(
        _ dispositivo: ProviderDevice
    ) -> ServiceDevice {
        var servicio = ServiceDevice(
            id: dispositivo.id,
            name: dispositivo.name,
            kind: tipoServicio(dispositivo),
            room: dispositivo.roomName)
        servicio.homeName = dispositivo.homeName
        servicio.online = dispositivo.isOnline ?? true
        var capacidades: [String] = []
        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .brightness:
                if !capacidades.contains("brightness") {
                    capacidades.append("brightness")
                }
            case .colorTemperature:
                if !capacidades.contains("temp") { capacidades.append("temp") }
            case .color:
                if !capacidades.contains("color") { capacidades.append("color") }
            case .thermostat(_, _, let rango, _, _):
                if let rango { servicio.range = (rango.lowerBound, rango.upperBound) }
            case .climateCircuit(let circuito):
                if let rango = circuito.targetRange {
                    servicio.range = (rango.lowerBound, rango.upperBound)
                }
            default:
                break
            }
        }
        // Identidad de enchufe/regleta en el plano, sin importar la
        // marca: marcado `outlet` y sin capacidades de lámpara, su
        // objeto 3D se dibuja como toma de pared y solo enciende y
        // apaga (antes solo Hue lo marcaba y un enchufe Tapo, Tuya,
        // Xiaomi, Aqara o SmartThings entraba como lámpara). El
        // nombre, la casa y la habitación son los declarados, sin
        // tocar; cada canal hijo conserva además su canal en el
        // nombre y en `features`.
        if dispositivo.perfil.enchufe != nil {
            servicio.outlet = true
            capacidades = []
        }
        servicio.capabilities = capacidades
        servicio.detail = [dispositivo.perfil.enchufe != nil
                ? dispositivo.familia.nombre : nil,
                dispositivo.productName, dispositivo.category]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        servicio.features = caracteristicas(dispositivo)
        return servicio
    }

    /// Capacidades completas en forma JSON, para el editor y la propuesta:
    /// códigos, energía, padre/canal y si está en línea. Sin secretos: el
    /// payload crudo del proveedor no viaja aquí.
    public static func caracteristicas(
        _ dispositivo: ProviderDevice
    ) -> [String: Any] {
        var energia: [String: Any] = [:]
        var codigos: [String] = []
        for capacidad in dispositivo.capabilities {
            if let codigo = capacidad.code, !codigos.contains(codigo) {
                codigos.append(codigo)
            }
            if case .energy(let codigo, let magnitud, let valor, let unidad)
                = capacidad, let valor {
                energia[codigo] = [
                    "kind": magnitud.rawValue, "value": valor,
                    "unit": unidad ?? "",
                ] as [String: Any]
            }
        }
        var salida: [String: Any] = [
            "provider": dispositivo.provider.rawValue,
            "capabilities": codigos,
            "familia": dispositivo.familia.rawValue,
        ]
        if let enchufe = dispositivo.perfil.enchufe {
            // Canales y cuenta atrás declarados, para que el editor
            // y el objeto 3D sepan qué salida es sin fingir el resto:
            // encendido solo si consta y cuenta atrás solo en
            // segundos declarados.
            salida["canales"] = enchufe.canales.map { canal in
                var bloque: [String: Any] = [:]
                if let numero = canal.canal { bloque["canal"] = numero }
                if let encendido = canal.encendido {
                    bloque["encendido"] = encendido
                }
                if let cuenta = canal.cuentaAtras {
                    bloque["cuentaAtrasCodigo"] = cuenta.codigo
                    if let segundos = cuenta.segundos {
                        bloque["cuentaAtrasSegundos"] = segundos
                    }
                }
                return bloque
            }
            if !enchufe.historial.isEmpty {
                salida["historialEnergia"] = enchufe.historial.map {
                    ["codigo": $0.codigo,
                     "magnitud": $0.magnitud.rawValue,
                     "unidad": $0.unidad] as [String: Any]
                }
            }
        }
        if let padre = dispositivo.parentID { salida["parentId"] = padre }
        if let categoria = dispositivo.category {
            salida["category"] = categoria
        }
        if !energia.isEmpty { salida["energy"] = energia }
        return salida
    }

    /// Lo que una cámara directa puede hacer, en el vocabulario
    /// del panel (`cameraFeatures`): cada interruptor solo si la
    /// cuenta lo declara presente, con la identidad del
    /// dispositivo (nombre en su cuenta, marca y habitación) para
    /// que su objeto 3D no pierda quién es aunque el plano lo
    /// llame de otra manera. La instantánea solo si se declara:
    /// no se promete foto de una Tapo/Xiaomi que aquí no la da.
    public static func caracteristicasCamara(
        _ dispositivo: ProviderDevice, estado: EstadoCamara
    ) -> [String: Any] {
        var salida: [String: Any] = [
            "privacy": estado.privacidadDeclarada,
            "night": estado.visionNocturna != nil
                || estado.control(.visionNocturna) != nil,
            "motion": estado.deteccionMovimiento != nil
                || estado.control(.deteccionMovimiento)?.escribible
                    == true,
            "record": estado.control(.grabacion)?.escribible == true,
            "flip": estado.control(.imagenInvertida)?.escribible
                == true,
            "led": estado.control(.indicador)?.escribible == true,
            "ptz": estado.ptz.map { $0.canPan || $0.canTilt }
                ?? false,
            "snapshot": estado.instantanea,
            "tracking": estado.seguimiento != nil,
            "eventHistory": estado.historialEventos,
            "activeEvents": estado.eventosActivos,
            "doorbell": estado.esMirilla,
        ]
        if let ptz = estado.ptz {
            salida["ptzPan"] = ptz.canPan
            salida["ptzTilt"] = ptz.canTilt
            salida["ptzZoom"] = ptz.canZoom
            if let rango = ptz.panRange {
                salida["panRange"] = [rango.lowerBound, rango.upperBound]
            }
            if let rango = ptz.tiltRange {
                salida["tiltRange"] = [rango.lowerBound, rango.upperBound]
            }
            if let rango = ptz.zoomRange {
                salida["zoomRange"] = [rango.lowerBound, rango.upperBound]
            }
            if !ptz.presets.isEmpty {
                salida["presets"] = ptz.presets.map {
                    ["id": $0.id, "name": $0.name ?? $0.id]
                }
            }
        }
        if !estado.detecciones.isEmpty {
            salida["detections"] = estado.detecciones
        }
        var identidad: [String: Any] = [
            "name": dispositivo.name,
            "brand": dispositivo.provider.displayName,
        ]
        if let habitacion = dispositivo.roomName,
           !habitacion.isEmpty {
            identidad["room"] = habitacion
        }
        if let casa = dispositivo.homeName, !casa.isEmpty {
            identidad["home"] = casa
        }
        salida["identity"] = identidad
        return salida
    }

    /// Estado en el vocabulario del panel, desde lo último descubierto.
    public static func lectura(_ dispositivo: ProviderDevice) -> DeviceReading {
        var luz: [String: Any] = [:]
        var aire: [String: Any] = [:]
        var camara: [String: Any] = [:]
        var temperatura: Double?
        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .power(_, _, let encendido):
                if let encendido {
                    if luz["on"] == nil { luz["on"] = encendido }
                    if aire["on"] == nil { aire["on"] = encendido }
                }
            case .brightness(_, let rango, let valor):
                if let valor, rango.upperBound > rango.lowerBound {
                    luz["brightness"] = max(0, min(1,
                        (valor - rango.lowerBound)
                            / (rango.upperBound - rango.lowerBound)))
                }
            case .colorTemperature(_, let rango, let valor):
                if let valor {
                    luz["temp"] = kelvin(valor: valor, rango: rango)
                }
            case .color(_, let valor):
                if let valor { luz["color"] = valor }
            case .thermostat(let actual, let objetivo, _, let modo, _):
                if let objetivo { aire["target"] = objetivo }
                if let modo { aire["mode"] = modo }
                if let actual { temperatura = actual }
            case .climateCircuit(let circuito):
                if let objetivo = circuito.targetTemperature {
                    aire["target"] = objetivo
                }
                if let modo = circuito.mode { aire["mode"] = modo }
                if let actual = circuito.currentTemperature {
                    temperatura = actual
                }
            case .temperature(_, let valor, _):
                if temperatura == nil { temperatura = valor }
            case .camera(let privacidad, let nocturna, let movimiento,
                         let grabacion, _):
                if let privacidad { camara["on"] = !privacidad }
                if let movimiento { camara["motion"] = movimiento }
                if let grabacion { camara["record"] = grabacion }
                if let nocturna { camara["night"] = nocturna ? "on" : "off" }
            default:
                break
            }
        }
        let tipo = tipoServicio(dispositivo)
        // Cámara como tipo: el resto de su estado declarado
        // (imagen invertida, LED, seguimiento, batería) y qué
        // controles ofrece de verdad, para que su objeto 3D
        // enseñe solo lo presente sea la marca que sea. Antes una
        // cámara directa enlazada no mandaba `cameraFeatures` y
        // su hoja 3D solo ofrecía instantánea, aunque la pantalla
        // de familia tuviera privacidad/movimiento/PTZ.
        var funcionesCamara: [String: Any]?
        if tipo == .camera,
           let estado = dispositivo.perfil.estadoCamara {
            if camara["on"] == nil, let privacidad = estado.privacidad {
                camara["on"] = !privacidad
            }
            if camara["motion"] == nil,
               let movimiento = estado.deteccionMovimiento {
                camara["motion"] = movimiento
            }
            if camara["record"] == nil {
                if let grabacion = estado.grabacion {
                    camara["record"] = grabacion
                } else if let control = estado.control(.grabacion),
                          let valor = control.valorBool {
                    camara["record"] = valor
                }
            }
            if let valor = estado.control(.imagenInvertida)?.valorBool {
                camara["flip"] = valor
            }
            if let valor = estado.control(.indicador)?.valorBool {
                camara["led"] = valor
            }
            if let seguimiento = estado.seguimiento {
                camara["tracking"] = seguimiento
            }
            if let bateria = estado.bateria {
                camara["battery"] = bateria
            }
            funcionesCamara = caracteristicasCamara(
                dispositivo, estado: estado)
        }
        return DeviceReading(
            light: tipo == .light && !luz.isEmpty ? luz : nil,
            ac: tipo == .ac && !aire.isEmpty ? aire : nil,
            temperature: temperatura,
            camera: tipo == .camera && !camara.isEmpty ? camara : nil,
            cameraFeatures: funcionesCamara,
            datos: datosActuales(dispositivo),
            online: dispositivo.isOnline ?? true)
    }

    /// Cambio del panel a acciones del proveedor. Solo se traduce lo que el
    /// dispositivo declara; el resto se ignora en vez de inventar comandos.
    public static func acciones(
        patch: [String: Any], dispositivo: ProviderDevice
    ) -> [DeviceAction] {
        var salida: [DeviceAction] = []
        let tipo = tipoServicio(dispositivo)
        let estadoCamara = tipo == .camera
            ? dispositivo.perfil.estadoCamara : nil
        if let encendido = booleano(patch["on"]) {
            if tipo == .camera {
                // Solo si la cuenta declara privacidad: encender
                // una Ring/SmartThings sin ese control no inventa
                // un comando que su marca rechazaría.
                if estadoCamara?.privacidadDeclarada == true {
                    salida.append(.setCameraPrivacy(!encendido))
                }
            } else if let canal = primerCanal(dispositivo) {
                salida.append(.setPower(channel: canal, isOn: encendido))
            } else if dispositivo.capabilities.contains(where: {
                if case .fan = $0 { return true }
                return false
            }) {
                salida.append(.setFanPower(isOn: encendido))
            }
        }
        if let brillo = numero(patch["brightness"]),
           let rango = rangoBrillo(dispositivo) {
            let valor = rango.lowerBound
                + max(0, min(1, brillo)) * (rango.upperBound - rango.lowerBound)
            salida.append(.setBrightness(valor))
        }
        if let kelvin = numero(patch["temp"]),
           let rango = rangoTemperaturaColor(dispositivo) {
            salida.append(.setColorTemperature(
                valorTemperaturaColor(kelvin: kelvin, rango: rango)))
        }
        if let color = patch["color"] as? String,
           dispositivo.capabilities.contains(where: {
               if case .color = $0 { return true }
               return false
           }) {
            salida.append(.setColor(color))
        }
        if let objetivo = numero(patch["target"]) {
            if let circuito = primerCircuito(dispositivo) {
                salida.append(.setCircuitTarget(
                    circuit: circuito, value: objetivo))
            } else {
                salida.append(.setThermostatTarget(objetivo))
            }
        }
        if let modo = patch["mode"] as? String {
            if let circuito = primerCircuito(dispositivo) {
                salida.append(.setCircuitMode(circuit: circuito, mode: modo))
            } else {
                salida.append(.setThermostatMode(modo))
            }
        }
        // Interruptores de cámara: solo lo declarado presente y
        // escribible. Grabación, imagen invertida y LED escriben
        // con el código que la marca declaró; sin código no hay
        // comando que inventar.
        if let movimiento = booleano(patch["motion"]),
           estadoCamara?.deteccionMovimiento != nil
            || estadoCamara?.control(.deteccionMovimiento)?
                .escribible == true {
            salida.append(.setCameraMotionDetection(movimiento))
        }
        if let noche = patch["night"] as? String,
           estadoCamara?.visionNocturna != nil
            || estadoCamara?.control(.visionNocturna) != nil {
            salida.append(.setCameraNightVision(noche != "off"))
        }
        if let grabacion = booleano(patch["record"]),
           let control = estadoCamara?.control(.grabacion),
           control.escribible {
            salida.append(.genericBool(
                code: control.codigo, value: grabacion))
        }
        if let invertida = booleano(patch["flip"]),
           let control = estadoCamara?.control(.imagenInvertida),
           control.escribible {
            salida.append(.genericBool(
                code: control.codigo, value: invertida))
        }
        if let led = booleano(patch["led"]),
           let control = estadoCamara?.control(.indicador),
           control.escribible {
            salida.append(.genericBool(
                code: control.codigo, value: led))
        }
        if let seguimiento = booleano(patch["tracking"]),
           estadoCamara?.seguimiento != nil {
            salida.append(.setCameraTracking(seguimiento))
        }
        // PTZ del panel: un paso en la dirección pedida, solo por
        // el eje que la cámara declara mover.
        if let direccion = patch["ptz"] as? String,
           let ptz = estadoCamara?.ptz {
            switch direccion {
            case "left" where ptz.canPan:
                salida.append(.ptzMove(pan: -1, tilt: 0, zoom: 0))
            case "right" where ptz.canPan:
                salida.append(.ptzMove(pan: 1, tilt: 0, zoom: 0))
            case "up" where ptz.canTilt:
                salida.append(.ptzMove(pan: 0, tilt: 1, zoom: 0))
            case "down" where ptz.canTilt:
                salida.append(.ptzMove(pan: 0, tilt: -1, zoom: 0))
            default:
                break
            }
        }
        return salida
    }

    // MARK: - Datos en su sitio

    static func ms(_ fecha: Date) -> Double {
        fecha.timeIntervalSince1970 * 1000
    }

    /// Último tramo de un código («siid:piid:contact-state» -> «contact-state»).
    static func tramo(_ codigo: String) -> String {
        codigo.split(separator: ":").last.map(String.init) ?? codigo
    }

    /// Contacto de puerta/ventana: la polaridad común vive en
    /// `ContactoPuertaVentana` (HouseProviders), la misma que usa
    /// la pantalla de familia, para que el 3D y la ficha no digan
    /// cosas distintas del mismo sensor según la marca.
    static func esCodigoContacto(_ codigo: String) -> Bool {
        ContactoPuertaVentana.esCodigo(codigo)
    }

    /// La API declara algo de ducha en el propio código (en uso, minutos,
    /// temperatura…): solo entonces hay datos de ducha que enseñar.
    static func esCodigoDucha(_ codigo: String) -> Bool {
        let texto = codigo.lowercased()
        return texto.contains("shower") || texto.contains("ducha")
    }

    static func declaraHistorico(_ dispositivo: ProviderDevice) -> Bool {
        if let estado = dispositivo.perfil.estadoCamara,
           estado.historialEventos || estado.eventosActivos {
            return true
        }
        return dispositivo.capabilities.contains {
            switch $0 {
            case .sensorHistory, .energyHistory: return true
            case .presence(let estado): return estado.hasHistory
            case .doorViewer(let estado): return estado.hasEventHistory
            default: return false
            }
        }
    }

    /// Actual + histórico en un solo contrato; el histórico no pisa el
    /// actual y los eventos recientes de presencia se suman a los del
    /// rango consultado sin duplicar la misma fecha.
    static func fusionar(
        actual: [String: Any]?, historico: [String: Any]
    ) -> [String: Any]? {
        guard !historico.isEmpty else { return actual }
        var salida = actual ?? [:]
        // Un evento activo con fecha manda sobre el actual leído
        // del listado; su hora viaja con él, no se presenta como
        // «ahora» sin fecha cuando la caché envejece.
        if let actualActivo = historico["actual"] {
            salida["actual"] = actualActivo
        }
        if let serie = historico["serie"] { salida["serie"] = serie }
        var sucesos = (salida["sucesos"] as? [[String: Any]]) ?? []
        let vistos = Set(sucesos.map {
            "\($0["at"] as? Double ?? 0)|\($0["texto"] as? String ?? "")"
        })
        for suceso in (historico["sucesos"] as? [[String: Any]]) ?? []
        where !vistos.contains(
            "\(suceso["at"] as? Double ?? 0)"
                + "|\(suceso["texto"] as? String ?? "")") {
            sucesos.append(suceso)
        }
        if !sucesos.isEmpty { salida["sucesos"] = sucesos }
        var eventos = (salida["eventos"] as? [[String: Any]]) ?? []
        let fechas = Set(eventos.compactMap { $0["at"] as? Double })
        for evento in (historico["eventos"] as? [[String: Any]]) ?? []
        where !(evento["at"] as? Double).map(fechas.contains) ?? false {
            eventos.append(evento)
        }
        if !eventos.isEmpty { salida["eventos"] = eventos }
        return salida.isEmpty ? nil : salida
    }

    /// Símbolo de la unidad de energía declarada cuando la palabra
    /// es conocida (MIoT declara «watt», «kilowatt-hour»…); otra
    /// unidad declarada va tal cual y sin declaración no hay unidad.
    static func unidadEnergiaVisible(_ unidad: String?) -> String? {
        switch unidad?.lowercased() ?? "" {
        case "": return nil
        case "watt", "watts": return "W"
        case "kilowatt-hour", "kilowatt-hours", "kwh": return "kWh"
        case "volt", "volts": return "V"
        case "ampere", "amperes", "amp", "amps": return "A"
        default: return unidad
        }
    }

    static func numeroTexto(_ valor: Double) -> String {
        let formato = NumberFormatter()
        formato.locale = Locale(identifier: "es_ES")
        formato.numberStyle = .decimal
        formato.minimumFractionDigits = 0
        formato.maximumFractionDigits = 1
        return formato.string(from: NSNumber(value: valor))
            ?? "\(valor)"
    }

    /// El actual de un dispositivo desde sus capacidades unificadas, en
    /// el contrato de datos-en-su-sitio. Nil cuando ninguna capacidad da
    /// un estado o una medida que enseñar: sin dato, ningún bloque.
    /// La fecha (`at`) solo va si la cuenta la da (presencia desde
    /// cuándo); una medida sin fecha se enseña sin hora, no con la de
    /// la lectura disfrazada de fecha del dato.
    public static func datosActuales(
        _ dispositivo: ProviderDevice
    ) -> [String: Any]? {
        // El contacto ya viene unificado en el perfil (Xiaomi,
        // Aqara, SmartThings y Tuya, cada uno con su polaridad):
        // aquí solo se pinta, sin reinterpretar códigos por marca.
        var contactoAbierta: Bool? =
            dispositivo.perfil.contactoAbierta
        var presencia: PresenceState?
        var cerradura: Bool?
        var duchaEnUso: Bool?
        var duchaMinutos: Double?
        var duchaTexto: String?
        var medidas: [String] = []
        var temperatura: (Double, String?)?
        var bateriaTexto: String?
        var camaraTexto: [String] = []
        var booleanoConocido: (texto: String, activo: Bool,
                               etiquetaActivo: String,
                               etiquetaInactivo: String)?

        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .genericBool(let codigo, let valor, let escribible)
                where !escribible:
                guard let valor else { break }
                if esCodigoContacto(codigo) {
                    break // ya está en el perfil unificado
                } else if esCodigoDucha(codigo) {
                    duchaEnUso = valor
                } else {
                    switch tramo(codigo) {
                    case "Occupancy":
                        booleanoConocido = (
                            valor ? "Hay alguien" : "Sin nadie", valor,
                            "Hay alguien", "Sin nadie")
                    case "MotionDetected":
                        booleanoConocido = (
                            valor ? "Movimiento detectado" : "Sin movimiento",
                            valor, "Movimiento", "Sin movimiento")
                    case "LeakState":
                        booleanoConocido = (
                            valor ? "Fuga detectada" : "Sin fuga", valor,
                            "Fuga", "Sin fuga")
                    case "SmokeDetected":
                        booleanoConocido = (
                            valor ? "Humo detectado" : "Sin humo", valor,
                            "Humo", "Sin humo")
                    default:
                        break
                    }
                }
            case .genericNumber(let codigo, let valor, _, let unidad, _)
                where esCodigoDucha(codigo):
                guard let valor else { break }
                let texto = codigo.lowercased()
                if texto.contains("minute") || texto.contains("minuto")
                    || texto.contains("duration")
                    || texto.contains("duracion")
                    || unidad == "min" {
                    duchaMinutos = valor
                } else if texto.contains("temp") {
                    temperatura = (valor, unidad ?? "°C")
                }
            case .genericEnum(let codigo, let valor, _, _)
                where esCodigoDucha(codigo):
                duchaTexto = valor
            case .genericText(let codigo, let valor, _)
                where esCodigoDucha(codigo):
                duchaTexto = valor
            case .presence(let estado):
                presencia = estado
            case .lock(_, let cerrada, _):
                cerradura = cerrada
            case .temperature(_, let valor, let unidad):
                if temperatura == nil, let valor {
                    temperatura = (valor, unidad)
                }
            case .humidity(_, let valor):
                if let valor {
                    medidas.append("\(numeroTexto(valor)) %")
                }
            case .sensor(let codigo, let valor, let unidad)
                where tramo(codigo) != "wifi_rssi":
                // La señal wifi es salud del dispositivo, no la
                // medida del objeto: no tapa el actual de la cámara.
                // El contacto tampoco es una medida «1 contacto»:
                // su estado va como abierta/cerrada desde el perfil.
                if let valor, !esCodigoContacto(codigo) {
                    medidas.append(
                        "\(numeroTexto(valor))\(unidad.map { " \($0)" } ?? "")")
                }
            case .energy(_, let magnitud, let valor, let unidad):
                // Enchufe completo en su sitio (Xiaomi y Aqara):
                // potencia, consumo acumulado, tensión y corriente,
                // cada una etiquetada para no mezclar magnitudes y
                // con la unidad declarada (símbolo si la palabra
                // declarada es conocida; sin unidad, sin unidad).
                guard let valor else { break }
                let sufijo = unidadEnergiaVisible(unidad)
                    .map { " \($0)" } ?? ""
                let numero = numeroTexto(valor) + sufijo
                switch magnitud {
                case .power:
                    medidas.append(numero)
                case .totalConsumption:
                    medidas.append("\(numero) acumulados")
                case .voltage:
                    medidas.append("\(numero) de tensión")
                case .current:
                    medidas.append("\(numero) de corriente")
                default:
                    medidas.append(numero)
                }
            case .battery(_, let porcentaje):
                if let porcentaje, (0...100).contains(porcentaje) {
                    bateriaTexto = "batería \(numeroTexto(porcentaje)) %"
                }
            case .genericEnum(let codigo, let valor, _, let escribible)
                where !escribible
                    && tramo(codigo) == "battery-level":
                // Batería enumerada (sensor de puerta Xiaomi):
                // la descripción declarada tal cual, no un
                // porcentaje fingido.
                if let valor, !valor.isEmpty {
                    bateriaTexto = "batería: \(valor)"
                }
            case .genericNumber(let codigo, let valor, _, let unidad,
                                let escribible)
                where !escribible && !esCodigoDucha(codigo):
                // Medida declarada de solo lectura con unidad
                // (presión del termómetro Aqara, humedad con
                // «%RH»): entra en el actual con su unidad tal
                // cual. Sin unidad declarada no se interpreta:
                // un número a secas no dice qué mide.
                if let valor, let unidad, !unidad.isEmpty {
                    medidas.append("\(numeroTexto(valor)) \(unidad)")
                }
            case .camera(let privacidad, let nocturna, let movimiento,
                         let grabacion, _):
                // Actual de cámara solo con lo declarado: lo que
                // la cuenta no dice no se enseña ni como apagado.
                if let privacidad {
                    camaraTexto.append(
                        privacidad ? "Privacidad activada" : "Cámara activa")
                }
                if let movimiento {
                    camaraTexto.append(movimiento
                        ? "Detección de movimiento activada"
                        : "Detección de movimiento desactivada")
                }
                if let grabacion {
                    camaraTexto.append(
                        grabacion ? "Grabación activada"
                            : "Grabación desactivada")
                }
                if let nocturna {
                    camaraTexto.append(nocturna
                        ? "Visión nocturna activada"
                        : "Visión nocturna desactivada")
                }
            default:
                break
            }
        }
        if let temperatura {
            medidas.insert(
                "\(numeroTexto(temperatura.0))\(temperatura.1.map { " \($0)" } ?? "")",
                at: 0)
        }

        func bloque(
            texto: String, activo: Bool?, at: Date? = nil,
            etiquetaActivo: String, etiquetaInactivo: String,
            eventos: [[String: Any]] = [],
            sucesos: [[String: Any]] = []
        ) -> [String: Any] {
            var actual: [String: Any] = ["texto": texto]
            if let activo { actual["activo"] = activo }
            if let at { actual["at"] = ms(at) }
            var salida: [String: Any] = [
                "titulo": dispositivo.name,
                "actual": actual,
                "etiquetaActivo": etiquetaActivo,
                "etiquetaInactivo": etiquetaInactivo,
            ]
            if !eventos.isEmpty { salida["eventos"] = eventos }
            if !sucesos.isEmpty { salida["sucesos"] = sucesos }
            return salida
        }

        // Cámara/mirilla en su sitio 3D: el actual narrativo solo
        // con lo declarado («En privado», «Viendo · grabando…»,
        // presencia con su fecha) y los eventos recientes con
        // fecha como sucesos puntuales. Sin nada conocido ni
        // eventos leídos no hay bloque: no se finge «en directo».
        // El histórico de hoy (historicoDeHoy) suma sus sucesos
        // por la caché de 5 minutos si la cuenta lo declara.
        if let estado = dispositivo.perfil.estadoCamara {
            let sucesos = estado.eventosRecientes.map {
                ["at": ms($0.date),
                 "texto": EstadoCamara.textoEvento($0.kind)]
            }
            if let resumen = estado.resumenActual {
                return bloque(
                    texto: resumen,
                    activo: estado.privacidad.map { !$0 }
                        ?? estado.presencia?.occupied,
                    at: estado.presencia?.since,
                    etiquetaActivo: estado.privacidadDeclarada
                        ? "Viendo" : "Activo",
                    etiquetaInactivo: estado.privacidadDeclarada
                        ? "En privado" : "Inactivo",
                    sucesos: sucesos)
            }
            if let ultimo = estado.ultimoEvento {
                return bloque(
                    texto: EstadoCamara.textoEvento(ultimo.kind),
                    activo: nil, at: ultimo.date,
                    etiquetaActivo: "Activo",
                    etiquetaInactivo: "Inactivo",
                    sucesos: sucesos)
            }
            if estado.historialEventos || estado.eventosActivos {
                // Declara historial pero aún no consta actual ni
                // evento leído: el bloque espera al histórico de
                // hoy sin enseñar un estado inventado. Sin
                // sucesos todavía, bloqueDatosEnSuSitio no pinta
                // nada si tampoco hay actual… por eso el actual
                // dice «sin dato» tal cual.
                return bloque(
                    texto: "Sin dato todavía",
                    activo: nil,
                    etiquetaActivo: "Activo",
                    etiquetaInactivo: "Inactivo",
                    sucesos: sucesos)
            }
        }

        // Puerta/ventana: intervalos apertura-cierre cuando el histórico
        // del contacto los da (historicoDeHoy); aquí, el actual.
        if let contactoAbierta {
            // Si el mismo aparato también es termómetro, su medida
            // acompaña al estado en vez de perderse por el contacto;
            // y la batería declarada, igual que en el resto.
            var estado = contactoAbierta ? "Abierta" : "Cerrada"
            if !medidas.isEmpty {
                estado += " · " + medidas.joined(separator: " · ")
            }
            if let bateriaTexto { estado += " · \(bateriaTexto)" }
            return bloque(
                texto: estado,
                activo: contactoAbierta,
                etiquetaActivo: "Abierta", etiquetaInactivo: "Cerrada")
        }
        if let presencia, let ocupado = presencia.occupied {
            return bloque(
                texto: ocupado ? "Hay alguien" : "Sin nadie",
                activo: ocupado, at: presencia.since,
                etiquetaActivo: "Hay alguien",
                etiquetaInactivo: "Sin nadie",
                eventos: presencia.recentEvents.map {
                    ["at": ms($0.date), "activo": $0.occupied]
                })
        }
        if let cerradura {
            return bloque(
                texto: cerradura ? "Cerrada con llave" : "Sin cerrar",
                activo: !cerradura,
                etiquetaActivo: "Sin cerrar",
                etiquetaInactivo: "Cerrada con llave")
        }
        // Ducha: solo si la API declara ducha (en uso, minutos o su
        // temperatura en el mismo dispositivo). Sin eso, nada: una
        // ducha del plano sin dispositivo que la mida no enseña datos.
        if duchaEnUso != nil || duchaMinutos != nil || duchaTexto != nil {
            var partes: [String] = []
            if let duchaEnUso {
                partes.append(duchaEnUso ? "En uso" : "Libre")
            }
            if let duchaMinutos {
                partes.append("\(numeroTexto(duchaMinutos)) min")
            }
            if let duchaTexto, !duchaTexto.isEmpty {
                partes.append(duchaTexto)
            }
            if let temperatura {
                partes.append(
                    "\(numeroTexto(temperatura.0))\(temperatura.1.map { " \($0)" } ?? "")")
            }
            return bloque(
                texto: partes.joined(separator: " · "),
                activo: duchaEnUso,
                etiquetaActivo: "En uso", etiquetaInactivo: "Libre")
        }
        if let booleanoConocido {
            return bloque(
                texto: booleanoConocido.texto,
                activo: booleanoConocido.activo,
                etiquetaActivo: booleanoConocido.etiquetaActivo,
                etiquetaInactivo: booleanoConocido.etiquetaInactivo)
        }
        if !camaraTexto.isEmpty, medidas.isEmpty {
            // Cámara sin medidas: el actual es lo declarado de la
            // cámara y el histórico de hoy llega como sucesos
            // (timbre/movimiento) si la cuenta lo declara.
            if let bateriaTexto { camaraTexto.append(bateriaTexto) }
            return bloque(
                texto: camaraTexto.joined(separator: " · "),
                activo: nil,
                etiquetaActivo: "Activo", etiquetaInactivo: "Inactivo")
        }
        // Enchufe/regleta en su objeto 3D: encendido por canales,
        // potencia ahora y consumo solo si constan, y cuenta atrás
        // activa solo en segundos declarados. Sin ningún dato
        // declarado no hay bloque: el objeto no finge estado. El
        // `activo` es el del primer canal, que es el que conmuta
        // el objeto del plano; el texto dice el resto de canales.
        if let enchufe = dispositivo.perfil.enchufe {
            var partes: [String] = []
            if enchufe.canales.count > 1 {
                if enchufe.canalesConDato > 0 {
                    partes.append(
                        "\(enchufe.canalesEncendidos) de "
                        + "\(enchufe.canales.count) canales encendidos")
                }
            } else if let encendido = enchufe.canales.first?.encendido {
                partes.append(encendido ? "Encendido" : "Apagado")
            }
            if let potencia = enchufe.potenciaAhora,
               let valor = potencia.valor {
                partes.append(EstadoEnchufe.numero(
                    valor, unidad: potencia.unidad))
            }
            let consumo = enchufe.medida(.todayConsumption)?.valor != nil
                ? enchufe.medida(.todayConsumption)
                : enchufe.medida(.totalConsumption)
            if let consumo, let valor = consumo.valor {
                partes.append((consumo.magnitud == .todayConsumption
                        ? "hoy " : "total ")
                    + EstadoEnchufe.numeroConsumo(
                        valor, unidad: consumo.unidad))
            }
            for cuenta in enchufe.cuentasAtras {
                if let segundos = cuenta.segundos, segundos > 0 {
                    partes.append("cuenta atrás "
                        + CuentaAtrasEnchufe.textoDuracion(
                            segundos: segundos))
                }
            }
            if !partes.isEmpty {
                return bloque(
                    texto: partes.joined(separator: " · "),
                    activo: enchufe.canales.first?.encendido,
                    etiquetaActivo: "Encendido",
                    etiquetaInactivo: "Apagado")
            }
            // Sin dato de enchufe: sigue el bloque de medidas si
            // otra capacidad declarada lo da; si no, nil abajo.
        }
        if !medidas.isEmpty {
            // Sensor/enchufe de medida: el actual es la medida; la
            // serie de hoy llega del histórico declarado, si lo hay.
            if let bateriaTexto { medidas.append(bateriaTexto) }
            return bloque(
                texto: medidas.joined(separator: " · "),
                activo: nil,
                etiquetaActivo: "Activo", etiquetaInactivo: "Inactivo")
        }
        return nil
    }

    // MARK: - Piezas

    private static func primerCanal(
        _ dispositivo: ProviderDevice
    ) -> Int?? {
        for capacidad in dispositivo.capabilities {
            if case .power(_, let canal, _) = capacidad {
                return .some(canal)
            }
        }
        return nil
    }

    private static func rangoBrillo(
        _ dispositivo: ProviderDevice
    ) -> ClosedRange<Double>? {
        for capacidad in dispositivo.capabilities {
            if case .brightness(_, let rango, _) = capacidad { return rango }
        }
        return nil
    }

    private static func rangoTemperaturaColor(
        _ dispositivo: ProviderDevice
    ) -> ClosedRange<Double>? {
        for capacidad in dispositivo.capabilities {
            if case .colorTemperature(_, let rango, _) = capacidad {
                return rango
            }
        }
        return nil
    }

    private static func primerCircuito(
        _ dispositivo: ProviderDevice
    ) -> String? {
        for capacidad in dispositivo.capabilities {
            if case .climateCircuit(let circuito) = capacidad {
                return circuito.id
            }
        }
        return nil
    }

    /// El panel habla en kelvin; el proveedor puede declarar kelvin o una
    /// escala propia (0…100, 0…1000). Se convierte según el rango declarado.
    private static func kelvin(
        valor: Double, rango: ClosedRange<Double>
    ) -> Double {
        if rango.upperBound > 1000 {
            return max(rango.lowerBound, min(rango.upperBound, valor))
        }
        let fraccion = rango.upperBound > rango.lowerBound
            ? (valor - rango.lowerBound) / (rango.upperBound - rango.lowerBound)
            : 0
        return 2200 + max(0, min(1, fraccion)) * 4300
    }

    private static func valorTemperaturaColor(
        kelvin: Double, rango: ClosedRange<Double>
    ) -> Double {
        if rango.upperBound > 1000 {
            return max(rango.lowerBound, min(rango.upperBound, kelvin))
        }
        let fraccion = max(0, min(1, (kelvin - 2200) / 4300))
        return rango.lowerBound
            + fraccion * (rango.upperBound - rango.lowerBound)
    }

    private static func booleano(_ valor: Any?) -> Bool? {
        if let booleano = valor as? Bool { return booleano }
        if let numero = valor as? NSNumber { return numero.boolValue }
        return nil
    }

    private static func numero(_ valor: Any?) -> Double? {
        if let numero = valor as? Double { return numero }
        if let numero = valor as? NSNumber { return numero.doubleValue }
        if let texto = valor as? String { return Double(texto) }
        return nil
    }
}

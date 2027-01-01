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
/// enlaza como luz (encendido, y brillo/color si los declara), un termostato
/// o circuito de clima como aire, y lo demás con solo lectura como sensor.
/// El detalle y las capacidades completas viajan en `features`, sin fingir
/// que el plano los pinta todos.
///
/// Leer no toca la red: devuelve lo último que el coordinador descubrió o
/// sondeó a su ritmo prudente por marca. Sondear aquí cada pocos segundos
/// agotaría la cuota de Aqara/SmartThings o bloquearía Ariston NET.
@MainActor
public final class ServicioProveedorDirecto: DeviceService {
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

    /// Serie y eventos de hoy desde los historiales declarados
    /// (sensorHistory/energyHistory/presencia), ya en el contrato de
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

        for capacidad in dispositivo.capabilities {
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
                await anadirSerie(
                    codigo: estado.code, unidad: nil,
                    resoluciones: estado.resolutions,
                    dispositivo: dispositivo, desde: inicioDia,
                    hasta: ahora, salida: &salida, eventos: &eventos)
            default:
                break
            }
        }
        if !eventos.isEmpty { salida["eventos"] = eventos }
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
        // Una serie 0/1 del propio contacto de puerta son aperturas y
        // cierres con fecha (1 = hay contacto = cerrada), no una medida:
        // van como intervalos. Igual la ducha declarada en uso (1 = en
        // uso). Cualquier otra serie es medida con su unidad declarada.
        let esContacto = codigo.map(Self.esCodigoContacto) ?? false
        let esDucha = codigo.map(Self.esCodigoDucha) ?? false
        let binaria = serie.samples.allSatisfy {
            $0.value == 0 || $0.value == 1
        }
        if binaria, esContacto || esDucha {
            eventos += serie.samples.map {
                ["at": Self.ms($0.date),
                 "activo": esContacto ? $0.value == 0 : $0.value == 1]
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
        servicio.capabilities = capacidades
        servicio.detail = [dispositivo.productName, dispositivo.category]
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
        ]
        if let padre = dispositivo.parentID { salida["parentId"] = padre }
        if let categoria = dispositivo.category {
            salida["category"] = categoria
        }
        if !energia.isEmpty { salida["energy"] = energia }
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
        return DeviceReading(
            light: tipo == .light && !luz.isEmpty ? luz : nil,
            ac: tipo == .ac && !aire.isEmpty ? aire : nil,
            temperature: temperatura,
            camera: tipo == .camera && !camara.isEmpty ? camara : nil,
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
        if let encendido = booleano(patch["on"]) {
            if tipo == .camera {
                salida.append(.setCameraPrivacy(!encendido))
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
        if let movimiento = booleano(patch["motion"]) {
            salida.append(.setCameraMotionDetection(movimiento))
        }
        if let noche = patch["night"] as? String {
            salida.append(.setCameraNightVision(noche != "off"))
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

    /// Contacto de puerta/ventana con polaridad conocida: hay contacto
    /// = cerrada (MIoT `contact-state` y trait Aqara `ContactSensorState`,
    /// igual que en la pantalla de familia). Otro código de contacto sin
    /// polaridad declarada no se interpreta: no se finge abierta/cerrada.
    static func esCodigoContacto(_ codigo: String) -> Bool {
        ["contact-state", "ContactSensorState"].contains(tramo(codigo))
    }

    /// La API declara algo de ducha en el propio código (en uso, minutos,
    /// temperatura…): solo entonces hay datos de ducha que enseñar.
    static func esCodigoDucha(_ codigo: String) -> Bool {
        let texto = codigo.lowercased()
        return texto.contains("shower") || texto.contains("ducha")
    }

    static func declaraHistorico(_ dispositivo: ProviderDevice) -> Bool {
        dispositivo.capabilities.contains {
            switch $0 {
            case .sensorHistory, .energyHistory: return true
            case .presence(let estado): return estado.hasHistory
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
        if let serie = historico["serie"] { salida["serie"] = serie }
        var eventos = (salida["eventos"] as? [[String: Any]]) ?? []
        let fechas = Set(eventos.compactMap { $0["at"] as? Double })
        for evento in (historico["eventos"] as? [[String: Any]]) ?? []
        where !(evento["at"] as? Double).map(fechas.contains) ?? false {
            eventos.append(evento)
        }
        if !eventos.isEmpty { salida["eventos"] = eventos }
        return salida.isEmpty ? nil : salida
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
        var contacto: Bool?
        var presencia: PresenceState?
        var cerradura: Bool?
        var duchaEnUso: Bool?
        var duchaMinutos: Double?
        var duchaTexto: String?
        var medidas: [String] = []
        var temperatura: (Double, String?)?
        var booleanoConocido: (texto: String, activo: Bool,
                               etiquetaActivo: String,
                               etiquetaInactivo: String)?

        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .genericBool(let codigo, let valor, let escribible)
                where !escribible:
                guard let valor else { break }
                if esCodigoContacto(codigo) {
                    contacto = valor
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
            case .sensor(_, let valor, let unidad):
                if let valor {
                    medidas.append(
                        "\(numeroTexto(valor))\(unidad.map { " \($0)" } ?? "")")
                }
            case .energy(_, let magnitud, let valor, let unidad)
                where magnitud == .power:
                if let valor {
                    medidas.append(
                        "\(numeroTexto(valor))\(unidad.map { " \($0)" } ?? "")")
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
            eventos: [[String: Any]] = []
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
            return salida
        }

        // Puerta/ventana: intervalos apertura-cierre cuando el histórico
        // del contacto los da (historicoDeHoy); aquí, el actual.
        if let contacto {
            return bloque(
                texto: contacto ? "Cerrada" : "Abierta",
                activo: !contacto,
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
        if !medidas.isEmpty {
            // Sensor de medida: el actual es la medida; la serie de hoy
            // llega del histórico declarado, si lo hay.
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

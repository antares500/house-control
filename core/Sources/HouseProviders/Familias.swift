import Foundation

/// Familia canónica de un dispositivo: lo que es, lo llame como lo llame
/// cada marca. Una cámara Aqara, una Tapo, una Xiaomi y una Tuya son la
/// misma familia con más o menos capacidades, y comparten la misma
/// pantalla (el supercomponente de su familia): se muestra solo lo que
/// el dispositivo declara y lo ausente simplemente no aparece, sin
/// pantallas por marca ni por modelo.
///
/// La familia se deduce de lo que la cuenta declara (categoría, modelo,
/// códigos de función) y, si eso no basta, de las capacidades ya
/// mapeadas. Nunca es una lista blanca: lo no reconocido cae en
/// `generico` con sus controles genéricos seguros.
public enum FamiliaDispositivo: String, Codable, CaseIterable, Equatable, Sendable {
    case camara
    case mirilla
    case altavoz
    case enchufe
    case regleta
    case luz
    case interruptor
    case aspirador
    case cerradura
    case persiana
    case clima
    case caldera
    case electrodomestico
    case sensor
    case television
    case ventilador
    case concentrador
    case generico

    /// Nombre visible en español.
    public var nombre: String {
        switch self {
        case .camara: return "Cámara"
        case .mirilla: return "Mirilla / timbre"
        case .altavoz: return "Altavoz"
        case .enchufe: return "Enchufe"
        case .regleta: return "Regleta"
        case .luz: return "Luz"
        case .interruptor: return "Interruptor"
        case .aspirador: return "Aspirador"
        case .cerradura: return "Cerradura"
        case .persiana: return "Persiana / cortina"
        case .clima: return "Clima"
        case .caldera: return "Caldera"
        case .electrodomestico: return "Electrodoméstico"
        case .sensor: return "Sensor"
        case .television: return "Televisión"
        case .ventilador: return "Ventilador"
        case .concentrador: return "Concentrador"
        case .generico: return "Dispositivo"
        }
    }

    /// Símbolo SF para filas y cabeceras, igual en iPhone y Mac.
    public var simbolo: String {
        switch self {
        case .camara: return "video.fill"
        case .mirilla: return "doorbell.fill"
        case .altavoz: return "hifispeaker.fill"
        case .enchufe: return "powerplug.fill"
        case .regleta: return "powerplug.portrait.fill"
        case .luz: return "lightbulb.fill"
        case .interruptor: return "switch.2"
        case .aspirador: return "fanblades.fill"
        case .cerradura: return "lock.fill"
        case .persiana: return "blinds.horizontal.closed"
        case .clima: return "air.conditioner.horizontal.fill"
        case .caldera: return "flame.fill"
        case .electrodomestico: return "washer.fill"
        case .sensor: return "sensor.fill"
        case .television: return "tv.fill"
        case .ventilador: return "fan.fill"
        case .concentrador: return "antenna.radiowaves.left.and.right"
        case .generico: return "square.grid.2x2.fill"
        }
    }
}

extension ProviderDevice {
    /// Familia canónica deducida de categoría, modelo, códigos y
    /// capacidades. El orden importa: lo específico (mirilla, caldera,
    /// regleta) gana a lo genérico (cámara, clima, enchufe).
    public var familia: FamiliaDispositivo {
        let pista = [category, productName, name]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
        let codigos = Set(capabilities.compactMap(\.code).map { $0.lowercased() })

        // Categorías cerradas de cada marca, tal como las declara la cuenta.
        // Tuya: códigos de categoría de dos letras. Aqara: deviceTypes.
        // Tapo: deviceType. SmartThings: category. Ring: family/kind.
        // Xiaomi: modelo MIoT (chuangmi.camera…, yeelink.light…).
        let categoria = (category ?? "").lowercased()
        switch categoria {
        case "cz": return .enchufe
        case "pc": return .regleta
        case "kg": return .interruptor
        case "dj", "dd", "fwd", "xdd": return .luz
        case "sp", "dghsxj", "sp_wnq", "spxj", "ipc": return .camara
        case "sd": return .aspirador
        case "cl": return .persiana
        case "ms": return .cerradura
        case "kt", "ktkzq", "infrared_ac": return .clima
        case "wsdcg", "mcs", "pir", "ywbj", "rqbj", "sj": return .sensor
        case "caldera": return .caldera
        default: break
        }

        func contiene(_ palabras: [String]) -> Bool {
            palabras.contains { pista.contains($0) }
        }
        if contiene(["doorbell", "doorbot", "mirilla", "timbre", "chime",
                     "doorviewer", "peephole"]) {
            return .mirilla
        }
        if provider == .fourHeat || contiene(["caldera", "boiler", "pellet",
                                              "stove", "estufa"]) {
            return .caldera
        }
        if contiene(["vacuum", "aspirador", "roborock", "robot"]) {
            return .aspirador
        }
        if contiene(["speaker", "altavoz", "homepod", "echo", "soundbar",
                     "barra de sonido"]) {
            return .altavoz
        }
        if contiene(["camera", "cámara", "camara", "ipc", "stickup"]) {
            return .camara
        }
        if contiene(["lock", "cerradura", "deadbolt"]) { return .cerradura }
        if contiene(["curtain", "blind", "persiana", "cortina", "shade",
                     "roller"]) {
            return .persiana
        }
        if contiene(["washer", "dryer", "dishwasher", "oven", "fridge",
                     "refrigerator", "lavadora", "secadora", "lavavajillas",
                     "horno", "frigorífico", "frigorifico", "nevera"]) {
            return .electrodomestico
        }
        if contiene(["tv", "television", "televisión", "televisiones"]) {
            return .television
        }
        if contiene(["fan", "ventilador"]) { return .ventilador }
        if contiene(["hub", "gateway", "concentrador", "bridge", "pasarela"]) {
            return .concentrador
        }
        if contiene(["plug", "enchufe", "socket", "outlet"]) {
            return parentID == nil && canalesEncendido.count > 1
                ? .regleta : .enchufe
        }
        if contiene(["switch", "interruptor", "wallswitch", "relay"]) {
            return .interruptor
        }
        if contiene(["light", "bulb", "lamp", "luz", "bombilla", "lámpara",
                     "lampara", "yeelink", "strip"]) {
            return .luz
        }
        if contiene(["thermostat", "termostato", "airconditioner",
                     "aire acondicionado", "heatpump", "aerotermia"]) {
            return .clima
        }
        if contiene(["sensor", "detector", "contact", "magnet", "motion", "presence",
                     "humidity", "temperature"]) {
            return .sensor
        }

        // Sin pista de nombre: mandan las capacidades declaradas.
        for capacidad in capabilities {
            switch capacidad {
            case .doorViewer: return .mirilla
            case .camera, .cameraControl: return .camara
            case .lock: return .cerradura
            case .cover: return .persiana
            case .appliance: return .electrodomestico
            case .vacuum: return .aspirador
            case .climateCircuit: return .clima
            case .thermostat: return .clima
            case .fan: return .ventilador
            case .brightness, .color, .colorTemperature: return .luz
            default: break
            }
        }
        if codigos.contains("volume") || codigos.contains("ring_volume")
            || codigos.contains("mute") {
            return .altavoz
        }
        if !canalesEncendido.isEmpty {
            // Encendido con energía medida: enchufe; varios canales sin
            // padre: regleta; encendido a secas: interruptor.
            let mideEnergia = capabilities.contains {
                if case .energy = $0 { return true }
                return false
            }
            if mideEnergia {
                return canalesEncendido.count > 1 && parentID == nil
                    ? .regleta : .enchufe
            }
            return .interruptor
        }
        let esSensor = capabilities.contains {
            switch $0 {
            case .temperature, .humidity, .presence, .sensor,
                 .sensorHistory, .battery:
                return true
            case .genericBool(let codigo, _, _):
                // Sensor de puerta Xiaomi: código `siid:piid:contact-state`
                // sin batería porcentual que lo delate como sensor.
                return codigo.hasSuffix(":contact-state")
            default:
                return false
            }
        }
        return esSensor ? .sensor : .generico
    }

    /// Canales de encendido declarados (uno por salida).
    public var canalesEncendido: [(canal: Int?, encendido: Bool?)] {
        capabilities.compactMap {
            if case .power(_, let canal, let encendido) = $0 {
                return (canal, encendido)
            }
            return nil
        }
    }

    /// Perfil unificado para el supercomponente de su familia.
    public var perfil: PerfilDispositivo {
        PerfilDispositivo(dispositivo: self)
    }
}

/// Perfil unificado de un dispositivo: las capacidades presentes ya
/// agrupadas por lo que la pantalla de familia sabe pintar. Cada campo
/// es opcional porque cada marca declara más o menos: la interfaz
/// muestra solo los presentes, igual sea Aqara, Tapo, Xiaomi o Tuya.
public struct PerfilDispositivo: Equatable, Sendable {
    public let familia: FamiliaDispositivo
    public let canales: [(canal: Int?, encendido: Bool?)]
    public let brillo: (rango: ClosedRange<Double>, valor: Double?)?
    public let temperaturaColor: (rango: ClosedRange<Double>, valor: Double?)?
    public let color: String?
    /// Hay capacidad de color aunque la marca no dé el valor actual
    /// (Tapo declara tono/saturación y a veces solo uno): elegir
    /// color se ofrece por presencia, no por tener valor que enseñar.
    public let admiteColor: Bool
    public let energia: [(magnitud: EnergyKind, valor: Double?, unidad: String?)]
    public let temperatura: (valor: Double?, unidad: String?)?
    public let humedad: Double?
    /// La marca declara humedad aunque ahora no dé valor: en
    /// pantalla es «sin dato», no ausencia de la magnitud.
    public let humedadDeclarada: Bool
    public let bateria: Double?
    public let bateriaDeclarada: Bool
    /// Historiales consultables que la marca declara (energía o
    /// sensor), con su código y unidad. Ofrecerlos no promete
    /// datos: si la cuenta no guarda serie, se dice «sin dato».
    public let historiales: [(codigo: String, unidad: String?)]
    public let camara: (privacidad: Bool?, visionNocturna: Bool?,
                        movimiento: Bool?, grabacion: Bool?, ptz: Bool)?
    public let controlCamara: CameraControlState?
    public let mirilla: DoorViewerState?
    public let termostato: (actual: Double?, consigna: Double?,
                            rango: ClosedRange<Double>?, modo: String?,
                            modos: [String])?
    public let circuitos: [ClimateCircuitState]
    /// Caldera como tipo completo (combustión, potencia, alarma,
    /// circuitos de agua y medidas técnicas), derivada de las
    /// capacidades presentes solo si la familia es caldera. Nil en
    /// cualquier otra familia y también si la caldera no declara
    /// ninguna capacidad que enseñar.
    public let caldera: EstadoCaldera?
    /// Capacidades declaradas que aún no se saben interpretar: se
    /// conservan y se avisan en pantalla, no se descartan en silencio.
    public let capacidadesExtra: [CapacidadExtra]
    public let cerradura: (cerrada: Bool?, escribible: Bool)?
    public let persiana: (posicion: Double?, rango: ClosedRange<Double>,
                          escribible: Bool)?
    public let ventilador: (encendido: Bool?, velocidad: Double?,
                            rango: ClosedRange<Double>?)?
    public let electrodomestico: ApplianceState?
    public let aspirador: VacuumState?
    public let alarma: AlarmState?
    public let reproductor: MediaPlayerState?
    public let sirena: SirenState?
    public let presencia: PresenceState?
    /// Volumen de altavoz/timbre si la cuenta lo declara (genérico
    /// escribible con código de volumen), con su rango si lo da.
    public let volumen: (codigo: String, valor: Double?,
                         rango: ClosedRange<Double>?, escribible: Bool)?
    /// Resto de controles genéricos seguros declarados por la marca.
    public let genericos: [Capability]
    /// Sensores de solo lectura con nombre, valor y unidad.
    public let sensores: [(codigo: String, valor: Double?, unidad: String?)]

    public init(dispositivo: ProviderDevice) {
        let familiaDispositivo = dispositivo.familia
        familia = familiaDispositivo
        canales = dispositivo.canalesEncendido
        var brillo: (ClosedRange<Double>, Double?)?
        var temperaturaColor: (ClosedRange<Double>, Double?)?
        var color: String?
        var admiteColor = false
        var energia: [(EnergyKind, Double?, String?)] = []
        var temperatura: (Double?, String?)?
        var humedad: Double?
        var humedadDeclarada = false
        var bateria: Double?
        var bateriaDeclarada = false
        self.historiales = historiales
        self.camara = camara
        self.controlCamara = controlCamara
        self.mirilla = mirilla
        self.termostato = termostato
        self.circuitos = circuitos
        self.cerradura = cerradura
        self.persiana = persiana
        self.ventilador = ventilador
        self.electrodomestico = electrodomestico
        self.aspirador = aspirador
        self.alarma = alarma
        self.reproductor = reproductor
        self.sirena = sirena
        self.presencia = presencia
        self.volumen = volumen
        self.genericos = genericos
        self.sensores = sensores
        self.capacidadesExtra = capacidadesExtra
        if familiaDispositivo == .caldera {
            var estado = EstadoCaldera()
            estado.encendida =
                dispositivo.canalesEncendido.first?.encendido
            estado.estado = estadoCalderaTexto
            if let termostato {
                estado.temperaturaActual = termostato.0
                estado.consigna = termostato.1
                estado.rangoConsigna = termostato.2
                estado.modo = termostato.3
                estado.modos = termostato.4
                if estado.temperaturaActual != nil {
                    estado.unidadTemperatura = "°C"
                }
            }
            if estado.temperaturaActual == nil, let temperatura {
                estado.temperaturaActual = temperatura.0
                estado.unidadTemperatura = temperatura.1
            }
            estado.potenciaCodigo = potenciaCodigo
            estado.potenciaValor = potenciaValor
            estado.potenciaTexto = potenciaTexto
            estado.potenciaRango = potenciaRango
            estado.potenciaValores = potenciaValores
            estado.potenciaEscribible = potenciaEscribible
            estado.alarma = alarmaCaldera
            estado.alarmaTexto = alarmaTextoCaldera
            estado.circuitos = circuitos
            // Sin filemap confirmado (4HEAT lo declara en `raw`): la
            // sección Caldera avisa de la solo lectura en vez de
            // enseñar valores crudos como si se pudieran manejar.
            estado.sinMapaConfirmado =
                dispositivo.raw["conFilemap"]?.boolValue == false
            estado.medidasTecnicas = sensores.map {
                MedidaTecnicaCaldera(codigo: $0.0, valor: $0.1,
                                     unidad: $0.2)
            }
            self.caldera = estado.tieneContenido ? estado : nil
        } else {
            self.caldera = nil
        }
    }

    public static func == (a: PerfilDispositivo, b: PerfilDispositivo) -> Bool {
        a.familia == b.familia
            && a.canales.count == b.canales.count
            && a.genericos == b.genericos
            && a.circuitos == b.circuitos
            && a.caldera == b.caldera
            && a.capacidadesExtra == b.capacidadesExtra
    }
}

/// Intervalo de puerta/ventana abierta para pintarlo en su sitio
/// del modelo 3D (al acercarse a la puerta) como una sola línea
/// con inicio y fin: apertura y cierre emparejados, no dos eventos
/// sueltos. Solo se construye desde muestras reales con fecha que
/// dé la API de la marca (1 = con contacto/cerrado, 0 = abierto);
/// sin fechas de eventos no hay intervalos y no se inventa
/// ninguno. Un extremo `nil` significa que la serie consultada no
/// lo trae (ya estaba abierta al empezar el rango, o sigue abierta
/// al terminar), nunca una hora supuesta.
public struct IntervaloApertura: Equatable, Sendable {
    public var apertura: Date?
    public var cierre: Date?
    public init(apertura: Date?, cierre: Date?) {
        self.apertura = apertura
        self.cierre = cierre
    }

    /// Empareja aperturas y cierres de una serie de contacto.
    /// Muestras repetidas en el mismo estado no abren intervalos
    /// nuevos; valores que no sean 0/1 se ignoran porque no se
    /// sabe qué significan.
    public static func intervalos(
        desde muestras: [HistorySample]
    ) -> [IntervaloApertura] {
        var intervalos: [IntervaloApertura] = []
        var aperturaPendiente: Date?
        var hayAperturaPendiente = false
        var estadoAnterior: Double?
        for muestra in muestras.sorted(by: { $0.date < $1.date }) {
            guard muestra.value == 0 || muestra.value == 1 else {
                continue
            }
            defer { estadoAnterior = muestra.value }
            if muestra.value == 0 {
                if estadoAnterior == 1 {
                    aperturaPendiente = muestra.date
                    hayAperturaPendiente = true
                } else if estadoAnterior == nil {
                    // La serie empieza ya abierta: no consta
                    // cuándo abrió, apertura sin dato.
                    aperturaPendiente = nil
                    hayAperturaPendiente = true
                }
            } else if estadoAnterior == 0 {
                intervalos.append(IntervaloApertura(
                    apertura: aperturaPendiente, cierre: muestra.date))
                aperturaPendiente = nil
                hayAperturaPendiente = false
            } else if estadoAnterior == nil {
                // La serie empieza cerrada: no consta apertura
                // anterior en el rango, no se finge intervalo.
                continue
            }
        }
        if hayAperturaPendiente {
            intervalos.append(IntervaloApertura(
                apertura: aperturaPendiente, cierre: nil))
        }
        return intervalos
    }

    /// Intervalos que tocan un día concreto, para el gráfico del
    /// día junto a la puerta. Un intervalo sin cierre llega hasta
    /// el fin del rango consultado, no hasta una hora inventada:
    /// quien pinta decide el borde con el rango que pidió.
    public static func intervalos(
        desde muestras: [HistorySample], enDia dia: Date,
        calendario: Calendar = .current
    ) -> [IntervaloApertura] {
        let inicio = calendario.startOfDay(for: dia)
        guard let fin = calendario.date(
            byAdding: .day, value: 1, to: inicio) else { return [] }
        return intervalos(desde: muestras).filter { intervalo in
            let desde = intervalo.apertura ?? inicio
            let hasta = intervalo.cierre ?? fin
            return desde < fin && hasta > inicio
        }
    }
}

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

/// Qué sensor es, sin importar la marca: termómetro (temperatura
/// y/o humedad declaradas), contacto de puerta/ventana, o ambos en
/// el mismo aparato. Se deduce solo de las capacidades declaradas;
/// un sensor de otra magnitud (humo, fuga, presencia…) no entra
/// aquí y sigue como «Sensor» genérico, sin identidad inventada.
public enum SubtipoSensor: String, Codable, Equatable, Sendable {
    case termometro
    case contacto
    case termometroYContacto

    public var nombre: String {
        switch self {
        case .termometro: return "Termómetro"
        case .contacto: return "Sensor de puerta / ventana"
        case .termometroYContacto:
            return "Termómetro y sensor de puerta / ventana"
        }
    }

    public var simbolo: String {
        switch self {
        case .termometro, .termometroYContacto:
            return "thermometer.medium"
        case .contacto:
            return "sensor.fill"
        }
    }
}

/// Contacto de puerta/ventana en el vocabulario común, sea de la
/// marca que sea. La polaridad solo se interpreta en códigos cuyo
/// significado consta en su mapeador; otro código de contacto sin
/// polaridad declarada devuelve nil y no se finge abierta/cerrada:
///
/// - MIoT `contact-state` (servicio `magnet-sensor`) y trait Aqara
///   `ContactSensorState`: verdadero = hay contacto = cerrada.
/// - SmartThings `contactSensor.contact`: el mapeador ya convierte
///   «open» en verdadero, así que verdadero = abierta.
/// - Tuya `doorcontact_state`/`door_state`/`contact_state`: su
///   mapeador convierte «open»/verdadero en 1, así que 1 = abierta.
/// - Tapo `tapo:open` (hijo de hub, campo nativo `open`):
///   verdadero = abierta, como declara el propio nombre.
public enum ContactoPuertaVentana {
    private static func tramo(_ codigo: String) -> String {
        codigo.split(separator: ":").last.map(String.init) ?? codigo
    }

    /// El código es un contacto con polaridad conocida.
    public static func esCodigo(_ codigo: String) -> Bool {
        abierta(codigo: codigo, valor: true) != nil
    }

    /// Abierta según el booleano declarado; nil si el código no es
    /// un contacto de polaridad conocida.
    public static func abierta(codigo: String, valor: Bool) -> Bool? {
        if codigo == "tapo:open" { return valor }
        if codigo.contains(":contactSensor:contact") { return valor }
        switch tramo(codigo) {
        case "contact-state", "ContactSensorState":
            return !valor
        case "doorcontact_state", "door_state", "contact_state":
            return valor
        default:
            return nil
        }
    }

    /// Abierta según la muestra numérica de una serie histórica.
    /// Solo 0 y 1 son estados; cualquier otro número no se
    /// interpreta como apertura ni cierre.
    public static func abierta(
        codigo: String, valorNumerico: Double
    ) -> Bool? {
        guard valorNumerico == 0 || valorNumerico == 1 else {
            return nil
        }
        return abierta(codigo: codigo, valor: valorNumerico == 1)
    }
}

/// Intervalo apertura–cierre de un contacto de puerta/ventana,
/// emparejado desde muestras ya normalizadas a la forma común:
/// 0 = abierta, 1 = cerrada (la polaridad de cada marca la
/// resuelve `ContactoPuertaVentana` antes de llegar aquí).
/// Si la primera muestra ya viene abierta, la apertura es nil:
/// venía abierta de antes y no se finge una hora de apertura.
/// Sin muestra de cierre, el cierre es nil: sigue abierta o no
/// consta, y no se finge el cierre.
public struct IntervaloApertura: Equatable, Sendable {
    public let apertura: Date?
    public let cierre: Date?

    public init(apertura: Date?, cierre: Date?) {
        self.apertura = apertura
        self.cierre = cierre
    }

    /// Empareja las muestras en intervalos. Solo 0 y 1 son
    /// estados; cualquier otro valor se descarta sin cambiar el
    /// estado. Muestras repetidas en el mismo estado no abren
    /// ni cierran nada nuevo.
    public static func intervalos(
        desde muestras: [HistorySample]
    ) -> [IntervaloApertura] {
        var resultado: [IntervaloApertura] = []
        var apertura: Date?
        var abierta = false
        var primera = true
        for muestra in muestras.sorted(by: { $0.date < $1.date }) {
            guard muestra.value == 0 || muestra.value == 1 else {
                continue
            }
            let esAbierta = muestra.value == 0
            if primera {
                primera = false
                if esAbierta {
                    // Ya venía abierta: apertura sin dato.
                    abierta = true
                    apertura = nil
                }
                continue
            }
            if esAbierta, !abierta {
                abierta = true
                apertura = muestra.date
            } else if !esAbierta, abierta {
                abierta = false
                resultado.append(IntervaloApertura(
                    apertura: apertura, cierre: muestra.date))
                apertura = nil
            }
        }
        if abierta {
            resultado.append(IntervaloApertura(
                apertura: apertura, cierre: nil))
        }
        return resultado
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
        // Toda planta Ariston NET es clima/agua caliente (caldera,
        // aerotermia, híbrida o termo), la llame como la llame el
        // usuario: la familia caldera es la especificación 4HEAT
        // y en ella la consigna de ACS sin rango declarado dejaría
        // de poder ajustarse; sin esto, además, una planta GALEVO
        // sin ACS caería a «interruptor» por su encendido y un
        // termo sin estado leído también, que es familia falsa.
        if provider == .aristonNet {
            return .clima
        }
        if contiene(["doorbell", "doorbot", "mirilla", "timbre", "chime",
                     "doorviewer", "peephole"]) {
            return .mirilla
        }
        if provider == .fourHeat {
            return .caldera
        }
        if contiene(["caldera", "boiler", "pellet",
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
                     "roller", "shutter", "estores", "toldo"]) {
            return .persiana
        }
        if contiene(["washer", "dryer", "dishwasher", "oven", "fridge",
                     "refrigerator", "lavadora", "secadora", "lavavajillas",
                     "horno", "frigorífico", "frigorifico", "nevera"]) {
            return .electrodomestico
        }
        if contiene(["tv", "television", "televisión", "televisiones",
                     "smarttv", "androidtv"]) {
            return .television
        }
        // Clima antes que ventilador: un aire acondicionado con
        // «fan» en el modelo es clima, no un ventilador suelto.
        if contiene(["thermostat", "termostato", "aircondition",
                     "aire acondicionado", "heatpump", "aerotermia",
                     "aircon"]) {
            return .clima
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
            case .mediaPlayer(let estado):
                // Reproductor tipado sin pista de nombre: con canal
                // o fuente es televisión; solo volumen/reproducción
                // es altavoz. No se afirma TV sin papel de TV.
                return estado.canal != nil || estado.codigoCanal != nil
                    || estado.codigoFuente != nil
                    ? .television : .altavoz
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
                // Contacto de puerta/ventana de cualquier marca
                // (Xiaomi, Aqara, SmartThings) sin batería ni
                // nombre que lo delate como sensor.
                return ContactoPuertaVentana.esCodigo(codigo)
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
    /// Magnitudes de energía con histórico declarado y unidad
    /// declarada, para consultar por periodo. Sin unidad no entra:
    /// una serie sin unidad no se ofrece como consumo ni potencia.
    public let historialEnergia: [(codigo: String, magnitud: EnergyKind,
                                   unidad: String)]
    public let temperatura: (valor: Double?, unidad: String?)?
    public let humedad: Double?
    /// Hay capacidad de humedad declarada aunque aún no haya valor:
    /// la vista enseña «sin dato» en vez de ocultar la medida.
    public let humedadDeclarada: Bool
    public let bateria: Double?
    /// Hay capacidad de batería declarada aunque aún no haya valor.
    public let bateriaDeclarada: Bool
    /// Historiales consultables que la marca declara (energía o
    /// sensor), con su código y unidad. Ofrecerlos no promete
    /// datos: si la cuenta no guarda serie, se dice «sin dato».
    public let historiales: [(codigo: String, unidad: String?)]
    /// Versión de firmware si la cuenta la declara en el listado
    /// (`firmwareVersion` en `raw`, p. ej. Aqara); sin declaración,
    /// nil y no se enseña fila. Solo lectura: actualizar el
    /// firmware no consta vía y no se promete.
    public let firmware: String?
    public let camara: (privacidad: Bool?, visionNocturna: Bool?,
                        movimiento: Bool?, grabacion: Bool?, ptz: Bool)?
    /// La cuenta declara control de privacidad de cámara aunque su
    /// valor aún no conste: la vista enseña «sin dato» en vez de
    /// ocultar la fila. Sin declaración no se promete el control.
    public let privacidadCamaraDeclarada: Bool
    public let controlCamara: CameraControlState?
    public let mirilla: DoorViewerState?
    /// Cámara/mirilla como tipo completo (privacidad, nocturna,
    /// movimiento, grabación, PTZ con rangos, seguimiento,
    /// intercomunicación, detecciones, instantánea e historial
    /// declarados, eventos recientes con fecha, presencia, batería
    /// y controles agrupados por papel con su rango o valores),
    /// derivada de las capacidades presentes solo si la familia es
    /// cámara o mirilla. Nil en cualquier otra familia y también
    /// si la cámara no declara ninguna capacidad que enseñar.
    public let estadoCamara: EstadoCamara?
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
    /// Enchufe/regleta como tipo completo (canales, potencia ahora,
    /// consumos, histórico declarado y cuenta atrás por canal),
    /// derivado de las capacidades presentes solo si la familia es
    /// enchufe o regleta. Nil en cualquier otra familia; en la suya
    /// existe aunque solo conste el tipo, para que las filas fijas
    /// salgan con valor o «sin dato», nunca omitidas en silencio.
    public let enchufe: EstadoEnchufe?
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
    /// Televisión/altavoz como tipo completo: el reproductor
    /// tipado si la marca lo declara, o derivado de los papeles
    /// genéricos conocidos (volumen, silencio, fuente, canal,
    /// reproducción) solo en esas familias, para que una TV o un
    /// altavoz de cualquier marca comparta la misma sección y no
    /// deje el silencio crudo en «Más controles». En otra familia
    /// (timbre con volumen) el volumen sigue en `volumen`.
    public let reproductor: MediaPlayerState?
    /// Clima sin termostato tipado: modo de aire y velocidad de
    /// ventilador agrupados desde sus genéricos declarados, solo
    /// en familia clima. Nil si la cuenta no declara esos papeles.
    public let clima: EstadoClima?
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
    /// Identidad del sensor (termómetro, contacto o ambos) si la
    /// familia es sensor y las capacidades lo dicen; nil en el
    /// resto de familias y en sensores de otra magnitud.
    public let subtipoSensor: SubtipoSensor?
    /// Hay contacto de puerta/ventana declarado (aunque su estado
    /// aún no conste): la vista enseña «sin dato», no lo oculta.
    public let contactoDeclarado: Bool
    /// Abierta o cerrada según el contacto declarado; nil sin
    /// estado que conste. Nunca sale de un código sin polaridad.
    public let contactoAbierta: Bool?
    /// Contactos de puerta/ventana declarados además del principal
    /// (segundo endpoint Aqara, segundo componente SmartThings…):
    /// quedan visibles con su código y su estado, no se pierden
    /// por no ser el primero. El principal es el primero con
    /// estado que conste; si el primero no trae estado y otro sí,
    /// manda el que lo trae y el primero queda aquí «sin dato».
    public let contactosExtra: [(codigo: String, abierta: Bool?)]
    /// Fecha de la última lectura si el proveedor la declara en
    /// `raw` (`ultimaLectura` en ISO 8601 o `ultima_lectura` en
    /// epoch en segundos, las dos claves que ya usan las vistas);
    /// nil si no consta, y entonces ninguna pantalla enseña una
    /// hora de lectura inventada junto al termómetro o la puerta.
    public let fechaLectura: Date?

    public init(dispositivo: ProviderDevice) {
        let familiaDispositivo = dispositivo.familia
        familia = familiaDispositivo
        canales = dispositivo.canalesEncendido
        var brillo: (ClosedRange<Double>, Double?)?
        var temperaturaColor: (ClosedRange<Double>, Double?)?
        var color: String?
        var admiteColor = false
        var energia: [(EnergyKind, Double?, String?)] = []
        var medidasEnchufe: [MedidaEnchufe] = []
        var cuentasAtras: [CuentaAtrasEnchufe] = []
        var energiaPorCodigo: [String: (EnergyKind, String?)] = [:]
        var historialEnergiaDeclarado: [(codigo: String,
                                          magnitudes: [EnergyKind])] = []
        var temperatura: (Double?, String?)?
        var temperaturaCodigo: String?
        var humedad: Double?
        var humedadDeclarada = false
        var humedadCodigo: String?
        var bateria: Double?
        var bateriaDeclarada = false
        var bateriaCodigo: String?
        var camara: (Bool?, Bool?, Bool?, Bool?, Bool)?
        var controlCamara: CameraControlState?
        var mirilla: DoorViewerState?
        var termostato: (Double?, Double?, ClosedRange<Double>?, String?, [String])?
        var circuitos: [ClimateCircuitState] = []
        var cerradura: (Bool?, Bool)?
        var persiana: (Double?, ClosedRange<Double>, Bool)?
        var persianaCodigo: String?
        var ventilador: (Bool?, Double?, ClosedRange<Double>?)?
        var electrodomestico: ApplianceState?
        var aspirador: VacuumState?
        var alarma: AlarmState?
        var reproductor: MediaPlayerState?
        var sirena: SirenState?
        var presencia: PresenceState?
        var volumen: (String, Double?, ClosedRange<Double>?, Bool)?
        var genericos: [Capability] = []
        var historiales: [(String, String?)] = []
        var sensores: [(String, Double?, String?)] = []
        var contactos: [(String, Bool?)] = []
        var capacidadesExtra: [CapacidadExtra] = []
        // Controles de cámara que llegan como genéricos con su
        // código declarado (grabación, patrulla, sensibilidades,
        // imagen invertida…): se agrupan por papel en la
        // especificación de cámara en vez de quedar crudos en
        // «Más controles». Solo en familia cámara/mirilla y con
        // código exacto conocido; el resto sigue genérico.
        var controlesCamara: [ControlCamara] = []
        func esFamiliaCamara() -> Bool {
            familiaDispositivo == .camara
                || familiaDispositivo == .mirilla
        }
        // Papeles de caldera que llegan como genéricos con su código
        // declarado (en 4HEAT, los papeles del filemap: `powerLevel` y
        // `alarm`): se agrupan en la especificación de caldera en vez
        // de quedar como controles crudos en «Más controles». Solo con
        // código exacto conocido; cualquier otro registro sigue
        // genérico o extra, sin nombre inventado.
        var potenciaCodigo: String?
        var potenciaValor: Double?
        var potenciaTexto: String?
        var potenciaRango: ClosedRange<Double>?
        var potenciaValores: [String] = []
        var potenciaEscribible = false
        var alarmaCaldera: Bool?
        var alarmaTextoCaldera: String?
        var estadoCalderaTexto: String?
        func esCodigoPotencia(_ codigo: String) -> Bool {
            ["powerlevel", "power_level", "nivelpotencia",
             "nivel_potencia", "potencia"].contains(codigo.lowercased())
        }
        func esCodigoAlarma(_ codigo: String) -> Bool {
            ["alarm", "alarma", "bloqueo", "block"]
                .contains(codigo.lowercased())
        }
        func esCodigoEstado(_ codigo: String) -> Bool {
            ["state", "estado", "status", "operatingstate",
             "operating_state"].contains(codigo.lowercased())
        }

        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .power:
                break
            case .brightness(_, let rango, let valor):
                brillo = (rango, valor)
            case .colorTemperature(_, let rango, let valor):
                temperaturaColor = (rango, valor)
            case .color(_, let valor):
                color = valor
                admiteColor = true
            case .energy(let codigo, let magnitud, let valor, let unidad):
                energia.append((magnitud, valor, unidad))
                medidasEnchufe.append(MedidaEnchufe(
                    codigo: codigo, magnitud: magnitud,
                    valor: valor, unidad: unidad))
                // Código → magnitud/unidad para casar el histórico
                // declarado con su magnitud: sin esto
                // `historialEnergia` quedaba siempre vacío y ninguna
                // pantalla ofrecía la serie (SmartThings, Tuya…).
                // Si un mismo código trajera dos magnitudes, la
                // primera manda en este mapa y la segunda no la
                // pisa; el informe `powerConsumptionReport` de
                // SmartThings ya distingue potencia y acumulado
                // con códigos propios, así que ambas tienen serie.
                if energiaPorCodigo[codigo] == nil {
                    energiaPorCodigo[codigo] = (magnitud, unidad)
                }
            case .temperature(let codigo, let valor, let unidad):
                // La primera temperatura con valor es la principal;
                // las demás (segundo endpoint, humo, retorno, ACS…)
                // no la pisan en silencio: quedan como medida
                // técnica con su código, que es lo único que consta
                // de ellas. Una declarada sin valor tampoco tapa
                // una válida posterior: si la primera no trae valor
                // y otra sí, manda la que lo trae y la primera
                // queda visible «sin dato», igual que humedad y
                // batería duplicadas.
                if temperatura == nil {
                    temperatura = (valor, unidad)
                    temperaturaCodigo = codigo
                } else if temperatura?.0 == nil, let valor {
                    if let temperaturaCodigo {
                        sensores.append((temperaturaCodigo, nil,
                                         temperatura?.1))
                    }
                    temperatura = (valor, unidad)
                    temperaturaCodigo = codigo
                } else {
                    sensores.append((codigo, valor, unidad))
                }
            case .humidity(let codigo, let valor):
                // Como la temperatura: la primera humedad con valor
                // es la principal y las demás no la pisan en
                // silencio (un alias o un segundo endpoint de Aqara
                // declarando `CurrentHumidity` y `Humidity`, p. ej.):
                // quedan como medida con su código. Una declarada
                // sin valor tampoco borra una válida anterior, y si
                // la primera no trae valor y otra sí, manda la que
                // lo trae y la primera queda visible «sin dato».
                if !humedadDeclarada {
                    humedad = valor
                    humedadCodigo = codigo
                } else if humedad == nil, let valor {
                    if let humedadCodigo {
                        sensores.append((humedadCodigo, nil, "%"))
                    }
                    humedad = valor
                    humedadCodigo = codigo
                } else {
                    sensores.append((codigo, valor, "%"))
                }
                humedadDeclarada = true
            case .battery(let codigo, let porcentaje):
                // Igual que la humedad: `BatteryPercentage`,
                // `RemainingBattery` y `BatteryLevel` pueden venir
                // a la vez y la última sin valor no debe dejar la
                // batería en «sin dato» habiendo una válida.
                if !bateriaDeclarada {
                    bateria = porcentaje
                    bateriaCodigo = codigo
                } else if bateria == nil, let porcentaje {
                    if let bateriaCodigo {
                        sensores.append((bateriaCodigo, nil, "%"))
                    }
                    bateria = porcentaje
                    bateriaCodigo = codigo
                } else {
                    sensores.append((codigo, porcentaje, "%"))
                }
                bateriaDeclarada = true
            case .camera(let privacidad, let nocturna, let movimiento,
                         let grabacion, let ptz):
                camara = (privacidad, nocturna, movimiento, grabacion, ptz)
            case .cameraControl(let estado):
                controlCamara = estado
            case .doorViewer(let estado):
                mirilla = estado
            case .thermostat(let actual, let consigna, let rango,
                             let modo, let modos):
                // La primera consigna declarada manda; otra
                // posterior no la sustituye sin decirlo ni se
                // descarta: queda como circuito adicional en solo
                // lectura (en una hydro 4HEAT pueden convivir la
                // consigna de ambiente y la de agua/ACS, y perder
                // la segunda era perder un dato declarado). Solo
                // lectura porque escribirla exigiría saber a qué
                // circuito de la marca corresponde, y eso no consta
                // en la capacidad; el identificador es interno y
                // nunca se envía.
                if termostato == nil {
                    termostato = (actual, consigna, rango, modo, modos)
                } else {
                    var numero = circuitos.count + 1
                    while circuitos.contains(where: {
                        $0.id == "consigna-extra-\(numero)"
                    }) { numero += 1 }
                    circuitos.append(ClimateCircuitState(
                        id: "consigna-extra-\(numero)",
                        name: "Otra consigna declarada",
                        currentTemperature: actual,
                        targetTemperature: consigna,
                        targetRange: rango,
                        mode: modo,
                        availableModes: modos,
                        writable: false))
                }
            case .climateCircuit(let estado):
                circuitos.append(estado)
            case .lock(_, let cerrada, let escribible):
                cerradura = (cerrada, escribible)
            case .cover(let codigo, let posicion, let rango,
                        let escribible):
                // Dos capacidades de persiana (Aqara declara
                // objetivo y actual como traits separados): manda
                // la de objetivo, que es la escribible; la actual
                // no la pisa por llegar después.
                let esObjetivo = codigo.lowercased()
                    .contains("target")
                if persiana == nil
                    || (esObjetivo
                        && !(persianaCodigo?.lowercased()
                            .contains("target") ?? false)) {
                    persiana = (posicion, rango, escribible)
                    persianaCodigo = codigo
                }
            case .fan(let encendido, let velocidad, let rango):
                ventilador = (encendido, velocidad, rango)
            case .appliance(let estado):
                // Fragmentos en capacidades separadas (Xiaomi):
                // se fusionan, no se pisan.
                electrodomestico = electrodomestico?
                    .fusionado(con: estado) ?? estado
            case .vacuum(let estado):
                aspirador = estado
            case .alarm(let estado):
                alarma = estado
            case .mediaPlayer(let estado):
                reproductor = reproductor?
                    .fusionado(con: estado) ?? estado
            case .siren(let estado):
                sirena = estado
            case .presence(let estado):
                presencia = estado
            case .sensor(let codigo, let valor, let unidad):
                // Contacto de puerta/ventana (Tuya lo mapea como
                // sensor 0/1): va a su sitio en el supercomponente,
                // no como medida «1 contacto» entre los sensores.
                if familiaDispositivo == .sensor,
                   ContactoPuertaVentana.esCodigo(codigo) {
                    // Todos los contactos declarados se conservan:
                    // el principal y los extra se reparten al final,
                    // sin que el segundo desaparezca.
                    contactos.append((codigo, valor.flatMap {
                        ContactoPuertaVentana.abierta(
                            codigo: codigo, valorNumerico: $0)
                    }))
                } else {
                    sensores.append((codigo, valor, unidad))
                }
            case .genericNumber(let codigo, let valor, let rango,
                                let unidad, let escribible)
                where (familiaDispositivo == .enchufe
                    || familiaDispositivo == .regleta)
                    && CuentaAtrasEnchufe.canal(deCodigo: codigo) != nil:
                // Cuenta atrás del canal: la agrupa la especificación
                // de enchufe con su canal, rango y unidad declarados,
                // en vez de quedar como control crudo en «Más
                // controles». En una luz sigue genérica, como hasta
                // ahora, y sin código `countdown_<n>` declarado no
                // se inventa temporizador alguno.
                cuentasAtras.append(CuentaAtrasEnchufe(
                    codigo: codigo,
                    canal: CuentaAtrasEnchufe.canal(deCodigo: codigo),
                    valor: valor, unidad: unidad, rango: rango,
                    escribible: escribible))
            case .genericNumber(let codigo, let valor, let rango,
                                _, let escribible)
                where codigo.lowercased().contains("volume")
                    || codigo.lowercased().contains("volumen"):
                volumen = (codigo, valor, rango, escribible)
            case .genericNumber(let codigo, let valor, let rango,
                                _, let escribible)
                where familiaDispositivo == .caldera
                    && esCodigoPotencia(codigo)
                    && potenciaCodigo == nil:
                potenciaCodigo = codigo
                potenciaValor = valor
                potenciaRango = rango
                potenciaEscribible = escribible
            case .genericEnum(let codigo, let valor, let valores,
                              let escribible)
                where familiaDispositivo == .caldera
                    && esCodigoPotencia(codigo)
                    && potenciaCodigo == nil:
                potenciaCodigo = codigo
                potenciaTexto = valor
                potenciaValores = valores
                potenciaEscribible = escribible
            case .genericBool(let codigo, let valor, let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoAlarma(codigo) && alarmaCaldera == nil:
                // Solo lectura: una alarma escribible podría ser el
                // desbloqueo de la marca y se queda en genéricos con
                // su confirmación, no se convierte en dato.
                alarmaCaldera = valor
            case .genericEnum(let codigo, let valor, _, let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoAlarma(codigo):
                if alarmaTextoCaldera == nil, let valor {
                    alarmaTextoCaldera = valor
                } else {
                    // Segunda alarma/estado declarado: la primera
                    // manda en la sección Caldera y esta no se
                    // descarta, queda en «Más controles» en solo
                    // lectura con su código tal cual.
                    genericos.append(capacidad)
                }
            case .genericText(let codigo, let valor, let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoAlarma(codigo):
                if alarmaTextoCaldera == nil, let valor {
                    alarmaTextoCaldera = valor
                } else {
                    // Segunda alarma/estado declarado: la primera
                    // manda en la sección Caldera y esta no se
                    // descarta, queda en «Más controles» en solo
                    // lectura con su código tal cual.
                    genericos.append(capacidad)
                }
            case .genericEnum(let codigo, let valor, _, let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoEstado(codigo):
                if estadoCalderaTexto == nil, let valor {
                    estadoCalderaTexto = valor
                } else {
                    // Segunda alarma/estado declarado: la primera
                    // manda en la sección Caldera y esta no se
                    // descarta, queda en «Más controles» en solo
                    // lectura con su código tal cual.
                    genericos.append(capacidad)
                }
            case .genericText(let codigo, let valor, let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoEstado(codigo):
                if estadoCalderaTexto == nil, let valor {
                    estadoCalderaTexto = valor
                } else {
                    // Segunda alarma/estado declarado: la primera
                    // manda en la sección Caldera y esta no se
                    // descarta, queda en «Más controles» en solo
                    // lectura con su código tal cual.
                    genericos.append(capacidad)
                }
            case .genericNumber(let codigo, let valor, _, _,
                                let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoAlarma(codigo):
                // Alarma como código numérico de la placa: se
                // conserva tal cual («código N») sin afirmar
                // bloqueo, porque sin el filemap real no consta
                // qué código es alarma y cuál un estado neutro.
                // Escribible no entra: podría ser el desbloqueo.
                if alarmaTextoCaldera == nil, let valor {
                    alarmaTextoCaldera = "código "
                        + Self.textoCodigo(valor)
                } else {
                    // Segunda declarada, o declarada sin valor: no
                    // se descarta; en «Más controles» se enseña tal
                    // cual o «sin dato», sin afirmar bloqueo.
                    genericos.append(capacidad)
                }
            case .genericNumber(let codigo, let valor, _, _,
                                let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoEstado(codigo):
                if estadoCalderaTexto == nil, let valor {
                    estadoCalderaTexto = "código "
                        + Self.textoCodigo(valor)
                } else {
                    // Segunda declarada, o declarada sin valor: no
                    // se descarta; en «Más controles» se enseña tal
                    // cual o «sin dato», sin afirmar bloqueo.
                    genericos.append(capacidad)
                }
            case .genericText(let codigo, let valor, let escribible)
                where familiaDispositivo == .caldera
                    && esCodigoPotencia(codigo)
                    && potenciaCodigo == nil:
                potenciaCodigo = codigo
                potenciaTexto = valor
                potenciaEscribible = escribible
            case .genericBool(let codigo, let valor, let escribible)
                where esFamiliaCamara()
                    && ControlCamara.Papel.de(codigo: codigo) != nil:
                controlesCamara.append(ControlCamara(
                    papel: ControlCamara.Papel.de(codigo: codigo)!,
                    codigo: codigo, valorBool: valor,
                    escribible: escribible))
            case .genericNumber(let codigo, let valor, let rango,
                                let unidad, let escribible)
                where esFamiliaCamara()
                    && ControlCamara.Papel.de(codigo: codigo) != nil:
                controlesCamara.append(ControlCamara(
                    papel: ControlCamara.Papel.de(codigo: codigo)!,
                    codigo: codigo, valorNumero: valor, rango: rango,
                    unidad: unidad, escribible: escribible))
            case .genericEnum(let codigo, let valor, let valores,
                              let escribible)
                where esFamiliaCamara()
                    && ControlCamara.Papel.de(codigo: codigo) != nil:
                controlesCamara.append(ControlCamara(
                    papel: ControlCamara.Papel.de(codigo: codigo)!,
                    codigo: codigo, valorTexto: valor,
                    valores: valores, escribible: escribible))
            case .genericText(let codigo, let valor, let escribible)
                where esFamiliaCamara()
                    && ControlCamara.Papel.de(codigo: codigo) != nil:
                controlesCamara.append(ControlCamara(
                    papel: ControlCamara.Papel.de(codigo: codigo)!,
                    codigo: codigo, valorTexto: valor,
                    escribible: escribible))
            case .genericBool(let codigo, let valor, let escribible)
                where familiaDispositivo == .sensor && !escribible
                    && ContactoPuertaVentana.esCodigo(codigo):
                // Contacto solo lectura (Xiaomi, Aqara,
                // SmartThings): estado del supercomponente, no un
                // control más en «Más controles». Escribible no
                // entra: eso ya no es un sensor que informa.
                contactos.append((codigo, valor.flatMap {
                    ContactoPuertaVentana.abierta(
                        codigo: codigo, valor: $0)
                }))
            case .genericNumber(let codigo, let valor, _, let unidad,
                                let escribible)
                where !escribible
                    && ["CurrentHumidity", "Humidity",
                        "BatteryPercentage", "RemainingBattery",
                        "BatteryLevel"].contains(
                            codigo.split(separator: ":").last
                                .map(String.init) ?? codigo):
                // Medida ambiental declarada con unidad distinta
                // de la de su capacidad común (humedad «%RH» o
                // batería no porcentual de Aqara): va con las
                // medidas del termómetro/sensor, con su unidad
                // declarada y sin convertir, no enterrada en
                // «Más controles». Escribible no entra: eso ya
                // sería un control, no una medida.
                sensores.append((codigo, valor, unidad))
            case .genericBool, .genericNumber, .genericEnum, .genericText:
                genericos.append(capacidad)
            case .unknown(let codigo, let tipo, let valor):
                capacidadesExtra.append(CapacidadExtra(
                    codigo: codigo, tipo: tipo,
                    valor: Self.textoValorExtra(valor)))
            case .energyHistory(let estado):
                if let codigo = estado.code {
                    // Las magnitudes declaradas del histórico se
                    // conservan: un mismo código puede declarar
                    // potencia y consumo, y quedarse solo con el
                    // código dejaba la segunda sin pantalla.
                    if let indice = historialEnergiaDeclarado
                        .firstIndex(where: { $0.codigo == codigo }) {
                        for magnitud in estado.kinds
                        where !historialEnergiaDeclarado[indice]
                            .magnitudes.contains(magnitud) {
                            historialEnergiaDeclarado[indice]
                                .magnitudes.append(magnitud)
                        }
                    } else {
                        historialEnergiaDeclarado.append(
                            (codigo, estado.kinds))
                    }
                    historiales.append((codigo, nil))
                }
            case .sensorHistory(let estado):
                if let codigo = estado.code {
                    historiales.append((codigo, estado.unit))
                }
            }
        }
        // Papeles de televisión/altavoz y de clima que llegan como
        // genéricos con código conocido: se agrupan en su tipo
        // completo y salen de «Más controles». Solo código exacto
        // (último tramo tras «:») y solo en su familia; cualquier
        // otro genérico sigue crudo, sin nombre inventado. El
        // código enviado no cambia: la escritura va por la acción
        // genérica de siempre con ese código declarado.
        var climaAgrupado: EstadoClima?
        func papel(_ codigo: String) -> String {
            // El mismo papel se escribe distinto por marca
            // (`inputSource`, `input-source`, `input_source`):
            // se compara sin guiones ni guiones bajos, sin
            // cambiar el código que se envía al escribir.
            (codigo.split(separator: ":").last.map(String.init)
                ?? codigo).lowercased()
                .filter { $0 != "-" && $0 != "_" && $0 != " " }
        }
        if familiaDispositivo == .television
            || familiaDispositivo == .altavoz {
            var derivado = MediaPlayerState()
            if let volumen {
                derivado.volumen = volumen.1
                derivado.rangoVolumen = volumen.2
                derivado.codigoVolumen = volumen.0
                derivado.volumenEscribible = volumen.3
            }
            var resto: [Capability] = []
            for capacidad in genericos {
                var agrupada = false
                switch capacidad {
                case .genericBool(let codigo, let valor, let escribible)
                    where ["mute", "silencio", "muted"].contains(
                        papel(codigo)) && derivado.codigoSilencio == nil:
                    derivado.silencio = valor
                    derivado.codigoSilencio = codigo
                    derivado.silencioEscribible = escribible
                    agrupada = true
                case .genericEnum(let codigo, let valor, let valores,
                                  let escribible)
                    where ["mute", "silencio"].contains(papel(codigo))
                        && derivado.codigoSilencio == nil:
                    // Dialecto SmartThings: «muted»/«unmuted». Otro
                    // valor no se convierte en sí/no: queda genérico.
                    if let valor, ["muted", "unmuted"].contains(
                        valor.lowercased()) {
                        derivado.silencio =
                            valor.lowercased() == "muted"
                        derivado.codigoSilencio = codigo
                        derivado.silencioEscribible = escribible
                        agrupada = true
                    }
                case .genericEnum(let codigo, let valor, let valores,
                                  let escribible)
                    where ["inputsource", "source", "input", "fuente",
                           "entrada"].contains(papel(codigo))
                        && derivado.codigoFuente == nil:
                    derivado.fuente = valor
                    derivado.fuentes = valores
                    derivado.codigoFuente = codigo
                    derivado.fuenteEscribible = escribible
                    agrupada = true
                case .genericEnum(let codigo, let valor, let valores,
                                  let escribible)
                    where ["playbackstatus", "playback", "reproduccion",
                           "reproducción"].contains(papel(codigo))
                        && derivado.codigoReproduccion == nil:
                    derivado.estadoReproduccion = valor
                    derivado.codigoReproduccion = codigo
                    derivado.reproducciones = escribible ? valores : []
                    derivado.reproduciendo = valor.flatMap {
                        switch $0.lowercased() {
                        case "playing", "play": return true
                        case "paused", "pause", "stopped", "stop":
                            return false
                        default: return nil
                        }
                    }
                    agrupada = true
                case .genericText(let codigo, let valor, _)
                    where ["tvchannel", "channel", "canal"].contains(
                        papel(codigo)) && derivado.codigoCanal == nil:
                    derivado.canal = valor
                    derivado.codigoCanal = codigo
                    agrupada = true
                case .genericNumber(let codigo, let valor, _, _, _)
                    where ["tvchannel", "channel", "canal"].contains(
                        papel(codigo)) && derivado.codigoCanal == nil:
                    derivado.canal = valor.map {
                        $0.formatted(
                            .number.precision(.fractionLength(0...0)))
                    }
                    derivado.codigoCanal = codigo
                    agrupada = true
                default:
                    break
                }
                if !agrupada { resto.append(capacidad) }
            }
            if derivado.tieneContenido {
                genericos = resto
                // El volumen ya vive en el reproductor: no se
                // repite como fila suelta en «resto».
                volumen = nil
                reproductor = reproductor?
                    .fusionado(con: derivado) ?? derivado
            }
        }
        if familiaDispositivo == .clima {
            var estado = EstadoClima()
            var resto: [Capability] = []
            for capacidad in genericos {
                var agrupada = false
                if case .genericEnum(let codigo, let valor, let valores,
                                     let escribible) = capacidad {
                    switch papel(codigo) {
                    case "airconditionermode", "thermostatmode"
                        where estado.codigoModo == nil:
                        estado.modo = valor
                        estado.modos = valores
                        estado.codigoModo = codigo
                        estado.modoEscribible = escribible
                        agrupada = true
                    case "mode" where estado.codigoModo == nil
                        && termostato == nil:
                        // «mode» a secas (aire Tuya) solo es modo de
                        // clima si no hay termostato tipado que ya
                        // lo represente; con termostato queda
                        // genérico para no duplicar el selector.
                        estado.modo = valor
                        estado.modos = valores
                        estado.codigoModo = codigo
                        estado.modoEscribible = escribible
                        agrupada = true
                    case "fanmode", "thermostatfanmode",
                         "fanspeedenum", "windspeed", "fanlevel"
                        where estado.codigoModoVentilador == nil:
                        estado.modoVentilador = valor
                        estado.modosVentilador = valores
                        estado.codigoModoVentilador = codigo
                        estado.modoVentiladorEscribible = escribible
                        agrupada = true
                    default:
                        break
                    }
                }
                if !agrupada { resto.append(capacidad) }
            }
            if estado.tieneContenido {
                genericos = resto
                climaAgrupado = estado
            }
        }
        self.clima = climaAgrupado
        self.brillo = brillo
        self.temperaturaColor = temperaturaColor
        self.color = color
        self.admiteColor = admiteColor
        self.energia = energia
        // Solo con código y unidad declarados en la magnitud
        // correspondiente; el resto no se ofrece por periodo.
        // Una serie por magnitud declarada, con la unidad de la
        // medida de ese mismo código y magnitud. Sin unidad
        // declarada no se ofrece por periodo (queda «sin dato»
        // en el historial genérico); la unidad de otra magnitud
        // o de otro código no se presta.
        var historialEnergia: [(codigo: String,
                                 magnitud: EnergyKind,
                                 unidad: String)] = []
        for declarado in historialEnergiaDeclarado {
            // Sin magnitudes declaradas manda la de la medida de
            // ese código, como hasta ahora.
            let magnitudes = declarado.magnitudes.isEmpty
                ? energiaPorCodigo[declarado.codigo]
                    .map { [$0.0] } ?? []
                : declarado.magnitudes
            for magnitud in magnitudes {
                let unidad = medidasEnchufe.first {
                    $0.codigo == declarado.codigo
                        && $0.magnitud == magnitud
                }?.unidad ?? (energiaPorCodigo[declarado.codigo]?.0
                    == magnitud
                    ? energiaPorCodigo[declarado.codigo]?.1 : nil)
                guard let unidad, !unidad.isEmpty,
                      !historialEnergia.contains(where: {
                          $0.codigo == declarado.codigo
                              && $0.magnitud == magnitud
                      }) else { continue }
                historialEnergia.append(
                    (declarado.codigo, magnitud, unidad))
            }
        }
        self.historialEnergia = historialEnergia
        self.temperatura = temperatura
        self.humedad = humedad
        self.humedadDeclarada = humedadDeclarada
        self.bateria = bateria
        self.bateriaDeclarada = bateriaDeclarada
        let firmwareDeclarado = dispositivo.raw["firmwareVersion"]?
            .stringValue?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.firmware = (firmwareDeclarado?.isEmpty == false)
            ? firmwareDeclarado : nil
        self.camara = camara
        self.privacidadCamaraDeclarada =
            dispositivo.raw["privacidadCamaraDeclarada"]?.boolValue == true
            || camara?.0 != nil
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
        // Una magnitud ya ofrecida por periodo en
        // «Historial de energía» no se repite en el «Historial»
        // genérico de 30 días: misma serie, dos secciones y dos
        // rangos con el mismo estado se pisaban. Sin unidad
        // declarada no entra por periodo y sí queda aquí como
        // «sin dato» consultable, sin duplicados por código.
        var codigosHistoriales: Set<String> = []
        self.historiales = historiales.filter { historial in
            !historialEnergia.contains { $0.codigo == historial.0 }
                && codigosHistoriales.insert(historial.0).inserted
        }
        self.sensores = sensores
        self.capacidadesExtra = capacidadesExtra
        // Contacto principal: el primero con estado que conste; sin
        // ninguno con estado, el primero declarado («sin dato»).
        // El resto queda visible como extra con su código.
        let indiceContactoPrincipal = contactos.firstIndex {
            $0.1 != nil
        } ?? (contactos.isEmpty ? nil : 0)
        let contactoDeclarado = indiceContactoPrincipal != nil
        self.contactoDeclarado = contactoDeclarado
        self.contactoAbierta = indiceContactoPrincipal.map {
            contactos[$0].1
        } ?? nil
        self.contactosExtra = contactos.enumerated()
            .filter { $0.offset != indiceContactoPrincipal }
            .map { (codigo: $0.element.0, abierta: $0.element.1) }
        // Una sola lectura de la fecha declarada para todo el
        // perfil: la ficha, el actual en su sitio del 3D y las
        // secciones de cámara/caldera dicen la misma hora.
        let fechaLecturaDeclarada: Date?
        if let texto = dispositivo.raw["ultimaLectura"]?
            .stringValue {
            fechaLecturaDeclarada =
                ISO8601DateFormatter().date(from: texto)
        } else if let epoch = dispositivo.raw["ultima_lectura"]?
            .numberValue, epoch > 0 {
            fechaLecturaDeclarada =
                Date(timeIntervalSince1970: epoch)
        } else {
            fechaLecturaDeclarada = nil
        }
        self.fechaLectura = fechaLecturaDeclarada
        // Termómetro es temperatura o humedad declaradas, haya o
        // no valor ahora; sin ninguna de las dos ni contacto, el
        // sensor no gana una identidad que no declara.
        let esTermometro = familiaDispositivo == .sensor
            && (temperatura != nil || humedadDeclarada)
        self.subtipoSensor = switch (esTermometro, contactoDeclarado) {
        case (true, true): .termometroYContacto
        case (true, false): .termometro
        case (false, true): .contacto
        case (false, false): nil
        }
        if familiaDispositivo == .camara
            || familiaDispositivo == .mirilla {
            var estado = EstadoCamara(
                esMirilla: familiaDispositivo == .mirilla)
            estado.privacidadDeclarada =
                dispositivo.raw["privacidadCamaraDeclarada"]?.boolValue
                    == true || camara?.0 != nil
                || controlesCamara.contains { $0.papel == .privacidad }
            estado.privacidad = camara?.0
                ?? controlesCamara.first { $0.papel == .privacidad }?
                    .valorBool
            estado.visionNocturna = camara?.1
            estado.deteccionMovimiento = camara?.2
                ?? controlesCamara.first {
                    $0.papel == .deteccionMovimiento
                }?.valorBool
            estado.grabacion = camara?.3
            estado.seguimiento = controlCamara?.tracking
                ?? controlesCamara.first { $0.papel == .seguimiento }?
                    .valorBool
            estado.giroDeclarado = camara?.4 == true
                || controlCamara?.ptz != nil
            estado.ptz = controlCamara?.ptz
            estado.intercom = controlCamara?.intercom
                ?? mirilla?.intercom
            estado.detecciones = controlCamara?.detections ?? []
            estado.automatizaciones =
                controlCamara?.automations ?? []
            estado.instantanea = mirilla?.hasSnapshot == true
            estado.historialEventos = mirilla?.hasEventHistory == true
            estado.eventosActivos = mirilla?.hasActiveEvents == true
            estado.timbre = mirilla?.canChime == true
            estado.eventosRecientes = mirilla?.recentEvents ?? []
            estado.presencia = presencia
            estado.bateria = bateria
            estado.bateriaDeclarada = bateriaDeclarada
            estado.controles = controlesCamara
            estado.fechaLectura = fechaLecturaDeclarada
            self.estadoCamara = estado.tieneContenido ? estado : nil
        } else {
            self.estadoCamara = nil
        }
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
            }
            // La unidad sale solo de lo declarado: la capacidad de
            // temperatura trae la suya y la consigna puede traerla
            // en `raw`; sin declaración no se impone «°C».
            if let temperatura {
                if estado.temperaturaActual == nil {
                    estado.temperaturaActual = temperatura.0
                }
                estado.unidadTemperatura = temperatura.1
            }
            estado.unidadConsigna =
                dispositivo.raw["unidadConsigna"]?.stringValue
            estado.fechaLectura = fechaLecturaDeclarada
            estado.potenciaCodigo = potenciaCodigo
            estado.potenciaValor = potenciaValor
            estado.potenciaTexto = potenciaTexto
            estado.potenciaRango = potenciaRango
            estado.potenciaValores = potenciaValores
            estado.potenciaEscribible = potenciaEscribible
            estado.alarma = alarmaCaldera
            estado.alarmaTexto = alarmaTextoCaldera
            // Sin mapa confirmado (4HEAT lo declara en `raw`): la
            // sección Caldera y la fila del listado avisan de la solo
            // lectura en vez de enseñar valores crudos como si se
            // pudieran manejar. Solo si la cuenta lo declara falso;
            // sin la clave no se afirma nada.
            estado.sinMapaConfirmado =
                dispositivo.raw["conFilemap"]?.boolValue == false
            estado.circuitos = circuitos
            estado.medidasTecnicas = sensores.map {
                MedidaTecnicaCaldera(codigo: $0.0, valor: $0.1,
                                     unidad: $0.2)
            }
            self.caldera = estado.tieneContenido ? estado : nil
        } else {
            self.caldera = nil
        }
        if familiaDispositivo == .enchufe
            || familiaDispositivo == .regleta {
            // Cada cuenta atrás va con su canal declarado; una cuyo
            // canal no conste entre los de encendido (hijo de canal
            // sin encendido leído, p. ej.) no se pierde: entra como
            // canal propio con encendido sin dato.
            var canalesEnchufe = dispositivo.canalesEncendido.map {
                canal in
                CanalEnchufe(
                    canal: canal.canal, encendido: canal.encendido,
                    cuentaAtras: cuentasAtras.first {
                        $0.canal == canal.canal
                            || (canal.canal == nil
                                && dispositivo.canalesEncendido.count == 1)
                    })
            }
            for cuenta in cuentasAtras
            where !canalesEnchufe.contains(where: {
                $0.cuentaAtras?.codigo == cuenta.codigo
            }) {
                canalesEnchufe.append(CanalEnchufe(
                    canal: cuenta.canal, encendido: nil,
                    cuentaAtras: cuenta))
            }
            self.enchufe = EstadoEnchufe(
                esRegleta: familiaDispositivo == .regleta,
                canales: canalesEnchufe,
                medidas: medidasEnchufe,
                historial: historialEnergia.map {
                    HistorialEnchufe(codigo: $0.codigo,
                                     magnitud: $0.magnitud,
                                     unidad: $0.unidad)
                })
        } else {
            self.enchufe = nil
        }
    }

    /// Código numérico tal cual, sin decimales inventados: entero
    /// si lo es y con su fracción si la trae.
    private static func textoCodigo(_ valor: Double) -> String {
        valor == valor.rounded() && abs(valor) < 1e15
            ? String(Int(valor)) : String(valor)
    }

    /// Valor escalar de una capacidad extra, tal como lo declara la
    /// cuenta y sin interpretarlo. Compuesto o nulo: nil.
    private static func textoValorExtra(_ valor: JSONValue?) -> String? {
        switch valor {
        case .number(let numero): return textoCodigo(numero)
        case .bool(let bool): return bool ? "sí" : "no"
        case .string(let texto): return texto.isEmpty ? nil : texto
        case .null, .array, .object, nil: return nil
        }
    }

    /// Posición de persiana en palabras, solo con lo declarado:
    /// extremos del rango declarado son cerrada/abierta, un rango
    /// 0–100 se lee en porcentaje y otro rango va como valor en su
    /// rango, sin convertirlo a porcentaje supuesto. Sin posición
    /// declarada, «sin dato»: no se finge cerrada.
    public var textoPersiana: String? {
        guard let persiana else { return nil }
        guard let posicion = persiana.posicion else { return "sin dato" }
        if posicion <= persiana.rango.lowerBound { return "cerrada" }
        if posicion >= persiana.rango.upperBound { return "abierta" }
        let numero = posicion.formatted(
            .number.precision(.fractionLength(0...0)))
        return persiana.rango == 0...100
            ? "abierta al \(numero) %"
            : "posición \(numero)"
    }

    /// Identidad del supercomponente en palabras: el subtipo de
    /// sensor si consta (termómetro, contacto o ambos) y si no la
    /// familia. Es lo que nombra su objeto 3D y su hoja, sea de la
    /// marca que sea; un sensor de otra magnitud sigue «Sensor»,
    /// sin identidad inventada.
    public var identidadSupercomponente: String {
        subtipoSensor?.nombre ?? familia.nombre
    }

    /// Actual del supercomponente en una línea, solo con dato real
    /// declarado o «sin dato»: termómetro/puerta, persiana, clima y
    /// televisión comparten el mismo contrato en iPhone, Mac y el
    /// objeto 3D. Nil en el resto de familias, que resumen por su
    /// tipo propio. Ninguna estimación entra aquí: lo supuesto
    /// (mando infrarrojo, temperatura simulada) lo etiqueta la
    /// interfaz donde lo genera, nunca este perfil.
    public var textoActualSupercomponente: String? {
        func numero(_ valor: Double, _ decimales: Int = 1) -> String {
            valor.formatted(.number.precision(
                .fractionLength(0...decimales)))
        }
        switch familia {
        case .sensor:
            var partes: [String] = []
            if contactoDeclarado {
                partes.append(contactoAbierta.map {
                    $0 ? "abierta" : "cerrada"
                } ?? "sin dato")
            }
            if let temperatura {
                if let valor = temperatura.valor {
                    partes.append(numero(valor)
                        + (temperatura.unidad.map { " \($0)" } ?? ""))
                } else {
                    partes.append("temperatura sin dato")
                }
            }
            if humedadDeclarada {
                partes.append(humedad.map {
                    "humedad \(numero($0, 0)) %"
                } ?? "humedad sin dato")
            }
            return partes.isEmpty ? "sin dato"
                : partes.joined(separator: " · ")
        case .persiana:
            return textoPersiana ?? "sin dato"
        case .clima:
            var partes: [String] = []
            if let termostato {
                if let actual = termostato.actual {
                    partes.append("\(numero(actual)) °C")
                }
                if let consigna = termostato.consigna {
                    partes.append("consigna \(numero(consigna)) °C")
                }
                if let modo = termostato.modo, !modo.isEmpty {
                    partes.append(EstadoClima.nombreModo(modo))
                }
            }
            if let clima, termostato?.modo == nil,
               let modo = clima.modo, !modo.isEmpty {
                partes.append(EstadoClima.nombreModo(modo))
            }
            if partes.isEmpty, let temperatura,
               let valor = temperatura.valor {
                partes.append(numero(valor)
                    + (temperatura.unidad.map { " \($0)" } ?? ""))
            }
            return partes.isEmpty ? "sin dato"
                : partes.joined(separator: " · ")
        case .television:
            let resumen = reproductor?.resumenListado ?? []
            return resumen.isEmpty ? "sin dato"
                : resumen.joined(separator: " · ")
        default:
            return nil
        }
    }

    /// Resumen de la fila del listado por familia, una sola vez en
    /// el núcleo para iPhone y Mac: lo propio del tipo (fuente y
    /// canal de la TV, brillo de la luz, posición de la persiana,
    /// consigna y modo del clima, programa del electrodoméstico)
    /// más energía y batería declaradas. La caldera resume por su
    /// tipo propio y no entra aquí. Vacío si la familia no declara
    /// nada resumible: la fila enseña solo familia y marca.
    public var resumenListado: [String] {
        var partes: [String] = []
        switch familia {
        case .television, .altavoz:
            partes += reproductor?.resumenListado ?? []
        case .luz:
            if let brillo, let valor = brillo.valor {
                // Porcentaje solo si el rango declarado es 0–100;
                // con otro rango (Tuya 10–1000) va el valor a secas.
                let numero = valor.formatted(
                    .number.precision(.fractionLength(0...0)))
                partes.append(brillo.rango == 0...100
                    ? "brillo \(numero) %" : "brillo \(numero)")
            }
            if let temperaturaColor, let valor = temperaturaColor.valor {
                partes.append(
                    "\(valor.formatted(.number.precision(.fractionLength(0...0)))) K")
            }
            if admiteColor, let color, !color.isEmpty {
                partes.append("color \(color)")
            }
        case .persiana:
            if let textoPersiana { partes.append(textoPersiana) }
        case .clima:
            if let termostato {
                if let actual = termostato.actual {
                    partes.append(
                        "\(actual.formatted(.number.precision(.fractionLength(0...1)))) °C")
                }
                if let consigna = termostato.consigna {
                    partes.append("consigna "
                        + consigna.formatted(
                            .number.precision(.fractionLength(0...1)))
                        + " °C")
                }
                if let modo = termostato.modo, !modo.isEmpty {
                    partes.append(EstadoClima.nombreModo(modo))
                }
            }
            if let clima {
                if termostato?.modo == nil, let modo = clima.modo,
                   !modo.isEmpty {
                    partes.append(EstadoClima.nombreModo(modo))
                }
                if let ventilador = clima.modoVentilador,
                   !ventilador.isEmpty {
                    partes.append(
                        "ventilador \(EstadoClima.nombreModo(ventilador))")
                }
            }
            if termostato == nil, let temperatura,
               let valor = temperatura.valor {
                let numero = valor.formatted(
                    .number.precision(.fractionLength(0...1)))
                partes.append(temperatura.unidad.map {
                    "\(numero) \($0)"
                } ?? numero)
            }
            if let humedad {
                partes.append("humedad "
                    + humedad.formatted(
                        .number.precision(.fractionLength(0...0)))
                    + " %")
            }
        case .electrodomestico:
            partes += electrodomestico?.resumenListado ?? []
        default:
            break
        }
        // Energía y batería declaradas, como en el resumen
        // genérico de siempre, sin duplicar la temperatura que el
        // tipo ya resume.
        for magnitud in energia {
            guard let valor = magnitud.valor else { continue }
            let nombre: String
            switch magnitud.magnitud {
            case .power: nombre = "potencia"
            case .voltage: nombre = "tensión"
            case .current: nombre = "corriente"
            case .totalConsumption: nombre = "consumo"
            case .todayConsumption: nombre = "consumo de hoy"
            case .monthConsumption: nombre = "consumo del mes"
            }
            let numero = valor.formatted(
                .number.precision(.fractionLength(0...1)))
            partes.append(magnitud.unidad.map {
                "\(nombre) \(numero) \($0)"
            } ?? "\(nombre) \(numero)")
        }
        if let bateria {
            partes.append("batería "
                + bateria.formatted(
                    .number.precision(.fractionLength(0...0)))
                + " %")
        }
        return partes
    }

    public static func == (a: PerfilDispositivo, b: PerfilDispositivo) -> Bool {
        a.familia == b.familia
            && a.canales.count == b.canales.count
            && a.genericos == b.genericos
            && a.circuitos == b.circuitos
            && a.caldera == b.caldera
            && a.estadoCamara == b.estadoCamara
            && a.enchufe == b.enchufe
            && a.reproductor == b.reproductor
            && a.clima == b.clima
            && a.electrodomestico == b.electrodomestico
            && a.capacidadesExtra == b.capacidadesExtra
    }
}

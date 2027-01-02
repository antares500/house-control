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
        var energiaPorCodigo: [String: (EnergyKind, String?)] = [:]
        var codigosHistorialEnergia: [String] = []
        var temperatura: (Double?, String?)?
        var humedad: Double?
        var humedadDeclarada = false
        var bateria: Double?
        var bateriaDeclarada = false
        var camara: (Bool?, Bool?, Bool?, Bool?, Bool)?
        var controlCamara: CameraControlState?
        var mirilla: DoorViewerState?
        var termostato: (Double?, Double?, ClosedRange<Double>?, String?, [String])?
        var circuitos: [ClimateCircuitState] = []
        var cerradura: (Bool?, Bool)?
        var persiana: (Double?, ClosedRange<Double>, Bool)?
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
        var capacidadesExtra: [CapacidadExtra] = []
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
                // Código → magnitud/unidad para casar el histórico
                // declarado con su magnitud: sin esto
                // `historialEnergia` quedaba siempre vacío y ninguna
                // pantalla ofrecía la serie (SmartThings, Tuya…).
                // Si un mismo código trae dos magnitudes (el informe
                // `powerConsumptionReport` de SmartThings: potencia
                // en W y acumulado en kWh bajo el mismo código), la
                // primera manda, que es la que su `history()`
                // devuelve como serie; la segunda no la pisa.
                if energiaPorCodigo[codigo] == nil {
                    energiaPorCodigo[codigo] = (magnitud, unidad)
                }
            case .temperature(let codigo, let valor, let unidad):
                // La primera temperatura declarada es la principal;
                // las demás (humo, retorno, ACS…) no la pisan en
                // silencio: quedan como medida técnica con su
                // código, que es lo único que consta de ellas.
                if temperatura == nil {
                    temperatura = (valor, unidad)
                } else {
                    sensores.append((codigo, valor, unidad))
                }
            case .humidity(_, let valor):
                humedad = valor
                humedadDeclarada = true
            case .battery(_, let porcentaje):
                bateria = porcentaje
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
                // posterior no la sustituye sin decirlo.
                if termostato == nil {
                    termostato = (actual, consigna, rango, modo, modos)
                }
            case .climateCircuit(let estado):
                circuitos.append(estado)
            case .lock(_, let cerrada, let escribible):
                cerradura = (cerrada, escribible)
            case .cover(_, let posicion, let rango, let escribible):
                persiana = (posicion, rango, escribible)
            case .fan(let encendido, let velocidad, let rango):
                ventilador = (encendido, velocidad, rango)
            case .appliance(let estado):
                electrodomestico = estado
            case .vacuum(let estado):
                aspirador = estado
            case .alarm(let estado):
                alarma = estado
            case .mediaPlayer(let estado):
                reproductor = estado
            case .siren(let estado):
                sirena = estado
            case .presence(let estado):
                presencia = estado
            case .sensor(let codigo, let valor, let unidad):
                sensores.append((codigo, valor, unidad))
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
                if alarmaTextoCaldera == nil {
                    alarmaTextoCaldera = valor
                }
            case .genericText(let codigo, let valor, let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoAlarma(codigo):
                if alarmaTextoCaldera == nil {
                    alarmaTextoCaldera = valor
                }
            case .genericEnum(let codigo, let valor, _, let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoEstado(codigo):
                if estadoCalderaTexto == nil {
                    estadoCalderaTexto = valor
                }
            case .genericText(let codigo, let valor, let escribible)
                where familiaDispositivo == .caldera && !escribible
                    && esCodigoEstado(codigo):
                if estadoCalderaTexto == nil {
                    estadoCalderaTexto = valor
                }
            case .genericBool, .genericNumber, .genericEnum, .genericText:
                genericos.append(capacidad)
            case .unknown(let codigo, let tipo, _):
                capacidadesExtra.append(
                    CapacidadExtra(codigo: codigo, tipo: tipo))
            case .energyHistory(let estado):
                if let codigo = estado.code {
                    if !codigosHistorialEnergia.contains(codigo) {
                        codigosHistorialEnergia.append(codigo)
                    }
                    historiales.append((codigo, nil))
                }
            case .sensorHistory(let estado):
                if let codigo = estado.code {
                    historiales.append((codigo, estado.unit))
                }
            }
        }
        self.brillo = brillo
        self.temperaturaColor = temperaturaColor
        self.color = color
        self.admiteColor = admiteColor
        self.energia = energia
        // Solo con código y unidad declarados en la magnitud
        // correspondiente; el resto no se ofrece por periodo.
        let historialEnergia = codigosHistorialEnergia.compactMap {
            codigo -> (codigo: String, magnitud: EnergyKind,
                       unidad: String)? in
            guard let (magnitud, unidad) = energiaPorCodigo[codigo],
                  let unidad, !unidad.isEmpty else { return nil }
            return (codigo, magnitud, unidad)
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
            // Fecha de la última lectura con éxito si el proveedor
            // la declara en ISO 8601; otra cosa no se interpreta.
            if let texto = dispositivo.raw["ultimaLectura"]?.stringValue {
                estado.fechaLectura =
                    ISO8601DateFormatter().date(from: texto)
            }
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

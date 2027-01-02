import Foundation

// Capacidades amplias de las marcas: electrodomésticos, clima de agua,
// cámaras PTZ/mirillas, presencia, sensores y energía con histórico.
// Regla común: todo campo existe solo si el proveedor lo declara; lo que no
// declara queda nil/vacío y la interfaz no ofrece el control. Sin lista
// cerrada de modelos: manda la rama/capacidad declarada, no el modelo.

/// Compartimento con temperatura propia: frigorífico, congelador, horno…
public struct CompartmentTemperature: Codable, Equatable, Sendable {
    public var id: String
    public var name: String?
    public var current: Double?
    public var target: Double?
    public var range: ClosedRange<Double>?
    public var unit: String?
    public var writable: Bool
    public init(id: String, name: String? = nil, current: Double? = nil,
                target: Double? = nil, range: ClosedRange<Double>? = nil,
                unit: String? = "°C", writable: Bool = false) {
        self.id = id; self.name = name; self.current = current
        self.target = target; self.range = range; self.unit = unit
        self.writable = writable
    }
}

/// Estado de un electrodoméstico con ciclo o compartimentos.
public struct ApplianceState: Codable, Equatable, Sendable {
    public var code: String?
    /// Programa/ciclo elegido, tal como lo nombra el proveedor.
    public var program: String?
    public var availablePrograms: [String]
    /// Fase actual: lavando, aclarando, centrifugando, precalentando…
    public var phase: String?
    /// Segundos restantes si el proveedor los declara.
    public var remainingSeconds: Double?
    public var isRunning: Bool?
    public var isPaused: Bool?
    public var canPause: Bool
    public var canResume: Bool
    /// Puerta abierta/cerrada si hay sensor declarado.
    public var doorOpen: Bool?
    public var compartments: [CompartmentTemperature]
    /// Consumo del ciclo o acumulado, si lo declara.
    public var consumption: Double?
    public var consumptionUnit: String?
    public init(code: String? = nil, program: String? = nil,
                availablePrograms: [String] = [], phase: String? = nil,
                remainingSeconds: Double? = nil, isRunning: Bool? = nil,
                isPaused: Bool? = nil, canPause: Bool = false,
                canResume: Bool = false, doorOpen: Bool? = nil,
                compartments: [CompartmentTemperature] = [],
                consumption: Double? = nil, consumptionUnit: String? = nil) {
        self.code = code; self.program = program
        self.availablePrograms = availablePrograms; self.phase = phase
        self.remainingSeconds = remainingSeconds; self.isRunning = isRunning
        self.isPaused = isPaused; self.canPause = canPause
        self.canResume = canResume; self.doorOpen = doorOpen
        self.compartments = compartments; self.consumption = consumption
        self.consumptionUnit = consumptionUnit
    }
}

/// Circuito de clima de agua: aerotermia, ACS/tanque, zona o suelo radiante.
public struct ClimateCircuitState: Codable, Equatable, Sendable {
    public var code: String?
    public var id: String
    public var name: String?
    /// Tipo declarado: calefacción, refrigeración, ACS, piscina…
    public var kind: String?
    public var currentTemperature: Double?
    public var targetTemperature: Double?
    public var targetRange: ClosedRange<Double>?
    public var mode: String?
    public var availableModes: [String]
    /// Curva de calefacción si el proveedor la declara (pendiente/desplazamiento).
    public var curveSlope: Double?
    public var curveOffset: Double?
    public var writable: Bool
    public init(code: String? = nil, id: String, name: String? = nil,
                kind: String? = nil, currentTemperature: Double? = nil,
                targetTemperature: Double? = nil,
                targetRange: ClosedRange<Double>? = nil, mode: String? = nil,
                availableModes: [String] = [], curveSlope: Double? = nil,
                curveOffset: Double? = nil, writable: Bool = false) {
        self.code = code; self.id = id; self.name = name; self.kind = kind
        self.currentTemperature = currentTemperature
        self.targetTemperature = targetTemperature
        self.targetRange = targetRange; self.mode = mode
        self.availableModes = availableModes; self.curveSlope = curveSlope
        self.curveOffset = curveOffset; self.writable = writable
    }
}

/// Posición guardada de una cámara PTZ.
public struct PTZPreset: Codable, Equatable, Sendable {
    public var id: String
    public var name: String?
    public init(id: String, name: String? = nil) { self.id = id; self.name = name }
}

/// Ejes PTZ que la cámara declara mover.
public struct PTZState: Codable, Equatable, Sendable {
    public var canPan: Bool
    public var canTilt: Bool
    public var canZoom: Bool
    public var presets: [PTZPreset]
    /// Límites de giro en grados si la cuenta los declara (una PTZ
    /// solo horizontal declara pan y no tilt; los límites acotan los
    /// botones de la pantalla de familia).
    public var panRange: ClosedRange<Double>?
    public var tiltRange: ClosedRange<Double>?
    public var zoomRange: ClosedRange<Double>?
    public init(canPan: Bool = true, canTilt: Bool = true,
                canZoom: Bool = false, presets: [PTZPreset] = [],
                panRange: ClosedRange<Double>? = nil,
                tiltRange: ClosedRange<Double>? = nil,
                zoomRange: ClosedRange<Double>? = nil) {
        self.canPan = canPan; self.canTilt = canTilt
        self.canZoom = canZoom; self.presets = presets
        self.panRange = panRange; self.tiltRange = tiltRange
        self.zoomRange = zoomRange
    }
}

/// Sesión de intercomunicación bidireccional.
public struct IntercomState: Codable, Equatable, Sendable {
    public enum Session: String, Codable, Equatable, Sendable {
        case idle, connecting, active, unavailable
    }
    public var session: Session
    /// Si la cuenta permite hablar (micrófono) además de escuchar.
    public var canTalk: Bool
    public init(session: Session = .idle, canTalk: Bool = true) {
        self.session = session; self.canTalk = canTalk
    }
}

/// Automatización que vive en el propio dispositivo, tal como la expone la
/// cuenta. Se lista y se activa/desactiva si es escribible; no se inventa
/// ejecución ni edición que el proveedor no declare.
public struct DeviceAutomation: Codable, Equatable, Sendable {
    public var id: String
    public var name: String?
    public var enabled: Bool?
    public var writable: Bool
    public init(id: String, name: String? = nil, enabled: Bool? = nil,
                writable: Bool = false) {
        self.id = id; self.name = name; self.enabled = enabled
        self.writable = writable
    }
}

/// Cámara avanzada: PTZ, seguimiento, intercomunicación y automatizaciones.
public struct CameraControlState: Codable, Equatable, Sendable {
    public var code: String?
    public var ptz: PTZState?
    /// Seguimiento de persona/objeto activado, si lo declara.
    public var tracking: Bool?
    public var intercom: IntercomState?
    /// Detecciones declaradas: persona, vehículo, paquete, animal…
    public var detections: [String]
    public var automations: [DeviceAutomation]
    public init(code: String? = nil, ptz: PTZState? = nil,
                tracking: Bool? = nil, intercom: IntercomState? = nil,
                detections: [String] = [], automations: [DeviceAutomation] = []) {
        self.code = code; self.ptz = ptz; self.tracking = tracking
        self.intercom = intercom; self.detections = detections
        self.automations = automations
    }
}

/// Evento de visita en una mirilla/timbre.
public struct DoorEvent: Codable, Equatable, Sendable {
    public var id: String
    public var date: Date
    /// Timbre, movimiento, persona… tal como lo declara el proveedor.
    public var kind: String
    public var hasSnapshot: Bool
    public var hasRecording: Bool
    public init(id: String, date: Date, kind: String,
                hasSnapshot: Bool = false, hasRecording: Bool = false) {
        self.id = id; self.date = date; self.kind = kind
        self.hasSnapshot = hasSnapshot; self.hasRecording = hasRecording
    }
}

/// Mirilla de puerta con cámara: timbre, visitas e intercomunicación.
public struct DoorViewerState: Codable, Equatable, Sendable {
    public var code: String?
    public var canChime: Bool
    public var intercom: IntercomState?
    public var recentEvents: [DoorEvent]
    /// Si la cuenta permite consultar eventos antiguos por rango.
    public var hasEventHistory: Bool
    /// Si la cuenta permite pedir una instantánea reciente. Solo se
    /// ofrece el botón cuando el proveedor lo declara.
    public var hasSnapshot: Bool
    /// Si la cuenta permite consultar los eventos activos ahora mismo
    /// (llamada o movimiento en curso), aparte del historial. Solo se
    /// enseña el bloque cuando el proveedor lo declara; no es un
    /// aviso push ni promete avisar fuera de la app.
    public var hasActiveEvents: Bool
    public init(code: String? = nil, canChime: Bool = false,
                intercom: IntercomState? = nil, recentEvents: [DoorEvent] = [],
                hasEventHistory: Bool = false, hasSnapshot: Bool = false,
                hasActiveEvents: Bool = false) {
        self.code = code; self.canChime = canChime; self.intercom = intercom
        self.recentEvents = recentEvents; self.hasEventHistory = hasEventHistory
        self.hasSnapshot = hasSnapshot; self.hasActiveEvents = hasActiveEvents
    }

    private enum CodingKeys: String, CodingKey {
        case code, canChime, intercom, recentEvents, hasEventHistory
        case hasSnapshot, hasActiveEvents
    }

    // Decodificación tolerante: un estado guardado antes de existir
    // `hasSnapshot` (o cualquier campo nuevo) no debe tumbar la lectura.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decodeIfPresent(String.self, forKey: .code)
        canChime = try container.decodeIfPresent(Bool.self, forKey: .canChime)
            ?? false
        intercom = try container.decodeIfPresent(
            IntercomState.self, forKey: .intercom)
        recentEvents = try container.decodeIfPresent(
            [DoorEvent].self, forKey: .recentEvents) ?? []
        hasEventHistory = try container.decodeIfPresent(
            Bool.self, forKey: .hasEventHistory) ?? false
        hasSnapshot = try container.decodeIfPresent(
            Bool.self, forKey: .hasSnapshot) ?? false
        hasActiveEvents = try container.decodeIfPresent(
            Bool.self, forKey: .hasActiveEvents) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(code, forKey: .code)
        try container.encode(canChime, forKey: .canChime)
        try container.encodeIfPresent(intercom, forKey: .intercom)
        try container.encode(recentEvents, forKey: .recentEvents)
        try container.encode(hasEventHistory, forKey: .hasEventHistory)
        try container.encode(hasSnapshot, forKey: .hasSnapshot)
        try container.encode(hasActiveEvents, forKey: .hasActiveEvents)
    }
}

/// Evento de presencia/ocupación.
public struct PresenceEvent: Codable, Equatable, Sendable {
    public var date: Date
    public var occupied: Bool
    public init(date: Date, occupied: Bool) {
        self.date = date; self.occupied = occupied
    }
}

/// Presencia como capacidad propia: estado, desde cuándo e historial.
public struct PresenceState: Codable, Equatable, Sendable {
    public var code: String?
    public var occupied: Bool?
    public var since: Date?
    public var recentEvents: [PresenceEvent]
    public var hasHistory: Bool
    public init(code: String? = nil, occupied: Bool? = nil, since: Date? = nil,
                recentEvents: [PresenceEvent] = [], hasHistory: Bool = false) {
        self.code = code; self.occupied = occupied; self.since = since
        self.recentEvents = recentEvents; self.hasHistory = hasHistory
    }
}

/// Resolución de una serie histórica, tal como la ofrece el proveedor.
public enum HistoryResolution: String, Codable, Equatable, Sendable {
    case minute, hour, day, month
}

/// Consulta de histórico por rango. La resolución pedida debe estar entre
/// las declaradas; si no, el proveedor devuelve la más cercana o error claro.
public struct HistoryQuery: Codable, Equatable, Sendable {
    public var from: Date
    public var to: Date
    public var resolution: HistoryResolution
    public init(from: Date, to: Date, resolution: HistoryResolution) {
        self.from = from; self.to = to; self.resolution = resolution
    }
}

/// Muestra de una serie histórica.
public struct HistorySample: Codable, Equatable, Sendable {
    public var date: Date
    public var value: Double
    public init(date: Date, value: Double) { self.date = date; self.value = value }
}

/// Serie histórica devuelta por un proveedor.
public struct HistorySeries: Codable, Equatable, Sendable {
    public var code: String?
    public var unit: String?
    public var resolution: HistoryResolution
    public var samples: [HistorySample]
    public init(code: String? = nil, unit: String? = nil,
                resolution: HistoryResolution, samples: [HistorySample] = []) {
        self.code = code; self.unit = unit
        self.resolution = resolution; self.samples = samples
    }

    /// Resumen para iPhone y Mac, una sola vez: «1 muestra» en
    /// singular, nunca «1 muestras».
    public var textoResumen: String {
        // Sin muestras no hay mínimo ni máximo: no se inventa un 0.
        let valores = samples.map(\.value)
        guard let minimo = valores.min(), let maximo = valores.max()
        else { return "sin muestras" }
        let unidad = unit ?? ""
        let cantidad = samples.count == 1
            ? "1 muestra" : "\(samples.count) muestras"
        return "\(cantidad) · mínimo "
            + "\(minimo.formatted(.number.precision(.fractionLength(0...2)))) \(unidad)"
            + " · máximo "
            + "\(maximo.formatted(.number.precision(.fractionLength(0...2)))) \(unidad)"
    }
}

/// Energía con histórico: magnitudes y resoluciones que la cuenta declara.
public struct EnergyHistoryState: Codable, Equatable, Sendable {
    public var code: String?
    public var kinds: [EnergyKind]
    public var resolutions: [HistoryResolution]
    /// Días máximos de histórico si el proveedor los declara.
    public var maxRangeDays: Int?
    public init(code: String? = nil, kinds: [EnergyKind] = [.power, .totalConsumption],
                resolutions: [HistoryResolution] = [], maxRangeDays: Int? = nil) {
        self.code = code; self.kinds = kinds
        self.resolutions = resolutions; self.maxRangeDays = maxRangeDays
    }
}

/// Sensor con histórico: termómetro, humedad, CO₂, presión, nivel…
public struct SensorHistoryState: Codable, Equatable, Sendable {
    public var code: String?
    /// Magnitud declarada: temperatura, humedad, co2, presión…
    public var kind: String
    public var unit: String?
    public var resolutions: [HistoryResolution]
    public var maxRangeDays: Int?
    public init(code: String? = nil, kind: String, unit: String? = nil,
                resolutions: [HistoryResolution] = [], maxRangeDays: Int? = nil) {
        self.code = code; self.kind = kind; self.unit = unit
        self.resolutions = resolutions; self.maxRangeDays = maxRangeDays
    }
}

/// Robot aspirador: estado, succión, agua y base tal como los declara
/// la cuenta. Los códigos de acción son los declarados por la marca
/// (empezar/pausar/base), para escribir solo lo que ella expone.
public struct VacuumState: Codable, Equatable, Sendable {
    public var code: String?
    public var estado: String?
    public var bateria: Double?
    public var succion: String?
    public var succiones: [String]
    public var codigoSuccion: String?
    public var agua: String?
    public var codigoEmpezar: String?
    public var codigoPausar: String?
    public var codigoBase: String?
    public init(code: String? = nil, estado: String? = nil,
                bateria: Double? = nil, succion: String? = nil,
                succiones: [String] = [], codigoSuccion: String? = nil,
                agua: String? = nil, codigoEmpezar: String? = nil,
                codigoPausar: String? = nil, codigoBase: String? = nil) {
        self.code = code; self.estado = estado; self.bateria = bateria
        self.succion = succion; self.succiones = succiones
        self.codigoSuccion = codigoSuccion; self.agua = agua
        self.codigoEmpezar = codigoEmpezar; self.codigoPausar = codigoPausar
        self.codigoBase = codigoBase
    }
}

/// Panel de alarma (Ring Alarm, concentrador Aqara/Xiaomi, Tuya):
/// modos de armado declarados y estado, como el dominio
/// alarm_control_panel de Home Assistant (fuente de hechos, Apache-2.0;
/// implementación propia). Desarmar puede exigir código: la interfaz
/// lo pide, nunca lo guarda.
public struct AlarmState: Codable, Equatable, Sendable {
    public var code: String?
    /// desarmada, armada_hogar, armada_ausente, armada_noche,
    /// disparada, armando, pendiente… tal como lo declare la marca.
    public var estado: String?
    public var modos: [String]
    public var codigoModo: String?
    public var requiereCodigo: Bool
    public init(code: String? = nil, estado: String? = nil,
                modos: [String] = [], codigoModo: String? = nil,
                requiereCodigo: Bool = false) {
        self.code = code; self.estado = estado; self.modos = modos
        self.codigoModo = codigoModo; self.requiereCodigo = requiereCodigo
    }
}

/// Reproductor (altavoz/TV): volumen y silencio tipados, fuente y
/// reproducción si la cuenta los declara. Sustituye el volumen
/// genérico suelto en las familias altavoz y televisión.
public struct MediaPlayerState: Codable, Equatable, Sendable {
    public var code: String?
    public var volumen: Double?
    public var rangoVolumen: ClosedRange<Double>?
    public var codigoVolumen: String?
    public var silencio: Bool?
    public var codigoSilencio: String?
    public var reproduciendo: Bool?
    public var fuente: String?
    public var fuentes: [String]
    public var codigoFuente: String?
    public init(code: String? = nil, volumen: Double? = nil,
                rangoVolumen: ClosedRange<Double>? = nil,
                codigoVolumen: String? = nil, silencio: Bool? = nil,
                codigoSilencio: String? = nil,
                reproduciendo: Bool? = nil, fuente: String? = nil,
                fuentes: [String] = [], codigoFuente: String? = nil) {
        self.code = code; self.volumen = volumen
        self.rangoVolumen = rangoVolumen; self.codigoVolumen = codigoVolumen
        self.silencio = silencio; self.codigoSilencio = codigoSilencio
        self.reproduciendo = reproduciendo; self.fuente = fuente
        self.fuentes = fuentes; self.codigoFuente = codigoFuente
    }
}

/// Sirena de cámara, concentrador o alarma, con duración si se declara.
public struct SirenState: Codable, Equatable, Sendable {
    public var code: String?
    public var encendida: Bool?
    public var codigo: String?
    public var duracionSegundos: Double?
    public init(code: String? = nil, encendida: Bool? = nil,
                codigo: String? = nil, duracionSegundos: Double? = nil) {
        self.code = code; self.encendida = encendida; self.codigo = codigo
        self.duracionSegundos = duracionSegundos
    }
}

/// Capacidad que la cuenta declara y House Control aún no sabe
/// interpretar: se conserva en solo lectura y se avisa en pantalla con
/// su código y tipo, nunca se oculta ni se le inventa un comando. Es la
/// salida genérica para un producto o un registro nuevo (p. ej. un
/// filemap 4HEAT sin confirmar).
public struct CapacidadExtra: Codable, Equatable, Sendable {
    public var codigo: String
    public var tipo: String
    public init(codigo: String, tipo: String) {
        self.codigo = codigo
        self.tipo = tipo
    }
}

/// Medida técnica de una caldera tal como la declara su cuenta:
/// presión, temperatura de humos, depresión, ACS/buffer o la que sea,
/// con su código, valor y unidad. Sin código conocido no se le pone
/// nombre inventado: se enseña el código declarado.
public struct MedidaTecnicaCaldera: Codable, Equatable, Sendable {
    public var codigo: String
    public var valor: Double?
    public var unidad: String?
    public init(codigo: String, valor: Double? = nil,
                unidad: String? = nil) {
        self.codigo = codigo
        self.valor = valor
        self.unidad = unidad
    }
}

/// Especificación de la familia caldera como tipo completo, no como
/// variante de termostato: combustión (encendida, estado, alarma o
/// bloqueo), consigna principal con su rango declarado, nivel de
/// potencia de combustión con su rango o sus valores declarados,
/// circuitos de agua (calefacción, ACS/tanque, zona) y medidas
/// técnicas. Cada campo existe solo si la cuenta lo declara; lo no
/// declarado queda nil/vacío y la interfaz no ofrece ese control ni
/// enseña un rango inventado. No lleva acciones propias: escribir usa
/// las acciones ya existentes (encendido confirmado, consigna, modo,
/// circuito y genérico con el código declarado de potencia), sin
/// inventar payload de ninguna marca.
public struct EstadoCaldera: Codable, Equatable, Sendable {
    /// Encendido declarado (ignición/extinción), no «en marcha»: una
    /// caldera encendida puede estar en espera, encendiendo o enfriando.
    public var encendida: Bool?
    /// Estado de funcionamiento tal como lo nombra la cuenta
    /// (encendiendo, en marcha, bloqueo, enfriando…), si lo declara.
    public var estado: String?
    public var temperaturaActual: Double?
    /// Unidad solo si la cuenta la declara; sin declaración la
    /// pantalla enseña el número sin unidad, nunca «°C» impuesto.
    public var unidadTemperatura: String?
    /// Consigna principal (ambiente en estufa de aire, agua en hydro).
    public var consigna: Double?
    /// Unidad de la consigna solo si la cuenta la declara.
    public var unidadConsigna: String?
    /// Rango de la consigna solo si la cuenta lo declara.
    public var rangoConsigna: ClosedRange<Double>?
    public var modo: String?
    public var modos: [String]
    /// Nivel de potencia de combustión: código declarado por la marca
    /// (papel `powerLevel` en 4HEAT), valor numérico o texto, rango o
    /// valores declarados (p. ej. 1–5/Auto) y si se puede escribir.
    public var potenciaCodigo: String?
    public var potenciaValor: Double?
    public var potenciaTexto: String?
    public var potenciaRango: ClosedRange<Double>?
    public var potenciaValores: [String]
    public var potenciaEscribible: Bool
    /// Alarma o bloqueo declarado, en solo lectura: desbloquear exige
    /// una vía constatada de la marca y nunca se deduce de este dato.
    public var alarma: Bool?
    public var alarmaTexto: String?
    /// Circuitos de agua declarados (calefacción, ACS/tanque, zona).
    public var circuitos: [ClimateCircuitState]
    /// Medidas técnicas declaradas (presión, humos, ACS/buffer…).
    public var medidasTecnicas: [MedidaTecnicaCaldera]
    /// La cuenta no confirmó el mapa de parámetros de la placa
    /// (filemap en 4HEAT): todo queda en solo lectura y no se ofrece
    /// encendido ni ajuste alguno, aunque lleguen valores crudos.
    public var sinMapaConfirmado: Bool
    /// Cuándo se leyó este estado de la cuenta con éxito, si el
    /// proveedor lo declara. Es fecha de lectura, no fecha de la
    /// placa ni garantía de que el módulo siga en línea: sin ella
    /// no se enseña fecha alguna junto al estado actual.
    public var fechaLectura: Date?
    public init(encendida: Bool? = nil, estado: String? = nil,
                temperaturaActual: Double? = nil,
                unidadTemperatura: String? = nil,
                consigna: Double? = nil,
                unidadConsigna: String? = nil,
                rangoConsigna: ClosedRange<Double>? = nil,
                modo: String? = nil, modos: [String] = [],
                potenciaCodigo: String? = nil,
                potenciaValor: Double? = nil,
                potenciaTexto: String? = nil,
                potenciaRango: ClosedRange<Double>? = nil,
                potenciaValores: [String] = [],
                potenciaEscribible: Bool = false,
                alarma: Bool? = nil, alarmaTexto: String? = nil,
                circuitos: [ClimateCircuitState] = [],
                medidasTecnicas: [MedidaTecnicaCaldera] = [],
                sinMapaConfirmado: Bool = false,
                fechaLectura: Date? = nil) {
        self.encendida = encendida
        self.estado = estado
        self.temperaturaActual = temperaturaActual
        self.unidadTemperatura = unidadTemperatura
        self.consigna = consigna
        self.unidadConsigna = unidadConsigna
        self.rangoConsigna = rangoConsigna
        self.modo = modo
        self.modos = modos
        self.potenciaCodigo = potenciaCodigo
        self.potenciaValor = potenciaValor
        self.potenciaTexto = potenciaTexto
        self.potenciaRango = potenciaRango
        self.potenciaValores = potenciaValores
        self.potenciaEscribible = potenciaEscribible
        self.alarma = alarma
        self.alarmaTexto = alarmaTexto
        self.circuitos = circuitos
        self.medidasTecnicas = medidasTecnicas
        self.sinMapaConfirmado = sinMapaConfirmado
        self.fechaLectura = fechaLectura
    }

    /// Alarma afirmativa declarada por la cuenta. Un texto de alarma
    /// sin sí/no no basta para afirmar que está bloqueada: puede ser
    /// un código o un estado neutro y se enseña tal cual, sin rojo.
    public var enAlarma: Bool { alarma == true }

    /// Alarma en una frase, solo con lo declarado: el sí/no y, si la
    /// cuenta da además código o texto, ese dato tal cual, sin
    /// traducirlo a un significado que no consta. Sin dato, `nil`.
    public var textoAlarma: String? {
        if alarma == true {
            if let alarmaTexto, !alarmaTexto.isEmpty {
                return "bloqueada o en alarma · \(alarmaTexto)"
            }
            return "bloqueada o en alarma"
        }
        if alarma == false { return "sin alarma" }
        if let alarmaTexto, !alarmaTexto.isEmpty {
            return "alarma: \(alarmaTexto)"
        }
        return nil
    }

    /// Resumen para la fila del listado, sin abrir la caldera: estado
    /// tal como lo nombra la cuenta, temperatura y consigna con la
    /// unidad solo si se declara (sin declaración, número sin unidad,
    /// nunca «°C» impuesto) y potencia declarada. La alarma no va
    /// aquí: la fila la enseña aparte para que no quede truncada
    /// entre el resto del resumen.
    public var resumenListado: [String] {
        var partes: [String] = []
        if let estado, !estado.isEmpty { partes.append(estado) }
        if let temperaturaActual {
            partes.append(Self.numero(temperaturaActual,
                                      unidad: unidadTemperatura))
        }
        if let consigna {
            partes.append("consigna "
                + Self.numero(consigna, unidad: unidadConsigna))
        }
        if potenciaCodigo != nil {
            if let potenciaTexto, !potenciaTexto.isEmpty {
                partes.append("potencia \(potenciaTexto)")
            } else if let potenciaValor {
                partes.append("potencia "
                    + Self.numero(potenciaValor, unidad: nil))
            }
        }
        if sinMapaConfirmado { partes.append("solo lectura") }
        return partes
    }

    private static func numero(_ valor: Double,
                               unidad: String?) -> String {
        let texto = valor.formatted(
            .number.precision(.fractionLength(0...1)))
        if let unidad, !unidad.isEmpty { return "\(texto) \(unidad)" }
        return texto
    }

    /// Si hay algo que enseñar: una caldera sin ninguna capacidad
    /// declarada no enseña una sección vacía; sus capacidades extra,
    /// si las hay, se avisan aparte.
    public var tieneContenido: Bool {
        encendida != nil || estado != nil || temperaturaActual != nil
            || consigna != nil || modo != nil || !modos.isEmpty
            || potenciaCodigo != nil || alarma != nil
            || alarmaTexto != nil || !circuitos.isEmpty
            || !medidasTecnicas.isEmpty || sinMapaConfirmado
    }
}

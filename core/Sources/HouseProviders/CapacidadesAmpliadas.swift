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

extension ApplianceState {
    /// Fusión de fragmentos que llegan en capacidades separadas
    /// (Xiaomi declara tiempo restante y puerta en propiedades
    /// distintas, cada una su `.appliance`): el primer valor
    /// declarado de cada campo manda, los compartimentos se unen
    /// por id y nada declarado se pierde por llegar en dos piezas.
    public func fusionado(con otro: ApplianceState) -> ApplianceState {
        var resultado = self
        if resultado.code == nil { resultado.code = otro.code }
        if resultado.program == nil { resultado.program = otro.program }
        if resultado.availablePrograms.isEmpty {
            resultado.availablePrograms = otro.availablePrograms
        }
        if resultado.phase == nil { resultado.phase = otro.phase }
        if resultado.remainingSeconds == nil {
            resultado.remainingSeconds = otro.remainingSeconds
        }
        if resultado.isRunning == nil {
            resultado.isRunning = otro.isRunning
        }
        if resultado.isPaused == nil { resultado.isPaused = otro.isPaused }
        resultado.canPause = resultado.canPause || otro.canPause
        resultado.canResume = resultado.canResume || otro.canResume
        if resultado.doorOpen == nil { resultado.doorOpen = otro.doorOpen }
        for compartimento in otro.compartments
        where !resultado.compartments.contains(
            where: { $0.id == compartimento.id }) {
            resultado.compartments.append(compartimento)
        }
        if resultado.consumption == nil {
            resultado.consumption = otro.consumption
            resultado.consumptionUnit = otro.consumptionUnit
        }
        return resultado
    }

    /// Estado en una frase, solo con lo declarado: en pausa manda
    /// sobre en marcha y la fase declarada se enseña tal cual.
    public var textoEstado: String? {
        if isPaused == true { return "en pausa" }
        if let phase, !phase.isEmpty { return phase }
        if isRunning == true { return "en marcha" }
        if isRunning == false { return "parado" }
        return nil
    }

    /// Tiempo restante legible («1 h 05 min», «42 min»): solo si la
    /// cuenta declara los segundos; sin declaración, nil.
    public var textoRestante: String? {
        guard let remainingSeconds, remainingSeconds > 0 else {
            return nil
        }
        let minutos = Int((remainingSeconds / 60).rounded())
        if minutos >= 60 {
            return "\(minutos / 60) h "
                + String(format: "%02d min", minutos % 60)
        }
        return "\(max(minutos, 1)) min"
    }

    /// Resumen para la fila del listado: programa, estado, tiempo
    /// restante y compartimentos con su temperatura declarada
    /// (unidad solo si se declara; sin ella, número a secas).
    public var resumenListado: [String] {
        var partes: [String] = []
        if let program, !program.isEmpty { partes.append(program) }
        if let textoEstado { partes.append(textoEstado) }
        if let textoRestante {
            partes.append("quedan \(textoRestante)")
        }
        if doorOpen == true { partes.append("puerta abierta") }
        for compartimento in compartments {
            guard let actual = compartimento.current else { continue }
            let numero = actual.formatted(
                .number.precision(.fractionLength(0...1)))
            let unidad = compartimento.unit.flatMap {
                $0.isEmpty ? nil : " \($0)"
            } ?? ""
            partes.append(
                "\(compartimento.name ?? compartimento.id) "
                + "\(numero)\(unidad)")
        }
        return partes
    }
}

/// Clima como tipo completo cuando la cuenta no declara termostato
/// tipado (aire acondicionado SmartThings: modo y velocidad de
/// ventilador como genéricos crudos en «Más controles»): modo de
/// funcionamiento y modo de ventilador agrupados con sus valores
/// declarados y su código de escritura. Sin estos papeles no hay
/// `EstadoClima` y la sección Clima sigue siendo la del termostato
/// o los circuitos, como hasta ahora.
public struct EstadoClima: Codable, Equatable, Sendable {
    public var modo: String?
    public var modos: [String]
    public var codigoModo: String?
    public var modoEscribible: Bool
    public var modoVentilador: String?
    public var modosVentilador: [String]
    public var codigoModoVentilador: String?
    public var modoVentiladorEscribible: Bool
    public init(modo: String? = nil, modos: [String] = [],
                codigoModo: String? = nil, modoEscribible: Bool = false,
                modoVentilador: String? = nil,
                modosVentilador: [String] = [],
                codigoModoVentilador: String? = nil,
                modoVentiladorEscribible: Bool = false) {
        self.modo = modo; self.modos = modos
        self.codigoModo = codigoModo; self.modoEscribible = modoEscribible
        self.modoVentilador = modoVentilador
        self.modosVentilador = modosVentilador
        self.codigoModoVentilador = codigoModoVentilador
        self.modoVentiladorEscribible = modoVentiladorEscribible
    }

    public var tieneContenido: Bool {
        codigoModo != nil || codigoModoVentilador != nil
    }

    /// Modo legible: traducción solo de valores conocidos de
    /// termostato/aire; otro valor se enseña tal cual lo declara
    /// la cuenta. El valor enviado no cambia.
    public static func nombreModo(_ modo: String) -> String {
        switch modo.lowercased() {
        case "heat", "heating": return "calefacción"
        case "cool", "cooling": return "frío"
        case "auto", "automatic": return "automático"
        case "dry", "dehumidify", "dehumidification":
            return "deshumidificar"
        case "fanonly", "fan_only", "fan": return "solo ventilador"
        case "off": return "apagado"
        case "eco": return "eco"
        case "sleep": return "noche"
        case "turbo", "powerful": return "turbo"
        case "quiet", "silent": return "silencioso"
        case "low": return "bajo"
        case "medium", "mid": return "medio"
        case "high": return "alto"
        case "emergency heat", "auxheatonly": return "calor de emergencia"
        default: return modo
        }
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

/// Control de cámara que llega como genérico con su código declarado
/// (grabación y patrulla Tuya, sensibilidades, imagen invertida,
/// indicador, modos Xiaomi…): se agrupa en la especificación de
/// cámara con su papel, su valor y su rango o valores declarados, en
/// vez de quedar suelto en «Más controles» sin contexto. Solo entra
/// con código exacto conocido; cualquier otro genérico sigue genérico.
public struct ControlCamara: Codable, Equatable, Sendable {
    public enum Papel: String, Codable, Equatable, Sendable {
        case privacidad, visionNocturna, deteccionMovimiento, grabacion
        case modoGrabacion, seguimiento, patrulla, imagenInvertida
        case indicador, deteccionSonido, sensibilidadMovimiento
        case sensibilidadSonido, sensibilidadDeteccion, almacenamiento
        case tapaFisica, zonaPrivacidad, marcaHora, rangoDinamico
        case correccionDistorsion, intervaloAvisos, horarioDeteccion
        case grabacionRestante, captura, activa, grabacionesDisponibles

        /// Título visible en español, el mismo sea la marca que sea.
        public var titulo: String {
            switch self {
            case .privacidad: return "Privacidad"
            case .visionNocturna: return "Visión nocturna"
            case .deteccionMovimiento: return "Detección de movimiento"
            case .grabacion: return "Grabación"
            case .modoGrabacion: return "Modo de grabación"
            case .seguimiento: return "Seguimiento"
            case .patrulla: return "Patrulla"
            case .imagenInvertida: return "Girar la imagen"
            case .indicador: return "LED de estado"
            case .deteccionSonido: return "Detección de sonido"
            case .sensibilidadMovimiento:
                return "Sensibilidad de movimiento"
            case .sensibilidadSonido: return "Sensibilidad de sonido"
            case .sensibilidadDeteccion:
                return "Sensibilidad de detección"
            case .almacenamiento: return "Grabación en"
            case .tapaFisica: return "Tapa física de la lente"
            case .zonaPrivacidad: return "Zona de privacidad"
            case .marcaHora: return "Marca de hora en la imagen"
            case .rangoDinamico: return "Rango dinámico amplio"
            case .correccionDistorsion:
                return "Corrección de distorsión"
            case .intervaloAvisos: return "Intervalo entre avisos"
            case .horarioDeteccion: return "Horario de detección"
            case .grabacionRestante:
                return "Grabación restante en la tarjeta"
            case .captura: return "Captura de la cámara"
            case .activa: return "Cámara activa"
            case .grabacionesDisponibles:
                return "Grabaciones disponibles"
            }
        }

        /// Papel de un código declarado, por su último tramo
        /// («siid:piid:night-shot» y «basic_nightvision» son lo
        /// mismo). Nil si el código no es de cámara conocido: no se
        /// agrupa por parecido ni se le inventa un papel.
        public static func de(codigo: String) -> Papel? {
            let tramo = codigo.split(separator: ":").last
                .map(String.init) ?? codigo
            switch tramo {
            // «privacy_mode» es el campo que declara la cámara
            // Tapo (SMART escribible tipado; IOT solo lectura).
            case "basic_private", "privacy", "private_switch",
                 "privacy_mode":
                return .privacidad
            case "basic_nightvision", "nightvision_mode", "night-shot":
                return .visionNocturna
            case "motion_switch", "motion-detection",
                 "motion_detection":
                return .deteccionMovimiento
            case "record_switch": return .grabacion
            // La cuenta declara mostrar grabaciones del
            // dispositivo (Ring `features.show_recordings`): no
            // es «grabando ahora» ni un interruptor, es si hay
            // grabaciones que reproducir.
            case "ring_show_recordings":
                return .grabacionesDisponibles
            case "recording-mode": return .modoGrabacion
            case "motion_tracking", "human_tracking",
                 "tracking_switch", "auto_tracking",
                 "human-tracking", "motion-tracking":
                return .seguimiento
            case "cruise_switch": return .patrulla
            case "basic_flip", "image-rollover": return .imagenInvertida
            case "basic_indicator", "indicator-light": return .indicador
            case "decibel_switch": return .deteccionSonido
            case "motion_sensitivity": return .sensibilidadMovimiento
            case "decibel_sensitivity": return .sensibilidadSonido
            case "detection-sensitivity": return .sensibilidadDeteccion
            case "record_storage": return .almacenamiento
            // «lens_mask» es el campo que declara la cámara Tapo
            // (en solo lectura: no consta que sea el que se
            // escribe, así que nunca nace escribible de aquí).
            case "physical-mask", "lens_mask": return .tapaFisica
            case "region-privacy-switch": return .zonaPrivacidad
            case "time-watermark": return .marcaHora
            case "wdr-mode": return .rangoDinamico
            case "image-distortion-correction":
                return .correccionDistorsion
            case "alarm-interval": return .intervaloAvisos
            case "motion-detection-start-time",
                 "motion-detection-end-time":
                return .horarioDeteccion
            case "remaining-recording-duration":
                return .grabacionRestante
            case "P2PCaptureEnabled": return .captura
            case "CameraActiveStatus": return .activa
            default: return nil
            }
        }
    }

    public var papel: Papel
    /// Código tal como lo declara la marca: es el que se envía al
    /// escribir, sin traducir ni recortar.
    public var codigo: String
    public var valorBool: Bool?
    public var valorNumero: Double?
    /// Rango solo si la cuenta lo declara; sin rango no se ofrece
    /// deslizador con recorrido inventado.
    public var rango: ClosedRange<Double>?
    public var unidad: String?
    public var valorTexto: String?
    /// Valores enumerados declarados (auto/on/off, sd/cloud…).
    public var valores: [String]
    public var escribible: Bool
    public init(papel: Papel, codigo: String, valorBool: Bool? = nil,
                valorNumero: Double? = nil,
                rango: ClosedRange<Double>? = nil, unidad: String? = nil,
                valorTexto: String? = nil, valores: [String] = [],
                escribible: Bool = false) {
        self.papel = papel; self.codigo = codigo
        self.valorBool = valorBool; self.valorNumero = valorNumero
        self.rango = rango; self.unidad = unidad
        self.valorTexto = valorTexto; self.valores = valores
        self.escribible = escribible
    }

    /// Recorrido declarado en una frase («0…300 s»), solo si la
    /// cuenta declara rango; sin rango no hay recorrido que
    /// enseñar y no se inventa uno a partir del valor actual.
    public var textoRango: String? {
        // Un rango con extremos no finitos no es un recorrido
        // declarado enseñable: sin recorrido, no «nan…inf».
        guard let rango, rango.lowerBound.isFinite,
              rango.upperBound.isFinite else { return nil }
        func numero(_ valor: Double) -> String {
            valor.formatted(.number.precision(.fractionLength(0...2)))
        }
        var texto = numero(rango.lowerBound) + "…"
            + numero(rango.upperBound)
        if let unidad, !unidad.isEmpty { texto += " " + unidad }
        return texto
    }
}

/// Especificación de la familia cámara como tipo completo, no como
/// tupla de interruptores: privacidad, visión nocturna, detección de
/// movimiento y grabación con lo que la cuenta declara de cada una,
/// PTZ por ejes con sus rangos declarados y posiciones, seguimiento,
/// intercomunicación, detecciones declaradas, instantánea e
/// historial de eventos si la cuenta los ofrece, eventos recientes
/// con fecha, presencia/movimiento actual si se declara, batería y
/// el resto de controles de cámara agrupados por papel con su rango
/// o valores. Vale igual para una cámara y para una mirilla/timbre
/// (`esMirilla`): misma pantalla, más o menos capacidades. Cada
/// campo existe solo si la cuenta lo declara; lo no declarado queda
/// nil/vacío y la interfaz no ofrece ese control ni enseña un rango
/// inventado. No lleva acciones propias: escribir usa las acciones
/// ya existentes (privacidad, nocturna, movimiento, seguimiento,
/// PTZ y genérico con el código declarado), sin inventar payload de
/// ninguna marca.
public struct EstadoCamara: Codable, Equatable, Sendable {
    public var esMirilla: Bool
    /// La cuenta declara control de privacidad aunque su valor aún
    /// no conste: se enseña «sin dato», no se oculta ni se finge.
    public var privacidadDeclarada: Bool
    public var privacidad: Bool?
    public var visionNocturna: Bool?
    public var deteccionMovimiento: Bool?
    /// Grabación declarada (la cuenta dice que graba); el
    /// interruptor, si lo hay, va en `controles` como papel
    /// grabación con su código escribible.
    public var grabacion: Bool?
    public var seguimiento: Bool?
    /// La cuenta declara giro/inclinación aunque no detalle ejes:
    /// no se inventan ejes ni rangos a partir de este sí.
    public var giroDeclarado: Bool
    public var ptz: PTZState?
    public var intercom: IntercomState?
    /// Detecciones declaradas: persona, vehículo, paquete, animal…
    public var detecciones: [String]
    public var automatizaciones: [DeviceAutomation]
    /// La cuenta ofrece instantánea / historial de eventos /
    /// eventos activos ahora mismo / timbre interior. Solo se
    /// ofrece cada botón cuando el proveedor lo declara.
    public var instantanea: Bool
    public var historialEventos: Bool
    public var eventosActivos: Bool
    public var timbre: Bool
    /// Eventos recientes ya leídos con su fecha real, si la cuenta
    /// los dio en el listado; vacío no afirma que no haya eventos.
    public var eventosRecientes: [DoorEvent]
    /// Presencia/movimiento actual declarado por la propia cámara,
    /// con su fecha si la cuenta la da.
    public var presencia: PresenceState?
    public var bateria: Double?
    public var bateriaDeclarada: Bool
    /// Controles de cámara agrupados por papel, con rango o valores
    /// declarados. No repiten privacidad/nocturna/movimiento/
    /// seguimiento ya representados arriba salvo que traigan el
    /// código escribible o el modo enumerado que arriba no cabe.
    public var controles: [ControlCamara]
    /// Cuándo se leyó este estado de la cuenta con éxito, si el
    /// proveedor lo declara. Es fecha de lectura, no fecha del
    /// último evento ni garantía de que siga en línea.
    public var fechaLectura: Date?
    public init(esMirilla: Bool = false, privacidadDeclarada: Bool = false,
                privacidad: Bool? = nil, visionNocturna: Bool? = nil,
                deteccionMovimiento: Bool? = nil,
                grabacion: Bool? = nil, seguimiento: Bool? = nil,
                giroDeclarado: Bool = false, ptz: PTZState? = nil, intercom: IntercomState? = nil,
                detecciones: [String] = [],
                automatizaciones: [DeviceAutomation] = [],
                instantanea: Bool = false, historialEventos: Bool = false,
                eventosActivos: Bool = false, timbre: Bool = false,
                eventosRecientes: [DoorEvent] = [],
                presencia: PresenceState? = nil,
                bateria: Double? = nil, bateriaDeclarada: Bool = false,
                controles: [ControlCamara] = [],
                fechaLectura: Date? = nil) {
        self.esMirilla = esMirilla
        self.privacidadDeclarada = privacidadDeclarada
        self.privacidad = privacidad
        self.visionNocturna = visionNocturna
        self.deteccionMovimiento = deteccionMovimiento
        self.grabacion = grabacion
        self.seguimiento = seguimiento
        self.giroDeclarado = giroDeclarado
        self.ptz = ptz
        self.intercom = intercom
        self.detecciones = detecciones
        self.automatizaciones = automatizaciones
        self.instantanea = instantanea
        self.historialEventos = historialEventos
        self.eventosActivos = eventosActivos
        self.timbre = timbre
        self.eventosRecientes = eventosRecientes
        self.presencia = presencia
        // Batería fuera de 0…100 o no finita no es un nivel que
        // conste: queda declarada sin valor («sin dato»).
        self.bateria = bateria.flatMap {
            $0.isFinite && (0...100).contains($0) ? $0 : nil
        }
        self.bateriaDeclarada = bateriaDeclarada
        self.controles = controles
        self.fechaLectura = fechaLectura
    }

    /// Si hay algo que enseñar: una cámara sin ninguna capacidad
    /// declarada no enseña una sección vacía; sus capacidades
    /// extra, si las hay, se avisan aparte.
    public var tieneContenido: Bool {
        privacidadDeclarada || privacidad != nil
            || visionNocturna != nil || deteccionMovimiento != nil
            || grabacion != nil || seguimiento != nil || giroDeclarado
            || ptz != nil
            || intercom != nil || !detecciones.isEmpty
            || !automatizaciones.isEmpty || instantanea
            || historialEventos || eventosActivos || timbre
            || !eventosRecientes.isEmpty || presencia != nil
            || bateriaDeclarada || !controles.isEmpty
    }

    /// Control agrupado de un papel, si la cuenta lo declara.
    public func control(_ papel: ControlCamara.Papel) -> ControlCamara? {
        controles.first { $0.papel == papel }
    }

    /// El evento reciente más nuevo con fecha, si la cuenta dio
    /// alguno. Sin eventos leídos no se afirma «sin eventos».
    public var ultimoEvento: DoorEvent? {
        eventosRecientes.max { $0.date < $1.date }
    }

    /// Historial de eventos en una frase, solo si la cuenta lo
    /// declara o ya dio eventos con fecha: con eventos leídos se
    /// cuentan y se nombra el último; declarado sin eventos
    /// leídos es «sin dato», nunca «sin eventos» (puede no haberse
    /// leído aún o no guardarlos el plan de la marca). Sin
    /// declaración ni eventos es nil y la fila no aparece: no se
    /// promete un historial que la cámara no ofrece.
    public var textoHistorial: String? {
        guard historialEventos || !eventosRecientes.isEmpty
        else { return nil }
        guard let ultimo = ultimoEvento else { return "sin dato" }
        let cuantos = eventosRecientes.count == 1
            ? "1 evento leído"
            : "\(eventosRecientes.count) eventos leídos"
        return cuantos + " · último: "
            + Self.textoEvento(ultimo.kind).lowercased() + " "
            + ultimo.date.formatted(
                date: .abbreviated, time: .shortened)
    }

    /// Tipo de evento en español; lo no conocido no enseña el
    /// código crudo de la marca ni se le inventa un significado.
    public static func textoEvento(_ tipo: String) -> String {
        switch tipo.lowercased() {
        case "ding": return "Han llamado al timbre"
        case "motion": return "Movimiento detectado"
        case "button": return "Botón pulsado"
        case "person": return "Persona detectada"
        case "vehicle": return "Vehículo detectado"
        case "package": return "Paquete detectado"
        case "animal": return "Animal detectado"
        case "intercom_unlock": return "Apertura de puerta"
        default: return "Otro evento"
        }
    }

    /// Tipo de detección declarada en español; el código crudo de
    /// la marca no se enseña y lo no conocido no gana un
    /// significado inventado («otra detección»).
    public static func textoDeteccion(_ tipo: String) -> String {
        switch tipo.lowercased() {
        case "person", "human", "persona": return "persona"
        case "vehicle", "car", "vehiculo", "vehículo":
            return "vehículo"
        case "package", "paquete": return "paquete"
        case "animal": return "animal"
        case "pet", "mascota": return "mascota"
        case "motion", "movimiento": return "movimiento"
        case "sound", "sonido": return "sonido"
        case "baby_crying", "llanto": return "llanto de bebé"
        default: return "otra detección"
        }
    }

    /// Detecciones declaradas ya legibles y sin repetir: dos
    /// códigos que dicen lo mismo no se enseñan dos veces.
    public var deteccionesTexto: [String] {
        var vistas: [String] = []
        for deteccion in detecciones {
            let texto = Self.textoDeteccion(deteccion)
            if !vistas.contains(texto) { vistas.append(texto) }
        }
        return vistas
    }

    /// Intercomunicación declarada en una frase, sin botón: la
    /// sesión de audio no consta como acción en este cliente y
    /// no se ofrece un control que fallaría. Nil si la cuenta no
    /// declara intercomunicación.
    public var textoIntercomunicacion: String? {
        guard let intercom else { return nil }
        switch intercom.session {
        case .unavailable:
            return "no disponible ahora"
        case .connecting:
            return "conectando"
        case .active:
            return intercom.canTalk
                ? "en llamada, hablar y escuchar"
                : "en llamada, solo escuchar"
        case .idle:
            return intercom.canTalk
                ? "hablar y escuchar" : "solo escuchar"
        }
    }

    /// Ejes de giro declarados en una frase. Giro declarado sin
    /// ejes detallados se dice tal cual, sin inventar ejes ni
    /// botones; sin giro declarado es nil y no aparece.
    public var textoGiro: String? {
        if let ptz {
            var ejes: [String] = []
            if ptz.canPan { ejes.append("gira") }
            if ptz.canTilt { ejes.append("se inclina") }
            if ptz.canZoom { ejes.append("acerca la imagen") }
            return ejes.isEmpty
                ? "sin ejes de giro declarados"
                : ejes.joined(separator: " y ")
        }
        return giroDeclarado
            ? "giro declarado, ejes sin dato" : nil
    }

    /// Recorrido PTZ declarado: giro e inclinación en grados y
    /// zoom sin unidad inventada (su rango no son grados).
    /// Solo entran los rangos que la cuenta declara.
    public var textoRecorridoPTZ: String? {
        guard let ptz else { return nil }
        func numero(_ valor: Double) -> String {
            valor.formatted(.number.precision(.fractionLength(0...1)))
        }
        var partes: [String] = []
        if let rango = ptz.panRange {
            partes.append("giro " + numero(rango.lowerBound)
                + "°…" + numero(rango.upperBound) + "°")
        }
        if let rango = ptz.tiltRange {
            partes.append("inclinación " + numero(rango.lowerBound)
                + "°…" + numero(rango.upperBound) + "°")
        }
        if let rango = ptz.zoomRange {
            partes.append("zoom " + numero(rango.lowerBound)
                + "…" + numero(rango.upperBound))
        }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    /// El actual en una frase, solo con lo declarado y conocido:
    /// «En privado», «Viendo · grabando · detección de movimiento
    /// activada», «Movimiento detectado»… Lo desconocido no entra
    /// y sin nada conocido es nil («sin dato» lo dice la vista),
    /// nunca un «en directo» por defecto.
    public var resumenActual: String? {
        var partes: [String] = []
        if privacidad == true {
            partes.append("En privado")
        } else if privacidad == false {
            partes.append("Viendo")
        }
        if let ocupado = presencia?.occupied {
            partes.append(ocupado ? "hay alguien" : "sin nadie")
        }
        if grabacion == true
            || control(.grabacion)?.valorBool == true {
            partes.append("grabando")
        }
        if let movimiento = deteccionMovimiento {
            partes.append(movimiento
                ? "detección de movimiento activada"
                : "detección de movimiento desactivada")
        }
        if seguimiento == true { partes.append("con seguimiento") }
        if visionNocturna == true {
            partes.append("visión nocturna activada")
        }
        if control(.deteccionSonido)?.valorBool == true {
            partes.append("detección de sonido activada")
        }
        if control(.patrulla)?.valorBool == true {
            partes.append("de patrulla")
        }
        if control(.tapaFisica)?.valorBool == true {
            partes.append("tapa de la lente cerrada")
        }
        // Desactivada manda sobre el resto: no está viendo aunque
        // otros interruptores consten activados.
        if control(.activa)?.valorBool == false {
            return "Cámara desactivada"
                + (partes.isEmpty ? ""
                    : " · " + partes.joined(separator: " · "))
        }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    /// Resumen para la fila del listado, sin abrir la cámara: el
    /// actual narrativo, la batería si se declara y el último
    /// evento con su fecha si la cuenta lo dio.
    public var resumenListado: [String] {
        var partes: [String] = []
        if let resumenActual { partes.append(resumenActual) }
        if let bateria, bateria.isFinite,
           (0...100).contains(bateria) {
            partes.append("batería "
                + bateria.formatted(
                    .number.precision(.fractionLength(0...1))) + " %")
        } else if bateriaDeclarada {
            partes.append("batería sin dato")
        }
        if let ultimoEvento {
            partes.append(Self.textoEvento(ultimoEvento.kind)
                .lowercased() + " "
                + ultimoEvento.date.formatted(
                    date: .abbreviated, time: .shortened))
        }
        return partes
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

    /// Muestras dentro de un rango, ordenadas y sin duplicar la
    /// misma fecha: la cuenta puede devolverlas desordenadas o
    /// fuera del rango pedido, y ni el gráfico del día ni su
    /// resumen deben pintar una muestra de ayer o de mañana como
    /// si fuera de hoy. Ante dos valores con la misma fecha manda
    /// el último que la cuenta dio.
    public func muestras(
        desde: Date, hasta: Date
    ) -> [HistorySample] {
        var porFecha: [Date: HistorySample] = [:]
        for muestra in samples
        where muestra.date >= desde && muestra.date < hasta {
            porFecha[muestra.date] = muestra
        }
        return porFecha.values.sorted { $0.date < $1.date }
    }

    /// Resumen para iPhone y Mac, una sola vez: «1 muestra» en
    /// singular, nunca «1 muestras».
    public var textoResumen: String {
        textoResumen(de: samples)
    }

    /// Resumen solo de las muestras del rango (el día en la ficha
    /// del termómetro), con la hora real de cada extremo: un
    /// mínimo sin hora no dice cuándo hizo ese frío.
    public func textoResumen(desde: Date, hasta: Date) -> String {
        textoResumen(de: muestras(desde: desde, hasta: hasta),
                     conHora: true)
    }

    private func textoResumen(
        de muestras: [HistorySample], conHora: Bool = false
    ) -> String {
        // Sin muestras no hay mínimo ni máximo: no se inventa un 0.
        guard let minimo = muestras.min(by: { $0.value < $1.value }),
              let maximo = muestras.max(by: { $0.value < $1.value })
        else { return "sin muestras" }
        let unidad = unit ?? ""
        let cantidad = muestras.count == 1
            ? "1 muestra" : "\(muestras.count) muestras"
        func extremo(_ muestra: HistorySample) -> String {
            var texto = muestra.value.formatted(
                .number.precision(.fractionLength(0...2)))
                + " \(unidad)"
            if conHora {
                texto += " ("
                    + muestra.date.formatted(
                        date: .omitted, time: .shortened) + ")"
            }
            return texto
        }
        return "\(cantidad) · mínimo " + extremo(minimo)
            + " · máximo " + extremo(maximo)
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

/// Reproductor como tipo completo de las familias televisión y
/// altavoz, sin importar la marca: volumen y silencio tipados,
/// fuente/entrada con las declaradas, canal de TV, estado de
/// reproducción con las acciones declaradas y pista anterior/
/// siguiente. Cada campo existe solo si la cuenta lo declara; lo no
/// declarado queda nil/vacío y la interfaz no ofrece ese control ni
/// enseña un rango inventado. Sustituye el volumen genérico suelto
/// y el silencio crudo («muted»/«unmuted») en «Más controles»: la
/// escritura sigue yendo por las acciones genéricas con el código
/// declarado de cada papel, sin payload nuevo por marca.
public struct MediaPlayerState: Codable, Equatable, Sendable {
    public var code: String?
    public var volumen: Double?
    public var rangoVolumen: ClosedRange<Double>?
    public var codigoVolumen: String?
    /// Volumen escribible solo si la cuenta lo declara así; un
    /// volumen de solo lectura se enseña sin deslizador activo.
    public var volumenEscribible: Bool
    public var silencio: Bool?
    public var codigoSilencio: String?
    public var silencioEscribible: Bool
    /// Reproduciendo sí/no si la cuenta lo declara como booleano o
    /// se deduce de un estado de reproducción conocido; un estado
    /// desconocido no se convierte en sí/no.
    public var reproduciendo: Bool?
    /// Estado de reproducción tal como lo nombra la cuenta
    /// («playing», «paused»…), si lo declara en texto.
    public var estadoReproduccion: String?
    public var codigoReproduccion: String?
    /// Acciones de reproducción declaradas escribibles, con el
    /// valor que se envía («playing»/«paused»/«stopped»… o el que
    /// declare la marca): solo se ofrecen botones para estas.
    public var reproducciones: [String]
    public var fuente: String?
    public var fuentes: [String]
    public var codigoFuente: String?
    public var fuenteEscribible: Bool
    /// Canal de TV tal como lo declara la cuenta (número o texto).
    public var canal: String?
    public var codigoCanal: String?
    /// Código para pista anterior/siguiente si la cuenta declara
    /// ese control; el valor enviado es «previous»/«next» y cada
    /// proveedor lo traduce a su comando constatado.
    public var codigoPista: String?
    public init(code: String? = nil, volumen: Double? = nil,
                rangoVolumen: ClosedRange<Double>? = nil,
                codigoVolumen: String? = nil,
                volumenEscribible: Bool = true,
                silencio: Bool? = nil,
                codigoSilencio: String? = nil,
                silencioEscribible: Bool = true,
                reproduciendo: Bool? = nil,
                estadoReproduccion: String? = nil,
                codigoReproduccion: String? = nil,
                reproducciones: [String] = [],
                fuente: String? = nil,
                fuentes: [String] = [], codigoFuente: String? = nil,
                fuenteEscribible: Bool = true,
                canal: String? = nil, codigoCanal: String? = nil,
                codigoPista: String? = nil) {
        self.code = code; self.volumen = volumen
        self.rangoVolumen = rangoVolumen; self.codigoVolumen = codigoVolumen
        self.volumenEscribible = volumenEscribible
        self.silencio = silencio; self.codigoSilencio = codigoSilencio
        self.silencioEscribible = silencioEscribible
        self.reproduciendo = reproduciendo
        self.estadoReproduccion = estadoReproduccion
        self.codigoReproduccion = codigoReproduccion
        self.reproducciones = reproducciones
        self.fuente = fuente
        self.fuentes = fuentes; self.codigoFuente = codigoFuente
        self.fuenteEscribible = fuenteEscribible
        self.canal = canal; self.codigoCanal = codigoCanal
        self.codigoPista = codigoPista
    }

    private enum CodingKeys: String, CodingKey {
        case code, volumen, rangoVolumen, codigoVolumen
        case volumenEscribible, silencio, codigoSilencio
        case silencioEscribible, reproduciendo, estadoReproduccion
        case codigoReproduccion, reproducciones, fuente, fuentes
        case codigoFuente, fuenteEscribible, canal, codigoCanal
        case codigoPista
    }

    // Decodificación tolerante: un estado guardado antes de existir
    // canal/reproducción/pista no debe tumbar la lectura; lo nuevo
    // entra ausente, no inventado.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decodeIfPresent(String.self, forKey: .code)
        volumen = try container.decodeIfPresent(
            Double.self, forKey: .volumen)
        rangoVolumen = try container.decodeIfPresent(
            ClosedRange<Double>.self, forKey: .rangoVolumen)
        codigoVolumen = try container.decodeIfPresent(
            String.self, forKey: .codigoVolumen)
        volumenEscribible = try container.decodeIfPresent(
            Bool.self, forKey: .volumenEscribible) ?? true
        silencio = try container.decodeIfPresent(
            Bool.self, forKey: .silencio)
        codigoSilencio = try container.decodeIfPresent(
            String.self, forKey: .codigoSilencio)
        silencioEscribible = try container.decodeIfPresent(
            Bool.self, forKey: .silencioEscribible) ?? true
        reproduciendo = try container.decodeIfPresent(
            Bool.self, forKey: .reproduciendo)
        estadoReproduccion = try container.decodeIfPresent(
            String.self, forKey: .estadoReproduccion)
        codigoReproduccion = try container.decodeIfPresent(
            String.self, forKey: .codigoReproduccion)
        reproducciones = try container.decodeIfPresent(
            [String].self, forKey: .reproducciones) ?? []
        fuente = try container.decodeIfPresent(
            String.self, forKey: .fuente)
        fuentes = try container.decodeIfPresent(
            [String].self, forKey: .fuentes) ?? []
        codigoFuente = try container.decodeIfPresent(
            String.self, forKey: .codigoFuente)
        fuenteEscribible = try container.decodeIfPresent(
            Bool.self, forKey: .fuenteEscribible) ?? true
        canal = try container.decodeIfPresent(
            String.self, forKey: .canal)
        codigoCanal = try container.decodeIfPresent(
            String.self, forKey: .codigoCanal)
        codigoPista = try container.decodeIfPresent(
            String.self, forKey: .codigoPista)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(code, forKey: .code)
        try container.encodeIfPresent(volumen, forKey: .volumen)
        try container.encodeIfPresent(rangoVolumen, forKey: .rangoVolumen)
        try container.encodeIfPresent(codigoVolumen, forKey: .codigoVolumen)
        try container.encode(volumenEscribible, forKey: .volumenEscribible)
        try container.encodeIfPresent(silencio, forKey: .silencio)
        try container.encodeIfPresent(
            codigoSilencio, forKey: .codigoSilencio)
        try container.encode(
            silencioEscribible, forKey: .silencioEscribible)
        try container.encodeIfPresent(reproduciendo, forKey: .reproduciendo)
        try container.encodeIfPresent(
            estadoReproduccion, forKey: .estadoReproduccion)
        try container.encodeIfPresent(
            codigoReproduccion, forKey: .codigoReproduccion)
        try container.encode(reproducciones, forKey: .reproducciones)
        try container.encodeIfPresent(fuente, forKey: .fuente)
        try container.encode(fuentes, forKey: .fuentes)
        try container.encodeIfPresent(codigoFuente, forKey: .codigoFuente)
        try container.encode(fuenteEscribible, forKey: .fuenteEscribible)
        try container.encodeIfPresent(canal, forKey: .canal)
        try container.encodeIfPresent(codigoCanal, forKey: .codigoCanal)
        try container.encodeIfPresent(codigoPista, forKey: .codigoPista)
    }

    /// Si hay algo que enseñar: sin ningún papel declarado no se
    /// enseña una sección de reproductor vacía.
    public var tieneContenido: Bool {
        codigoVolumen != nil || volumen != nil
            || codigoSilencio != nil || silencio != nil
            || estadoReproduccion != nil || reproduciendo != nil
            || codigoReproduccion != nil || fuente != nil
            || codigoFuente != nil || canal != nil
            || codigoCanal != nil || codigoPista != nil
    }

    /// Estado de reproducción legible: traducción solo de los
    /// valores conocidos; otro valor se enseña tal cual lo declara
    /// la cuenta, sin traducirlo a un significado que no consta.
    public var textoReproduccion: String? {
        if let estadoReproduccion, !estadoReproduccion.isEmpty {
            switch estadoReproduccion.lowercased() {
            case "playing", "play": return "reproduciendo"
            case "paused", "pause": return "en pausa"
            case "stopped", "stop": return "detenido"
            case "fast forwarding", "fastforward", "fast_forward":
                return "avance rápido"
            case "rewinding", "rewind": return "retroceso rápido"
            case "buffering": return "cargando"
            default: return estadoReproduccion
            }
        }
        return reproduciendo.map { $0 ? "reproduciendo" : "en pausa" }
    }

    /// Fuente legible: «digitalTv» es la TV digital declarada por
    /// SmartThings; el resto (HDMI1, USB, bluetooth…) se enseña tal
    /// cual, que es como lo nombra la cuenta y el mando.
    public var textoFuente: String? {
        guard let fuente, !fuente.isEmpty else { return nil }
        return fuente == "digitalTv" ? "TV digital" : fuente
    }

    /// Resumen para la fila del listado, sin abrir la TV o el
    /// altavoz: fuente, canal, reproducción y volumen/silencio,
    /// solo con lo declarado. El encendido va aparte en la fila.
    public var resumenListado: [String] {
        var partes: [String] = []
        if let textoFuente { partes.append(textoFuente) }
        if let canal, !canal.isEmpty { partes.append("canal \(canal)") }
        if let textoReproduccion { partes.append(textoReproduccion) }
        if silencio == true {
            partes.append("silencio")
        } else if let volumen {
            // El volumen solo lleva «%» si su rango declarado es
            // 0–100; con otro rango (o sin rango) va el número a
            // secas, sin unidad supuesta.
            let texto = volumen.formatted(
                .number.precision(.fractionLength(0...0)))
            partes.append(rangoVolumen == 0...100
                ? "volumen \(texto) %" : "volumen \(texto)")
        }
        return partes
    }

    /// Fusión de papeles que llegan en capacidades separadas (una
    /// marca declara volumen en un punto y fuente en otro): el
    /// primer valor declarado de cada papel manda y el resto
    /// rellena huecos, sin pisar en silencio lo ya declarado.
    public func fusionado(con otro: MediaPlayerState) -> MediaPlayerState {
        var resultado = self
        if resultado.code == nil { resultado.code = otro.code }
        if resultado.codigoVolumen == nil {
            resultado.volumen = otro.volumen
            resultado.rangoVolumen = otro.rangoVolumen
            resultado.codigoVolumen = otro.codigoVolumen
            resultado.volumenEscribible = otro.volumenEscribible
        } else if resultado.volumen == nil {
            resultado.volumen = otro.volumen
        }
        if resultado.codigoSilencio == nil {
            resultado.silencio = otro.silencio
            resultado.codigoSilencio = otro.codigoSilencio
            resultado.silencioEscribible = otro.silencioEscribible
        } else if resultado.silencio == nil {
            resultado.silencio = otro.silencio
        }
        if resultado.reproduciendo == nil {
            resultado.reproduciendo = otro.reproduciendo
        }
        if resultado.codigoReproduccion == nil {
            resultado.estadoReproduccion = otro.estadoReproduccion
            resultado.codigoReproduccion = otro.codigoReproduccion
            resultado.reproducciones = otro.reproducciones
        } else if resultado.estadoReproduccion == nil {
            resultado.estadoReproduccion = otro.estadoReproduccion
        }
        if resultado.codigoFuente == nil {
            resultado.fuente = otro.fuente
            resultado.fuentes = otro.fuentes
            resultado.codigoFuente = otro.codigoFuente
            resultado.fuenteEscribible = otro.fuenteEscribible
        } else if resultado.fuente == nil {
            resultado.fuente = otro.fuente
        }
        if resultado.codigoCanal == nil {
            resultado.canal = otro.canal
            resultado.codigoCanal = otro.codigoCanal
        } else if resultado.canal == nil {
            resultado.canal = otro.canal
        }
        if resultado.codigoPista == nil {
            resultado.codigoPista = otro.codigoPista
        }
        return resultado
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
    /// Valor escalar tal como lo declara la cuenta, sin interpretar
    /// (un código numérico de modo, un texto, un sí/no): se conserva
    /// para enseñarlo tal cual en vez de anunciar solo que existe
    /// una capacidad extra. Compuesto o ausente: nil, sin volcar
    /// estructuras enteras en pantalla.
    public var valor: String?
    public init(codigo: String, tipo: String, valor: String? = nil) {
        self.codigo = codigo
        self.tipo = tipo
        self.valor = valor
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
            // Solo la fecha de lectura también es contenido: sin
            // ella en esta cuenta, una caldera leída sin valores
            // enseñables perdía hasta cuándo se leyó.
            || fechaLectura != nil
    }
}

/// Medida de energía de un enchufe/regleta tal como la declara su
/// cuenta: magnitud, valor (nil si se declara sin dato) y unidad solo
/// si consta. El código declarado se conserva: es el que casa con su
/// histórico y el que se escribiría, nunca uno inventado.
public struct MedidaEnchufe: Codable, Equatable, Sendable {
    public var codigo: String
    public var magnitud: EnergyKind
    public var valor: Double?
    public var unidad: String?
    public init(codigo: String, magnitud: EnergyKind,
                valor: Double? = nil, unidad: String? = nil) {
        self.codigo = codigo
        self.magnitud = magnitud
        self.valor = valor
        self.unidad = unidad
    }

    /// Nombre visible en español de la magnitud, igual en iPhone,
    /// Mac y listado: la potencia histórica no usa este nombre (en
    /// el historial no es «ahora»).
    public var nombre: String { Self.nombre(magnitud) }

    /// Nombre de una magnitud aunque no se declare: las filas
    /// fijas de consumo (hoy, mes, total) se rotulan igual con
    /// valor que con «sin dato».
    public static func nombre(_ magnitud: EnergyKind) -> String {
        switch magnitud {
        case .power: return "Potencia ahora"
        case .voltage: return "Tensión"
        case .current: return "Corriente"
        case .totalConsumption: return "Consumo total"
        case .todayConsumption: return "Consumo de hoy"
        case .monthConsumption: return "Consumo del mes"
        }
    }
}

/// Histórico de energía declarado de un enchufe/regleta, con la
/// magnitud y la unidad que constan. Sin unidad declarada no entra
/// aquí: una serie sin unidad no se ofrece como consumo ni potencia
/// (queda consultable como «sin dato» en el historial genérico).
public struct HistorialEnchufe: Codable, Equatable, Sendable {
    public var codigo: String
    public var magnitud: EnergyKind
    public var unidad: String
    public init(codigo: String, magnitud: EnergyKind, unidad: String) {
        self.codigo = codigo
        self.magnitud = magnitud
        self.unidad = unidad
    }

    /// Nombre en el histórico: la potencia de una serie no es
    /// «Potencia ahora» y el consumo total no se acorta.
    public var nombre: String {
        magnitud == .power ? "Potencia"
            : MedidaEnchufe.nombre(magnitud)
    }
}

/// Cuenta atrás declarada de un canal de enchufe/regleta (código
/// `countdown_<canal>` tal como lo declara la cuenta, p. ej. Tuya).
/// Solo existe si el punto se declara: sin declaración no hay fila
/// ni temporizador inventado. Programarla exige además rango y
/// unidad de segundos declarados y que sea escribible; sin eso se
/// enseña en solo lectura, sin atajos supuestos.
public struct CuentaAtrasEnchufe: Codable, Equatable, Sendable {
    public var codigo: String
    /// Canal al que pertenece, del sufijo declarado del código.
    public var canal: Int?
    public var valor: Double?
    public var unidad: String?
    public var rango: ClosedRange<Double>?
    public var escribible: Bool
    public init(codigo: String, canal: Int? = nil,
                valor: Double? = nil, unidad: String? = nil,
                rango: ClosedRange<Double>? = nil,
                escribible: Bool = false) {
        self.codigo = codigo
        self.canal = canal
        // Valor o rango no finitos no constan: quedan sin dato y
        // sin recorrido programable, nunca «nan» ni un atajo fuera
        // de un rango que no se puede comprobar.
        self.valor = valor.flatMap { $0.isFinite ? $0 : nil }
        self.unidad = unidad
        self.rango = rango.flatMap {
            $0.lowerBound.isFinite && $0.upperBound.isFinite
                ? $0 : nil
        }
        self.escribible = escribible
    }

    /// La unidad declarada dice segundos. Sin unidad no se supone:
    /// el valor se enseña tal cual, sin convertirlo a duración.
    public var unidadEsSegundos: Bool {
        guard let unidad else { return false }
        return ["s", "seg", "segs", "segundo", "segundos", "second",
                "seconds", "sec", "secs"]
            .contains(unidad.lowercased())
    }

    /// Se puede programar desde aquí: escribible, con rango y en
    /// segundos declarados. Los atajos que se ofrezcan deben caer
    /// dentro de ese rango; fuera de él no se envía nada.
    public var programable: Bool {
        escribible && unidadEsSegundos
            && rango.map {
                $0.lowerBound.isFinite && $0.upperBound.isFinite
            } == true
    }

    /// Segundos restantes solo si la unidad declarada lo dice.
    public var segundos: Double? {
        // También tras decodificar, donde el init no sanea.
        guard unidadEsSegundos, let valor, valor.isFinite
        else { return nil }
        return valor
    }

    /// Cuenta atrás en palabras: «sin cuenta atrás» si consta cero,
    /// la duración si consta en segundos y el número con su unidad
    /// declarada en cualquier otro caso. Sin valor, «sin dato».
    public var texto: String {
        guard let valor, valor.isFinite else { return "sin dato" }
        guard unidadEsSegundos else {
            return EstadoEnchufe.numero(valor, unidad: unidad)
        }
        return Self.textoDuracion(segundos: valor)
    }

    public static func textoDuracion(segundos: Double) -> String {
        guard segundos.isFinite else { return "sin dato" }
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

    /// Canal declarado en un código `countdown_<n>`; nil si el
    /// código no es exactamente esa forma (`countdown` a secas es
    /// tiempo restante de electrodoméstico y no entra aquí).
    public static func canal(deCodigo codigo: String) -> Int? {
        guard codigo.hasPrefix("countdown_") else { return nil }
        let sufijo = codigo.dropFirst("countdown_".count)
        guard !sufijo.isEmpty, sufijo.allSatisfy(\.isNumber)
        else { return nil }
        return Int(sufijo)
    }
}

/// Un canal (salida) de un enchufe/regleta: su número declarado si
/// lo hay, su encendido si consta (nil = sin dato, nunca apagado
/// fingido) y su cuenta atrás si la cuenta la declara para él.
public struct CanalEnchufe: Codable, Equatable, Sendable {
    public var canal: Int?
    public var encendido: Bool?
    public var cuentaAtras: CuentaAtrasEnchufe?
    public init(canal: Int? = nil, encendido: Bool? = nil,
                cuentaAtras: CuentaAtrasEnchufe? = nil) {
        self.canal = canal
        self.encendido = encendido
        self.cuentaAtras = cuentaAtras
    }
}

/// Especificación de la familia enchufe/regleta como tipo completo,
/// sin importar la marca: canales con su encendido y su cuenta
/// atrás declarada, potencia ahora y consumos (hoy, mes, total)
/// con su unidad solo si consta, tensión/corriente si se declaran
/// e histórico de energía consultable solo con código y unidad
/// declarados. Cada campo existe solo si la cuenta lo declara; lo
/// no declarado queda vacío y la interfaz enseña «sin dato» en las
/// filas fijas de la familia (potencia ahora, consumo total e
/// historial por periodo) sin inventar valor, unidad ni serie.
/// No lleva acciones propias: escribir usa las ya existentes
/// (encendido por canal confirmado y genérico con el código
/// declarado de la cuenta atrás), sin payload de ninguna marca.
public struct EstadoEnchufe: Codable, Equatable, Sendable {
    /// Regleta (varias salidas o categoría de regleta) frente a
    /// enchufe simple, tal como lo deduce la familia canónica.
    public var esRegleta: Bool
    public var canales: [CanalEnchufe]
    public var medidas: [MedidaEnchufe]
    public var historial: [HistorialEnchufe]
    public init(esRegleta: Bool = false, canales: [CanalEnchufe] = [],
                medidas: [MedidaEnchufe] = [],
                historial: [HistorialEnchufe] = []) {
        self.esRegleta = esRegleta
        self.canales = canales
        // Una misma medida declarada dos veces (mismo código y
        // magnitud, p. ej. al fusionar vías de una marca) es una
        // sola fila: manda la que trae valor y, si ninguna, la
        // que trae unidad. Un valor no finito no es un dato: se
        // queda declarado sin valor, «sin dato», nunca «nan W».
        var medidasUnicas: [MedidaEnchufe] = []
        for medida in medidas {
            var medida = medida
            if let valor = medida.valor, !valor.isFinite {
                medida.valor = nil
            }
            if let indice = medidasUnicas.firstIndex(where: {
                $0.codigo == medida.codigo
                    && $0.magnitud == medida.magnitud
            }) {
                let previa = medidasUnicas[indice]
                if previa.valor == nil,
                   medida.valor != nil || previa.unidad == nil {
                    medidasUnicas[indice] = medida
                }
            } else {
                medidasUnicas.append(medida)
            }
        }
        self.medidas = medidasUnicas
        var historialUnico: [HistorialEnchufe] = []
        for serie in historial
        where !historialUnico.contains(where: {
            $0.codigo == serie.codigo
                && $0.magnitud == serie.magnitud
        }) {
            historialUnico.append(serie)
        }
        self.historial = historialUnico
    }

    /// Medida de una magnitud: si varios códigos la declaran
    /// (componentes de una regleta), manda la primera con valor;
    /// una declarada sin valor no tapa el dato real de otra.
    public func medida(_ magnitud: EnergyKind) -> MedidaEnchufe? {
        medidas.first { $0.magnitud == magnitud && $0.valor != nil }
            ?? medidas.first { $0.magnitud == magnitud }
    }

    /// Magnitudes de consumo fijas de la familia, en orden de
    /// lectura: hoy, mes y total salen siempre, con su valor o
    /// «sin dato», se declaren o no.
    public static let magnitudesConsumo: [EnergyKind] = [
        .todayConsumption, .monthConsumption, .totalConsumption,
    ]

    /// Texto de la fila de canales de una regleta: con dato
    /// parcial se dice cuántos canales no constan, en vez de
    /// dar por apagados los que no se han leído.
    public var textoCanales: String {
        guard canalesConDato > 0 else {
            return "\(canales.count) · sin dato"
        }
        var texto = "\(canales.count) · "
            + "\(canalesEncendidos) encendidos"
        let sinDato = canales.count - canalesConDato
        if sinDato > 0 {
            texto += sinDato == 1 ? " · 1 sin dato"
                : " · \(sinDato) sin dato"
        }
        return texto
    }

    /// Magnitudes con histórico declarado, sin repetir, para la
    /// fila «Historial por periodo» de la propia sección.
    public var textoHistorial: String {
        var nombres: [String] = []
        for serie in historial where !nombres.contains(serie.nombre) {
            nombres.append(serie.nombre)
        }
        return nombres.isEmpty ? "sin dato"
            : nombres.joined(separator: " · ")
    }

    /// Potencia ahora declarada, con su valor o sin dato.
    public var potenciaAhora: MedidaEnchufe? { medida(.power) }

    /// Consumos declarados en orden de lectura: hoy, mes, total.
    public var consumos: [MedidaEnchufe] {
        [.todayConsumption, .monthConsumption, .totalConsumption]
            .compactMap { medida($0) }
    }

    /// Cuentas atrás declaradas, en el orden de sus canales.
    public var cuentasAtras: [CuentaAtrasEnchufe] {
        canales.compactMap(\.cuentaAtras)
    }

    /// Canales cuyo encendido consta encendido. Un canal sin dato
    /// no cuenta ni como encendido ni como apagado.
    public var canalesEncendidos: Int {
        canales.filter { $0.encendido == true }.count
    }

    /// Canales cuyo encendido consta, encendido o apagado.
    public var canalesConDato: Int {
        canales.filter { $0.encendido != nil }.count
    }

    /// El actual en una frase, como el «Ahora» de la cámara:
    /// canales que constan encendidos o apagados (los sin leer
    /// se dicen, no se dan por apagados), potencia ahora solo
    /// con valor y su unidad declarada, y cuenta atrás activa
    /// solo si consta en segundos. Sin ningún dato conocido es
    /// nil y la vista enseña «sin dato», nunca «apagado · 0 W».
    public var resumenActual: String? {
        var partes: [String] = []
        if canales.count == 1, let encendido = canales[0].encendido {
            partes.append(encendido ? "Encendido" : "Apagado")
        } else if canales.count > 1, canalesConDato > 0 {
            var texto = canalesEncendidos == 1
                ? "1 canal encendido"
                : "\(canalesEncendidos) canales encendidos"
            let apagados = canalesConDato - canalesEncendidos
            if apagados > 0 {
                texto += apagados == 1 ? " · 1 apagado"
                    : " · \(apagados) apagados"
            }
            let sinDato = canales.count - canalesConDato
            if sinDato > 0 {
                texto += sinDato == 1 ? " · 1 sin dato"
                    : " · \(sinDato) sin dato"
            }
            partes.append(texto)
        }
        if let potencia = potenciaAhora, let valor = potencia.valor {
            partes.append("potencia "
                + Self.numero(valor, unidad: potencia.unidad))
        }
        for cuenta in cuentasAtras {
            if let segundos = cuenta.segundos, segundos > 0 {
                let canal = canales.count > 1 || cuenta.canal != 1
                    ? cuenta.canal.map { " canal \($0)" } ?? ""
                    : ""
                partes.append("cuenta atrás\(canal): "
                    + CuentaAtrasEnchufe.textoDuracion(
                        segundos: segundos))
            }
        }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    /// Resumen para la fila del listado, sin abrir el enchufe:
    /// canales encendidos solo si constan, potencia ahora y
    /// consumo de hoy o total con la unidad solo si se declara, y
    /// cuenta atrás activa si consta en segundos. Sin dato
    /// declarado no se añade parte alguna: nada de «0 W» fingido.
    public var resumenListado: [String] {
        var partes: [String] = []
        if canales.count > 1, canalesConDato > 0 {
            var texto = canalesEncendidos == 1
                ? "1 canal encendido"
                : "\(canalesEncendidos) canales encendidos"
            // Con dato parcial no se da por apagado el resto.
            let sinDato = canales.count - canalesConDato
            if sinDato > 0 {
                texto += sinDato == 1 ? " · 1 sin dato"
                    : " · \(sinDato) sin dato"
            }
            partes.append(texto)
        }
        if let potencia = potenciaAhora, let valor = potencia.valor {
            partes.append("potencia "
                + Self.numero(valor, unidad: potencia.unidad))
        }
        let consumo = medida(.todayConsumption)?.valor != nil
            ? medida(.todayConsumption) : medida(.totalConsumption)
        if let consumo, let valor = consumo.valor {
            let nombre = consumo.magnitud == .todayConsumption
                ? "consumo de hoy" : "consumo"
            partes.append(nombre + " "
                + Self.numeroConsumo(valor, unidad: consumo.unidad))
        }
        for cuenta in cuentasAtras {
            if let segundos = cuenta.segundos, segundos > 0 {
                let canal = canales.count > 1 || cuenta.canal != 1
                    ? cuenta.canal.map { " canal \($0)" } ?? ""
                    : ""
                partes.append("cuenta atrás\(canal): "
                    + CuentaAtrasEnchufe.textoDuracion(
                        segundos: segundos))
            }
        }
        return partes
    }

    /// Número con su unidad declarada; sin unidad, solo el número.
    public static func numero(_ valor: Double,
                              unidad: String?) -> String {
        guard valor.isFinite else { return "sin dato" }
        let texto = valor.formatted(
            .number.precision(.fractionLength(0...1)))
        if let unidad, !unidad.isEmpty { return "\(texto) \(unidad)" }
        return texto
    }

    /// Consumo con tres decimales: con uno, 40 Wh en kWh saldría
    /// «0 kWh» y parecería que no ha consumido nada.
    public static func numeroConsumo(_ valor: Double,
                                     unidad: String?) -> String {
        guard valor.isFinite else { return "sin dato" }
        let texto = valor.formatted(
            .number.precision(.fractionLength(0...3)))
        if let unidad, !unidad.isEmpty { return "\(texto) \(unidad)" }
        return texto
    }

    /// Si hay algo que enseñar: un enchufe sin ninguna capacidad
    /// declarada no enseña una sección vacía; sus capacidades
    /// extra, si las hay, se avisan aparte. Con familia enchufe o
    /// regleta la sección se enseña aunque solo conste el tipo,
    /// con sus filas fijas en «sin dato».
    public var tieneContenido: Bool {
        !canales.isEmpty || !medidas.isEmpty || !historial.isEmpty
    }
}

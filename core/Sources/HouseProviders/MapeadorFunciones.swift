import Foundation

/// Tipo de valor que un proveedor declara para una función o punto de datos.
public enum FunctionValueType: String, Codable, Equatable, Sendable {
    case boolean
    case integer
    case enumeration = "enum"
    case string
    case fault
    case raw

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self).lowercased()
        switch rawValue {
        case "boolean", "bool": self = .boolean
        case "integer", "int", "value": self = .integer
        case "enum": self = .enumeration
        case "string", "text": self = .string
        case "fault", "bitmap": self = .fault
        case "raw": self = .raw
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Tipo de función no reconocido: \(rawValue)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Descripción de una función tal como la declara el proveedor.
///
/// Es la forma común a la que cada marca reduce su catálogo: Tuya la obtiene de la
/// especificación de puntos de datos, SmartThings de sus capacidades, Aqara de sus
/// rasgos y Tapo de los componentes del dispositivo.
public struct ProviderFunctionDescriptor: Codable, Equatable, Sendable {
    public var code: String
    public var type: FunctionValueType
    /// Si el proveedor declara la función escribible. Sin esto, solo lectura.
    public var writable: Bool
    /// Rango declarado, en las unidades crudas del proveedor.
    public var range: ClosedRange<Double>?
    public var step: Double?
    /// Decimales implícitos: el valor real es el crudo dividido por 10^scale.
    public var scale: Int
    public var unit: String?
    /// Valores permitidos cuando el tipo es enumeración.
    public var values: [String]
    public var currentValue: JSONValue?

    public init(
        code: String,
        type: FunctionValueType,
        writable: Bool = false,
        range: ClosedRange<Double>? = nil,
        step: Double? = nil,
        scale: Int = 0,
        unit: String? = nil,
        values: [String] = [],
        currentValue: JSONValue? = nil
    ) {
        self.code = code
        self.type = type
        self.writable = writable
        self.range = range
        self.step = step
        self.scale = scale
        self.unit = unit
        self.values = values
        self.currentValue = currentValue
    }

    /// Valor numérico ya dividido por la escala declarada.
    public var scaledNumberValue: Double? {
        guard let number = currentValue?.numberValue else { return nil }
        return number / pow(10.0, Double(scale))
    }

    /// Rango ya dividido por la escala declarada.
    public var scaledRange: ClosedRange<Double>? {
        guard let range else { return nil }
        let divisor = pow(10.0, Double(scale))
        return (range.lowerBound / divisor)...(range.upperBound / divisor)
    }
}

/// Convierte descriptores de función en capacidades, sin lista de modelos.
///
/// Los códigos conocidos se interpretan por su significado; los desconocidos se
/// convierten en controles genéricos según su tipo declarado. RAW y fault quedan
/// siempre en solo lectura: nunca se construye un valor para enviarlos.
public enum ProviderCapabilityMapper {
    public static func capabilities(
        from descriptors: [ProviderFunctionDescriptor]
    ) -> [Capability] {
        let hasThermostatTarget = descriptors.contains {
            ["temp_set", "target_temp", "target_temperature"].contains($0.code)
        }

        var result: [Capability] = []
        var camera = CameraParts()
        var cameraIndex: Int?
        var thermostat = ThermostatParts()
        var thermostatIndex: Int?
        var fan = FanParts()
        var fanIndex: Int?
        var appliance = ApplianceState()
        var applianceIndex: Int?
        var cameraControl = CameraControlState()
        var cameraControlIndex: Int?
        func markAppliance(_ code: String) {
            if applianceIndex == nil { applianceIndex = result.count }
            if appliance.code == nil { appliance.code = code }
        }
        var vacuum = VacuumState()
        var vacuumIndex: Int?
        var alarm = AlarmState()
        var alarmIndex: Int?
        func markAlarm(_ code: String) {
            if alarmIndex == nil { alarmIndex = result.count }
            if alarm.code == nil { alarm.code = code }
        }
        var media = MediaPlayerState()
        var mediaIndex: Int?
        func markMedia(_ code: String) {
            if mediaIndex == nil { mediaIndex = result.count }
            if media.code == nil { media.code = code }
        }
        var siren = SirenState()
        var sirenIndex: Int?
        func markVacuum(_ code: String) {
            if vacuumIndex == nil { vacuumIndex = result.count }
            if vacuum.code == nil { vacuum.code = code }
        }
        func markCameraControl(_ code: String) {
            if cameraControlIndex == nil { cameraControlIndex = result.count }
            if cameraControl.code == nil { cameraControl.code = code }
        }
        // PTZ nace sin ejes: cada eje se enciende solo si un código
        // escribible lo declara. El `PTZState()` por defecto trae
        // giro e inclinación, y darlos por hechos enseñaba botones
        // verticales en cámaras solo horizontales y botones en
        // cámaras que solo declaran zoom, patrulla o calibración.
        func asegurarPTZ(_ code: String) {
            markCameraControl(code)
            if cameraControl.ptz == nil {
                cameraControl.ptz = PTZState(
                    canPan: false, canTilt: false)
            }
        }

        for descriptor in descriptors {
            let code = descriptor.code
            let bool = descriptor.currentValue?.boolValue
            let number = descriptor.scaledNumberValue
            let text = descriptor.currentValue?.stringValue

            switch code {
            case "switch", "switch_led", "switch_power":
                // Declarado con otro tipo (enumerado de modos,
                // entero…): no es un sí/no aunque el código se
                // llame interruptor. Forzarlo a `power` enseñaba
                // «sin dato» y al tocarlo se enviaba un booleano a
                // un punto que no lo declara; queda genérico con
                // su tipo, valores y rango declarados.
                if descriptor.type != .boolean {
                    result.append(genericCapability(for: descriptor))
                // Interruptor declarado de solo lectura en la
                // especificación (enchufe/regleta que solo informa):
                // dato legible, no un encendido accionable. La
                // capacidad `power` no lleva escribible y la vista
                // lo ofrecería como interruptor que escribe contra
                // lo declarado.
                } else if descriptor.writable {
                    result.append(.power(
                        code: code, channel: nil, isOn: bool))
                } else {
                    result.append(.genericBool(
                        code: code, value: bool, writable: false))
                }
            case "bright_value", "bright_value_v2", "brightness":
                // Sin rango declarado no se impone 0...100: queda
                // genérico sin deslizador, dato legible tal cual.
                if let rango = descriptor.scaledRange {
                    result.append(.brightness(
                        code: code, range: rango, value: number))
                } else {
                    result.append(genericCapability(for: descriptor))
                }
            case "temp_value", "temp_value_v2", "colour_temp", "color_temp":
                if let rango = descriptor.scaledRange {
                    result.append(.colorTemperature(
                        code: code, range: rango, value: number))
                } else {
                    result.append(genericCapability(for: descriptor))
                }
            case "colour_data", "colour_data_v2", "color_data":
                result.append(.color(code: code, value: text))
            // Energía: la unidad es solo la declarada por el punto de
            // datos; sin declaración se enseña el número sin unidad,
            // nunca una supuesta (W, V, mA o kWh) que podría ser falsa.
            case "cur_power", "power":
                result.append(.energy(
                    code: code, kind: .power, value: number, unit: descriptor.unit
                ))
            case "cur_voltage", "voltage":
                result.append(.energy(
                    code: code, kind: .voltage, value: number, unit: descriptor.unit
                ))
            case "cur_current", "current":
                result.append(.energy(
                    code: code, kind: .current, value: number, unit: descriptor.unit
                ))
            case "add_ele", "total_energy", "energy":
                result.append(.energy(
                    code: code,
                    kind: .totalConsumption,
                    value: number,
                    unit: descriptor.unit
                ))
            case "temp_current", "va_temperature":
                if hasThermostatTarget {
                    if thermostatIndex == nil { thermostatIndex = result.count }
                    thermostat.current = number
                } else {
                    result.append(.temperature(
                        code: code, value: number, unit: descriptor.unit
                    ))
                }
            case "temperature":
                result.append(.temperature(
                    code: code, value: number, unit: descriptor.unit
                ))
            case "temp_set", "target_temp", "target_temperature":
                if thermostatIndex == nil { thermostatIndex = result.count }
                thermostat.target = number
                thermostat.range = descriptor.scaledRange
            case "mode" where hasThermostatTarget:
                if thermostatIndex == nil { thermostatIndex = result.count }
                thermostat.mode = text
                thermostat.modes = descriptor.values
            case "humidity_value", "va_humidity", "humidity":
                result.append(.humidity(code: code, value: number))
            case "battery_percentage", "battery", "residual_electricity":
                result.append(.battery(code: code, percentage: number))
            case "basic_private", "privacy", "motion_switch",
                 "motion_detection", "record_switch", "recording":
                // Declarados con otro tipo que booleano (enumerado
                // de modos, entero…): no son un sí/no aunque el
                // código sea de cámara. Forzarlos al agregado
                // enseñaba «sin dato» y al tocarlos se enviaba un
                // booleano a un punto que no lo declara; quedan
                // genéricos con su tipo, valores y rango, y la
                // vista los agrupa por su papel de cámara.
                if descriptor.type != .boolean {
                    result.append(genericCapability(for: descriptor))
                } else {
                    if cameraIndex == nil {
                        cameraIndex = result.count
                    }
                    switch code {
                    case "basic_private", "privacy":
                        camera.privacy = bool
                    case "motion_switch", "motion_detection":
                        camera.motionDetection = bool
                    default:
                        camera.recording = bool
                    }
                }
            case "basic_nightvision", "nightvision", "night_vision":
                // La nocturna Tuya es enumerado 0/1/2 (traducido a
                // booleano al leer) o booleano en otras marcas, y
                // sin especificación puede inferirse texto: esos
                // tres siguen como interruptor. Declarada entera,
                // fault o raw no es un sí/no ni el enumerado
                // conocido: queda genérica con lo declarado.
                if descriptor.type == .integer
                    || descriptor.type == .fault
                    || descriptor.type == .raw {
                    result.append(genericCapability(for: descriptor))
                } else {
                    if cameraIndex == nil {
                        cameraIndex = result.count
                    }
                    camera.nightVision = bool
                }
            case "lock", "door_lock", "switch_lock":
                result.append(.lock(
                    code: code, isLocked: bool, writable: descriptor.writable
                ))
            case "percent_control", "position", "curtain_position", "cover_position":
                if let rango = descriptor.scaledRange {
                    result.append(.cover(
                        code: code, position: number, range: rango,
                        writable: descriptor.writable))
                } else {
                    result.append(genericCapability(for: descriptor))
                }
            case "switch_fan", "fan_power":
                if fanIndex == nil { fanIndex = result.count }
                fan.isOn = bool
            case "fan_speed", "windspeed", "fan_speed_value":
                if fanIndex == nil { fanIndex = result.count }
                fan.speed = number
                fan.speedRange = descriptor.scaledRange
            case "pm25_value", "co2_value", "voc_value", "ch2o_value",
                 "illuminance_value", "pressure_value", "water_level":
                result.append(.sensor(code: code, value: number, unit: descriptor.unit))
            case "program", "cycle", "wash_program", "washing_program",
                 "dry_program", "cooking_program":
                markAppliance(code)
                appliance.program = text
                appliance.availablePrograms = descriptor.values
            case "work_status", "work_state", "cycle_status", "phase",
                 "running_status":
                markAppliance(code)
                appliance.phase = text
                if let text {
                    appliance.isRunning = !["idle", "standby", "finished",
                        "complete", "off"].contains(text.lowercased())
                    appliance.isPaused = text.lowercased().contains("pause")
                }
            case "remaining_time", "remain_time", "countdown",
                 "time_remaining":
                markAppliance(code)
                // Minutos si la unidad lo dice; si no, segundos declarados.
                appliance.remainingSeconds = number.map {
                    (descriptor.unit?.lowercased().hasPrefix("min") == true)
                        ? $0 * 60 : $0
                }
            case "pause", "pause_switch":
                markAppliance(code)
                appliance.isPaused = bool
                appliance.canPause = descriptor.writable
                appliance.canResume = descriptor.writable
            case "door_state", "door_open", "door_switch":
                markAppliance(code)
                appliance.doorOpen = bool ?? text.map {
                    ["open", "opened", "true"].contains($0.lowercased())
                }
            case "fridge_temp", "refrigerator_temp", "freezer_temp",
                 "fridge_temp_set", "freezer_temp_set":
                markAppliance(code)
                let isFreezer = code.contains("freezer")
                let isTarget = code.hasSuffix("_set")
                let id = isFreezer ? "congelador" : "frigorifico"
                var compartment = appliance.compartments.first { $0.id == id }
                    ?? CompartmentTemperature(id: id)
                if isTarget {
                    compartment.target = number
                    compartment.range = descriptor.scaledRange
                    compartment.writable = descriptor.writable
                } else {
                    compartment.current = number
                }
                appliance.compartments.removeAll { $0.id == id }
                appliance.compartments.append(compartment)
            case "zoom_control":
                // Solo el control de zoom escribible declara el
                // eje; `zoom_stop` a secas no dice que se pueda
                // acercar ni alejar, y el zoom no implica giro.
                if descriptor.writable {
                    asegurarPTZ(code)
                    cameraControl.ptz?.canZoom = true
                } else {
                    result.append(genericCapability(for: descriptor))
                }
            case "zoom_stop", "ptz_stop":
                // Parar no declara ningún eje: sin control que
                // mover no nacen botones. De solo lectura queda
                // como dato; escribible lo usa `comandos` al parar.
                if !descriptor.writable {
                    result.append(genericCapability(for: descriptor))
                }
            case "ptz_calibration":
                if descriptor.writable {
                    asegurarPTZ(code)
                    if cameraControl.ptz?.presets.contains(
                        where: { $0.id == "calibrar" }) != true {
                        cameraControl.ptz?.presets.append(
                            PTZPreset(id: "calibrar", name: "Calibrar"))
                    }
                } else {
                    result.append(genericCapability(for: descriptor))
                }
            case "cruise_switch":
                // La patrulla la ofrece `capacidadesExtra` como
                // interruptor propio; que patrulle no declara que
                // se pueda girar a mano ni en qué ejes.
                break
            case "ptz_control":
                if descriptor.writable {
                    asegurarPTZ(code)
                    if cameraIndex == nil {
                        cameraIndex = result.count
                    }
                    // Ejes según las direcciones declaradas
                    // (0 arriba, 1 arriba-derecha, 2 derecha,
                    // 3 abajo-derecha, 4 abajo, 5 abajo-izquierda,
                    // 6 izquierda, 7 arriba-izquierda): una cámara
                    // que solo declara 2 y 6 es solo horizontal.
                    // Sin valores declarados (sin especificación)
                    // manda el código semántico conocido de 8
                    // direcciones, como hasta ahora.
                    if descriptor.values.isEmpty {
                        cameraControl.ptz?.canPan = true
                        cameraControl.ptz?.canTilt = true
                    } else {
                        let direcciones = Set(descriptor.values)
                        if !direcciones.isDisjoint(with: [
                            "1", "2", "3", "5", "6", "7",
                        ]) {
                            cameraControl.ptz?.canPan = true
                        }
                        if !direcciones.isDisjoint(with: [
                            "0", "1", "3", "4", "5", "7",
                        ]) {
                            cameraControl.ptz?.canTilt = true
                        }
                    }
                    if cameraControl.ptz?.canPan == true
                        || cameraControl.ptz?.canTilt == true {
                        camera.panTilt = true
                    }
                } else {
                    result.append(genericCapability(for: descriptor))
                }
            case "ptz_preset", "preset_position", "cruise_point":
                if descriptor.writable {
                    asegurarPTZ(code)
                    // Posiciones sin pisar «Calibrar» si la
                    // calibración llegó antes en la lista.
                    let calibrar = cameraControl.ptz?.presets.filter {
                        $0.id == "calibrar"
                    } ?? []
                    cameraControl.ptz?.presets = calibrar
                        + descriptor.values.map {
                            PTZPreset(id: $0, name: $0)
                        }
                } else {
                    result.append(genericCapability(for: descriptor))
                }
            case "tracking_switch", "motion_tracking", "human_tracking",
                 "auto_tracking":
                // Seguimiento declarado no booleano: genérico con
                // su tipo y valores, no interruptor «sin dato» al
                // que se le enviaría un booleano no declarado.
                if descriptor.type != .boolean {
                    result.append(genericCapability(for: descriptor))
                } else {
                    markCameraControl(code)
                    cameraControl.tracking = bool
                }
            case "intercom", "two_way_audio", "talk_switch":
                markCameraControl(code)
                cameraControl.intercom = IntercomState(
                    session: bool == true ? .active : .idle
                )
            case "presence", "presence_state", "occupancy", "human_presence",
                 "pir", "pir_state":
                // Solo valores conocidos: un texto no reconocido
                // («unknown», un enum nuevo) no es «sin nadie»,
                // es sin dato; «pir»/«motion» sí es presencia
                // (así lo declara Tuya) y antes caía a ausente.
                let ocupadoTexto: Bool? = text.flatMap { texto in
                    switch texto.lowercased() {
                    case "present", "occupied", "detected", "active",
                         "pir", "motion", "true", "1":
                        return true
                    case "none", "absent", "absence", "unoccupied",
                         "inactive", "normal", "false", "0":
                        return false
                    default:
                        return nil
                    }
                }
                result.append(.presence(PresenceState(
                    code: code,
                    occupied: bool ?? ocupadoTexto
                )))
            case "power_go", "clean_start", "start_clean", "vacuum_start":
                markVacuum(code)
                if descriptor.writable { vacuum.codigoEmpezar = code }
            case "pause_clean", "vacuum_pause":
                markVacuum(code)
                if descriptor.writable { vacuum.codigoPausar = code }
            case "return_charge", "charge_go", "dock", "return_dock",
                 "vacuum_dock":
                markVacuum(code)
                if descriptor.writable { vacuum.codigoBase = code }
            case "suction", "suction_power", "fan_suction", "clean_power":
                markVacuum(code)
                vacuum.succion = text
                vacuum.succiones = descriptor.values
                if descriptor.writable { vacuum.codigoSuccion = code }
            case "water_output", "water_level_mop", "mop_water":
                markVacuum(code)
                vacuum.agua = text
            case "vacuum_status", "clean_status", "robot_status":
                markVacuum(code)
                vacuum.estado = text
            case "alarm_mode", "arm_mode", "security_mode", "alarm_state":
                markAlarm(code)
                alarm.estado = text
                alarm.modos = descriptor.values
                if descriptor.writable { alarm.codigoModo = code }
            case "volume", "media_volume", "speaker_volume":
                markMedia(code)
                media.volumen = number
                media.rangoVolumen = descriptor.scaledRange
                if descriptor.writable { media.codigoVolumen = code }
            case "mute", "media_mute", "speaker_mute":
                markMedia(code)
                media.silencio = bool
                if descriptor.writable { media.codigoSilencio = code }
            case "source", "input_source", "media_source":
                markMedia(code)
                media.fuente = text
                media.fuentes = descriptor.values
                if descriptor.writable { media.codigoFuente = code }
            case "siren", "siren_switch", "alarm_siren":
                if sirenIndex == nil { sirenIndex = result.count }
                siren.code = code
                siren.encendida = bool
                if descriptor.writable { siren.codigo = code }
            case "doorbell", "doorbell_ring", "visitor":
                result.append(.doorViewer(DoorViewerState(
                    code: code, canChime: descriptor.writable
                )))
            default:
                if let channel = channelNumber(in: code) {
                    // Canal declarado con otro tipo que booleano:
                    // como el interruptor simple, genérico con su
                    // tipo declarado y sin hijo de canal accionable.
                    if descriptor.type != .boolean {
                        result.append(
                            genericCapability(for: descriptor))
                    // Canal de regleta declarado de solo lectura:
                    // como el interruptor simple, dato y no control;
                    // tampoco nace hijo de canal accionable.
                    } else if descriptor.writable {
                        result.append(.power(
                            code: code, channel: channel, isOn: bool))
                    } else {
                        result.append(.genericBool(
                            code: code, value: bool, writable: false))
                    }
                } else {
                    result.append(genericCapability(for: descriptor))
                }
            }
        }

        // Las capacidades agregadas ocupan el sitio de su primera función.
        var insertions: [(index: Int, capability: Capability)] = []
        if let cameraIndex {
            insertions.append((cameraIndex, .camera(
                privacy: camera.privacy,
                nightVision: camera.nightVision,
                motionDetection: camera.motionDetection,
                recording: camera.recording,
                panTilt: camera.panTilt
            )))
        }
        if let thermostatIndex {
            insertions.append((thermostatIndex, .thermostat(
                currentTemperature: thermostat.current,
                targetTemperature: thermostat.target,
                targetRange: thermostat.range,
                mode: thermostat.mode,
                availableModes: thermostat.modes
            )))
        }
        if let fanIndex {
            insertions.append((fanIndex, .fan(
                isOn: fan.isOn, speed: fan.speed, speedRange: fan.speedRange
            )))
        }
        if let applianceIndex {
            insertions.append((applianceIndex, .appliance(appliance)))
        }
        if let cameraControlIndex {
            // Un PTZ sin ejes ni posiciones (solo parada, o un
            // enumerado de direcciones no reconocido) no es un
            // control: no se enseña una sección vacía.
            if let ptz = cameraControl.ptz,
               !ptz.canPan, !ptz.canTilt, !ptz.canZoom,
               ptz.presets.isEmpty {
                cameraControl.ptz = nil
            }
            insertions.append((cameraControlIndex, .cameraControl(cameraControl)))
        }
        if let vacuumIndex {
            insertions.append((vacuumIndex, .vacuum(vacuum)))
        }
        if let alarmIndex {
            insertions.append((alarmIndex, .alarm(alarm)))
        }
        if let mediaIndex {
            insertions.append((mediaIndex, .mediaPlayer(media)))
        }
        if let sirenIndex {
            insertions.append((sirenIndex, .siren(siren)))
        }
        for insertion in insertions.sorted(by: { $0.index > $1.index }) {
            result.insert(insertion.capability, at: min(insertion.index, result.count))
        }
        return result
    }

    /// Canal de códigos como `switch_1` o `switch_12`; `nil` si no es un canal.
    private static func channelNumber(in code: String) -> Int? {
        guard code.hasPrefix("switch_") else { return nil }
        let suffix = code.dropFirst("switch_".count)
        guard !suffix.isEmpty, suffix.allSatisfy(\.isNumber) else { return nil }
        return Int(suffix)
    }

    /// Control genérico seguro para una función desconocida, según su tipo.
    private static func genericCapability(
        for descriptor: ProviderFunctionDescriptor
    ) -> Capability {
        switch descriptor.type {
        case .boolean:
            return .genericBool(
                code: descriptor.code,
                value: descriptor.currentValue?.boolValue,
                writable: descriptor.writable
            )
        case .integer:
            return .genericNumber(
                code: descriptor.code,
                value: descriptor.scaledNumberValue,
                range: descriptor.scaledRange,
                unit: descriptor.unit,
                writable: descriptor.writable
            )
        case .enumeration:
            return .genericEnum(
                code: descriptor.code,
                value: descriptor.currentValue?.stringValue,
                values: descriptor.values,
                writable: descriptor.writable
            )
        case .string:
            // Texto desconocido: solo lectura hasta que alguien lo mapee a mano.
            return .genericText(
                code: descriptor.code,
                value: descriptor.currentValue?.stringValue,
                writable: false
            )
        case .fault, .raw:
            return .unknown(
                code: descriptor.code,
                type: descriptor.type.rawValue,
                value: descriptor.currentValue
            )
        }
    }

    private struct CameraParts {
        var privacy: Bool?
        var nightVision: Bool?
        var motionDetection: Bool?
        var recording: Bool?
        var panTilt = false
    }

    private struct ThermostatParts {
        var current: Double?
        var target: Double?
        var range: ClosedRange<Double>?
        var mode: String?
        var modes: [String] = []
    }

    private struct FanParts {
        var isOn: Bool?
        var speed: Double?
        var speedRange: ClosedRange<Double>?
    }
}

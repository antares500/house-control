import Foundation

/// Magnitud de energía que mide un dispositivo.
public enum EnergyKind: String, Codable, Equatable, Sendable {
    case power
    case voltage
    case current
    case totalConsumption
    /// Consumo del día en curso, si la marca lo declara aparte del
    /// acumulado: mismo nombre en todas las marcas, no se confunde
    /// con el total.
    case todayConsumption
    /// Consumo del mes en curso, si la marca lo declara aparte.
    case monthConsumption
}

/// Capacidad de un dispositivo, ya interpretada para la interfaz.
///
/// Los casos semánticos cubren lo que la interfaz sabe pintar bien. Los genéricos
/// aparecen solo cuando el proveedor declara tipo, rango o valores y si se puede
/// escribir; lo desconocido queda en solo lectura y nunca se inventa un comando.
public enum Capability: Codable, Equatable, Sendable {
    /// Encendido de un canal; `channel` es `nil` en dispositivos de un solo canal.
    case power(code: String, channel: Int?, isOn: Bool?)
    case brightness(code: String, range: ClosedRange<Double>, value: Double?)
    case colorTemperature(code: String, range: ClosedRange<Double>, value: Double?)
    case color(code: String, value: String?)
    case energy(code: String, kind: EnergyKind, value: Double?, unit: String?)
    case temperature(code: String, value: Double?, unit: String?)
    case humidity(code: String, value: Double?)
    case battery(code: String, percentage: Double?)
    case camera(
        privacy: Bool?,
        nightVision: Bool?,
        motionDetection: Bool?,
        recording: Bool?,
        panTilt: Bool
    )
    case thermostat(
        currentTemperature: Double?,
        targetTemperature: Double?,
        targetRange: ClosedRange<Double>?,
        mode: String?,
        availableModes: [String]
    )
    case lock(code: String, isLocked: Bool?, writable: Bool)
    case cover(code: String, position: Double?, range: ClosedRange<Double>, writable: Bool)
    case fan(isOn: Bool?, speed: Double?, speedRange: ClosedRange<Double>?)
    /// Electrodoméstico con ciclo: lavadora, secadora, lavavajillas, horno,
    /// frigorífico y cualquier rama que declare programa/fase/compartimentos.
    case appliance(ApplianceState)
    /// Circuito de clima de agua: aerotermia, caldera, tanque/ACS, suelo
    /// radiante o zona, con consigna y modo propios por circuito.
    case climateCircuit(ClimateCircuitState)
    /// Cámara avanzada: PTZ, presets, seguimiento, intercomunicación,
    /// detección y automatizaciones del propio dispositivo si la cuenta las
    /// expone. Complementa a `camera`, no la sustituye.
    case cameraControl(CameraControlState)
    /// Mirilla de puerta: cámara con timbre y eventos de visita.
    case doorViewer(DoorViewerState)
    /// Robot aspirador con estado, succión, agua y base declarados.
    case vacuum(VacuumState)
    case alarm(AlarmState)
    case mediaPlayer(MediaPlayerState)
    case siren(SirenState)
    /// Presencia/ocupación declarada por el proveedor, con historial si lo da.
    case presence(PresenceState)
    /// Sensor con serie histórica consultable, igual que energía.
    case sensorHistory(SensorHistoryState)
    /// Energía con histórico consultable por rango, no solo valor actual.
    case energyHistory(EnergyHistoryState)
    /// Sensor de medida conocido pero sin pantalla propia: nombre, valor y unidad.
    case sensor(code: String, value: Double?, unit: String?)
    case genericBool(code: String, value: Bool?, writable: Bool)
    case genericNumber(
        code: String,
        value: Double?,
        range: ClosedRange<Double>?,
        unit: String?,
        writable: Bool
    )
    case genericEnum(code: String, value: String?, values: [String], writable: Bool)
    case genericText(code: String, value: String?, writable: Bool)
    /// Función que no se sabe interpretar: se conserva y se muestra, sin escribir.
    case unknown(code: String, type: String, value: JSONValue?)

    /// Código del proveedor del que salió la capacidad, cuando hay uno solo.
    public var code: String? {
        switch self {
        case .power(let code, _, _),
             .brightness(let code, _, _),
             .colorTemperature(let code, _, _),
             .color(let code, _),
             .energy(let code, _, _, _),
             .temperature(let code, _, _),
             .humidity(let code, _),
             .battery(let code, _),
             .lock(let code, _, _),
             .cover(let code, _, _, _),
             .sensor(let code, _, _),
             .genericBool(let code, _, _),
             .genericNumber(let code, _, _, _, _),
             .genericEnum(let code, _, _, _),
             .genericText(let code, _, _),
             .unknown(let code, _, _):
            return code
        case .appliance(let state): return state.code
        case .climateCircuit(let state): return state.code
        case .cameraControl(let state): return state.code
        case .doorViewer(let state): return state.code
        case .vacuum(let state): return state.code
        case .alarm(let state): return state.code
        case .mediaPlayer(let state): return state.code
        case .siren(let state): return state.code
        case .presence(let state): return state.code
        case .sensorHistory(let state): return state.code
        case .energyHistory(let state): return state.code
        case .camera, .thermostat, .fan:
            return nil
        }
    }

    /// Si la interfaz puede ofrecer un control para cambiar esta capacidad.
    public var isWritable: Bool {
        switch self {
        case .power, .brightness, .colorTemperature, .color, .thermostat:
            return true
        case .camera(let privacy, let nightVision, let motionDetection, let recording, _):
            // Solo si la cuenta declara algún control; una cámara de solo
            // lectura no debe ofrecer interruptores que fallarán.
            return privacy != nil || nightVision != nil
                || motionDetection != nil || recording != nil
        case .lock(_, _, let writable),
             .cover(_, _, _, let writable),
             .genericBool(_, _, let writable),
             .genericNumber(_, _, _, _, let writable),
             .genericEnum(_, _, _, let writable),
             .genericText(_, _, let writable):
            return writable
        case .fan(let isOn, let speed, _):
            return isOn != nil || speed != nil
        case .appliance(let state):
            return state.canPause || state.canResume || !state.availablePrograms.isEmpty
                || state.compartments.contains { $0.writable }
        case .climateCircuit(let state):
            return state.writable
        case .cameraControl(let state):
            return state.ptz != nil || state.intercom != nil
                || state.tracking != nil
                || state.automations.contains { $0.writable }
        case .doorViewer(let state):
            return state.intercom != nil || state.canChime
        case .vacuum(let state):
            return state.codigoEmpezar != nil || state.codigoPausar != nil
                || state.codigoBase != nil || state.codigoSuccion != nil
        case .alarm(let state):
            return state.codigoModo != nil
        case .mediaPlayer(let state):
            return state.codigoVolumen != nil || state.codigoSilencio != nil
                || state.codigoFuente != nil
        case .siren(let state):
            return state.codigo != nil
        case .presence, .sensorHistory, .energyHistory,
             .energy, .temperature, .humidity, .battery, .sensor, .unknown:
            return false
        }
    }
}

/// Acción que la interfaz pide sobre un dispositivo.
///
/// Las semánticas las traduce cada proveedor a su protocolo; las genéricas llevan
/// el código exacto que el proveedor declaró escribible.
public enum DeviceAction: Codable, Equatable, Sendable {
    case setPower(channel: Int?, isOn: Bool)
    case setBrightness(Double)
    case setColorTemperature(Double)
    case setColor(String)
    case setThermostatTarget(Double)
    case setThermostatMode(String)
    case setLock(isLocked: Bool)
    case setCoverPosition(Double)
    case setFanPower(isOn: Bool)
    case setFanSpeed(Double)
    case setCameraPrivacy(Bool)
    case setCameraNightVision(Bool)
    case setCameraMotionDetection(Bool)
    /// Electrodoméstico. Arrancar un ciclo es sensible: exige confirmación.
    case setApplianceProgram(String)
    case startAppliance(confirmed: Bool)
    case pauseAppliance
    case resumeAppliance
    case setCompartmentTemperature(compartment: String, value: Double)
    /// Circuito de clima de agua/aerotermia/tanque.
    case setCircuitTarget(circuit: String, value: Double)
    case setCircuitMode(circuit: String, mode: String)
    /// PTZ: velocidad normalizada -1...1 por eje; parar es acción propia.
    case ptzMove(pan: Double, tilt: Double, zoom: Double)
    case ptzStop
    case ptzGoToPreset(String)
    case setCameraTracking(Bool)
    /// Intercomunicación bidireccional: sesión, no un interruptor suelto.
    case startIntercom
    case stopIntercom
    /// Automatización del propio dispositivo: solo activar/desactivar si la
    /// cuenta la expone; nunca se inventa su ejecución.
    case setDeviceAutomation(id: String, enabled: Bool)
    case genericBool(code: String, value: Bool)
    case genericNumber(code: String, value: Double)
    case genericEnum(code: String, value: String)
    case genericText(code: String, value: String)
}

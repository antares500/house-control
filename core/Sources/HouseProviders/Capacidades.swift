import Foundation

/// Magnitud de energía que mide un dispositivo.
public enum EnergyKind: String, Codable, Equatable, Sendable {
    case power
    case voltage
    case current
    case totalConsumption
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
        case .camera, .thermostat, .fan:
            return nil
        }
    }

    /// Si la interfaz puede ofrecer un control para cambiar esta capacidad.
    public var isWritable: Bool {
        switch self {
        case .power, .brightness, .colorTemperature, .color, .camera, .thermostat:
            return true
        case .lock(_, _, let writable),
             .cover(_, _, _, let writable),
             .genericBool(_, _, let writable),
             .genericNumber(_, _, _, _, let writable),
             .genericEnum(_, _, _, let writable),
             .genericText(_, _, let writable):
            return writable
        case .fan(let isOn, let speed, _):
            return isOn != nil || speed != nil
        case .energy, .temperature, .humidity, .battery, .sensor, .unknown:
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
    case genericBool(code: String, value: Bool)
    case genericNumber(code: String, value: Double)
    case genericEnum(code: String, value: String)
    case genericText(code: String, value: String)
}

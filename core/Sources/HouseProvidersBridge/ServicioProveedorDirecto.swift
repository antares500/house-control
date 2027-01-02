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
            lecturas[dispositivo.id] = Self.lectura(dispositivo)
        }
        return lecturas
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

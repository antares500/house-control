import XCTest
import HouseProviders
@testable import HouseSmartLife

/// Tuya en el modelo común: canales e hijos, tipo propio, energía con
/// escala, sensores, comandos seguros e histórico local declarado.
@MainActor
final class TuyaProveedorTests: XCTestCase {

    private func punto(_ codigo: String, _ valor: Any) -> [String: Any] {
        ["code": codigo, "value": valor]
    }

    /// Regleta de dos canales con energía: padre completo y dos hijos.
    func testRegletaCanalesYEnergia() {
        let listado: [[String: Any]] = [[
            "id": "regleta-1", "name": "Regleta cocina", "category": "pc",
            "product": "Regleta", "online": true,
            "home": "Casa", "room": "Cocina",
            "status": [
                punto("switch_1", true),
                punto("switch_2", false),
                punto("cur_power", 1234),
                punto("cur_voltage", 2301),
                punto("cur_current", 540),
                punto("add_ele", 12345),
            ],
        ]]
        let dispositivos = ProveedorTuya.dispositivos(
            desde: listado, estados: [:])
        XCTAssertEqual(dispositivos.count, 3)
        let padre = dispositivos[0]
        XCTAssertEqual(padre.raw["tipoPropio"]?.stringValue, "regleta")
        XCTAssertEqual(padre.homeName, "Casa")
        XCTAssertEqual(padre.roomName, "Cocina")
        let energia = padre.capabilities.compactMap { capacidad -> Double? in
            if case .energy(let codigo, .power, let valor, _) = capacidad,
               codigo == "cur_power" {
                return valor
            }
            return nil
        }
        XCTAssertEqual(energia.first ?? 0, 123.4, accuracy: 0.001)
        XCTAssertTrue(padre.capabilities.contains {
            if case .energyHistory(let estado) = $0 {
                return estado.code == "add_ele" && estado.resolutions.isEmpty
            }
            return false
        })
        let hijos = Array(dispositivos.dropFirst())
        XCTAssertEqual(hijos.map(\.id),
                       ["regleta-1#switch_1", "regleta-1#switch_2"])
        XCTAssertEqual(hijos.map(\.parentID), ["regleta-1", "regleta-1"])
        XCTAssertEqual(
            ProveedorTuya.padreDeCanal("regleta-1#switch_2").padre,
            "regleta-1")
        XCTAssertEqual(
            ProveedorTuya.padreDeCanal("regleta-1#switch_2").codigoCanal,
            "switch_2")
    }

    /// Enchufe e interruptor simples no se duplican como hijo.
    func testEnchufeEInterruptorPropios() {
        let listado: [[String: Any]] = [
            ["id": "enchufe-1", "name": "Enchufe", "category": "cz",
             "online": true, "status": [punto("switch_1", true)]],
            ["id": "interruptor-1", "name": "Interruptor", "category": "kg",
             "online": true,
             "status": [punto("switch_1", true), punto("switch_2", true),
                        punto("switch_3", false)]],
        ]
        let dispositivos = ProveedorTuya.dispositivos(
            desde: listado, estados: [:])
        XCTAssertEqual(
            dispositivos.filter { $0.id == "enchufe-1" }.count, 1)
        XCTAssertFalse(dispositivos.contains {
            $0.id.hasPrefix("enchufe-1#")
        })
        XCTAssertEqual(
            dispositivos.first { $0.id == "enchufe-1" }?
                .raw["tipoPropio"]?.stringValue,
            "enchufe")
        XCTAssertEqual(
            dispositivos.filter { $0.parentID == "interruptor-1" }.count, 3)
        XCTAssertEqual(
            dispositivos.first { $0.id == "interruptor-1" }?
                .raw["tipoPropio"]?.stringValue,
            "interruptor")
    }

    /// Sensor temperatura/humedad/batería e hijo de pasarela con padre.
    func testSensoresEHijoPasarela() {
        let listado: [[String: Any]] = [
            ["id": "sensor-1", "name": "Sensor", "category": "wsdcg",
             "online": true, "parentId": "pasarela-1", "sub": true,
             "status": [
                punto("va_temperature", 215),
                punto("va_humidity", 456),
                punto("battery_percentage", 87),
                punto("doorcontact_state", true),
             ]],
        ]
        let dispositivos = ProveedorTuya.dispositivos(
            desde: listado, estados: [:])
        XCTAssertEqual(dispositivos.count, 1)
        let sensor = dispositivos[0]
        XCTAssertEqual(sensor.parentID, "pasarela-1")
        XCTAssertTrue(sensor.capabilities.contains {
            if case .temperature(_, let valor, _) = $0 {
                return valor == 21.5
            }
            return false
        })
        XCTAssertTrue(sensor.capabilities.contains {
            if case .humidity(_, let valor) = $0 { return valor == 45.6 }
            return false
        })
        XCTAssertTrue(sensor.capabilities.contains {
            if case .battery(_, let valor) = $0 { return valor == 87 }
            return false
        })
        XCTAssertTrue(sensor.capabilities.contains {
            if case .sensorHistory(let estado) = $0 {
                return estado.code == "va_temperature"
            }
            return false
        })
        XCTAssertTrue(sensor.capabilities.contains {
            if case .sensor(let codigo, let valor, _) = $0 {
                return codigo == "doorcontact_state" && valor == 1
            }
            return false
        })
        // El contacto declara histórico local: gráfico del día con
        // intervalos apertura-cierre desde las muestras observadas.
        XCTAssertTrue(sensor.capabilities.contains {
            if case .sensorHistory(let estado) = $0 {
                return estado.code == "doorcontact_state"
                    && estado.kind == "contacto"
            }
            return false
        })
    }

    /// Un texto de sensor no reconocido no es el estado seguro:
    /// «unknown» no es puerta cerrada, sin humo ni sin nadie, y un
    /// número fuera de 0/1 tampoco. Los valores conocidos de cada
    /// lado siguen diciendo lo suyo.
    func testSensorTextoDesconocidoNoEsEstadoSeguro() {
        func sensor(_ codigo: String, _ valor: Any) -> Double?? {
            let dispositivos = ProveedorTuya.dispositivos(
                desde: [["id": "s-1", "name": "Sensor",
                         "category": "mcs", "online": true,
                         "status": [punto(codigo, valor)]]],
                estados: [:])
            for capacidad in dispositivos.first?.capabilities ?? [] {
                if case .sensor(let c, let v, _) = capacidad,
                   c == codigo {
                    return .some(v)
                }
            }
            return nil
        }
        func presencia(_ codigo: String, _ valor: Any) -> Bool?? {
            let dispositivos = ProveedorTuya.dispositivos(
                desde: [["id": "s-1", "name": "Sensor",
                         "category": "pir", "online": true,
                         "status": [punto(codigo, valor)]]],
                estados: [:])
            for capacidad in dispositivos.first?.capabilities ?? [] {
                if case .presence(let estado) = capacidad,
                   estado.code == codigo {
                    return .some(estado.occupied)
                }
            }
            return nil
        }
        // Desconocido: sin dato, no 0.
        XCTAssertEqual(sensor("doorcontact_state", "unknown"),
                       .some(nil))
        XCTAssertEqual(sensor("smoke_sensor_state", "unknown"),
                       .some(nil))
        XCTAssertEqual(sensor("gas_sensor_state", "error"),
                       .some(nil))
        XCTAssertEqual(sensor("water_sensor_state", 2), .some(nil))
        XCTAssertEqual(presencia("motion_state", "unknown"),
                       .some(nil))
        XCTAssertEqual(presencia("pir_state", "unknown"),
                       .some(nil))
        // Conocidos de cada lado, como antes.
        XCTAssertEqual(sensor("doorcontact_state", "open"), .some(1))
        XCTAssertEqual(sensor("doorcontact_state", "closed"),
                       .some(0))
        XCTAssertEqual(sensor("smoke_sensor_state", "alarm"),
                       .some(1))
        XCTAssertEqual(sensor("smoke_sensor_state", "normal"),
                       .some(0))
        XCTAssertEqual(sensor("water_sensor_state", "normal"),
                       .some(0))
        XCTAssertEqual(presencia("motion_state", "pir"), .some(true))
        XCTAssertEqual(presencia("motion_state", "none"),
                       .some(false))
        XCTAssertEqual(presencia("pir_state", "pir"), .some(true))
        XCTAssertEqual(presencia("pir_state", "none"), .some(false))
    }

    /// Comandos: canal hijo, brillo en rango declarado y genérico seguro.
    func testComandos() throws {
        let canal = try ProveedorTuya.comandos(
            accion: .setPower(channel: 2, isOn: false),
            codigoCanal: "switch_2",
            codigos: ["switch_1", "switch_2"])
        XCTAssertEqual(canal.first?["code"] as? String, "switch_2")
        XCTAssertEqual(canal.first?["value"] as? Bool, false)

        let brillo = try ProveedorTuya.comandos(
            accion: .setBrightness(505), codigoCanal: nil,
            codigos: ["switch_led", "bright_value_v2"])
        XCTAssertEqual(brillo.first?["code"] as? String, "bright_value_v2")
        XCTAssertEqual(brillo.first?["value"] as? Int, 505)

        // Desconocido no escribible: no se envía nada.
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .genericBool(code: "misterio", value: true),
            codigoCanal: nil, codigos: ["misterio"]))
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .genericText(code: "nombre", value: "x"),
            codigoCanal: nil, codigos: ["nombre"]))

        // Declarado escribible en la especificación: sí, con su escala.
        let descriptor = ProviderFunctionDescriptor(
            code: "nivel", type: .integer, writable: true,
            range: 0...1000, scale: 1)
        let nivel = try ProveedorTuya.comandos(
            accion: .genericNumber(code: "nivel", value: 12.3),
            codigoCanal: nil, codigos: ["nivel"],
            descriptores: [descriptor])
        XCTAssertEqual(nivel.first?["value"] as? Int, 123)
    }

    /// Descriptores: la especificación manda sobre la inferencia.
    func testDescriptoresEspecificacion() {
        let especificacion = [
            ProviderFunctionDescriptor(
                code: "cur_power", type: .integer, writable: false,
                range: 0...100000, scale: 2, unit: "W"),
            ProviderFunctionDescriptor(
                code: "secreto", type: .string, writable: false),
        ]
        let descriptores = ProveedorTuya.descriptoresConValor(
            estado: [punto("cur_power", 12345), punto("secreto", "x"),
                     punto("switch_1", true)],
            especificacion: especificacion, rangos: [:], enums: [:])
        let potencia = descriptores.first { $0.code == "cur_power" }
        XCTAssertEqual(potencia?.scale, 2)
        XCTAssertEqual(potencia?.scaledNumberValue ?? 0, 123.45,
                       accuracy: 0.001)
        XCTAssertEqual(
            descriptores.first { $0.code == "secreto" }?.writable, false)
        XCTAssertEqual(
            descriptores.first { $0.code == "switch_1" }?.writable, true)
    }

    /// Detección de cámara: sonido escribible como código semántico
    /// conocido; sensibilidades solo con valores declarados, sin
    /// rango supuesto cuando no hay especificación.
    func testDeteccionCamara() throws {
        let listado: [[String: Any]] = [[
            "id": "camara-1", "name": "Cámara", "category": "sp",
            "online": true,
            "status": [
                punto("motion_switch", true),
                punto("motion_sensitivity", "1"),
                punto("decibel_switch", false),
                punto("decibel_sensitivity", "0"),
            ],
        ]]
        let camara = ProveedorTuya.dispositivos(
            desde: listado, estados: [:])[0]
        XCTAssertTrue(camara.capabilities.contains {
            if case .genericBool(let codigo, let valor, let escribible) = $0 {
                return codigo == "decibel_switch" && valor == false
                    && escribible
            }
            return false
        })
        // Sin especificación no se inventan los valores del
        // enumerado: quedan en solo lectura con su valor actual.
        for codigo in ["motion_sensitivity", "decibel_sensitivity"] {
            XCTAssertTrue(camara.capabilities.contains {
                if case .genericText(let c, _, let escribible) = $0 {
                    return c == codigo && !escribible
                }
                return false
            }, codigo)
        }

        // Con valores declarados escribibles se envía el declarado,
        // sin traducir; fuera del enumerado no se envía nada.
        let sensibilidad = ProviderFunctionDescriptor(
            code: "motion_sensitivity", type: .enumeration,
            writable: true, values: ["0", "1", "2"])
        let comando = try ProveedorTuya.comandos(
            accion: .genericEnum(code: "motion_sensitivity", value: "2"),
            codigoCanal: nil, codigos: ["motion_sensitivity"],
            descriptores: [sensibilidad])
        XCTAssertEqual(comando.first?["code"] as? String,
                       "motion_sensitivity")
        XCTAssertEqual(comando.first?["value"] as? String, "2")
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .genericEnum(code: "motion_sensitivity", value: "5"),
            codigoCanal: nil, codigos: ["motion_sensitivity"],
            descriptores: [sensibilidad]))

        // Visión nocturna automática (0) no se enseña como
        // encendida: el modelo común solo sabe encendida/apagada y
        // la automática queda sin valor, no con un estado supuesto.
        for (valor, esperado) in [("0", nil), ("1", false),
                                  ("2", true), ("9", nil)]
            as [(String, Bool?)] {
            let descriptores = ProveedorTuya.descriptoresConValor(
                estado: [punto("basic_nightvision", valor)],
                especificacion: [], rangos: [:], enums: [:])
            let actual = descriptores.first {
                $0.code == "basic_nightvision"
            }?.currentValue
            if let esperado {
                XCTAssertEqual(actual, .bool(esperado), valor)
            } else {
                XCTAssertNil(actual, valor)
            }
        }

        // Si la especificación lo declara de solo lectura, manda
        // ella aunque el código sea semántico conocido.
        let sonidoSoloLectura = ProviderFunctionDescriptor(
            code: "decibel_switch", type: .boolean, writable: false)
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .genericBool(code: "decibel_switch", value: true),
            codigoCanal: nil, codigos: ["decibel_switch"],
            descriptores: [sonidoSoloLectura]))
    }

    /// Visión nocturna automática Tuya (0): el modo declarado se
    /// conserva como dato de solo lectura en vez de perderse en
    /// «sin dato»; encendida/apagada no se duplican como enum.
    func testVisionNocturnaAutomaticaConservada() {
        for (valor, esperado) in [("0", true), ("2", false)] {
            let listado: [[String: Any]] = [[
                "id": "camara-1", "name": "Cámara", "category": "sp",
                "online": true,
                "status": [punto("basic_nightvision", valor)],
            ]]
            let camara = ProveedorTuya.dispositivos(
                desde: listado, estados: [:])[0]
            XCTAssertEqual(camara.capabilities.contains {
                if case .genericEnum(let codigo, let v, _, let esc) = $0 {
                    return codigo == "basic_nightvision"
                        && v == valor && !esc
                }
                return false
            }, esperado, valor)
        }
    }

    /// Interruptores de cámara declarados de solo lectura en la
    /// especificación: se enseñan como dato con su papel y no se
    /// escriben, aunque el código sea semántico conocido. Sin
    /// especificación (proyecto cloud) se siguen escribiendo como
    /// hasta ahora, sin duplicar genéricos.
    func testCamaraSoloLecturaDeclarada() throws {
        // motion_tracking primero: consta como código de la
        // capacidad agregada de control de cámara y aun así el
        // rescate de solo lectura no debe descartarse.
        let estado = [
            punto("motion_tracking", true),
            punto("basic_private", false),
            punto("motion_switch", true),
            punto("basic_nightvision", "2"),
        ]
        let listado: [[String: Any]] = [[
            "id": "camara-1", "name": "Cámara", "category": "sp",
            "online": true, "status": estado,
        ]]
        let soloLectura = [
            ProviderFunctionDescriptor(
                code: "motion_tracking", type: .boolean,
                writable: false),
            ProviderFunctionDescriptor(
                code: "basic_private", type: .boolean,
                writable: false),
            ProviderFunctionDescriptor(
                code: "motion_switch", type: .boolean,
                writable: false),
            ProviderFunctionDescriptor(
                code: "basic_nightvision", type: .enumeration,
                writable: false, values: ["0", "1", "2"]),
        ]
        let camara = ProveedorTuya.dispositivos(
            desde: listado, estados: [:],
            descriptores: ["camara-1": soloLectura])[0]
        for (codigo, esperado) in [
            ("motion_tracking", true), ("basic_private", false),
            ("motion_switch", true),
        ] {
            XCTAssertTrue(camara.capabilities.contains {
                if case .genericBool(let c, let valor, let esc) = $0 {
                    return c == codigo && valor == esperado && !esc
                }
                return false
            }, codigo)
        }
        XCTAssertTrue(camara.capabilities.contains {
            if case .genericEnum(let codigo, let valor, _, let esc) = $0 {
                return codigo == "basic_nightvision"
                    && valor == "2" && !esc
            }
            return false
        })

        let codigos: Set<String> = [
            "motion_tracking", "basic_private", "motion_switch",
            "basic_nightvision",
        ]
        for accion in [
            DeviceAction.setCameraPrivacy(true),
            .setCameraNightVision(false),
            .setCameraMotionDetection(false),
            .setCameraTracking(false),
        ] {
            XCTAssertThrowsError(try ProveedorTuya.comandos(
                accion: accion, codigoCanal: nil, codigos: codigos,
                descriptores: soloLectura))
            // Sin especificación no se bloquea lo que hoy se
            // escribe por código semántico conocido.
            XCTAssertNoThrow(try ProveedorTuya.comandos(
                accion: accion, codigoCanal: nil, codigos: codigos))
        }

        // Sin especificación tampoco nacen genéricos de solo
        // lectura que dupliquen los interruptores.
        let sinEspecificacion = ProveedorTuya.dispositivos(
            desde: listado, estados: [:])[0]
        XCTAssertFalse(sinEspecificacion.capabilities.contains {
            if case .genericBool(let codigo, _, let esc) = $0 {
                return codigos.contains(codigo) && !esc
            }
            return false
        })
    }

    /// Seguimiento declarado por alias (`human_tracking`,
    /// `tracking_switch`, `auto_tracking`) de solo lectura: dato
    /// legible con su papel, no interruptor que siempre falla.
    /// Sin especificación sigue escribible por código semántico
    /// conocido, y un alias escribible no queda tapado por otro
    /// de solo lectura del mismo seguimiento.
    func testSeguimientoAliasSoloLectura() throws {
        func camara(
            _ estado: [[String: Any]],
            _ descriptores: [ProviderFunctionDescriptor] = []
        ) -> ProviderDevice {
            ProveedorTuya.dispositivos(
                desde: [[
                    "id": "camara-1", "name": "Cámara",
                    "category": "sp", "online": true,
                    "status": estado,
                ]], estados: [:],
                descriptores: ["camara-1": descriptores])[0]
        }
        func genericoSoloLectura(
            _ dispositivo: ProviderDevice, _ codigo: String
        ) -> Bool {
            dispositivo.capabilities.contains {
                if case .genericBool(let c, let valor, let esc) = $0 {
                    return c == codigo && valor == true && !esc
                }
                return false
            }
        }
        for alias in ["human_tracking", "tracking_switch",
                      "auto_tracking"] {
            let soloLectura = [ProviderFunctionDescriptor(
                code: alias, type: .boolean, writable: false)]
            XCTAssertTrue(
                genericoSoloLectura(
                    camara([punto(alias, true)], soloLectura), alias),
                alias)
            XCTAssertThrowsError(try ProveedorTuya.comandos(
                accion: .setCameraTracking(false), codigoCanal: nil,
                codigos: [alias], descriptores: soloLectura), alias)
            // Sin especificación: interruptor escribible como
            // `motion_tracking`, sin genérico que lo duplique.
            XCTAssertFalse(
                genericoSoloLectura(
                    camara([punto(alias, true)]), alias), alias)
            XCTAssertNoThrow(try ProveedorTuya.comandos(
                accion: .setCameraTracking(false), codigoCanal: nil,
                codigos: [alias]), alias)
        }

        // Alias de solo lectura junto a otro escribible: manda el
        // interruptor y se escribe el escribible, en ambos órdenes.
        for (soloLectura, escribible) in [
            ("human_tracking", "motion_tracking"),
            ("motion_tracking", "human_tracking"),
        ] {
            let descriptores = [
                ProviderFunctionDescriptor(
                    code: soloLectura, type: .boolean, writable: false),
                ProviderFunctionDescriptor(
                    code: escribible, type: .boolean, writable: true),
            ]
            let dispositivo = camara(
                [punto(soloLectura, true), punto(escribible, true)],
                descriptores)
            XCTAssertFalse(
                genericoSoloLectura(dispositivo, soloLectura),
                soloLectura)
            let comandos = try ProveedorTuya.comandos(
                accion: .setCameraTracking(false), codigoCanal: nil,
                codigos: [soloLectura, escribible],
                descriptores: descriptores)
            XCTAssertEqual(comandos.first?["code"] as? String,
                           escribible)
        }
    }

    /// PTZ por ejes declarados: el enumerado de direcciones manda
    /// (solo 2/6 = solo horizontal), el zoom no inventa giro, la
    /// patrulla no inventa ejes y lo declarado de solo lectura no
    /// se ofrece ni se escribe. Sin especificación se mantiene el
    /// código semántico conocido de 8 direcciones.
    func testPTZPorEjesDeclaradosYSoloLectura() throws {
        func camara(
            _ estado: [[String: Any]],
            _ descriptores: [ProviderFunctionDescriptor]
        ) -> ProviderDevice {
            ProveedorTuya.dispositivos(
                desde: [[
                    "id": "camara-ptz", "name": "Cámara",
                    "category": "sp", "online": true,
                    "status": estado,
                ]], estados: [:],
                descriptores: ["camara-ptz": descriptores])[0]
        }
        func ptzDe(_ dispositivo: ProviderDevice) -> PTZState? {
            for capacidad in dispositivo.capabilities {
                if case .cameraControl(let estado) = capacidad {
                    return estado.ptz
                }
            }
            return nil
        }

        // Solo horizontal declarada: sin inclinación ni zoom.
        let horizontal = camara(
            [punto("ptz_control", "2")],
            [ProviderFunctionDescriptor(
                code: "ptz_control", type: .enumeration,
                writable: true, values: ["2", "6"])])
        XCTAssertEqual(ptzDe(horizontal)?.canPan, true)
        XCTAssertEqual(ptzDe(horizontal)?.canTilt, false)
        XCTAssertEqual(ptzDe(horizontal)?.canZoom, false)
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .ptzMove(pan: 0, tilt: 1, zoom: 0),
            codigoCanal: nil, codigos: ["ptz_control"],
            descriptores: [ProviderFunctionDescriptor(
                code: "ptz_control", type: .enumeration,
                writable: true, values: ["2", "6"])]))
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .ptzMove(pan: 1, tilt: 0, zoom: 0),
            codigoCanal: nil, codigos: ["ptz_control"],
            descriptores: [ProviderFunctionDescriptor(
                code: "ptz_control", type: .enumeration,
                writable: true, values: ["2", "6"])]))

        // Zoom a secas: zoom sí, giro e inclinación no. Y pedir
        // zoom sin `zoom_control` no gira a la derecha.
        let soloZoom = camara(
            [punto("zoom_control", "1")],
            [ProviderFunctionDescriptor(
                code: "zoom_control", type: .enumeration,
                writable: true, values: ["0", "1"])])
        XCTAssertEqual(ptzDe(soloZoom)?.canZoom, true)
        XCTAssertEqual(ptzDe(soloZoom)?.canPan, false)
        XCTAssertEqual(ptzDe(soloZoom)?.canTilt, false)
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .ptzMove(pan: 0, tilt: 0, zoom: 1),
            codigoCanal: nil, codigos: ["ptz_control"]))

        // Patrulla a secas: interruptor propio, sin ejes PTZ.
        let patrulla = camara(
            [punto("cruise_switch", true)],
            [ProviderFunctionDescriptor(
                code: "cruise_switch", type: .boolean,
                writable: true)])
        XCTAssertNil(ptzDe(patrulla))
        XCTAssertTrue(patrulla.capabilities.contains {
            if case .genericBool(let codigo, _, let esc) = $0 {
                return codigo == "cruise_switch" && esc
            }
            return false
        })

        // Todo PTZ de solo lectura: dato genérico, sin botones y
        // `comandos` rechaza mover, posición, calibrar y parar.
        let soloLectura = [
            ProviderFunctionDescriptor(
                code: "ptz_control", type: .enumeration,
                writable: false, values: ["0", "2", "4", "6"]),
            ProviderFunctionDescriptor(
                code: "zoom_control", type: .enumeration,
                writable: false, values: ["0", "1"]),
            ProviderFunctionDescriptor(
                code: "ptz_preset", type: .enumeration,
                writable: false, values: ["1"]),
            ProviderFunctionDescriptor(
                code: "ptz_calibration", type: .boolean,
                writable: false),
            ProviderFunctionDescriptor(
                code: "ptz_stop", type: .boolean, writable: false),
        ]
        let declarada = camara(
            [punto("ptz_control", "2"), punto("ptz_stop", false)],
            soloLectura)
        XCTAssertNil(ptzDe(declarada))
        XCTAssertTrue(declarada.capabilities.contains {
            if case .genericEnum(let codigo, _, _, let esc) = $0 {
                return codigo == "ptz_control" && !esc
            }
            return false
        })
        let codigos: Set<String> = [
            "ptz_control", "zoom_control", "ptz_preset",
            "ptz_calibration", "ptz_stop",
        ]
        for accion in [
            DeviceAction.ptzMove(pan: 1, tilt: 0, zoom: 0),
            .ptzMove(pan: 0, tilt: 0, zoom: 1),
            .ptzGoToPreset("1"),
            .ptzGoToPreset("calibrar"),
            .ptzStop,
        ] {
            XCTAssertThrowsError(try ProveedorTuya.comandos(
                accion: accion, codigoCanal: nil,
                codigos: codigos, descriptores: soloLectura))
            // Sin especificación no se bloquea lo que hoy se
            // escribe por código semántico conocido.
            XCTAssertNoThrow(try ProveedorTuya.comandos(
                accion: accion, codigoCanal: nil, codigos: codigos))
        }

        // Sin especificación: 8 direcciones como hasta ahora.
        let sinEspecificacion = ProveedorTuya.dispositivos(
            desde: [[
                "id": "camara-ptz", "name": "Cámara",
                "category": "sp", "online": true,
                "status": [punto("ptz_control", "2")],
            ]], estados: [:])[0]
        XCTAssertEqual(ptzDe(sinEspecificacion)?.canPan, true)
        XCTAssertEqual(ptzDe(sinEspecificacion)?.canTilt, true)
    }

    /// Interruptor de enchufe/regleta declarado de solo lectura en
    /// la especificación: se enseña como dato «Encendido» y no se
    /// ofrece ni se escribe como control, aunque el código sea
    /// semántico conocido. Sin especificación (proyecto cloud) se
    /// sigue ofreciendo y escribiendo como hasta ahora.
    func testInterruptorEnchufeSoloLecturaDeclarada() throws {
        let listado: [[String: Any]] = [[
            "id": "regleta-1", "name": "Regleta", "category": "pc",
            "online": true,
            "status": [punto("switch_1", true),
                       punto("switch_2", false)],
        ]]
        let soloLectura = [
            ProviderFunctionDescriptor(
                code: "switch_1", type: .boolean, writable: false),
            ProviderFunctionDescriptor(
                code: "switch_2", type: .boolean, writable: true),
        ]
        let dispositivos = ProveedorTuya.dispositivos(
            desde: listado, estados: [:],
            descriptores: ["regleta-1": soloLectura])
        // Un solo canal escribible: no nace hijo accionable del
        // canal de solo lectura ni se duplica el escribible.
        XCTAssertEqual(dispositivos.count, 1)
        let regleta = dispositivos[0]
        XCTAssertTrue(regleta.capabilities.contains {
            if case .genericBool(let codigo, let valor, let esc) = $0 {
                return codigo == "switch_1" && valor == true && !esc
            }
            return false
        })
        XCTAssertTrue(regleta.capabilities.contains {
            if case .power(let codigo, let canal, let encendido) = $0 {
                return codigo == "switch_2" && canal == 2
                    && encendido == false
            }
            return false
        })
        XCTAssertFalse(regleta.capabilities.contains {
            if case .power(let codigo, _, _) = $0 {
                return codigo == "switch_1"
            }
            return false
        })

        let codigos: Set<String> = ["switch_1", "switch_2"]
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setPower(channel: 1, isOn: false),
            codigoCanal: nil, codigos: codigos,
            descriptores: soloLectura))
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setPower(channel: nil, isOn: false),
            codigoCanal: "switch_1", codigos: codigos,
            descriptores: soloLectura))
        // El canal escribible y el genérico sin especificación
        // siguen escribiendo.
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .setPower(channel: 2, isOn: true),
            codigoCanal: nil, codigos: codigos,
            descriptores: soloLectura))
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .setPower(channel: 1, isOn: false),
            codigoCanal: nil, codigos: codigos))

        // Enchufe simple con `switch` de solo lectura: dato, no
        // capacidad de encendido.
        let enchufe = ProveedorTuya.dispositivos(
            desde: [[
                "id": "enchufe-1", "name": "Enchufe",
                "category": "cz", "online": true,
                "status": [punto("switch", true)],
            ]], estados: [:],
            descriptores: ["enchufe-1": [
                ProviderFunctionDescriptor(
                    code: "switch", type: .boolean, writable: false),
            ]])[0]
        XCTAssertTrue(enchufe.capabilities.contains {
            if case .genericBool(let codigo, let valor, let esc) = $0 {
                return codigo == "switch" && valor == true && !esc
            }
            return false
        })
        XCTAssertFalse(enchufe.capabilities.contains {
            if case .power = $0 { return true }
            return false
        })
    }

    /// Refresco parcial: solo entra en el histórico local lo leído
    /// en esa petición; el resto conserva su valor guardado y no
    /// finge una muestra con la hora actual.
    func testRefrescoParcialSoloRegistraLoLeido() {
        let listado: [[String: Any]] = [
            ["id": "enchufe-1", "name": "Enchufe", "category": "cz",
             "online": true,
             "status": [punto("switch_1", true),
                        punto("cur_power", 100)]],
            ["id": "regleta-1", "name": "Regleta", "category": "pc",
             "online": true,
             "status": [punto("switch_1", true),
                        punto("switch_2", false),
                        punto("cur_power", 200)]],
        ]
        let todos = ProveedorTuya.dispositivos(
            desde: listado, estados: [:])
        let leidos = ProveedorTuya.soloLeidos(
            todos, estados: ["regleta-1": [punto("cur_power", 210)]])
        XCTAssertEqual(
            leidos.map(\.id),
            ["regleta-1", "regleta-1#switch_1", "regleta-1#switch_2"])
        XCTAssertTrue(ProveedorTuya.soloLeidos(
            todos, estados: [:]).isEmpty)
    }

    /// Refresco sin lectura: si la cuenta no devuelve el estado
    /// de un padre pedido (o lo devuelve sin puntos), no hay
    /// lectura que dar por buena; el valor guardado no se
    /// presenta como actual.
    func testRefrescoSinLecturaNoEsExito() {
        let estados: [String: [[String: Any]]] = [
            "enchufe-1": [punto("switch_1", true)],
            "regleta-1": [],
        ]
        XCTAssertEqual(
            ProveedorTuya.padresSinLectura(
                pedidos: ["enchufe-1", "regleta-1", "camara-1"],
                estados: estados),
            ["regleta-1", "camara-1"])
        XCTAssertTrue(ProveedorTuya.padresSinLectura(
            pedidos: ["enchufe-1"], estados: estados).isEmpty)
        XCTAssertTrue(ProveedorTuya.padresSinLectura(
            pedidos: [], estados: [:]).isEmpty)
    }

    /// Grabación y patrulla declaradas como enumerado no son un
    /// interruptor: se ofrecen con los valores declarados y
    /// escribir un booleano en ese punto se rechaza. Otro tipo no
    /// booleano queda como dato de solo lectura.
    func testGrabacionYPatrullaEnumeradasNoSonInterruptor() throws {
        let descriptores = [
            ProviderFunctionDescriptor(
                code: "record_switch", type: .enumeration,
                writable: true, values: ["0", "1", "2"]),
            ProviderFunctionDescriptor(
                code: "cruise_switch", type: .integer,
                writable: true),
        ]
        let camara = ProveedorTuya.dispositivos(
            desde: [[
                "id": "camara-1", "name": "Cámara",
                "category": "sp", "online": true,
                "status": [punto("record_switch", "1"),
                           punto("cruise_switch", 2)],
            ]], estados: [:],
            descriptores: ["camara-1": descriptores])[0]
        XCTAssertTrue(camara.capabilities.contains {
            if case .genericEnum(let codigo, let valor, let valores,
                                 let esc) = $0 {
                return codigo == "record_switch" && valor == "1"
                    && valores == ["0", "1", "2"] && esc
            }
            return false
        })
        XCTAssertTrue(camara.capabilities.contains {
            if case .genericEnum(let codigo, let valor, let valores,
                                 let esc) = $0 {
                return codigo == "cruise_switch" && valor == "2"
                    && valores.isEmpty && !esc
            }
            return false
        })
        XCTAssertFalse(camara.capabilities.contains {
            if case .genericBool(let codigo, _, _) = $0 {
                return codigo == "record_switch"
                    || codigo == "cruise_switch"
            }
            return false
        })
        // El enumerado se escribe con su valor declarado…
        let comandos = try ProveedorTuya.comandos(
            accion: .genericEnum(code: "record_switch", value: "2"),
            codigoCanal: nil, codigos: ["record_switch"],
            descriptores: descriptores)
        XCTAssertEqual(comandos.first?["value"] as? String, "2")
        // …y un booleano en ese punto, nunca.
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .genericBool(code: "record_switch", value: true),
            codigoCanal: nil, codigos: ["record_switch"],
            descriptores: descriptores))
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .genericBool(code: "cruise_switch", value: true),
            codigoCanal: nil, codigos: ["cruise_switch"],
            descriptores: descriptores))
    }

    /// Canal o genérico sobre un código que el dispositivo no
    /// declara: no se envía nada. El hijo «padre#switch_9» de una
    /// regleta que solo declara dos canales no acciona un punto
    /// inexistente, y un genérico conocido ausente tampoco.
    func testCanalYGenericoNoDeclaradosNoSeEscriben() throws {
        let codigos: Set<String> = ["switch_1", "switch_2"]
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setPower(channel: nil, isOn: true),
            codigoCanal: "switch_9", codigos: codigos))
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .genericBool(code: "switch_9", value: true),
            codigoCanal: nil, codigos: codigos))
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .genericBool(code: "basic_flip", value: true),
            codigoCanal: nil, codigos: codigos))
        // El canal declarado y el genérico presente siguen igual.
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .setPower(channel: nil, isOn: true),
            codigoCanal: "switch_2", codigos: codigos))
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .genericBool(code: "switch_2", value: true),
            codigoCanal: nil, codigos: codigos))
    }

    /// Interruptor o canal declarado con otro tipo que booleano
    /// (enumerado de modos, entero): no es un encendido. Se
    /// ofrece genérico con su tipo y valores declarados, sin
    /// hijo de canal accionable, y escribirle un booleano se
    /// rechaza; un alias booleano escribible sigue valiendo.
    func testInterruptorYCanalNoBooleanosNoSonEncendido() throws {
        let descriptores = [
            ProviderFunctionDescriptor(
                code: "switch_1", type: .enumeration,
                writable: true, values: ["0", "1", "2"]),
            ProviderFunctionDescriptor(
                code: "switch_2", type: .boolean, writable: true),
        ]
        let dispositivos = ProveedorTuya.dispositivos(
            desde: [[
                "id": "regleta-1", "name": "Regleta",
                "category": "pc", "online": true,
                "status": [punto("switch_1", "1"),
                           punto("switch_2", true)],
            ]], estados: [:],
            descriptores: ["regleta-1": descriptores])
        // Un solo canal booleano: no nace hijo del enumerado ni
        // se duplica el booleano.
        XCTAssertEqual(dispositivos.count, 1)
        let regleta = dispositivos[0]
        XCTAssertTrue(regleta.capabilities.contains {
            if case .genericEnum(let codigo, let valor, let valores,
                                 let esc) = $0 {
                return codigo == "switch_1" && valor == "1"
                    && valores == ["0", "1", "2"] && esc
            }
            return false
        })
        XCTAssertFalse(regleta.capabilities.contains {
            if case .power(let codigo, _, _) = $0 {
                return codigo == "switch_1"
            }
            return false
        })
        XCTAssertTrue(regleta.capabilities.contains {
            if case .power(let codigo, let canal, let encendido) = $0 {
                return codigo == "switch_2" && canal == 2
                    && encendido == true
            }
            return false
        })

        let codigos: Set<String> = ["switch_1", "switch_2"]
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setPower(channel: 1, isOn: false),
            codigoCanal: nil, codigos: codigos,
            descriptores: descriptores))
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setPower(channel: nil, isOn: false),
            codigoCanal: "switch_1", codigos: codigos,
            descriptores: descriptores))
        // El enumerado se escribe con su valor declarado y el
        // canal booleano como siempre.
        let comandos = try ProveedorTuya.comandos(
            accion: .genericEnum(code: "switch_1", value: "2"),
            codigoCanal: nil, codigos: codigos,
            descriptores: descriptores)
        XCTAssertEqual(comandos.first?["value"] as? String, "2")
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .setPower(channel: 2, isOn: false),
            codigoCanal: nil, codigos: codigos,
            descriptores: descriptores))

        // Enchufe con `switch` entero declarado: número genérico
        // con su rango, no capacidad de encendido, y `setPower`
        // sin canal no le manda un booleano.
        let entero = [
            ProviderFunctionDescriptor(
                code: "switch", type: .integer, writable: true,
                range: 0...2),
        ]
        let enchufe = ProveedorTuya.dispositivos(
            desde: [[
                "id": "enchufe-1", "name": "Enchufe",
                "category": "cz", "online": true,
                "status": [punto("switch", 1)],
            ]], estados: [:],
            descriptores: ["enchufe-1": entero])[0]
        XCTAssertTrue(enchufe.capabilities.contains {
            if case .genericNumber(let codigo, let valor, let rango,
                                   _, let esc) = $0 {
                return codigo == "switch" && valor == 1
                    && rango?.lowerBound == 0
                    && rango?.upperBound == 2 && esc
            }
            return false
        })
        XCTAssertFalse(enchufe.capabilities.contains {
            if case .power = $0 { return true }
            return false
        })
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setPower(channel: nil, isOn: true),
            codigoCanal: nil, codigos: ["switch"],
            descriptores: entero))
        // Un alias no booleano no tapa a otro booleano escribible.
        let alias = try ProveedorTuya.comandos(
            accion: .setPower(channel: nil, isOn: true),
            codigoCanal: nil, codigos: ["switch", "switch_1"],
            descriptores: entero + [
                ProviderFunctionDescriptor(
                    code: "switch_1", type: .boolean, writable: true),
            ])
        XCTAssertEqual(alias.first?["code"] as? String, "switch_1")
        // Sin especificación se sigue escribiendo como hasta ahora.
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .setPower(channel: nil, isOn: true),
            codigoCanal: nil, codigos: ["switch"]))
    }

    /// Interruptores de cámara declarados con otro tipo que
    /// booleano (privacidad/movimiento/seguimiento enumerados,
    /// nocturna sin el valor destino): no se ofrecen como
    /// interruptor «sin dato» ni reciben un booleano o un «2»
    /// no declarado; quedan genéricos con sus valores y un
    /// alias booleano de seguimiento sigue valiendo.
    func testCamaraNoBooleanaNoRecibeInterruptor() throws {
        let descriptores = [
            ProviderFunctionDescriptor(
                code: "basic_private", type: .enumeration,
                writable: true, values: ["0", "1", "2"]),
            ProviderFunctionDescriptor(
                code: "motion_switch", type: .integer,
                writable: true, range: 0...2),
            ProviderFunctionDescriptor(
                code: "basic_nightvision", type: .enumeration,
                writable: true, values: ["0", "1"]),
            ProviderFunctionDescriptor(
                code: "motion_tracking", type: .enumeration,
                writable: true, values: ["off", "on"]),
            ProviderFunctionDescriptor(
                code: "human_tracking", type: .boolean,
                writable: true),
        ]
        let camara = ProveedorTuya.dispositivos(
            desde: [[
                "id": "camara-1", "name": "Cámara",
                "category": "sp", "online": true,
                "status": [punto("basic_private", "1"),
                           punto("motion_switch", 1),
                           punto("basic_nightvision", "1"),
                           punto("motion_tracking", "on"),
                           punto("human_tracking", true)],
            ]], estados: [:],
            descriptores: ["camara-1": descriptores])[0]
        // Genéricos con lo declarado, sin duplicar.
        XCTAssertEqual(camara.capabilities.filter {
            $0.code == "basic_private"
        }.count, 1)
        XCTAssertTrue(camara.capabilities.contains {
            if case .genericEnum(let codigo, let valor, let valores,
                                 let esc) = $0 {
                return codigo == "basic_private" && valor == "1"
                    && valores == ["0", "1", "2"] && esc
            }
            return false
        })
        XCTAssertTrue(camara.capabilities.contains {
            if case .genericNumber(let codigo, _, _, _, _) = $0 {
                return codigo == "motion_switch"
            }
            return false
        })
        XCTAssertFalse(camara.capabilities.contains {
            if case .camera(let privacidad, _, let movimiento,
                            _, _) = $0 {
                return privacidad != nil || movimiento != nil
            }
            return false
        })

        let codigos: Set<String> = [
            "basic_private", "motion_switch", "basic_nightvision",
            "motion_tracking", "human_tracking",
        ]
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setCameraPrivacy(true), codigoCanal: nil,
            codigos: codigos, descriptores: descriptores))
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setCameraMotionDetection(true),
            codigoCanal: nil, codigos: codigos,
            descriptores: descriptores))
        // Nocturna solo automática/apagada: encenderla no envía
        // un «2» que la especificación no declara; apagar sí.
        XCTAssertThrowsError(try ProveedorTuya.comandos(
            accion: .setCameraNightVision(true), codigoCanal: nil,
            codigos: codigos, descriptores: descriptores))
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .setCameraNightVision(false), codigoCanal: nil,
            codigos: codigos, descriptores: descriptores))
        // El alias booleano de seguimiento manda sobre el
        // enumerado, y el enumerado se escribe con su valor.
        let seguimiento = try ProveedorTuya.comandos(
            accion: .setCameraTracking(false), codigoCanal: nil,
            codigos: codigos, descriptores: descriptores)
        XCTAssertEqual(
            seguimiento.first?["code"] as? String, "human_tracking")
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .genericEnum(code: "basic_private", value: "2"),
            codigoCanal: nil, codigos: codigos,
            descriptores: descriptores))
        // Sin especificación se sigue escribiendo como hasta ahora.
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .setCameraPrivacy(true), codigoCanal: nil,
            codigos: ["basic_private"]))
        XCTAssertNoThrow(try ProveedorTuya.comandos(
            accion: .setCameraNightVision(true), codigoCanal: nil,
            codigos: ["basic_nightvision"]))
    }
}

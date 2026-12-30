import XCTest
@testable import HouseProviders

final class MapeadorFuncionesTests: XCTestCase {
    private func descriptor(
        _ code: String,
        _ type: FunctionValueType,
        writable: Bool = true,
        range: ClosedRange<Double>? = nil,
        scale: Int = 0,
        unit: String? = nil,
        values: [String] = [],
        value: JSONValue? = nil
    ) -> ProviderFunctionDescriptor {
        ProviderFunctionDescriptor(
            code: code,
            type: type,
            writable: writable,
            range: range,
            scale: scale,
            unit: unit,
            values: values,
            currentValue: value
        )
    }

    func testLuzConBrilloTemperaturaYColor() {
        let capabilities = ProviderCapabilityMapper.capabilities(from: [
            descriptor("switch_led", .boolean, value: .bool(true)),
            descriptor("bright_value", .integer, range: 10...1000, value: .number(500)),
            descriptor("temp_value", .integer, range: 0...1000, value: .number(250)),
            descriptor("colour_data", .string, value: .string("00f0")),
            descriptor("work_mode", .enumeration, values: ["white", "colour"], value: .string("white")),
        ])

        XCTAssertTrue(capabilities.contains(.power(code: "switch_led", channel: nil, isOn: true)))
        XCTAssertTrue(capabilities.contains(.brightness(code: "bright_value", range: 10...1000, value: 500)))
        XCTAssertTrue(capabilities.contains(.colorTemperature(code: "temp_value", range: 0...1000, value: 250)))
        XCTAssertTrue(capabilities.contains(.color(code: "colour_data", value: "00f0")))
        XCTAssertTrue(capabilities.contains(.genericEnum(
            code: "work_mode", value: "white", values: ["white", "colour"], writable: true
        )))
    }

    func testRegletaMulticanalConEnergiaEscalada() {
        let capabilities = ProviderCapabilityMapper.capabilities(from: [
            descriptor("switch_1", .boolean, value: .bool(true)),
            descriptor("switch_2", .boolean, value: .bool(false)),
            descriptor("switch_3", .boolean, value: .bool(true)),
            descriptor("cur_power", .integer, writable: false, scale: 1, value: .number(123)),
            descriptor("cur_voltage", .integer, writable: false, scale: 1, value: .number(2305)),
            descriptor("add_ele", .integer, writable: false, scale: 2, value: .number(4567)),
        ])

        XCTAssertTrue(capabilities.contains(.power(code: "switch_1", channel: 1, isOn: true)))
        XCTAssertTrue(capabilities.contains(.power(code: "switch_2", channel: 2, isOn: false)))
        XCTAssertTrue(capabilities.contains(.power(code: "switch_3", channel: 3, isOn: true)))
        XCTAssertTrue(capabilities.contains(.energy(
            code: "cur_power", kind: .power, value: 12.3, unit: "W"
        )))
        XCTAssertTrue(capabilities.contains(.energy(
            code: "cur_voltage", kind: .voltage, value: 230.5, unit: "V"
        )))
        XCTAssertTrue(capabilities.contains(.energy(
            code: "add_ele", kind: .totalConsumption, value: 45.67, unit: "kWh"
        )))
    }

    func testDesconocidosComoGenericosSegunTipo() {
        let capabilities = ProviderCapabilityMapper.capabilities(from: [
            descriptor("inventado_bool", .boolean, value: .bool(true)),
            descriptor("inventado_numero", .integer, range: 0...50, unit: "%", value: .number(20)),
            descriptor(
                "inventado_modo", .enumeration,
                values: ["a", "b"], value: .string("b")
            ),
            descriptor("inventado_texto", .string, value: .string("hola")),
        ])

        XCTAssertTrue(capabilities.contains(.genericBool(
            code: "inventado_bool", value: true, writable: true
        )))
        XCTAssertTrue(capabilities.contains(.genericNumber(
            code: "inventado_numero", value: 20, range: 0...50, unit: "%", writable: true
        )))
        XCTAssertTrue(capabilities.contains(.genericEnum(
            code: "inventado_modo", value: "b", values: ["a", "b"], writable: true
        )))
        // El texto desconocido nunca se ofrece para escribir.
        XCTAssertTrue(capabilities.contains(.genericText(
            code: "inventado_texto", value: "hola", writable: false
        )))
    }

    func testRawYFaultSoloLectura() {
        let capabilities = ProviderCapabilityMapper.capabilities(from: [
            descriptor("datos_crudos", .raw, value: .string("AAEC")),
            descriptor("fallos", .fault, value: .number(4)),
        ])

        XCTAssertEqual(capabilities.count, 2)
        for capability in capabilities {
            XCTAssertFalse(capability.isWritable)
            if case .unknown = capability {
                // Esperado: se conserva sin interpretar.
            } else {
                XCTFail("RAW y fault deben quedar como desconocidos: \(capability)")
            }
        }
    }

    func testCamaraYTermostatoAgregados() {
        let camera = ProviderCapabilityMapper.capabilities(from: [
            descriptor("basic_private", .boolean, value: .bool(false)),
            descriptor("basic_nightvision", .boolean, value: .bool(true)),
            descriptor("motion_switch", .boolean, value: .bool(true)),
            descriptor("ptz_control", .string, value: .string("0")),
        ])
        // ptz_control da dos capacidades: la cámara agregada y su
        // control PTZ propio (capacidades ampliadas).
        XCTAssertEqual(camera.count, 2)
        XCTAssertTrue(camera.contains(.camera(
            privacy: false,
            nightVision: true,
            motionDetection: true,
            recording: nil,
            panTilt: true
        )))
        XCTAssertTrue(camera.contains(.cameraControl(
            CameraControlState(code: "ptz_control", ptz: PTZState()))))

        let thermostat = ProviderCapabilityMapper.capabilities(from: [
            descriptor("temp_current", .integer, writable: false, scale: 1, value: .number(215)),
            descriptor("temp_set", .integer, range: 50...300, scale: 1, value: .number(220)),
            descriptor(
                "mode", .enumeration,
                values: ["auto", "manual"], value: .string("auto")
            ),
        ])
        XCTAssertEqual(thermostat, [.thermostat(
            currentTemperature: 21.5,
            targetTemperature: 22,
            targetRange: 5...30,
            mode: "auto",
            availableModes: ["auto", "manual"]
        )])
    }

    func testJSONValueIdaYVuelta() throws {
        let original: [String: JSONValue] = [
            "nombre": .string("Salón"),
            "encendido": .bool(true),
            "brillo": .number(42),
            "canales": .array([.number(1), .null]),
            "extra": .object(["modo": .string("auto")]),
        ]
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode([String: JSONValue].self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testTipoDeFuncionAceptaMayusculasDelProveedor() throws {
        let data = Data(#""Boolean""#.utf8)
        let type = try JSONDecoder().decode(FunctionValueType.self, from: data)
        XCTAssertEqual(type, .boolean)
    }
}

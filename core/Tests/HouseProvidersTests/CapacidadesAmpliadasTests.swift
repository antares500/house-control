import XCTest
@testable import HouseProviders

/// Pruebas falsas por familia amplia: electrodoméstico, clima de agua,
/// cámara PTZ/mirilla, presencia, sensores y energía con histórico.
final class CapacidadesAmpliadasTests: XCTestCase {

    func testLavadoraDesdeDescriptores() {
        let caps = ProviderCapabilityMapper.capabilities(from: [
            .init(code: "wash_program", type: .enumeration, writable: true,
                  values: ["algodon", "rapido"], currentValue: .string("algodon")),
            .init(code: "work_status", type: .enumeration,
                  currentValue: .string("washing")),
            .init(code: "remaining_time", type: .integer, unit: "min",
                  currentValue: .number(42)),
            .init(code: "pause", type: .boolean, writable: true,
                  currentValue: .bool(false)),
            .init(code: "door_state", type: .boolean, currentValue: .bool(false)),
        ])
        guard case .appliance(let state) = caps.first else {
            return XCTFail("sin electrodoméstico: \(caps)")
        }
        XCTAssertEqual(state.program, "algodon")
        XCTAssertEqual(state.availablePrograms, ["algodon", "rapido"])
        XCTAssertEqual(state.phase, "washing")
        XCTAssertEqual(state.remainingSeconds, 42 * 60)
        XCTAssertEqual(state.isRunning, true)
        XCTAssertTrue(state.canPause)
        XCTAssertEqual(state.doorOpen, false)
    }

    func testFrigorificoCompartimentos() {
        let caps = ProviderCapabilityMapper.capabilities(from: [
            .init(code: "fridge_temp", type: .integer, currentValue: .number(4)),
            .init(code: "fridge_temp_set", type: .integer, writable: true,
                  range: 1...8, currentValue: .number(4)),
            .init(code: "freezer_temp", type: .integer, currentValue: .number(-18)),
        ])
        guard case .appliance(let state) = caps.first else {
            return XCTFail("sin frigorífico")
        }
        XCTAssertEqual(state.compartments.count, 2)
        let fridge = state.compartments.first { $0.id == "frigorifico" }
        XCTAssertEqual(fridge?.current, 4)
        XCTAssertEqual(fridge?.target, 4)
        XCTAssertTrue(fridge?.writable == true)
    }

    func testCamaraPTZIntercomYPresets() {
        let caps = ProviderCapabilityMapper.capabilities(from: [
            .init(code: "ptz_control", type: .string, writable: true),
            .init(code: "ptz_preset", type: .enumeration, writable: true,
                  values: ["puerta", "patio"]),
            .init(code: "human_tracking", type: .boolean, writable: true,
                  currentValue: .bool(true)),
            .init(code: "two_way_audio", type: .boolean, writable: true,
                  currentValue: .bool(false)),
        ])
        let control = caps.compactMap { cap -> CameraControlState? in
            if case .cameraControl(let state) = cap { return state }
            return nil
        }.first
        XCTAssertNotNil(control?.ptz)
        XCTAssertEqual(control?.ptz?.presets.map(\.id), ["puerta", "patio"])
        XCTAssertEqual(control?.tracking, true)
        XCTAssertEqual(control?.intercom?.session, .idle)
        XCTAssertTrue(control?.intercom?.canTalk == true)
    }

    func testPresenciaYMirilla() {
        let caps = ProviderCapabilityMapper.capabilities(from: [
            .init(code: "human_presence", type: .boolean,
                  currentValue: .bool(true)),
            .init(code: "doorbell", type: .boolean, writable: true,
                  currentValue: .bool(false)),
        ])
        XCTAssertTrue(caps.contains {
            if case .presence(let state) = $0 { return state.occupied == true }
            return false
        })
        XCTAssertTrue(caps.contains {
            if case .doorViewer(let state) = $0 { return state.canChime }
            return false
        })
    }

    func testCircuitoAerotermiaYAcciones() throws {
        let circuit = ClimateCircuitState(
            id: "acs", name: "Agua caliente", kind: "ACS",
            currentTemperature: 48, targetTemperature: 55,
            targetRange: 35...65, mode: "eco",
            availableModes: ["eco", "confort"], curveSlope: 0.6,
            writable: true
        )
        let cap = Capability.climateCircuit(circuit)
        XCTAssertTrue(cap.isWritable)
        XCTAssertEqual(cap.code, nil)
        let data = try JSONEncoder().encode(
            DeviceAction.setCircuitTarget(circuit: "acs", value: 55)
        )
        let back = try JSONDecoder().decode(DeviceAction.self, from: data)
        XCTAssertEqual(back, .setCircuitTarget(circuit: "acs", value: 55))
    }

    func testHistoricosEnergiaYSensor() {
        let energy = Capability.energyHistory(EnergyHistoryState(
            code: "cur_power", kinds: [.power, .totalConsumption],
            resolutions: [.minute, .hour, .day], maxRangeDays: 90
        ))
        XCTAssertFalse(energy.isWritable)
        XCTAssertEqual(energy.code, "cur_power")
        let sensor = Capability.sensorHistory(SensorHistoryState(
            code: "temp", kind: "temperatura", unit: "°C",
            resolutions: [.hour, .day]
        ))
        XCTAssertEqual(sensor.code, "temp")
        let query = HistoryQuery(
            from: Date(timeIntervalSince1970: 0),
            to: Date(timeIntervalSince1970: 86_400),
            resolution: .hour
        )
        XCTAssertEqual(query.resolution, .hour)
    }

    func testResumenHistoricoSingularYPlural() {
        let una = HistorySeries(
            unit: "kWh", resolution: .hour,
            samples: [HistorySample(
                date: Date(timeIntervalSince1970: 0), value: 2.5)]
        )
        XCTAssertTrue(una.textoResumen.hasPrefix("1 muestra · mínimo "))
        XCTAssertFalse(una.textoResumen.contains("1 muestras"))
        let varias = HistorySeries(
            unit: "kWh", resolution: .hour,
            samples: [
                HistorySample(
                    date: Date(timeIntervalSince1970: 0), value: 1),
                HistorySample(
                    date: Date(timeIntervalSince1970: 3_600), value: 3),
            ]
        )
        XCTAssertTrue(varias.textoResumen.hasPrefix("2 muestras · mínimo "))
        XCTAssertTrue(varias.textoResumen.contains(" · máximo "))
    }

    func testAutomatizacionDispositivoSoloSiDeclarada() {
        let state = CameraControlState(automations: [
            DeviceAutomation(id: "a1", name: "Avisar si hay persona",
                             enabled: true, writable: true),
            DeviceAutomation(id: "a2", enabled: false, writable: false),
        ])
        XCTAssertTrue(Capability.cameraControl(state).isWritable)
        XCTAssertEqual(state.automations.count, 2)
    }
}

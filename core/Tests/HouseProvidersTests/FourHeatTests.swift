import XCTest
@testable import HouseProviders

/// Transporte falso: responde por ruta y registra las peticiones.
final class FourHeatFakeTransport: FourHeatHTTPTransport, @unchecked Sendable {
    var handler: @Sendable (URLRequest) -> (Int, String)
    private(set) var requests: [URLRequest] = []
    private let lock = NSLock()

    init(handler: @escaping @Sendable (URLRequest) -> (Int, String)) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.lock()
        requests.append(request)
        lock.unlock()
        let (status, body) = handler(request)
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil
        )!
        return (Data(body.utf8), response)
    }
}

struct FourHeatFakeClock: FourHeatClock {
    var date: Date
    func now() -> Date { date }
}

final class FourHeatTests: XCTestCase {
    private let fileMap2Ways = """
    {"comunicazione":"2ways","productCode":"P1","productVersion":"4",
     "comandi_log":[
       {"id":"power","label":"Encendido","role":"power","writable":true,"min":0,"max":1},
       {"id":"setpoint","label":"Consigna","role":"setpoint","writable":true,"min":5,"max":30,"unit":"°C"},
       {"id":"level","label":"Potencia","role":"powerLevel","writable":true,"min":0,"max":5},
       {"id":"temp","label":"Ambiente","role":"temperature","writable":false,"unit":"°C"}
     ]}
    """

    private func makeProvider(
        realTimeValues: String,
        withFileMap: Bool = true,
        familia: String = "2ways"
    ) -> (FourHeatProvider, FourHeatFakeTransport) {
        let fileMap = fileMap2Ways
        let transport = FourHeatFakeTransport { request in
            let path = request.url?.path ?? ""
            switch path {
            case "/Token":
                return (200, #"{"access_token":"token-prueba","expires_in":1209600}"#)
            case "/api/User/Info":
                return (404, #"{"error":"sin lista"}"#)
            case "/api/devices/Details":
                return (200, "{\"Name\":\"Caldera pellet\",\"ProductCode\":\"P1\",\"ProductVersion\":\"4\",\"Family\":\"\(familia)\",\"DeviceKey\":\"secreto\"}")
            case "/api/DeviceTypes/LastVersion":
                return withFileMap ? (200, fileMap) : (404, "{}")
            case "/api/devices/realTime":
                return (200, #"{"Values":\#(realTimeValues)}"#)
            case "/api/devices/command":
                return (200, "{}")
            default:
                return (404, "{}")
            }
        }
        let provider = FourHeatProvider(
            configuration: FourHeatConfiguration(
                username: "persona@ejemplo.es",
                password: "no-real",
                deviceIDs: ["estufa-1"]
            ),
            transport: transport,
            clock: FourHeatFakeClock(date: Date(timeIntervalSince1970: 1_700_000_000))
        )
        return (provider, transport)
    }

    func testLoginYLectura2Ways() async throws {
        let (provider, transport) = makeProvider(
            realTimeValues: #"{"power":1,"setpoint":21,"level":3,"temp":20.5}"#
        )
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices[0].provider, .fourHeat)
        XCTAssertEqual(devices[0].category, "caldera")
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .power(_, _, let isOn) = $0 { return isOn == true }
            return false
        })
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .thermostat(let current, let target, _, _, _) = $0 {
                return current == 20.5 && target == 21
            }
            return false
        })
        // El secreto del detalle no se conserva en el payload.
        XCTAssertNil(devices[0].raw["DeviceKey"])
        XCTAssertTrue(transport.requests.contains { $0.url?.path == "/Token" })
    }

    func testSyevoSinFilemapSoloLecturaSinMapear() async throws {
        // Valor syevo de 18 caracteres: marcador + id 00042 + valor 000000000021.
        let (provider, _) = makeProvider(
            realTimeValues: #"["S00042000000000021"]"#,
            withFileMap: false,
            familia: "syevo"
        )
        let devices = try await provider.discoverDevices()
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .unknown(let code, let type, _) = $0 {
                return code == "00042" && type == "sin mapear"
            }
            return false
        })
        XCTAssertFalse(devices[0].capabilities.contains { $0.isWritable })
        do {
            try await provider.perform(
                .setPower(channel: nil, isOn: false), on: "estufa-1"
            )
            XCTFail("Sin filemap no debe escribir")
        } catch FourHeatError.sinFilemap {
            // Esperado.
        }
    }

    func testEncendidoSinConfirmarRechazado() async throws {
        let (provider, transport) = makeProvider(
            realTimeValues: #"{"power":0,"setpoint":21,"level":0,"temp":19}"#
        )
        _ = try await provider.discoverDevices()
        do {
            try await provider.perform(.setPower(channel: nil, isOn: true), on: "estufa-1")
            XCTFail("Encender sin confirmar debe rechazarse")
        } catch FourHeatError.encendidoSinConfirmar {
            // Esperado.
        }
        XCTAssertFalse(transport.requests.contains { $0.url?.path == "/api/devices/command" })
    }

    func testComandoConfirmadoPorRealTime() async throws {
        let (provider, _) = makeProvider(
            realTimeValues: #"{"power":1,"setpoint":22,"level":2,"temp":20}"#
        )
        _ = try await provider.discoverDevices()
        try await provider.perform(
            .setThermostatTarget(22), on: "estufa-1", confirmandoEncendido: false
        )
        let pending = await provider.commandState(for: "estufa-1")
        if case .esperandoConfirmacion = pending {} else {
            XCTFail("Debe esperar confirmación, no darlo por hecho")
        }
        _ = try await provider.refresh(deviceIDs: ["estufa-1"])
        let confirmed = await provider.commandState(for: "estufa-1")
        XCTAssertEqual(confirmed, .confirmado)
    }

    func testConsignaFueraDeLimitesRechazada() async throws {
        let (provider, _) = makeProvider(
            realTimeValues: #"{"power":1,"setpoint":21,"level":2,"temp":20}"#
        )
        _ = try await provider.discoverDevices()
        do {
            try await provider.perform(.setThermostatTarget(99), on: "estufa-1")
            XCTFail("Fuera de límites debe rechazarse")
        } catch FourHeatError.fueraDeLimites {
            // Esperado.
        }
    }

    /// Sesión notificada para persistir y lectura con backoff ante 429.
    func testSesionPersistidaYBackoff429() async throws {
        final class Contador: @unchecked Sendable { var realTime = 0 }
        let contador = Contador()
        let fileMap = fileMap2Ways
        let transport = FourHeatFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/Token":
                return (200, #"{"access_token":"token-prueba","expires_in":1209600}"#)
            case "/api/User/Info":
                return (404, "{}")
            case "/api/devices/Details":
                return (200, #"{"Name":"Caldera","ProductCode":"P1","ProductVersion":"4","Family":"2ways"}"#)
            case "/api/DeviceTypes/LastVersion":
                return (200, fileMap)
            case "/api/devices/realTime":
                contador.realTime += 1
                if contador.realTime == 1 {
                    return (429, "{}")
                }
                return (200, #"{"Values":{"power":1,"setpoint":21,"level":3,"temp":20}}"#)
            default:
                return (404, "{}")
            }
        }
        var sesiones: [FourHeatSession?] = []
        var esperas: [TimeInterval] = []
        let provider = FourHeatProvider(
            configuration: FourHeatConfiguration(
                username: "persona@ejemplo.es",
                password: "secreta-de-prueba",
                deviceIDs: ["estufa-1"]
            ),
            transport: transport,
            clock: FourHeatFakeClock(date: Date(timeIntervalSince1970: 1_700_000_000)),
            onSessionUpdated: { sesiones.append($0) },
            sleep: { esperas.append($0) }
        )
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(contador.realTime, 2)
        XCTAssertEqual(esperas, [1])
        XCTAssertEqual(sesiones.last??.accessToken, "token-prueba")
        XCTAssertEqual(sesiones.last??.deviceIDs, ["estufa-1"])
    }

}

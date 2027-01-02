import XCTest
@testable import HouseProviders

/// Reloj falso: avanza solo cuando el cliente duerme.
final class TapoFakeClock: TapoClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_700_000_000)
    private(set) var sleeps: [TimeInterval] = []

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func sleep(seconds: TimeInterval) async {
        lock.lock()
        sleeps.append(seconds)
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }

    func advance(seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

/// Transporte falso que responde según la ruta y registra las peticiones.
final class TapoFakeTransport: TapoHTTPTransport, @unchecked Sendable {
    struct Request {
        var url: URL
        var headers: [String: String]
        var body: String
    }

    private let lock = NSLock()
    private(set) var requests: [Request] = []
    var handler: @Sendable (URL, String) -> TapoHTTPResponse

    init(handler: @escaping @Sendable (URL, String) -> TapoHTTPResponse) {
        self.handler = handler
    }

    func send(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?
    ) async throws -> TapoHTTPResponse {
        let text = body.map { String(decoding: $0, as: UTF8.self) } ?? ""
        lock.lock()
        requests.append(Request(url: url, headers: headers, body: text))
        lock.unlock()
        return handler(url, text)
    }

    func requests(containing fragment: String) -> [Request] {
        lock.lock()
        defer { lock.unlock() }
        return requests.filter { $0.url.absoluteString.contains(fragment) || $0.body.contains(fragment) }
    }
}

final class TapoTests: XCTestCase {
    private func identity(_ cloud: TapoCloud) -> TapoAppIdentity {
        TapoAppIdentity(
            accessKey: "clave-acceso-ejemplo",
            secretKey: "clave-secreta-ejemplo",
            appType: cloud == .kasa ? "Kasa_Android_Mix" : "TP-Link_Tapo_iOS",
            appVersion: "1.0.0",
            platform: "iOS",
            baseURL: URL(string: "https://n-wap.tplinkcloud.com")!
        )
    }

    private func provider(
        transport: TapoFakeTransport,
        clock: TapoFakeClock = TapoFakeClock()
    ) -> TapoProvider {
        TapoProvider(
            email: "persona@ejemplo.es",
            password: "contrasena-ejemplo",
            terminalUUID: "terminal-estable-ejemplo",
            identities: [.kasa: identity(.kasa), .tapo: identity(.tapo)],
            transport: transport,
            clock: clock,
            nonceProvider: { "nonce-ejemplo" }
        )
    }

    private static func json(_ text: String) -> TapoHTTPResponse {
        TapoHTTPResponse(statusCode: 200, body: Data(text.utf8))
    }

    /// Respuestas base: regional sin URL, login correcto en ambas nubes.
    private static func baseHandler(
        _ url: URL,
        _ body: String
    ) -> TapoHTTPResponse? {
        if url.path.contains("getAccountStatusAndUrl") {
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        if url.path.contains("account/login") {
            return Self.json(#"{"error_code":0,"result":{"token":"token-ejemplo","refreshToken":"refresh-ejemplo"}}"#)
        }
        return nil
    }

    func testLoginConMFA() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body), !url.path.contains("account/login") {
                return base
            }
            if url.path.contains("getEmailVC4TerminalMFA") {
                return Self.json(#"{"error_code":0,"result":{}}"#)
            }
            if url.path.contains("checkMFACodeAndLogin") {
                return Self.json(#"{"error_code":0,"result":{"token":"token-tras-mfa","refreshToken":"refresh-tras-mfa"}}"#)
            }
            if url.path.contains("account/login") {
                // Solo la nube Tapo pide MFA en este escenario.
                if body.contains("TP-Link_Tapo_iOS") {
                    return Self.json(#"{"error_code":-20677,"msg":"MFA required","result":{"MFAProcessId":"proceso-ejemplo"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"token":"token-kasa","refreshToken":"refresh-kasa"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
        }
        let provider = provider(transport: transport)
        do {
            try await provider.connect()
            XCTFail("Debía pedir código MFA")
        } catch TapoError.necesitaCodigoMFA(let cloud) {
            XCTAssertEqual(cloud, .tapo)
        }
        // Se pidió el código por correo con el terminal estable.
        let emailRequests = transport.requests(containing: "getEmailVC4TerminalMFA")
        XCTAssertEqual(emailRequests.count, 1)
        XCTAssertTrue(emailRequests[0].body.contains("terminal-estable-ejemplo"))
        // Firma v2 presente y sin constantes reales.
        XCTAssertNotNil(emailRequests[0].headers["Content-MD5"])
        let authorization = emailRequests[0].headers["X-Authorization"] ?? ""
        XCTAssertTrue(authorization.contains("AccessKey=clave-acceso-ejemplo"))
        XCTAssertTrue(authorization.contains("Timestamp=9999999999"))

        try await provider.completeMFA(cloud: .tapo, code: "123456")
        let devices = try await provider.discoverDevices()
        XCTAssertTrue(devices.isEmpty)
    }

    func testRenovacionAnteTokenCaducado() async throws {
        let counter = Counter()
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if url.path.contains("refreshToken") {
                return Self.json(#"{"error_code":0,"result":{"token":"token-renovado","refreshToken":"refresh-renovado"}}"#)
            }
            if body.contains("getDeviceList") {
                if counter.next() == 1 {
                    return Self.json(#"{"error_code":-20651,"msg":"token expired","result":{}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{"deviceList":[],"total":0}}"#)
        }
        let provider = provider(transport: transport)
        try await provider.connect()
        _ = try await provider.discoverDevices()
        XCTAssertEqual(transport.requests.filter { $0.url.path.contains("refreshToken") }.count, 1)
        // El reintento usa el token renovado.
        let listRequests = transport.requests(containing: "getDeviceList")
        XCTAssertTrue(listRequests.last?.url.absoluteString.contains("token-renovado") ?? false)
    }

    func testListadoDeduplicadoConAliasBase64() async throws {
        let alias = Data("Luz del salón".utf8).base64EncodedString()
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json("""
                {"error_code":0,"result":{"deviceList":[
                  {"deviceId":"abc123","alias":"Enchufe Kasa","deviceType":"IOT.SMARTPLUGSWITCH","deviceModel":"HS100","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"},
                  {"deviceId":"solo-kasa","alias":"Interruptor","deviceType":"IOT.SMARTSWITCH","status":0,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":2,"deviceList":[
                  {"deviceId":"abc123","alias":"\(alias)","deviceType":"SMART.TAPOBULB","deviceModel":"L530","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"},
                  {"deviceId":"desconocido1","alias":"\(alias)","deviceType":"SMART.NUEVO","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 3)
        let merged = devices.first { $0.id == "abc123" }
        XCTAssertEqual(merged?.name, "Luz del salón")
        XCTAssertEqual(merged?.category, "SMART.TAPOBULB")
        let unknown = devices.first { $0.id == "desconocido1" }
        XCTAssertNotNil(unknown)
        XCTAssertFalse(unknown?.capabilities.isEmpty ?? true)
        XCTAssertTrue(unknown?.capabilities.allSatisfy { !$0.isWritable } ?? false)
    }

    func testPassthroughLuzYRegleta() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":2,"deviceList":[
                  {"deviceId":"luz1","alias":"THV6","deviceType":"SMART.TAPOBULB","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"},
                  {"deviceId":"regleta1","alias":"UmVnbGV0YQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"child_device_list\":[{\"device_id\":\"salida1\",\"nickname\":\"U2FsaWRhIDE=\",\"device_on\":true},{\"device_id\":\"salida2\",\"nickname\":\"U2FsaWRhIDI=\",\"device_on\":false}]}}"}}"#)
                }
                if body.contains("get_energy_usage") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"current_power\":12500,\"today_energy\":340}}"}}"#)
                }
                if body.contains("get_device_info") && body.contains("luz1") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"brightness\":80,\"color_temp\":4000,\"hue\":120,\"saturation\":50,\"model\":\"L530\"}}"}}"#)
                }
                if body.contains("get_device_info") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"model\":\"P304M\"}}"}}"#)
                }
                // set_device_info y control_child: éxito sin datos.
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])
        let light = refreshed.first { $0.id == "luz1" }
        XCTAssertTrue(light?.capabilities.contains {
            if case .brightness(_, _, let value) = $0 { return value == 80 }
            return false
        } ?? false)
        // Sin color_temp_range declarado no hay deslizador de blanco
        // con rango inventado: el valor queda en solo lectura.
        XCTAssertFalse(light?.capabilities.contains {
            if case .colorTemperature = $0 { return true }
            return false
        } ?? true)
        XCTAssertTrue(light?.capabilities.contains {
            if case .genericNumber(let code, let value, let range, let unit, let writable) = $0 {
                return code == "color_temp" && value == 4000
                    && range == nil && unit == "K" && !writable
            }
            return false
        } ?? false)
        let strip = refreshed.first { $0.id == "regleta1" }
        XCTAssertTrue(strip?.capabilities.contains {
            if case .energy(_, .power, let value, _) = $0 { return value == 12.5 }
            return false
        } ?? false)
        let child = refreshed.first { $0.id == "regleta1#salida1" }
        XCTAssertEqual(child?.parentID, "regleta1")
        XCTAssertEqual(child?.name, "Salida 1")

        try await provider.perform(.setBrightness(40), on: "luz1")
        try await provider.perform(.setPower(channel: nil, isOn: false), on: "regleta1#salida2")
        let commands = transport.requests(containing: "passthrough")
        XCTAssertTrue(commands.contains { $0.body.contains("set_device_info") && $0.body.contains("40") })
        XCTAssertTrue(commands.contains { $0.body.contains("control_child") && $0.body.contains("salida2") })
    }

    func testErrorInternoDeDispositivo() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json("""
                {"error_code":0,"result":{"deviceList":[
                  {"deviceId":"enchufe1","alias":"Enchufe","deviceType":"IOT.SMARTPLUGSWITCH","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json(#"{"error_code":0,"result":{"total":0,"deviceList":[]}}"#)
            }
            if body.contains("passthrough") {
                // La nube acepta, pero el dispositivo devuelve su propio error.
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"system\":{\"set_relay_state\":{\"err_code\":-1,\"err_msg\":\"device offline\"}}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        do {
            try await provider.perform(.setPower(channel: nil, isOn: true), on: "enchufe1")
            XCTFail("Debía lanzar el error del dispositivo")
        } catch TapoError.dispositivo(let codigo, _) {
            XCTAssertEqual(codigo, -1)
        }
    }

    func testBloqueo20004SinReintentos() async throws {
        let clock = TapoFakeClock()
        let transport = TapoFakeTransport { url, body in
            if url.path.contains("getAccountStatusAndUrl") {
                return Self.json(#"{"error_code":0,"result":{}}"#)
            }
            if url.path.contains("account/login") {
                return Self.json(#"{"error_code":-20004,"msg":"blocked for 900 seconds","result":{}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport, clock: clock)
        do {
            try await provider.connect()
            XCTFail("Debía lanzar bloqueo")
        } catch TapoError.bloqueado(let segundos) {
            XCTAssertTrue((890...900).contains(segundos))
        }
        let attempts = transport.requests(containing: "account/login").count
        // Sin esperar, el siguiente intento ni siquiera sale a la red.
        do {
            try await provider.connect()
            XCTFail("Debía seguir bloqueado")
        } catch TapoError.bloqueado {
        }
        XCTAssertEqual(transport.requests(containing: "account/login").count, attempts)
    }

    /// Con base NBU en la identidad, el listado coloca cámara y
    /// enchufe en la casa y habitación que devuelve la cuenta; el
    /// formato es el que ya espera el cliente, sin verificar contra
    /// una cuenta real.
    func testCasasYHabitacionesNBU() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if url.path.contains("nbu/homes") {
                return Self.json("""
                {"error_code":0,"result":{"homes":[
                  {"name":"Casa de ejemplo","rooms":[
                    {"name":"Salón","deviceIds":["camara1","enchufe1"]}
                  ]}
                ]}}
                """)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":2,"deviceList":[
                  {"deviceId":"camara1","alias":"Q2FtYXJh","deviceType":"SMART.IPCAMERA","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"},
                  {"deviceId":"enchufe1","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
        }
        var identidad = identity(.tapo)
        identidad.nbuBaseURL = URL(string: "https://nbu-wap.tplinkcloud.com")
        let provider = TapoProvider(
            email: "persona@ejemplo.es",
            password: "contrasena-ejemplo",
            terminalUUID: "terminal-estable-ejemplo",
            identities: [.tapo: identidad],
            transport: transport,
            clock: TapoFakeClock(),
            nonceProvider: { "nonce-ejemplo" }
        )
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 2)
        for device in devices {
            XCTAssertEqual(device.homeName, "Casa de ejemplo")
            XCTAssertEqual(device.roomName, "Salón")
        }
        XCTAssertEqual(
            transport.requests.filter { $0.url.path.contains("nbu/homes") }.count, 1)
    }

    /// Con color_temp_range declarado, el blanco sí es deslizador y
    /// su recorrido es exactamente el declarado, ni más ni menos.
    func testBlancoConRangoDeclarado() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":1,"deviceList":[
                  {"deviceId":"luz1","alias":"THV6","deviceType":"SMART.TAPOBULB","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"color_temp\":4000,\"color_temp_range\":[2700,6500],\"model\":\"L530\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])
        let light = refreshed.first { $0.id == "luz1" }
        XCTAssertTrue(light?.capabilities.contains {
            if case .colorTemperature(let code, let range, let value) = $0 {
                return code == "color_temp" && range == 2700...6500 && value == 4000
            }
            return false
        } ?? false)
    }

    /// Privacidad/detección declaradas sin booleano en SMART no
    /// desaparecen: quedan «sin dato» en solo lectura en la
    /// sección Cámara. En IOT con booleano se agrupan ahí con
    /// su papel, no crudas en «Más controles».
    func testCamaraPrivacidadYDeteccionDeclaradas() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json("""
                {"error_code":0,"result":{"deviceList":[
                  {"deviceId":"camara-iot","alias":"Camara IOT","deviceType":"IPC","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":1,"deviceList":[
                  {"deviceId":"camara-smart","alias":"Q2FtYXJh","deviceType":"SMART.IPCAMERA","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("camara-iot")
                    && body.contains("get_realtime") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"emeter\":{\"get_realtime\":{\"err_code\":0}}}"}}"#)
                }
                if body.contains("camara-iot") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"system\":{\"get_sysinfo\":{\"privacy_mode\":true,\"motion_detection\":false,\"err_code\":0}}}"}}"#)
                }
                if body.contains("get_child_device_list") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"privacy_mode\":null,\"motion_detection\":1,\"model\":\"C200\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])

        let smart = refreshed.first { $0.id == "camara-smart" }
        for campo in ["privacy_mode", "motion_detection"] {
            XCTAssertTrue(smart?.capabilities.contains {
                if case .genericBool(let code, let value, let writable) = $0 {
                    return code == campo && value == nil && !writable
                }
                return false
            } ?? false, campo)
        }
        let estadoSmart = smart?.perfil.estadoCamara
        XCTAssertEqual(estadoSmart?.privacidadDeclarada, true)
        XCTAssertNil(estadoSmart?.privacidad)
        XCTAssertEqual(
            estadoSmart?.control(.deteccionMovimiento)?.escribible,
            false)
        XCTAssertFalse(smart?.perfil.genericos.contains {
            $0.code == "privacy_mode" || $0.code == "motion_detection"
        } ?? true)

        let iot = refreshed.first { $0.id == "camara-iot" }
        let estadoIOT = iot?.perfil.estadoCamara
        XCTAssertEqual(estadoIOT?.privacidad, true)
        XCTAssertEqual(estadoIOT?.deteccionMovimiento, false)
        XCTAssertEqual(
            estadoIOT?.control(.privacidad)?.escribible, false)
        XCTAssertFalse(iot?.perfil.genericos.contains {
            $0.code == "privacy_mode" || $0.code == "motion_detection"
        } ?? true)
    }

    /// En IOT, privacidad nula y detección vacía también quedan
    /// «sin dato» en solo lectura en su sección: el volcado
    /// genérico salta null y texto vacío, así que sin este
    /// rescate la capacidad declarada desaparecía entera. Con
    /// booleano sigue mandando el volcado, sin duplicar (prueba
    /// anterior).
    func testCamaraIOTPrivacidadYDeteccionSinValor() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json("""
                {"error_code":0,"result":{"deviceList":[
                  {"deviceId":"camara-iot","alias":"Camara IOT","deviceType":"IPC","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json(
                    #"{"error_code":0,"result":{"total":0,"deviceList":[]}}"#)
            }
            if body.contains("passthrough") {
                if body.contains("get_realtime") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"emeter\":{\"get_realtime\":{\"err_code\":0}}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"system\":{\"get_sysinfo\":{\"privacy_mode\":null,\"motion_detection\":\"\",\"err_code\":0}}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])

        let iot = refreshed.first { $0.id == "camara-iot" }
        for campo in ["privacy_mode", "motion_detection"] {
            XCTAssertTrue(iot?.capabilities.contains {
                if case .genericBool(let code, let value, let writable) = $0 {
                    return code == campo && value == nil && !writable
                }
                return false
            } ?? false, campo)
        }
        let estado = iot?.perfil.estadoCamara
        XCTAssertEqual(estado?.privacidadDeclarada, true)
        XCTAssertNil(estado?.privacidad)
        XCTAssertNil(estado?.deteccionMovimiento)
        XCTAssertEqual(
            estado?.control(.privacidad)?.escribible, false)
        XCTAssertEqual(
            estado?.control(.deteccionMovimiento)?.escribible,
            false)
        XCTAssertFalse(iot?.perfil.genericos.contains {
            $0.code == "privacy_mode" || $0.code == "motion_detection"
        } ?? true)
    }

    /// Privacidad/detección «sin dato» en solo lectura tampoco se
    /// escriben por la acción tipada: sin booleano declarado en
    /// el estado se rechazan sin enviar set_device_info.
    func testCamaraSinBooleanoNoSeEscribe() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(
                    #"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":1,"deviceList":[
                  {"deviceId":"camara-smart","alias":"Q2FtYXJh","deviceType":"SMART.IPCAMERA","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"privacy_mode\":null,\"motion_detection\":1,\"model\":\"C200\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        _ = try await provider.refresh(deviceIDs: [])
        for accion in [DeviceAction.setCameraPrivacy(true),
                       .setCameraMotionDetection(false)] {
            do {
                try await provider.perform(accion, on: "camara-smart")
                XCTFail("Debía rechazar \(accion) sin booleano")
            } catch TapoError.accionNoDisponible {
                // Esperado: «sin dato» en solo lectura.
            }
        }
        XCTAssertFalse(transport.requests.contains {
            $0.body.contains("set_device_info")
        })
    }

    /// Encendido declarado sin valor válido no desaparece ni se
    /// escribe: SMART con `device_on` nulo e IOT con `relay_state`
    /// de texto quedan «sin dato» en solo lectura y `setPower` se
    /// rechaza sin enviar la escritura de ninguno de los dos.
    func testEncendidoSinValorValidoNoSeEscribe() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[{"deviceId":"enchufe-iot","alias":"Enchufe Kasa","deviceType":"IOT.SMARTPLUGSWITCH","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":1,"deviceList":[
                  {"deviceId":"enchufe-smart","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list")
                    || body.contains("get_energy_usage") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                if body.contains("get_sysinfo") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"system\":{\"get_sysinfo\":{\"relay_state\":\"on\",\"err_code\":0}}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":null,\"model\":\"P110\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])
        for (id, codigo) in [("enchufe-smart", "device_on"),
                             ("enchufe-iot", "relay_state")] {
            let enchufe = refreshed.first { $0.id == id }
            XCTAssertTrue(enchufe?.capabilities.contains {
                if case .genericBool(let code, let value, let writable) = $0 {
                    return code == codigo && value == nil && !writable
                }
                return false
            } ?? false, "\(id) debe constar sin dato")
            XCTAssertFalse(enchufe?.capabilities.contains {
                if case .power = $0 { return true }
                return false
            } ?? true, "\(id) no debe ofrecer interruptor")
            do {
                try await provider.perform(
                    .setPower(channel: nil, isOn: true), on: id)
                XCTFail("Debía rechazar setPower en \(id)")
            } catch TapoError.accionNoDisponible {
                // Esperado: «sin dato» en solo lectura.
            }
        }
        XCTAssertFalse(transport.requests.contains {
            $0.body.contains("set_device_info")
                || $0.body.contains("set_relay_state")
        })
    }

    /// Relé IOT numérico fuera de {0, 1} no se pinta encendido
    /// ni se escribe: `relay_state: 2` queda «sin dato» en solo
    /// lectura y `setPower` se rechaza sin `set_relay_state`.
    func testReleFueraDeCeroUnoNoSeEscribe() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[{"deviceId":"enchufe-iot","alias":"Enchufe Kasa","deviceType":"IOT.SMARTPLUGSWITCH","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json(#"{"error_code":0,"result":{"total":0,"deviceList":[]}}"#)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list")
                    || body.contains("get_energy_usage") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                if body.contains("get_sysinfo") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"system\":{\"get_sysinfo\":{\"relay_state\":2,\"err_code\":0}}}"}}"#)
                }
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])
        let enchufe = refreshed.first { $0.id == "enchufe-iot" }
        XCTAssertTrue(enchufe?.capabilities.contains {
            if case .genericBool(let code, let value, let writable) = $0 {
                return code == "relay_state" && value == nil && !writable
            }
            return false
        } ?? false, "relay_state 2 debe constar sin dato")
        XCTAssertFalse(enchufe?.capabilities.contains {
            if case .power = $0 { return true }
            return false
        } ?? true, "relay_state 2 no debe ofrecer interruptor")
        do {
            try await provider.perform(
                .setPower(channel: nil, isOn: true), on: "enchufe-iot")
            XCTFail("Debía rechazar setPower con relay_state 2")
        } catch TapoError.accionNoDisponible {
            // Esperado: «sin dato» en solo lectura.
        }
        XCTAssertFalse(transport.requests.contains {
            $0.body.contains("set_relay_state")
        })
    }

    /// Hijos de regleta con id vacío o duplicado no entran: dos
    /// tomas con el mismo id compartirían registro y tocar una
    /// accionaría la otra. En SMART gana la primera «salida1» y
    /// la de id vacío no aparece; en IOT el hijo sin id en el
    /// índice 1 no colisiona con el declarado «1» ni entra el
    /// de id vacío.
    func testHijosRegletaIdVacioODuplicadoNoEntran() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[{"deviceId":"regleta-iot","alias":"Regleta Kasa","deviceType":"IOT.SMARTPLUGSWITCH","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":1,"deviceList":[
                  {"deviceId":"regleta1","alias":"UmVnbGV0YQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"child_device_list\":[{\"device_id\":\"salida1\",\"nickname\":\"U2FsaWRhIDE=\",\"device_on\":true},{\"device_id\":\"salida1\",\"nickname\":\"T3RyYQ==\",\"device_on\":false},{\"device_id\":\"\",\"device_on\":true}]}}"}}"#)
                }
                if body.contains("get_energy_usage") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                if body.contains("get_sysinfo") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"system\":{\"get_sysinfo\":{\"relay_state\":1,\"children\":[{\"id\":\"1\",\"state\":1},{\"state\":0},{\"id\":\"\",\"state\":1}],\"err_code\":0}}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"model\":\"P304M\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])
        let ids = refreshed.map(\.id)
        XCTAssertEqual(ids.filter { $0 == "regleta1#salida1" }.count, 1)
        XCTAssertFalse(ids.contains("regleta1#"))
        XCTAssertEqual(ids.filter { $0 == "regleta-iot#1" }.count, 1)
        XCTAssertFalse(ids.contains("regleta-iot#"))
        // La toma superviviente es la primera declarada.
        let salida = refreshed.first { $0.id == "regleta1#salida1" }
        XCTAssertEqual(salida?.name, "Salida 1")
        try await provider.perform(
            .setPower(channel: nil, isOn: false), on: "regleta1#salida1")
        XCTAssertTrue(transport.requests.contains {
            $0.body.contains("control_child") && $0.body.contains("salida1")
        })
    }

    /// La toma que la regleta ya no declara se retira: con lista
    /// de hijos legible (SMART e IOT) el hijo retirado deja de
    /// salir en el refresco y en la caché, y accionarlo por id
    /// lanza «no encontrado» en vez de enviar `control_child` o
    /// `child_ids` a una toma que ya no existe.
    func testTomaRetiradaDejaDeSerAccionable() async throws {
        let fase = TapoFaseListado()
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[{"deviceId":"regleta-iot","alias":"Regleta Kasa","deviceType":"IOT.SMARTPLUGSWITCH","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":1,"deviceList":[
                  {"deviceId":"regleta1","alias":"UmVnbGV0YQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list") {
                    if fase.valor == 0 {
                        return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"child_device_list\":[{\"device_id\":\"salida1\",\"device_on\":true},{\"device_id\":\"salida2\",\"device_on\":false}]}}"}}"#)
                    }
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"child_device_list\":[{\"device_id\":\"salida1\",\"device_on\":true}]}}"}}"#)
                }
                if body.contains("get_energy_usage") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                if body.contains("get_sysinfo") {
                    if fase.valor == 0 {
                        return Self.json(#"{"error_code":0,"result":{"responseData":"{\"system\":{\"get_sysinfo\":{\"relay_state\":1,\"children\":[{\"id\":\"1\",\"state\":1},{\"id\":\"2\",\"state\":0}],\"err_code\":0}}}"}}"#)
                    }
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"system\":{\"get_sysinfo\":{\"relay_state\":1,\"children\":[{\"id\":\"1\",\"state\":1}],\"err_code\":0}}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"model\":\"P304M\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let primero = try await provider.refresh(deviceIDs: [])
        XCTAssertTrue(primero.contains { $0.id == "regleta1#salida2" })
        XCTAssertTrue(primero.contains { $0.id == "regleta-iot#2" })

        fase.valor = 1
        let segundo = try await provider.refresh(deviceIDs: [])
        XCTAssertTrue(segundo.contains { $0.id == "regleta1#salida1" })
        XCTAssertFalse(segundo.contains { $0.id == "regleta1#salida2" })
        XCTAssertTrue(segundo.contains { $0.id == "regleta-iot#1" })
        XCTAssertFalse(segundo.contains { $0.id == "regleta-iot#2" })
        // La caché del listado tampoco las conserva.
        let cache = try await provider.discoverDevices()
        XCTAssertFalse(cache.contains { $0.id == "regleta1#salida2" })
        XCTAssertFalse(cache.contains { $0.id == "regleta-iot#2" })

        // Accionar la retirada no envía nada: ya no consta.
        do {
            try await provider.perform(
                .setPower(channel: nil, isOn: true), on: "regleta1#salida2")
            XCTFail("la toma retirada no debe ser accionable")
        } catch let error as TapoError {
            XCTAssertEqual(
                error, .dispositivoNoEncontrado("regleta1#salida2"))
        }
        do {
            try await provider.perform(
                .setPower(channel: nil, isOn: true), on: "regleta-iot#2")
            XCTFail("la toma IOT retirada no debe ser accionable")
        } catch let error as TapoError {
            XCTAssertEqual(
                error, .dispositivoNoEncontrado("regleta-iot#2"))
        }
        XCTAssertFalse(transport.requests.contains {
            $0.body.contains("control_child")
                && $0.body.contains("salida2")
        })
    }

    /// Tensión/corriente declaradas sin número no desaparecen ni
    /// bloquean completar la medición: `voltage_mv` nulo y
    /// `current_ma` de texto disparan `get_energy_usage`, que
    /// rellena solo lo sin número sin pisar la potencia válida;
    /// si tampoco trae número, quedan «sin dato» en su fila.
    func testTensionYCorrienteSinNumeroNoBloqueanMedicion() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":2,"deviceList":[
                  {"deviceId":"enchufe-smart","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"},
                  {"deviceId":"enchufe-sin-dato","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                if body.contains("get_energy_usage") {
                    if body.contains("enchufe-sin-dato") {
                        return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                    }
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"current_power\":9000,\"voltage_mv\":230000,\"current_ma\":21,\"today_energy\":0,\"month_energy\":0}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"current_power\":5000,\"voltage_mv\":null,\"current_ma\":\"0.5\",\"today_energy\":100,\"month_energy\":200,\"model\":\"P110\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])
        func energia(_ id: String, _ codigo: String) -> (Bool, Double?) {
            for capacidad in refreshed.first(where: { $0.id == id })?
                .capabilities ?? [] {
                if case .energy(let code, _, let value, _) = capacidad,
                   code == codigo { return (true, value) }
            }
            return (false, nil)
        }
        // Completada desde get_energy_usage sin pisar lo válido.
        XCTAssertEqual(energia("enchufe-smart", "voltage_mv").1, 230)
        XCTAssertEqual(energia("enchufe-smart", "current_ma").1, 0.021)
        XCTAssertEqual(energia("enchufe-smart", "current_power").1, 5)
        // Sin número en ninguna vía: fila presente, «sin dato».
        XCTAssertTrue(energia("enchufe-sin-dato", "voltage_mv").0)
        XCTAssertNil(energia("enchufe-sin-dato", "voltage_mv").1)
        XCTAssertTrue(energia("enchufe-sin-dato", "current_ma").0)
        XCTAssertNil(energia("enchufe-sin-dato", "current_ma").1)
    }

    /// Los genéricos SMART constan en solo lectura y el proveedor
    /// no los escribe: una acción genérica con cualquier código se
    /// rechaza sin enviar set_device_info, en vez de escribir un
    /// campo no mapeado cuya escritura no consta.
    func testGenericosSmartSoloLecturaNoSeEscriben() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":1,"deviceList":[
                  {"deviceId":"enchufe-smart","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                if body.contains("get_energy_usage") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"current_power\":0,\"voltage_mv\":230000,\"current_ma\":0,\"today_energy\":0,\"month_energy\":0}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"auto_off_enabled\":false,\"auto_off_minutes\":30,\"modo_extra\":\"eco\",\"nota_extra\":\"hola\",\"model\":\"P110\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])
        let plug = refreshed.first { $0.id == "enchufe-smart" }
        // Los campos no mapeados se enseñan, pero en solo lectura.
        for codigo in ["auto_off_enabled", "auto_off_minutes",
                       "modo_extra", "nota_extra"] {
            XCTAssertTrue(plug?.capabilities.contains {
                switch $0 {
                case .genericBool(let code, _, let writable):
                    return code == codigo && !writable
                case .genericNumber(let code, _, _, _, let writable):
                    return code == codigo && !writable
                case .genericEnum(let code, _, _, let writable):
                    return code == codigo && !writable
                case .genericText(let code, _, let writable):
                    return code == codigo && !writable
                default:
                    return false
                }
            } ?? false, codigo)
        }
        let acciones: [DeviceAction] = [
            .genericBool(code: "auto_off_enabled", value: true),
            .genericNumber(code: "auto_off_minutes", value: 60),
            .genericEnum(code: "modo_extra", value: "turbo"),
            .genericText(code: "nota_extra", value: "adios"),
            .genericBool(code: "device_on", value: false),
        ]
        for accion in acciones {
            do {
                try await provider.perform(accion, on: "enchufe-smart")
                XCTFail("Debía rechazar el genérico \(accion)")
            } catch TapoError.accionNoDisponible {
                // Esperado: sin escritura genérica constatada.
            }
        }
        XCTAssertFalse(transport.requests.contains {
            $0.body.contains("set_device_info")
        })
    }

    func testURLNoConfiableNoRecibeToken() {
        XCTAssertTrue(TapoProvider.isTrustedTPLinkURL(
            URL(string: "https://eu-wap.tplinkcloud.com")!
        ))
        XCTAssertFalse(TapoProvider.isTrustedTPLinkURL(
            URL(string: "http://eu-wap.tplinkcloud.com")!
        ))
        XCTAssertFalse(TapoProvider.isTrustedTPLinkURL(
            URL(string: "https://tplinkcloud.com.ejemplo.es")!
        ))
    }


    /// Sesión guardada a punto de caducar: renueva por anticipado al
    /// conectar; si el refresh muere, un único re-login sin MFA si no lo pide.
    func testRenovacionAnticipadaYRelogin() async throws {
        let clock = TapoFakeClock()
        let transport = TapoFakeTransport { url, body in
            if url.path.contains("refreshToken") {
                return Self.json(#"{"error_code":-20655,"msg":"refresh expired","result":{}}"#)
            }
            if let base = Self.baseHandler(url, body) { return base }
            return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
        }
        var sesiones: [TapoSession] = []
        let caducaPronto = clock.now().addingTimeInterval(60)
        let provider = TapoProvider(
            email: "persona@ejemplo.es",
            password: "secreta-de-prueba",
            terminalUUID: "terminal-estable-ejemplo",
            identities: [.tapo: identity(.tapo)],
            transport: transport,
            clock: clock,
            nonceProvider: { "nonce-ejemplo" },
            initialSessions: [TapoSession(
                cloud: .tapo, token: "token-viejo",
                refreshToken: "refresh-muerto", expiresAt: caducaPronto
            )],
            onSessionUpdated: { sesiones.append($0) }
        )
        try await provider.connect()
        XCTAssertEqual(
            transport.requests.filter { $0.url.path.contains("refreshToken") }.count, 1
        )
        XCTAssertEqual(
            transport.requests.filter { $0.url.path.contains("account/login") }.count, 1
        )
        XCTAssertEqual(sesiones.last?.token, "token-ejemplo")
    }

    /// Un código de error ilegible no es éxito: texto, fraccionario
    /// o enorme en el sobre de la nube, y texto/enorme en el
    /// interior SMART/IOT, lanzan respuesta inválida en vez de
    /// confirmar la acción o tumbar la app en `Int(...)`.
    func testCodigoErrorIlegibleNoEsExito() async throws {
        for sobre in [
            #"{"error_code":"error","result":{}}"#,
            #"{"error_code":0.5,"result":{}}"#,
            #"{"error_code":1e30,"result":{}}"#,
            #"{"result":{}}"#,
        ] {
            let transport = TapoFakeTransport { url, body in
                if let base = Self.baseHandler(url, body) { return base }
                if url.path.contains("getDeviceListByPage") {
                    return Self.json(sobre)
                }
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            do {
                _ = try await provider(transport: transport)
                    .discoverDevices()
                XCTFail("sobre ilegible dado por éxito: \(sobre)")
            } catch let error as TapoError {
                guard case .respuestaInvalida = error else {
                    return XCTFail("error inesperado: \(error)")
                }
            }
        }
        // Interior SMART con error_code de texto al refrescar.
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":1,"deviceList":[
                  {"deviceId":"enchufe1","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":\"error\",\"result\":{\"device_on\":true}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        do {
            _ = try await provider.refresh(deviceIDs: [])
            XCTFail("interior ilegible dado por éxito")
        } catch let error as TapoError {
            guard case .respuestaInvalida = error else {
                return XCTFail("error inesperado: \(error)")
            }
        }
    }
    /// `camera_id` sin identificador no convierte un enchufe en
    /// cámara: nulo, falso y texto vacío conservan su medición
    /// (se pide `get_energy_usage`) y no enseñan controles de
    /// cámara. Con identificador de verdad sí es cámara y no se
    /// le pide medición de enchufe.
    func testCameraIdSinValorNoConvierteEnchufeEnCamara() async throws {
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return Self.json("""
                {"error_code":0,"result":{"total":4,"deviceList":[
                  {"deviceId":"enchufe-nulo","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"},
                  {"deviceId":"enchufe-falso","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"},
                  {"deviceId":"enchufe-vacio","alias":"RW5jaHVmZQ==","deviceType":"SMART.TAPOPLUG","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"},
                  {"deviceId":"camara-real","alias":"Q2FtYXJh","deviceType":"SMART.GENERICO","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                ]}}
                """)
            }
            if body.contains("passthrough") {
                if body.contains("get_child_device_list") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{}}"}}"#)
                }
                if body.contains("get_energy_usage") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"current_power\":5000,\"voltage_mv\":230000,\"current_ma\":21,\"today_energy\":100,\"month_energy\":200}}"}}"#)
                }
                if body.contains("camara-real") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"camera_id\":\"cam-1\",\"privacy_mode\":true,\"model\":\"C200\"}}"}}"#)
                }
                if body.contains("enchufe-falso") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"camera_id\":false,\"model\":\"P110\"}}"}}"#)
                }
                if body.contains("enchufe-vacio") {
                    return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"camera_id\":\"\",\"model\":\"P110\"}}"}}"#)
                }
                return Self.json(#"{"error_code":0,"result":{"responseData":"{\"error_code\":0,\"result\":{\"device_on\":true,\"camera_id\":null,\"model\":\"P110\"}}"}}"#)
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let provider = provider(transport: transport)
        _ = try await provider.discoverDevices()
        let refreshed = try await provider.refresh(deviceIDs: [])
        for id in ["enchufe-nulo", "enchufe-falso", "enchufe-vacio"] {
            let enchufe = refreshed.first { $0.id == id }
            XCTAssertFalse(enchufe?.capabilities.contains {
                if case .camera(_, _, _, _, _) = $0 { return true }
                return false
            } ?? true, "\(id) no es una cámara")
            XCTAssertTrue(enchufe?.capabilities.contains {
                if case .energy(let code, _, let value, _) = $0 {
                    return code == "voltage_mv" && value == 230
                }
                return false
            } ?? false, "\(id) conserva su medición")
            XCTAssertTrue(transport.requests.contains {
                $0.body.contains("get_energy_usage")
                    && $0.body.contains(id)
            }, "a \(id) se le pide la medición")
        }
        let camara = refreshed.first { $0.id == "camara-real" }
        XCTAssertTrue(camara?.capabilities.contains {
            if case .camera(let privacidad, _, _, _, _) = $0 {
                return privacidad == true
            }
            return false
        } ?? false, "con camera_id de verdad sí es cámara")
        XCTAssertFalse(transport.requests.contains {
            $0.body.contains("get_energy_usage")
                && $0.body.contains("camara-real")
        }, "a la cámara no se le pide medición de enchufe")
    }

    /// Un listado ilegible no es «sin dispositivos»: sin conocidos
    /// lanza, con conocidos los conserva y no cachea el parcial como
    /// completo; una nube válida vacía sí retira los suyos y el array
    /// vacío en ambas es cuenta sin dispositivos de verdad.
    func testListadoIlegibleNoEsSinDispositivosNiBorraConocidos() async throws {
        let fase = TapoFaseListado()
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                switch fase.valor {
                case 0:
                    return Self.json("""
                    {"error_code":0,"result":{"deviceList":[
                      {"deviceId":"enchufe-kasa","alias":"RW5jaHVmZQ==","deviceType":"IOT.SMARTPLUGSWITCH","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                    ]}}
                    """)
                case 1:
                    return Self.json(#"{"error_code":0,"result":{"error":"ilegible"}}"#)
                default:
                    return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
                }
            }
            if url.path.contains("getDeviceListByPage") {
                switch fase.valor {
                case 0:
                    return Self.json("""
                    {"error_code":0,"result":{"total":1,"deviceList":[
                      {"deviceId":"camara-tapo","alias":"Q2FtYXJh","deviceType":"SMART.IPCAMERA","status":1,"appServerUrl":"https://eu-wap.tplinkcloud.com"}
                    ]}}
                    """)
                case 1:
                    return Self.json(#"{"error_code":0,"result":{"deviceList":{}}}"#)
                case 2:
                    return Self.json(#"{"error_code":0,"result":{"total":1,"deviceList":[{"sinId":true}]}}"#)
                default:
                    return Self.json(#"{"error_code":0,"result":{"total":0,"deviceList":[]}}"#)
                }
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let clock = TapoFakeClock()
        let provider = provider(transport: transport, clock: clock)
        let conocidos = try await provider.discoverDevices()
        XCTAssertEqual(Set(conocidos.map(\.id)), ["enchufe-kasa", "camara-tapo"])

        // Ambas nubes ilegibles: los conocidos no se borran y el
        // parcial no queda cacheado como completo (se reintenta).
        clock.advance(seconds: 1801)
        fase.valor = 1
        let conservados = try await provider.discoverDevices()
        XCTAssertEqual(Set(conservados.map(\.id)), ["enchufe-kasa", "camara-tapo"])
        let peticiones = transport.requests(containing: "getDeviceList").count
        _ = try await provider.discoverDevices()
        XCTAssertGreaterThan(
            transport.requests(containing: "getDeviceList").count, peticiones)

        // Kasa válida vacía retira los suyos; Tapo ilegible (array sin
        // ningún registro legible) conserva los suyos.
        fase.valor = 2
        let parcial = try await provider.discoverDevices()
        XCTAssertEqual(parcial.map(\.id), ["camara-tapo"])

        // Array vacío en ambas: sin dispositivos de verdad.
        fase.valor = 3
        let vacio = try await provider.discoverDevices()
        XCTAssertTrue(vacio.isEmpty)

        // Sin conocidos, ilegible en ambas lanza en vez de fingir vacío.
        let transporteIlegible = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            return Self.json(#"{"error_code":0,"result":{"error":"ilegible"}}"#)
        }
        do {
            _ = try await provider(transport: transporteIlegible)
                .discoverDevices()
            XCTFail("Listado ilegible sin conocidos debe lanzar")
        } catch let error as TapoError {
            XCTAssertEqual(error, .respuestaInvalida)
        }
    }

    /// Los duplicados no cuentan hacia el total declarado: una
    /// página solapada no corta el listado dejando dispositivos
    /// fuera, y páginas repetidas que nunca completan el total son
    /// listado parcial, no completo cacheable.
    func testPaginacionDuplicadosNoCuentanHaciaElTotal() async throws {
        func pagina(_ ids: [String]) -> TapoHTTPResponse {
            let lista = ids.map {
                "{\"deviceId\":\"\($0)\",\"deviceType\":\"SMART.IPCAMERA\",\"status\":1,\"appServerUrl\":\"https://eu-wap.tplinkcloud.com\"}"
            }.joined(separator: ",")
            return Self.json(
                "{\"error_code\":0,\"result\":{\"total\":3,\"deviceList\":[\(lista)]}}")
        }
        let transport = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                if body.contains(#""page":1"#) { return pagina(["cam-a", "cam-b"]) }
                if body.contains(#""page":2"#) { return pagina(["cam-b", "cam-b"]) }
                return pagina(["cam-c"])
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        let devices = try await provider(transport: transport).discoverDevices()
        XCTAssertEqual(Set(devices.map(\.id)), ["cam-a", "cam-b", "cam-c"])

        // Repetida para siempre debiendo uno: parcial, lanza.
        let repetido = TapoFakeTransport { url, body in
            if let base = Self.baseHandler(url, body) { return base }
            if body.contains("getDeviceList") {
                return Self.json(#"{"error_code":0,"result":{"deviceList":[]}}"#)
            }
            if url.path.contains("getDeviceListByPage") {
                return pagina(["cam-a", "cam-b"])
            }
            return Self.json(#"{"error_code":0,"result":{}}"#)
        }
        do {
            _ = try await provider(transport: repetido).discoverDevices()
            XCTFail("Páginas repetidas sin completar el total deben lanzar")
        } catch let error as TapoError {
            XCTAssertEqual(error, .respuestaInvalida)
        }
    }

}

/// Fase mutable segura para cambiar las respuestas del transporte falso.
final class TapoFaseListado: @unchecked Sendable {
    private let lock = NSLock()
    private var fase = 0

    var valor: Int {
        get {
            lock.lock()
            defer { lock.unlock() }
            return fase
        }
        set {
            lock.lock()
            fase = newValue
            lock.unlock()
        }
    }
}

/// Contador seguro para el transporte falso.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

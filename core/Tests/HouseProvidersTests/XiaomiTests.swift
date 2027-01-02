import XCTest
@testable import HouseProviders

/// Transporte falso: responde por host y ruta, registra peticiones.
final class XiaomiFakeTransport: XiaomiHTTPTransport, @unchecked Sendable {
    var handler: @Sendable (URLRequest) -> (Int, String)
    var headers: @Sendable (URLRequest) -> [String: String] = { _ in [:] }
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
            url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers(request)
        )!
        return (Data(body.utf8), response)
    }
}

struct XiaomiFakeClock: XiaomiClock {
    var date: Date
    func now() -> Date { date }
}

final class XiaomiTests: XCTestCase {
    private let lightSpec = """
    {"type":"urn:miot-spec-v2:device:light:0000A001:ejemplo-1:1","services":[
      {"iid":2,"type":"urn:miot-spec-v2:service:light:00007802","properties":[
        {"iid":1,"type":"urn:miot-spec-v2:property:on:00000006","format":"bool","access":["read","write","notify"]},
        {"iid":2,"type":"urn:miot-spec-v2:property:brightness:0000000D","format":"uint8","access":["read","write"],"value-range":{"min":1,"max":100,"step":1}}
      ],"actions":[]}
    ]}
    """

    private func makeProvider(
        session: XiaomiSession? = XiaomiSession(
            userID: "1", serviceToken: "token-prueba", ssecurity: "secreto-prueba"
        ),
        searchAll: Bool = false
    ) -> (XiaomiProvider, XiaomiFakeTransport) {
        let spec = lightSpec
        let transport = XiaomiFakeTransport { request in
            let host = request.url?.host ?? ""
            let path = request.url?.path ?? ""
            switch path {
            case "/longPolling/loginUrl":
                return (200, #"{"qr":"https://ejemplo.invalid/qr","lp":"https://ejemplo.invalid/poll"}"#)
            case "/pass/serviceLogin":
                // Alta de región con la misma cuenta, sin contraseña.
                return (200, #"{"userId":"42","code":0}"#)
            case "/poll":
                return (200, #"{"userId":"42","serviceToken":"token-qr","ssecurity":"secreto-qr","region":"de"}"#)
            case "/app/home/device_list":
                if host.hasPrefix("de.") {
                    return (200, #"{"result":{"list":[{"did":"luz-1","name":"Luz salón","model":"ejemplo.light.1","token":"token-dispositivo","isOnline":true,"home_name":"Casa","room_name":"Salón"}]}}"#)
                }
                if host.hasPrefix("us.") {
                    // La misma luz en otra región y una aspiradora desconocida.
                    return (200, #"{"result":{"list":[{"did":"luz-1","name":"Luz salón","model":"ejemplo.light.1"},{"did":"aspiradora-1","name":"Aspiradora","model":"ejemplo.vacuum.1"}]}}"#)
                }
                return (200, #"{"result":{"list":[]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                if query.contains("model=") {
                    return (200, #"{"type":"urn:miot-spec-v2:device:light:0000A001:ejemplo-1:1"}"#)
                }
                return (200, spec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"luz-1","siid":2,"piid":1,"value":true},{"did":"luz-1","siid":2,"piid":2,"value":80}]}"#)
            case "/app/miotspec/prop/set", "/app/miotspec/action":
                return (200, #"{"result":[{"code":0}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            configuration: XiaomiConfiguration(searchAllRegions: searchAll),
            session: session,
            transport: transport,
            clock: XiaomiFakeClock(date: Date(timeIntervalSince1970: 1_700_000_000))
        )
        return (provider, transport)
    }

    func testLoginPorQR() async throws {
        let (provider, _) = makeProvider(session: nil)
        let qr = try await provider.beginQRLogin()
        XCTAssertEqual(qr, "https://ejemplo.invalid/qr")
        let waiting = await provider.state
        XCTAssertEqual(waiting, .esperandoQR(url: qr))
        try await provider.completeQRLogin(pollURL: "https://ejemplo.invalid/poll")
        let connected = await provider.state
        XCTAssertEqual(connected, .conectado)
    }

    /// La respuesta real de serviceLoginAuth2: sin serviceToken en el
    /// JSON, con `location` que lo deja en cookie. Y teléfono español
    /// sin prefijo, que debe viajar como +34.
    func testLoginContrasenaSigueLocationYNormalizaTelefono() async throws {
        let (provider, transport) = makeProvider(session: nil)
        transport.headers = { request in
            request.url?.path == "/sts"
                ? ["Set-Cookie": "serviceToken=token-real; Path=/; Secure"]
                : [:]
        }
        transport.handler = { request in
            switch request.url?.path {
            case "/pass/serviceLogin":
                return (200, #"&&&START&&&{"sid":"xiaomiio","_sign":"firma","qs":"%3Fsid%3Dxiaomiio","callback":"https://sts.api.io.mi.com/sts"}"#)
            case "/pass/serviceLoginAuth2":
                return (200, #"&&&START&&&{"ssecurity":"secreto","userId":42,"cUserId":"x","passToken":"p","location":"https://account.xiaomi.com/sts","code":0}"#)
            case "/sts":
                return (200, "{}")
            default:
                return (404, "{}")
            }
        }
        try await provider.login(
            username: "612 345 678", password: "clave", region: .europa)
        let estado = await provider.state
        XCTAssertEqual(estado, .conectado)
        let cuerpo = transport.requests
            .first { $0.url?.path == "/pass/serviceLoginAuth2" }?
            .httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertTrue(cuerpo.contains("user=%2B34612345678"), cuerpo)
        // Sin el paso 1 (_sign/qs/callback) Xiaomi dice «sid inválido».
        XCTAssertTrue(cuerpo.contains("_sign=firma"), cuerpo)
        XCTAssertTrue(cuerpo.contains("callback="), cuerpo)
    }

    func testListadoMultirregionDeduplicadoSinToken() async throws {
        let (provider, _) = makeProvider(searchAll: true)
        let devices = try await provider.discoverDevices()
        // Clave did+región: la misma luz en Europa y EE. UU. son dos
        // dispositivos controlables por separado.
        XCTAssertEqual(
            devices.map(\.id), ["de|luz-1", "us|luz-1", "us|aspiradora-1"]
        )
        XCTAssertEqual(devices[0].raw["region"]?.stringValue, "de")
        XCTAssertEqual(devices[1].raw["region"]?.stringValue, "us")
        XCTAssertEqual(devices[0].provider, .xiaomi)
        XCTAssertEqual(devices[0].homeName, "Casa")
        // El token de dispositivo se descarta al entrar.
        XCTAssertNil(devices[0].raw["token"])
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .brightness(_, let range, let value) = $0 {
                return range == 1...100 && value == 80
            }
            return false
        })
    }

    func testEscrituraFueraDeRangoRechazada() async throws {
        let (provider, transport) = makeProvider()
        _ = try await provider.discoverDevices()
        do {
            try await provider.perform(.setBrightness(150), on: "luz-1")
            XCTFail("Fuera de rango debe rechazarse")
        } catch XiaomiError.fueraDeRango {
            // Esperado.
        }
        XCTAssertFalse(transport.requests.contains {
            $0.url?.path == "/app/miotspec/prop/set"
        })
        try await provider.perform(.setBrightness(50), on: "luz-1")
        XCTAssertTrue(transport.requests.contains {
            $0.url?.path == "/app/miotspec/prop/set"
        })
    }

    func testSesionCaducadaYVideoPendiente() async throws {
        let (provider, _) = makeProvider(session: nil)
        do {
            try await provider.connect()
            XCTFail("Sin sesión debe pedir login")
        } catch XiaomiError.necesitaLogin {
            // Esperado.
        }
        do {
            _ = try await provider.videoURL(for: "luz-1")
            XCTFail("El vídeo P2P está pendiente")
        } catch XiaomiError.videoPendienteP2P {
            // Esperado.
        }
    }

    /// Dos regiones simultáneas de la misma cuenta: acción enrutada a su
    /// región y sesiones guardadas por región.
    func testDosRegionesSimultaneasAccionEnrutada() async throws {
        let spec = lightSpec
        let transport = XiaomiFakeTransport { request in
            let host = request.url?.host ?? ""
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                if host.hasPrefix("sg.") {
                    return (200, #"{"result":{"list":[{"did":"luz-1","name":"Luz Singapur","model":"ejemplo.light.1"}]}}"#)
                }
                return (200, #"{"result":{"list":[{"did":"luz-1","name":"Luz Europa","model":"ejemplo.light.1"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                if query.contains("model=") {
                    return (200, #"{"type":"urn:miot-spec-v2:device:light:0000A001:ejemplo-1:1"}"#)
                }
                return (200, spec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"luz-1","siid":2,"piid":1,"value":true},{"did":"luz-1","siid":2,"piid":2,"value":50}]}"#)
            case "/app/miotspec/prop/set":
                return (200, #"{"result":[{"code":0}]}"#)
            default:
                return (404, "{}")
            }
        }
        var sesionesGuardadas: [XiaomiSession] = []
        let provider = XiaomiProvider(
            configuration: XiaomiConfiguration(regions: [.europa, .singapur]),
            sessions: [
                XiaomiSession(
                    userID: "42", serviceToken: "token-de",
                    ssecurity: "secreto-de", region: .europa
                ),
                XiaomiSession(
                    userID: "42", serviceToken: "token-sg",
                    ssecurity: "secreto-sg", region: .singapur
                )
            ],
            transport: transport,
            clock: XiaomiFakeClock(date: Date(timeIntervalSince1970: 1_700_000_000)),
            onSessionsUpdated: { sesionesGuardadas = $0 }
        )
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.map(\.id), ["de|luz-1", "sg|luz-1"])
        let connected = await provider.connectedRegions
        XCTAssertEqual(connected, [.europa, .singapur])

        // La acción sobre la luz de Singapur sale solo a su región, con su
        // token, sin tocar la sesión europea.
        try await provider.perform(.setBrightness(60), on: "sg|luz-1")
        let writes = transport.requests.filter {
            $0.url?.path == "/app/miotspec/prop/set"
        }
        XCTAssertEqual(writes.count, 1)
        XCTAssertEqual(writes.first?.url?.host, "sg.api.io.mi.com")
        XCTAssertTrue(
            writes.first?.value(forHTTPHeaderField: "Cookie")?
                .contains("token-sg") ?? false
        )
        _ = sesionesGuardadas
    }

    /// Una región caducada no tumba la otra: el listado devuelve la sana y
    /// el estado regional marca la caída.
    func testRegionCaducadaNoTumbaLaOtra() async throws {
        let spec = lightSpec
        let transport = XiaomiFakeTransport { request in
            let host = request.url?.host ?? ""
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                if host.hasPrefix("cn.") {
                    return (200, #"{"code":3,"message":"auth error"}"#)
                }
                return (200, #"{"result":{"list":[{"did":"luz-1","name":"Luz Europa","model":"ejemplo.light.1"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                if query.contains("model=") {
                    return (200, #"{"type":"urn:miot-spec-v2:device:light:0000A001:ejemplo-1:1"}"#)
                }
                return (200, spec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"luz-1","siid":2,"piid":1,"value":false},{"did":"luz-1","siid":2,"piid":2,"value":10}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            configuration: XiaomiConfiguration(regions: [.china, .europa]),
            sessions: [
                XiaomiSession(
                    userID: "42", serviceToken: "token-cn",
                    ssecurity: "secreto-cn", region: .china
                ),
                XiaomiSession(
                    userID: "42", serviceToken: "token-de",
                    ssecurity: "secreto-de", region: .europa
                )
            ],
            transport: transport,
            clock: XiaomiFakeClock(date: Date(timeIntervalSince1970: 1_700_000_000))
        )
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.map(\.id), ["de|luz-1"])
        let states = await provider.regionStates
        XCTAssertEqual(states[.china], .necesitaLogin)
        XCTAssertEqual(states[.europa], .conectado)
        let global = await provider.state
        XCTAssertEqual(global, .conectado)
    }

    func testOperacionPTZMiss() {
        XCTAssertEqual(XiaomiProvider.operacionPTZ(pan: -1, tilt: 0), 1)
        XCTAssertEqual(XiaomiProvider.operacionPTZ(pan: 1, tilt: 0), 2)
        XCTAssertEqual(XiaomiProvider.operacionPTZ(pan: 0, tilt: 1), 3)
        XCTAssertEqual(XiaomiProvider.operacionPTZ(pan: 0, tilt: -1), 4)
        XCTAssertNil(XiaomiProvider.operacionPTZ(pan: 0, tilt: 0))
    }

    /// Sensor de puerta y termómetro según lo que declara MIoT:
    /// `contact-state` booleano de `magnet-sensor` en solo lectura
    /// (cerrado/abierto en pantalla), batería enumerada sin fingir
    /// porcentaje y temperatura con símbolo en vez de «celsius».
    func testSensorPuertaYTermometroSegunEspecificacion() async throws {
        let puertaSpec = """
        {"type":"urn:miot-spec-v2:device:magnet-sensor:0000A016:ejemplo-1:1","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:magnet-sensor:00007810","properties":[
            {"iid":1012,"type":"urn:miot-spec-v2:property:contact-state:00000001","format":"bool","access":["read","write","notify"]}
          ],"actions":[]},
          {"iid":3,"type":"urn:miot-spec-v2:service:battery:00007811","properties":[
            {"iid":1107,"type":"urn:miot-spec-v2:property:battery-level:00000002","format":"uint8","access":["read","notify"],"value-list":[{"value":0,"description":"Fully"},{"value":1,"description":"Low"}]}
          ],"actions":[]}
        ]}
        """
        let termoSpec = """
        {"type":"urn:miot-spec-v2:device:temperature-humidity-sensor:0000A00A:ejemplo-1:1","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:temperature-humidity-sensor:00007812","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:temperature:00000003","format":"float","access":["read","notify"],"unit":"celsius","value-range":{"min":-30,"max":100,"step":0.1}},
            {"iid":2,"type":"urn:miot-spec-v2:property:relative-humidity:00000004","format":"float","access":["read","notify"],"unit":"percentage","value-range":{"min":0,"max":100,"step":0.1}},
            {"iid":3,"type":"urn:miot-spec-v2:property:battery-level:00000002","format":"uint8","access":["read","notify"],"unit":"percentage","value-range":{"min":0,"max":100,"step":1}}
          ],"actions":[]}
        ]}
        """
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, #"{"result":{"list":[{"did":"puerta-1","name":"Puerta entrada","model":"ejemplo.magnet.1","spec_urn":"urn:puerta"},{"did":"termo-1","name":"Termómetro salón","model":"ejemplo.sensor_ht.1","spec_urn":"urn:termo"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                return (200, query.contains("urn%3Apuerta") || query.contains("urn:puerta")
                    ? puertaSpec : termoSpec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"puerta-1","siid":2,"piid":1012,"value":false},{"did":"puerta-1","siid":3,"piid":1107,"value":1},{"did":"termo-1","siid":2,"piid":1,"value":21.5},{"did":"termo-1","siid":2,"piid":2,"value":45},{"did":"termo-1","siid":2,"piid":3,"value":80}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "1", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"
            ),
            transport: transport,
            clock: XiaomiFakeClock(date: Date(timeIntervalSince1970: 1_700_000_000))
        )
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 2)
        let puerta = devices[0]
        XCTAssertEqual(puerta.familia, .sensor)
        // Abierto (sin contacto) y solo lectura aunque la
        // especificación lo declare escribible.
        XCTAssertTrue(puerta.capabilities.contains {
            $0 == .genericBool(
                code: "2:1012:contact-state", value: false, writable: false)
        })
        // Batería enumerada: descripción declarada, no «1 %».
        XCTAssertTrue(puerta.capabilities.contains {
            if case .genericEnum(let code, let value, _, let writable) = $0 {
                return code == "3:1107:battery-level" && value == "Low"
                    && !writable
            }
            return false
        })
        XCTAssertFalse(puerta.capabilities.contains {
            if case .battery = $0 { return true }
            return false
        })
        let termo = devices[1]
        XCTAssertTrue(termo.capabilities.contains {
            $0 == .temperature(code: "2:1:temperature", value: 21.5, unit: "°C")
        })
        XCTAssertTrue(termo.capabilities.contains {
            $0 == .humidity(code: "2:2:relative-humidity", value: 45)
        })
        XCTAssertTrue(termo.capabilities.contains {
            $0 == .battery(code: "2:3:battery-level", percentage: 80)
        })
    }

    /// Enchufe, termómetro y puerta con datos actuales reales de la
    /// especificación, fecha de lectura si la nube la da, historial
    /// por estadísticas documentadas y, para la puerta, historial
    /// de contacto emparejado en intervalos apertura–cierre. Sin
    /// rangos, unidades ni porcentajes inventados.
    func testHistorialesYDatosActualesSinInventar() async throws {
        let enchufeSpec = """
        {"type":"urn:enchufe","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:outlet:00007801","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:on:00000006","format":"bool","access":["read","write","notify"]},
            {"iid":2,"type":"urn:miot-spec-v2:property:brightness:0000000D","format":"uint8","access":["read","write"]}
          ],"actions":[]},
          {"iid":3,"type":"urn:miot-spec-v2:service:power-consumption:00007802","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:electric-power:00000001","format":"float","access":["read","notify"],"unit":"watt"},
            {"iid":2,"type":"urn:miot-spec-v2:property:power-consumption:00000002","format":"float","access":["read","notify"],"unit":"kilowatt-hour"}
          ],"actions":[]}
        ]}
        """
        let puertaSpec = """
        {"type":"urn:puerta","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:magnet-sensor:00007810","properties":[
            {"iid":1012,"type":"urn:miot-spec-v2:property:contact-state:00000001","format":"bool","access":["read","notify"]}
          ],"actions":[]},
          {"iid":3,"type":"urn:miot-spec-v2:service:battery:00007811","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:battery-level:00000002","format":"uint8","access":["read","notify"]}
          ],"actions":[]}
        ]}
        """
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, #"{"result":{"list":[{"did":"enchufe-1","name":"Enchufe lavadora","model":"ejemplo.plug.1","spec_urn":"urn:enchufe"},{"did":"puerta-1","name":"Puerta entrada","model":"ejemplo.magnet.1","spec_urn":"urn:puerta"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                return (200, query.contains("enchufe")
                    ? enchufeSpec : puertaSpec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"enchufe-1","siid":2,"piid":1,"value":true,"code":0,"updateTime":1700000000},{"did":"enchufe-1","siid":2,"piid":2,"value":80,"code":0},{"did":"enchufe-1","siid":3,"piid":1,"value":123.4,"code":0,"updateTime":1700000060},{"did":"enchufe-1","siid":3,"piid":2,"value":null,"code":-1},{"did":"puerta-1","siid":2,"piid":1012,"value":false,"code":0,"updateTime":1700000120},{"did":"puerta-1","siid":3,"piid":1,"value":1,"code":0}]}"#)
            case "/app/v2/user/statistics":
                let cuerpo = request.httpBody
                    .flatMap { String(data: $0, encoding: .utf8) } ?? ""
                if cuerpo.contains("puerta-1") {
                    // Sin estadística configurada para la puerta.
                    return (200, #"{"code":-8,"message":"invalid params","result":[]}"#)
                }
                return (200, #"{"code":0,"message":"ok","result":[{"value":"[1.5]","time":1699920000},{"value":"[2.5]","time":1700006400},{"value":"[1.0,3.0]","time":1700092800}]}"#)
            case "/app/user/get_user_device_data":
                return (200, #"{"code":0,"result":[{"time":1699990000,"value":false},{"time":1699993600,"value":true},{"time":1699997200,"value":false}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "42", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"),
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_100_000)))
        let devices = try await provider.discoverDevices()
        let enchufe = devices[0]
        // Potencia ahora con su unidad declarada; consumo con
        // error de lectura = sin dato, no cero.
        XCTAssertTrue(enchufe.capabilities.contains {
            $0 == .energy(code: "3:1:electric-power", kind: .power,
                          value: 123.4, unit: "watt")
        })
        XCTAssertTrue(enchufe.capabilities.contains {
            $0 == .energy(code: "3:2:power-consumption",
                          kind: .totalConsumption,
                          value: nil, unit: "kilowatt-hour")
        })
        // Brillo sin rango declarado: no se inventa 0–100.
        XCTAssertFalse(enchufe.capabilities.contains {
            if case .brightness = $0 { return true }
            return false
        })
        // La región no se pinta como categoría y la fecha de
        // lectura es la que dio la nube.
        XCTAssertNil(enchufe.category)
        XCTAssertEqual(enchufe.raw["region"]?.stringValue, "de")
        XCTAssertEqual(
            enchufe.raw["ultima_lectura"]?.numberValue, 1_700_000_060)
        // Historial de consumo por estadísticas: la entrada
        // mínimo/máximo no se convierte en un número fingido.
        let consulta = HistoryQuery(
            from: Date(timeIntervalSince1970: 1_699_000_000),
            to: Date(timeIntervalSince1970: 1_700_100_000),
            resolution: .day)
        let serieConsumo = try await provider.history(
            deviceID: "de|enchufe-1",
            code: "3:2:power-consumption", query: consulta)
        XCTAssertEqual(serieConsumo?.samples.map(\.value), [1.5, 2.5])
        XCTAssertEqual(
            serieConsumo?.samples.first?.date,
            Date(timeIntervalSince1970: 1_699_920_000))
        let cuerpoEstadisticas = transport.requests
            .first { $0.url?.path == "/app/v2/user/statistics" }?
            .httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let datos = cuerpoEstadisticas
            .removingPercentEncoding ?? cuerpoEstadisticas
        XCTAssertTrue(datos.contains("\"key\":\"3.2\""), datos)
        XCTAssertTrue(
            datos.contains("\"data_type\":\"stat_day_v3\""), datos)

        let puerta = devices[1]
        // Batería sin unidad ni lista: no es un porcentaje.
        XCTAssertFalse(puerta.capabilities.contains {
            if case .battery = $0 { return true }
            return false
        })
        XCTAssertEqual(
            puerta.raw["ultima_lectura"]?.numberValue, 1_700_000_120)
        // Puerta: estadística vacía y serie reportada real,
        // emparejada apertura–cierre y apertura sin cierre.
        let seriePuerta = try await provider.history(
            deviceID: "de|puerta-1",
            code: "2:1012:contact-state", query: consulta)
        XCTAssertEqual(seriePuerta?.samples.map(\.value), [0, 1, 0])
        let intervalos = IntervaloApertura.intervalos(
            desde: seriePuerta?.samples ?? [])
        XCTAssertEqual(intervalos.count, 2)
        // La serie empieza ya abierta: apertura sin dato.
        XCTAssertNil(intervalos[0].apertura)
        XCTAssertEqual(
            intervalos[0].cierre,
            Date(timeIntervalSince1970: 1_699_993_600))
        XCTAssertEqual(
            intervalos[1].apertura,
            Date(timeIntervalSince1970: 1_699_997_200))
        XCTAssertNil(intervalos[1].cierre)
    }

    /// Cámara según lo declarado, sin lista de modelos: una fija
    /// cuyo modelo no lleva «.camera.» entra como cámara por su
    /// servicio `camera-control`, `ptz-camera` en falso no enseña
    /// PTZ y la visión nocturna se lee y se escribe por la
    /// descripción declarada de cada valor. Hay especificaciones
    /// con 0 = encendido, 1 = apagado, 2 = auto y otras con
    /// 0 = apagado, 1 = encendido, 2 = auto: apagar nunca puede
    /// escribir el valor que el modelo declara como encendido.
    /// Sin lista declarada, `night-shot` queda genérico y el
    /// interruptor no inventa ningún número.
    func testCamaraSegunEspecificacionYNocturnaDeclarada() async throws {
        func specCamara(nocturna: String) -> String {
            """
            {"type":"urn:camara","services":[
              {"iid":2,"type":"urn:miot-spec-v2:service:camera-control:00007820","properties":[
                {"iid":1,"type":"urn:miot-spec-v2:property:on:00000006","format":"bool","access":["read","write","notify"]},
                {"iid":2,"type":"urn:miot-spec-v2:property:ptz-camera:00000007","format":"bool","access":["read","notify"]},
                {"iid":3,"type":"urn:miot-spec-v2:property:night-shot:00000008","format":"uint8","access":["read","write","notify"]\(nocturna)},
                {"iid":11,"type":"urn:miot-spec-v2:property:recording-mode:00000009","format":"uint8","access":["read","write","notify"],"value-list":[{"value":0,"description":"No Record"},{"value":1,"description":"Motion Record"},{"value":2,"description":"All Record"}]}
              ],"actions":[]},
              {"iid":5,"type":"urn:miot-spec-v2:service:motion-detection:00007821","properties":[
                {"iid":1,"type":"urn:miot-spec-v2:property:motion-detection:0000000A","format":"bool","access":["read","write","notify"]},
                {"iid":3,"type":"urn:miot-spec-v2:property:detection-sensitivity:0000000B","format":"uint8","access":["read","write","notify"],"value-list":[{"value":0,"description":"Low"},{"value":1,"description":"High"}]}
              ],"actions":[]}
            ]}
            """
        }
        // Dialecto A: 0 encendido, 1 apagado, 2 auto.
        let specA = specCamara(
            nocturna: ",\"value-list\":[{\"value\":0,\"description\":\"On\"},"
                + "{\"value\":1,\"description\":\"Off\"},"
                + "{\"value\":2,\"description\":\"Auto\"}]")
        // Dialecto B: 0 apagado, 1 encendido, 2 auto.
        let specB = specCamara(
            nocturna: ",\"value-list\":[{\"value\":0,\"description\":\"Off\"},"
                + "{\"value\":1,\"description\":\"On\"},"
                + "{\"value\":2,\"description\":\"Auto\"}]")
        // Sin lista declarada: no se sabe qué número apaga.
        let specC = specCamara(nocturna: "")
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, #"{"result":{"list":[{"did":"cam-a","name":"Salón A","model":"ejemplo.fija.1","spec_urn":"urn:cam-a"},{"did":"cam-b","name":"Salón B","model":"ejemplo.fija.2","spec_urn":"urn:cam-b"},{"did":"cam-c","name":"Salón C","model":"ejemplo.fija.3","spec_urn":"urn:cam-c"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                if query.contains("cam-a") { return (200, specA) }
                if query.contains("cam-b") { return (200, specB) }
                return (200, specC)
            case "/app/miotspec/prop/get":
                // A y B están apagadas en su dialecto (1 y 0);
                // C devuelve un número sin lista que lo explique.
                return (200, #"{"result":[{"did":"cam-a","siid":2,"piid":1,"value":true},{"did":"cam-a","siid":2,"piid":2,"value":false},{"did":"cam-a","siid":2,"piid":3,"value":1},{"did":"cam-a","siid":2,"piid":11,"value":1},{"did":"cam-a","siid":5,"piid":1,"value":true},{"did":"cam-a","siid":5,"piid":3,"value":1},{"did":"cam-b","siid":2,"piid":2,"value":false},{"did":"cam-b","siid":2,"piid":3,"value":0},{"did":"cam-c","siid":2,"piid":2,"value":false},{"did":"cam-c","siid":2,"piid":3,"value":1}]}"#)
            case "/app/miotspec/prop/set":
                return (200, #"{"result":[{"code":0}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "42", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"),
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_000_000)))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 3)
        for camara in devices {
            XCTAssertEqual(camara.familia, .camara)
            // Fija declarada (`ptz-camera` falso): sin PTZ y sin
            // control de cámara vacío.
            XCTAssertTrue(camara.capabilities.contains {
                if case .camera(_, _, _, _, let ptz) = $0 {
                    return !ptz
                }
                return false
            })
            XCTAssertFalse(camara.capabilities.contains {
                if case .cameraControl = $0 { return true }
                return false
            })
        }
        // Apagada en los dos dialectos, aunque el número difiera.
        for camara in [devices[0], devices[1]] {
            XCTAssertTrue(camara.capabilities.contains {
                if case .camera(_, let nocturna, _, _, _) = $0 {
                    return nocturna == false
                }
                return false
            })
        }
        // Detección y modo de grabación declarados, con sus
        // opciones tal como las declara la especificación.
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .camera(_, _, let movimiento, _, _) = $0 {
                return movimiento == true
            }
            return false
        })
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .genericEnum(let code, let value, let valores,
                                 let writable) = $0 {
                return code == "2:11:recording-mode"
                    && value == "Motion Record"
                    && valores == ["No Record", "Motion Record",
                                   "All Record"]
                    && writable
            }
            return false
        })
        // Sin lista: sin dato en el interruptor y genérico visible.
        XCTAssertTrue(devices[2].capabilities.contains {
            if case .camera(_, let nocturna, _, _, _) = $0 {
                return nocturna == nil
            }
            return false
        })
        XCTAssertTrue(devices[2].capabilities.contains {
            if case .genericNumber(let code, let value, _, _, _) = $0 {
                return code == "2:3:night-shot" && value == 1
            }
            return false
        })

        func escrituras() -> [String] {
            transport.requests
                .filter { $0.url?.path == "/app/miotspec/prop/set" }
                .map {
                    ($0.httpBody.flatMap {
                        String(data: $0, encoding: .utf8)
                    } ?? "").removingPercentEncoding ?? ""
                }
        }
        // Encender escribe el «auto» declarado en los dos
        // dialectos; apagar escribe su «apagado» declarado
        // (1 en A, 0 en B), nunca un número fijo.
        try await provider.perform(
            .setCameraNightVision(true), on: "de|cam-a")
        try await provider.perform(
            .setCameraNightVision(false), on: "de|cam-a")
        try await provider.perform(
            .setCameraNightVision(false), on: "de|cam-b")
        let cuerpos = escrituras()
        XCTAssertEqual(cuerpos.count, 3)
        XCTAssertTrue(cuerpos[0].contains("\"value\":2"), cuerpos[0])
        XCTAssertTrue(cuerpos[1].contains("\"value\":1"), cuerpos[1])
        XCTAssertTrue(cuerpos[2].contains("\"value\":0"), cuerpos[2])
        // Sin lista declarada no se escribe nada.
        do {
            try await provider.perform(
                .setCameraNightVision(false), on: "de|cam-c")
            XCTFail("sin lista declarada no debe escribir")
        } catch {
            XCTAssertEqual(escrituras().count, 3)
        }
    }

    /// Las acciones PTZ declaradas tienen control propio con su
    /// operación como argumento: no se duplican como botón
    /// genérico que las enviaría sin argumentos. El resto de
    /// acciones declaradas sí sigue como botón.
    func testAccionesPTZNoSeDuplicanGenericas() async throws {
        let spec = """
        {"type":"urn:camara-ptz","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:camera-control:00007820","properties":[
            {"iid":2,"type":"urn:miot-spec-v2:property:ptz-camera:00000007","format":"bool","access":["read","notify"]}
          ],"actions":[
            {"iid":1,"type":"urn:miot-spec-v2:action:ptz-move:00000001"},
            {"iid":2,"type":"urn:miot-spec-v2:action:ptz-stop:00000002"},
            {"iid":3,"type":"urn:miot-spec-v2:action:ptz-calibrate:00000003"},
            {"iid":4,"type":"urn:miot-spec-v2:action:start-hls-stream:00000004"},
            {"iid":5,"type":"urn:miot-spec-v2:action:play-alarm:00000005"}
          ]}
        ]}
        """
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, #"{"result":{"list":[{"did":"cam-ptz","name":"PTZ","model":"ejemplo.camera.1","spec_urn":"urn:camara-ptz"}]}}"#)
            case "/miot-spec-v2/instance":
                return (200, spec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"cam-ptz","siid":2,"piid":2,"value":true}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "42", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"),
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_000_000)))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 1)
        let genericas = devices[0].capabilities.compactMap {
            capacidad -> String? in
            if case .genericText(let code, _, _) = capacidad {
                return code
            }
            return nil
        }
        XCTAssertEqual(genericas, ["action:2:5:play-alarm"])
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .cameraControl(let control) = $0 {
                return control.ptz?.presets.map(\.id) == ["calibrar"]
            }
            return false
        })
    }

    /// Historial completo de lo ya declarado, por las mismas vías
    /// documentadas: tensión y corriente del enchufe por
    /// estadísticas (antes solo potencia y consumo, aunque la
    /// especificación declaraba las cuatro magnitudes) y eventos
    /// de presencia desde las muestras reportadas con fecha, solo
    /// si la especificación declara `notify`. Y el actual tras un
    /// refresco parcial o fallido es «sin dato», no el valor
    /// anterior enseñado como si siguiera vigente.
    func testHistorialTensionCorrienteYPresenciaSinDatoViejo()
        async throws {
        let enchufeSpec = """
        {"type":"urn:enchufe2","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:outlet:00007801","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:on:00000006","format":"bool","access":["read","write","notify"]}
          ],"actions":[]},
          {"iid":3,"type":"urn:miot-spec-v2:service:power-consumption:00007802","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:electric-power:00000001","format":"float","access":["read","notify"],"unit":"watt"},
            {"iid":2,"type":"urn:miot-spec-v2:property:power-consumption:00000002","format":"float","access":["read","notify"],"unit":"kilowatt-hour"},
            {"iid":3,"type":"urn:miot-spec-v2:property:voltage:00000003","format":"float","access":["read","notify"],"unit":"volt"},
            {"iid":4,"type":"urn:miot-spec-v2:property:electric-current:00000004","format":"float","access":["read","notify"],"unit":"ampere"}
          ],"actions":[]}
        ]}
        """
        let presenciaSpec = """
        {"type":"urn:presencia","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:occupancy-sensor:00007830","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:occupancy:00000001","format":"bool","access":["read","notify"]}
          ],"actions":[]}
        ]}
        """
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, #"{"result":{"list":[{"did":"enchufe-2","name":"Enchufe termo","model":"ejemplo.plug.2","spec_urn":"urn:enchufe2"},{"did":"presencia-1","name":"Presencia pasillo","model":"ejemplo.occupancy.1","spec_urn":"urn:presencia"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                return (200, query.contains("enchufe2")
                    ? enchufeSpec : presenciaSpec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"enchufe-2","siid":2,"piid":1,"value":true,"code":0},{"did":"enchufe-2","siid":3,"piid":1,"value":900,"code":0},{"did":"enchufe-2","siid":3,"piid":2,"value":12.5,"code":0},{"did":"enchufe-2","siid":3,"piid":3,"value":231,"code":0},{"did":"enchufe-2","siid":3,"piid":4,"value":3.9,"code":0},{"did":"presencia-1","siid":2,"piid":1,"value":true,"code":0}]}"#)
            case "/app/v2/user/statistics":
                return (200, #"{"code":0,"result":[{"value":"[230]","time":1699920000},{"value":"[232]","time":1700006400}]}"#)
            case "/app/user/get_user_device_data":
                // Repetir estado no es evento nuevo y un número
                // que no es 0/1 no se reinterpreta como ocupación.
                return (200, #"{"code":0,"result":[{"time":1699990000,"value":false},{"time":1699993600,"value":true},{"time":1699997200,"value":true},{"time":1700000800,"value":7},{"time":1700004400,"value":false}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "42", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"),
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_100_000)))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 2)
        let enchufe = devices[0]
        // Las cuatro magnitudes declaran historial con su
        // magnitud; el perfil lo ofrece por periodo con la
        // unidad declarada de cada una.
        for (codigo, magnitud) in [
            ("3:1:electric-power", EnergyKind.power),
            ("3:2:power-consumption", EnergyKind.totalConsumption),
            ("3:3:voltage", EnergyKind.voltage),
            ("3:4:electric-current", EnergyKind.current),
        ] {
            XCTAssertTrue(enchufe.capabilities.contains {
                if case .energyHistory(let estado) = $0 {
                    return estado.code == codigo
                        && estado.kinds == [magnitud]
                }
                return false
            }, codigo)
            XCTAssertTrue(enchufe.perfil.historialEnergia.contains {
                $0.codigo == codigo && $0.magnitud == magnitud
                    && !$0.unidad.isEmpty
            }, codigo)
        }
        let consulta = HistoryQuery(
            from: Date(timeIntervalSince1970: 1_699_000_000),
            to: Date(timeIntervalSince1970: 1_700_100_000),
            resolution: .day)
        let serieTension = try await provider.history(
            deviceID: "de|enchufe-2", code: "3:3:voltage",
            query: consulta)
        XCTAssertEqual(serieTension?.samples.map(\.value), [230, 232])
        XCTAssertEqual(serieTension?.unit, "volt")

        let presencia = devices[1]
        XCTAssertTrue(presencia.capabilities.contains {
            if case .presence(let estado) = $0 {
                return estado.occupied == true && estado.hasHistory
            }
            return false
        })
        let eventos = try await provider.presenceEvents(
            deviceID: "de|presencia-1", query: consulta)
        XCTAssertEqual(eventos.map(\.occupied), [false, true, false])
        XCTAssertEqual(
            eventos.map(\.date),
            [1_699_990_000.0, 1_699_993_600.0, 1_700_004_400.0].map {
                Date(timeIntervalSince1970: $0)
            })

        // Refresco parcial: lo que la respuesta no trae queda
        // «sin dato», no con el valor anterior como actual.
        transport.handler = { request in
            switch request.url?.path ?? "" {
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"enchufe-2","siid":2,"piid":1,"value":false,"code":0}]}"#)
            default:
                return (404, "{}")
            }
        }
        let parcial = try await provider.refresh(
            deviceIDs: ["de|enchufe-2"])
        XCTAssertTrue(parcial[0].capabilities.contains {
            $0 == .energy(code: "3:1:electric-power", kind: .power,
                          value: nil, unit: "watt")
        })
        // Refresco fallido: tampoco se enseña el actual anterior.
        transport.handler = { _ in (500, "{}") }
        let fallido = try await provider.refresh(
            deviceIDs: ["de|presencia-1"])
        XCTAssertTrue(fallido[0].capabilities.contains {
            if case .presence(let estado) = $0 {
                return estado.occupied == nil
            }
            return false
        })
    }

    /// Clima y persiana desde la especificación declarada: la
    /// consigna y el modo del servicio de clima entran como
    /// termostato (rango y opciones declarados, modo por su
    /// etiqueta) y la posición de la cortina como persiana con
    /// su rango; escribir va a la propiedad declarada y el modo
    /// escribe el valor de la opción, no la etiqueta. Sin rango
    /// declarado la persiana no gana deslizador inventado.
    func testClimaYPersianaDesdeEspecificacion() async throws {
        let aireSpec = """
        {"type":"urn:aire","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:air-conditioner:00007820","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:on:00000006","format":"bool","access":["read","write","notify"]},
            {"iid":2,"type":"urn:miot-spec-v2:property:mode:00000008","format":"uint8","access":["read","write","notify"],"value-list":[{"value":0,"description":"Cool"},{"value":1,"description":"Heat"}]},
            {"iid":3,"type":"urn:miot-spec-v2:property:target-temperature:00000020","format":"float","access":["read","write","notify"],"unit":"celsius","value-range":{"min":16,"max":30,"step":0.5}},
            {"iid":4,"type":"urn:miot-spec-v2:property:temperature:00000003","format":"float","access":["read","notify"],"unit":"celsius"},
            {"iid":5,"type":"urn:miot-spec-v2:property:fan-level:00000021","format":"uint8","access":["read","write","notify"],"value-list":[{"value":0,"description":"Auto"},{"value":1,"description":"Low"}]}
          ],"actions":[]}
        ]}
        """
        let cortinaSpec = """
        {"type":"urn:cortina","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:curtain:00007830","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:current-position:00000022","format":"uint8","access":["read","notify"],"unit":"percentage","value-range":{"min":0,"max":100,"step":1}},
            {"iid":2,"type":"urn:miot-spec-v2:property:target-position:00000023","format":"uint8","access":["read","write","notify"],"unit":"percentage","value-range":{"min":0,"max":100,"step":1}}
          ],"actions":[]}
        ]}
        """
        let cortinaSinRangoSpec = """
        {"type":"urn:cortina2","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:curtain:00007830","properties":[
            {"iid":2,"type":"urn:miot-spec-v2:property:target-position:00000023","format":"uint8","access":["read","write","notify"]}
          ],"actions":[]}
        ]}
        """
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, #"{"result":{"list":[{"did":"aire-1","name":"Aire salón","model":"ejemplo.aircondition.1","spec_urn":"urn:aire"},{"did":"cortina-1","name":"Cortina salón","model":"ejemplo.curtain.1","spec_urn":"urn:cortina"},{"did":"cortina-2","name":"Cortina estudio","model":"ejemplo.curtain.2","spec_urn":"urn:cortina2"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                if query.contains("cortina2") {
                    return (200, cortinaSinRangoSpec)
                }
                return (200, query.contains("cortina")
                    ? cortinaSpec : aireSpec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"aire-1","siid":2,"piid":1,"value":true},{"did":"aire-1","siid":2,"piid":2,"value":0},{"did":"aire-1","siid":2,"piid":3,"value":22},{"did":"aire-1","siid":2,"piid":4,"value":24},{"did":"aire-1","siid":2,"piid":5,"value":0},{"did":"cortina-1","siid":2,"piid":1,"value":40},{"did":"cortina-1","siid":2,"piid":2,"value":40},{"did":"cortina-2","siid":2,"piid":2,"value":40}]}"#)
            case "/app/miotspec/prop/set":
                return (200, #"{"result":[{"code":0}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "1", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"),
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_000_000)))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 3)
        let aire = devices[0]
        XCTAssertEqual(aire.familia, .clima)
        XCTAssertTrue(aire.capabilities.contains {
            $0 == .thermostat(
                currentTemperature: 24, targetTemperature: 22,
                targetRange: 16...30, mode: "Cool",
                availableModes: ["Cool", "Heat"])
        })
        // Consigna y modo no se duplican genéricos; el
        // ventilador se agrupa en el perfil de clima.
        XCTAssertFalse(aire.perfil.genericos.contains {
            $0.code?.contains("target-temperature") == true
                || $0.code?.contains(":mode") == true
        })
        XCTAssertEqual(aire.perfil.clima?.modoVentilador, "Auto")

        let cortina = devices[1]
        XCTAssertEqual(cortina.familia, .persiana)
        XCTAssertTrue(cortina.capabilities.contains {
            $0 == .cover(code: "2:2:target-position", position: 40,
                         range: 0...100, writable: true)
        })
        XCTAssertEqual(cortina.perfil.textoPersiana,
                       "abierta al 40 %")
        // Sin rango declarado: genérica, sin persiana inventada.
        XCTAssertFalse(devices[2].capabilities.contains {
            if case .cover = $0 { return true }
            return false
        })

        func escrituras() -> [String] {
            transport.requests
                .filter { $0.url?.path == "/app/miotspec/prop/set" }
                .map {
                    ($0.httpBody.flatMap {
                        String(data: $0, encoding: .utf8)
                    } ?? "").removingPercentEncoding ?? ""
                }
        }
        try await provider.perform(
            .setThermostatTarget(23), on: "de|aire-1")
        try await provider.perform(
            .setThermostatMode("Heat"), on: "de|aire-1")
        try await provider.perform(
            .setCoverPosition(80), on: "de|cortina-1")
        let cuerpos = escrituras()
        XCTAssertEqual(cuerpos.count, 3)
        XCTAssertTrue(cuerpos[0].contains("\"piid\":3"), cuerpos[0])
        XCTAssertTrue(cuerpos[0].contains("\"value\":23"), cuerpos[0])
        // El modo escribe el valor declarado (1), no «Heat».
        XCTAssertTrue(cuerpos[1].contains("\"piid\":2"), cuerpos[1])
        XCTAssertTrue(cuerpos[1].contains("\"value\":1"), cuerpos[1])
        XCTAssertTrue(cuerpos[2].contains("\"piid\":2"), cuerpos[2])
        XCTAssertTrue(cuerpos[2].contains("\"value\":80"), cuerpos[2])
        // Fuera del rango declarado no se escribe.
        do {
            try await provider.perform(
                .setThermostatTarget(40), on: "de|aire-1")
            XCTFail("fuera de rango no debe escribir")
        } catch {
            XCTAssertEqual(escrituras().count, 3)
        }
    }


    /// Ventilador suelto desde lo declarado: servicio `fan` con
    /// `fan-level` numérico y rango entra como familia ventilador
    /// con velocidad; enumerado o sin rango queda genérico, sin
    /// velocidad inventada.
    func testVentiladorDesdeEspecificacion() async throws {
        let fanSpec = """
        {"type":"urn:ventilador","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:fan:00007801","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:on:00000006","format":"bool","access":["read","write","notify"]},
            {"iid":2,"type":"urn:miot-spec-v2:property:fan-level:00000021","format":"uint8","access":["read","write","notify"],"unit":"percentage","value-range":{"min":1,"max":100,"step":1}}
          ],"actions":[]}
        ]}
        """
        let fanEnumSpec = """
        {"type":"urn:ventilador2","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:fan:00007801","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:on:00000006","format":"bool","access":["read","write","notify"]},
            {"iid":2,"type":"urn:miot-spec-v2:property:fan-level:00000021","format":"uint8","access":["read","write","notify"],"value-list":[{"value":1,"description":"Low"},{"value":2,"description":"High"}]}
          ],"actions":[]}
        ]}
        """
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, #"{"result":{"list":[{"did":"fan-1","name":"Ventilador salón","model":"ejemplo.fan.1","spec_urn":"urn:ventilador"},{"did":"fan-2","name":"Ventilador estudio","model":"ejemplo.fan.2","spec_urn":"urn:ventilador2"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                return (200, query.contains("ventilador2")
                    ? fanEnumSpec : fanSpec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[{"did":"fan-1","siid":2,"piid":1,"value":true},{"did":"fan-1","siid":2,"piid":2,"value":40},{"did":"fan-2","siid":2,"piid":1,"value":false},{"did":"fan-2","siid":2,"piid":2,"value":2}]}"#)
            case "/app/miotspec/prop/set":
                return (200, #"{"result":[{"code":0}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "1", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"),
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_000_000)))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 2)
        XCTAssertEqual(devices[0].familia, .ventilador)
        XCTAssertTrue(devices[0].capabilities.contains {
            $0 == .fan(isOn: true, speed: 40, speedRange: 1...100)
        })
        // Enumerado: sin capacidad ventilador numérica inventada.
        XCTAssertFalse(devices[1].capabilities.contains {
            if case .fan = $0 { return true }
            return false
        })
        try await provider.perform(
            .setFanSpeed(60), on: "de|fan-1")
        try await provider.perform(
            .setFanPower(isOn: false), on: "de|fan-1")
        let cuerpos = transport.requests
            .filter { $0.url?.path == "/app/miotspec/prop/set" }
            .map {
                ($0.httpBody.flatMap {
                    String(data: $0, encoding: .utf8)
                } ?? "").removingPercentEncoding ?? ""
            }
        XCTAssertEqual(cuerpos.count, 2)
        XCTAssertTrue(cuerpos[0].contains("\"piid\":2"), cuerpos[0])
        XCTAssertTrue(cuerpos[0].contains("\"value\":60"), cuerpos[0])
        XCTAssertTrue(cuerpos[1].contains("\"piid\":1"), cuerpos[1])
        // Fuera del rango declarado no se escribe.
        do {
            try await provider.perform(
                .setFanSpeed(140), on: "de|fan-1")
            XCTFail("fuera de rango no debe escribir")
        } catch {
            XCTAssertEqual(
                transport.requests.filter {
                    $0.url?.path == "/app/miotspec/prop/set"
                }.count, 2)
        }
    }


    /// Eventos y clips de cámara por el servicio cifrado de
    /// eventos: dos páginas con continuación y duplicado, evento
    /// sin fecha descartado, grabación solo con `videoStoreId`, y
    /// clip devuelto solo si la lista HLS responde. El transporte
    /// falso cifra como el servicio real (nonce firmado + RC4 con
    /// descarte) para que firma y descifrado queden probados sin
    /// red ni cuenta real.
    func testEventosYClipsCamaraCifrados() async throws {
        final class Paginas: @unchecked Sendable {
            var eventos = 0
        }
        let paginas = Paginas()
        let spec = """
        {"type":"urn:camara-eventos","services":[
          {"iid":2,"type":"urn:miot-spec-v2:service:camera-control:00007820","properties":[
            {"iid":1,"type":"urn:miot-spec-v2:property:on:00000006","format":"bool","access":["read","write","notify"]}
          ],"actions":[]}
        ]}
        """
        func respuestaCifrada(
            _ request: URLRequest, _ json: String
        ) -> (Int, String) {
            guard let url = request.url,
                  let nonce = XiaomiProvider.nonceDeURL(url)
            else { return (500, "{}") }
            let firmado = XiaomiProvider.nonceFirmado(
                ssecurity: "secreto-prueba", nonce: nonce)
            let cifrado = XiaomiProvider.rc4Xiaomi(
                key: firmado, data: Data(json.utf8))
            return (200, cifrado.base64EncodedString())
        }
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, #"{"result":{"list":[{"did":"cam-1","name":"Salón","model":"ejemplo.camera.1","spec_urn":"urn:camara-eventos"}]}}"#)
            case "/miot-spec-v2/instance":
                return (200, spec)
            case "/app/miotspec/prop/get":
                return (200, #"{"result":[]}"#)
            case "/common/app/get/eventlist":
                paginas.eventos += 1
                if paginas.eventos == 1 {
                    return respuestaCifrada(request, #"""
                    {"code":0,"data":{"isContinue":true,"nextTime":1699996400000,"thirdPartPlayUnits":[
                      {"fileId":"clip-2","createTime":1699999200000,"videoStoreId":"store-2","channel":"0","eventType":"Motion","isAlarm":true},
                      {"fileId":"sin-fecha","videoStoreId":"store-x","eventType":"Motion","isAlarm":true},
                      {"fileId":"clip-1","createTime":1699996400000,"videoStoreId":"","channel":"0","eventType":"Person","isAlarm":false}
                    ]}}
                    """#)
                }
                return respuestaCifrada(request, #"""
                {"code":0,"data":{"isContinue":false,"thirdPartPlayUnits":[
                  {"fileId":"clip-1","createTime":1699996400000,"videoStoreId":"","channel":"0","eventType":"Person","isAlarm":false},
                  {"fileId":"clip-0","createTime":1699992800000,"videoStoreId":"store-0","channel":"0","eventType":"","isAlarm":1}
                ]}}
                """#)
            case "/common/app/m3u8":
                return (200, "#EXTM3U\n#EXT-X-VERSION:3\nclip.ts\n")
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "42", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"),
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_000_000)))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.first?.raw["historialEventosCamara"]?.boolValue, true)

        let eventos = try await provider.doorEvents(
            deviceID: "de|cam-1",
            query: HistoryQuery(
                from: Date(timeIntervalSince1970: 1_699_990_000),
                to: Date(timeIntervalSince1970: 1_700_000_000),
                resolution: .day))
        XCTAssertEqual(eventos.count, 3)
        XCTAssertEqual(eventos.map(\.kind), ["Motion", "Person", "evento"])
        XCTAssertEqual(eventos.map(\.hasRecording), [true, false, true])
        XCTAssertFalse(eventos.contains { $0.hasSnapshot })
        XCTAssertEqual(
            eventos.first?.date,
            Date(timeIntervalSince1970: 1_699_999_200))

        // La petición va al host regional de cámara, cifrada y
        // firmada; el `data` descifrado lleva did, modelo y rango.
        let peticiones = transport.requests.filter {
            $0.url?.path == "/common/app/get/eventlist"
        }
        XCTAssertEqual(peticiones.count, 2)
        XCTAssertEqual(
            peticiones.first?.url?.host,
            "de.business.smartcamera.api.io.mi.com")
        XCTAssertEqual(
            peticiones.first?.value(
                forHTTPHeaderField: "MIOT-ENCRYPT-ALGORITHM"),
            "ENCRYPT-RC4")
        let primera = try XCTUnwrap(peticiones.first?.url)
        let nonce = try XCTUnwrap(XiaomiProvider.nonceDeURL(primera))
        let firmado = XiaomiProvider.nonceFirmado(
            ssecurity: "secreto-prueba", nonce: nonce)
        let consulta = URLComponents(
            url: primera, resolvingAgainstBaseURL: false)?
            .queryItems ?? []
        let datosCifrados = try XCTUnwrap(
            consulta.first { $0.name == "data" }?.value)
        let datos = XiaomiProvider.rc4Xiaomi(
            key: firmado,
            data: try XCTUnwrap(Data(base64Encoded: datosCifrados)))
        let texto = String(decoding: datos, as: UTF8.self)
        XCTAssertTrue(texto.contains("\"did\":\"cam-1\""), texto)
        XCTAssertTrue(texto.contains("\"model\":\"ejemplo.camera.1\""), texto)
        XCTAssertTrue(consulta.contains { $0.name == "signature" })
        XCTAssertTrue(consulta.contains { $0.name == "rc4_hash__" })

        // Clip del evento con vídeo: URL firmada validada contra
        // la lista HLS. Un identificador ajeno no pide nada.
        let clip = try await provider.recordingURL(
            deviceID: "de|cam-1", eventID: eventos[0].id)
        XCTAssertEqual(clip?.path, "/common/app/m3u8")
        XCTAssertTrue(
            clip?.absoluteString.contains("yetAnotherServiceToken=")
                ?? false)
        let ajeno = try await provider.recordingURL(
            deviceID: "de|cam-1", eventID: "clip-2")
        XCTAssertNil(ajeno)

        // Última grabación: el evento con vídeo más reciente.
        let ultima = try await provider.lastRecordingURL(
            deviceID: "de|cam-1")
        XCTAssertEqual(ultima?.path, "/common/app/m3u8")
    }

    /// Sin cámara declarada no se pide el servicio de eventos.
    func testEventosCamaraSoloEnCamaraDeclarada() async throws {
        let (provider, transport) = makeProvider()
        _ = try await provider.discoverDevices()
        let eventos = try await provider.doorEvents(
            deviceID: "de|luz-1",
            query: HistoryQuery(
                from: Date(timeIntervalSince1970: 1_699_990_000),
                to: Date(timeIntervalSince1970: 1_700_000_000),
                resolution: .day))
        XCTAssertTrue(eventos.isEmpty)
        XCTAssertFalse(transport.requests.contains {
            $0.url?.path == "/common/app/get/eventlist"
        })
    }

    /// El refresco agrupa por región en lotes de 50 parámetros:
    /// 30 luces con 2 propiedades legibles son 60 parámetros y
    /// salen en 2 peticiones `prop/get`, no en 30. La respuesta
    /// se reparte por `did` y cada luz recibe su brillo.
    func testRefrescoAgrupaPorRegionEnLotes() async throws {
        let spec = lightSpec
        let lista = (0..<30).map {
            #"{"did":"luz-\#($0)","name":"Luz \#($0)","model":"ejemplo.light.1"}"#
        }.joined(separator: ",")
        let lecturas = (0..<30).map {
            #"{"did":"luz-\#($0)","siid":2,"piid":1,"value":true},{"did":"luz-\#($0)","siid":2,"piid":2,"value":\#($0 + 10)}"#
        }.joined(separator: ",")
        let transport = XiaomiFakeTransport { request in
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                return (200, "{\"result\":{\"list\":[\(lista)]}}")
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                if query.contains("model=") {
                    return (200, #"{"type":"urn:miot-spec-v2:device:light:0000A001:ejemplo-1:1"}"#)
                }
                return (200, spec)
            case "/app/miotspec/prop/get":
                return (200, "{\"result\":[\(lecturas)]}")
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            session: XiaomiSession(
                userID: "1", serviceToken: "token-prueba",
                ssecurity: "secreto-prueba"),
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_000_000)))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 30)
        let peticiones = transport.requests.filter {
            $0.url?.path == "/app/miotspec/prop/get"
        }
        // 60 parámetros en lotes de 50: 2 peticiones en el listado.
        XCTAssertEqual(peticiones.count, 2)
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .brightness(_, _, let value) = $0 {
                return value == 10
            }
            return false
        })
        XCTAssertTrue(devices[29].capabilities.contains {
            if case .brightness(_, _, let value) = $0 {
                return value == 39
            }
            return false
        })
        // Un refresco completo repite los mismos 2 lotes.
        _ = try await provider.refresh(deviceIDs: [])
        XCTAssertEqual(
            transport.requests.filter {
                $0.url?.path == "/app/miotspec/prop/get"
            }.count, 4)
    }

    /// Mezcla de regiones: una llamada por región, el error por
    /// propiedad deja solo esa propiedad «sin dato», una respuesta
    /// sin `did` en lote multi-dispositivo no se reparte a ojo y
    /// la región caída queda «sin dato» sin tumbar la otra.
    func testRefrescoRegionesErrorParcialYRespuestaAmbigua() async throws {
        let spec = lightSpec
        let transport = XiaomiFakeTransport { request in
            let host = request.url?.host ?? ""
            switch request.url?.path ?? "" {
            case "/app/home/device_list":
                if host.hasPrefix("sg.") {
                    return (200, #"{"result":{"list":[{"did":"luz-sg","name":"Luz Singapur","model":"ejemplo.light.1"}]}}"#)
                }
                return (200, #"{"result":{"list":[{"did":"luz-a","name":"Luz A","model":"ejemplo.light.1"},{"did":"luz-b","name":"Luz B","model":"ejemplo.light.1"}]}}"#)
            case "/miot-spec-v2/instance":
                let query = request.url?.query ?? ""
                if query.contains("model=") {
                    return (200, #"{"type":"urn:miot-spec-v2:device:light:0000A001:ejemplo-1:1"}"#)
                }
                return (200, spec)
            case "/app/miotspec/prop/get":
                if host.hasPrefix("sg.") {
                    return (500, "{}")
                }
                // luz-a: brillo con error de lectura. luz-b: solo
                // encendido; su brillo llega sin `did`, ambiguo en
                // un lote de dos dispositivos, y no debe asignarse.
                return (200, #"{"result":[{"did":"luz-a","siid":2,"piid":1,"value":true,"code":0},{"did":"luz-a","siid":2,"piid":2,"value":70,"code":-1},{"did":"luz-b","siid":2,"piid":1,"value":false,"code":0},{"siid":2,"piid":2,"value":33,"code":0},{"did":"otra","siid":2,"piid":2,"value":99,"code":0}]}"#)
            default:
                return (404, "{}")
            }
        }
        let provider = XiaomiProvider(
            configuration: XiaomiConfiguration(regions: [.europa, .singapur]),
            sessions: [
                XiaomiSession(
                    userID: "42", serviceToken: "token-de",
                    ssecurity: "secreto-de", region: .europa),
                XiaomiSession(
                    userID: "42", serviceToken: "token-sg",
                    ssecurity: "secreto-sg", region: .singapur),
            ],
            transport: transport,
            clock: XiaomiFakeClock(
                date: Date(timeIntervalSince1970: 1_700_000_000)))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(
            devices.map(\.id), ["de|luz-a", "de|luz-b", "sg|luz-sg"])
        // Una petición por región, no una por dispositivo.
        let peticiones = transport.requests.filter {
            $0.url?.path == "/app/miotspec/prop/get"
        }
        XCTAssertEqual(peticiones.count, 2)
        XCTAssertEqual(
            Set(peticiones.compactMap { $0.url?.host }),
            ["de.api.io.mi.com", "sg.api.io.mi.com"])
        // Error por propiedad: brillo de luz-a «sin dato», su
        // encendido sí llega.
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .brightness(_, _, let value) = $0 {
                return value == nil
            }
            return false
        })
        XCTAssertTrue(devices[0].capabilities.contains {
            if case .power(_, _, let isOn) = $0 {
                return isOn == true
            }
            return false
        })
        // Sin `did` en lote multi-dispositivo: el brillo de luz-b
        // no se inventa repartiendo la respuesta ambigua.
        XCTAssertTrue(devices[1].capabilities.contains {
            if case .brightness(_, _, let value) = $0 {
                return value == nil
            }
            return false
        })
        // Región caída: luz-sg «sin dato» y la otra región intacta.
        XCTAssertTrue(devices[2].capabilities.contains {
            if case .brightness(_, _, let value) = $0 {
                return value == nil
            }
            return false
        })
        let states = await provider.regionStates
        XCTAssertEqual(states[.singapur], .necesitaLogin)
        XCTAssertEqual(states[.europa], .conectado)
    }
}

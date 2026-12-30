import XCTest
@testable import HouseProviders

/// Reloj falso controlable.
final class AqaraRelojFalso: AqaraClock, @unchecked Sendable {
    var fecha: Date
    init(_ fecha: Date) { self.fecha = fecha }
    func now() -> Date { fecha }
}

/// Transporte falso que responde por intent y guarda las peticiones.
final class AqaraTransporteFalso: AqaraHTTPTransport, @unchecked Sendable {
    var respuestas: [String: [String]] = [:]
    private(set) var intents: [String] = []
    private(set) var cabeceras: [[String: String]] = []
    private(set) var cuerpos: [[String: Any]] = []

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let body = request.httpBody ?? Data()
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let intent = (request.url?.path.contains("access_token") == true)
            ? "oauth.access_token"
            : (json?["intent"] as? String ?? "")
        intents.append(intent)
        cuerpos.append(json ?? [:])
        var headers: [String: String] = [:]
        for field in ["Appid", "Keyid", "Nonce", "Time", "Sign", "Accesstoken"] {
            if let value = request.value(forHTTPHeaderField: field) {
                headers[field] = value
            }
        }
        cabeceras.append(headers)
        guard var cola = respuestas[intent], !cola.isEmpty else {
            throw AqaraError.respuestaInvalida("sin respuesta falsa para \(intent)")
        }
        let texto = cola.count > 1 ? cola.removeFirst() : cola[0]
        respuestas[intent] = cola
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil
        )!
        return (Data(texto.utf8), response)
    }
}

final class AqaraTests: XCTestCase {
    private func configuracion(
        cuotaUsada: Int = 0,
        limite: Int = 100_000
    ) -> AqaraConfiguration {
        AqaraConfiguration(
            appId: "app-de-prueba",
            keyId: "clave-de-prueba",
            appKey: "secreto-de-prueba",
            account: "persona@ejemplo.es",
            pageSize: 2,
            quotaLimit: limite,
            quotaUsedInitially: cuotaUsada
        )
    }

    private func sesion(expiraEn segundos: TimeInterval, desde fecha: Date) -> AqaraSession {
        AqaraSession(
            accessToken: "token-acceso",
            refreshToken: "token-refresco",
            openId: "open-1",
            expiresAt: fecha.addingTimeInterval(segundos)
        )
    }

    /// Ejemplo oficial de la documentación de firma de Aqara.
    func testFirmaConocida() {
        let firma = AqaraProvider.signature(
            accessToken: "532cad73c5493193d63d367016b98b27",
            appId: "4e693d54d75db580a56d1263",
            keyId: "78784564654feda454557",
            nonce: "C6wuzd0Qguxzelhb",
            time: "1618914078668",
            appKey: "gU7Qtxi4dWnYAdmudyxni52bWZ58b8uN"
        )
        XCTAssertEqual(firma, "bfd8dd0e7c108353e6740d81e05982d8")
    }

    func testCodigoYTokenConReenvio() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        transporte.respuestas["config.auth.getAuthCode"] = [
            #"{"code":0,"message":"Success","result":{"authCode":"xxxx"}}"#
        ]
        transporte.respuestas["config.auth.getToken"] = [
            #"{"code":0,"message":"Success","result":{"expiresIn":"2592000","openId":"open-1","accessToken":"token-acceso","refreshToken":"token-refresco"}}"#
        ]
        var sesionGuardada: AqaraSession?
        let proveedor = AqaraProvider(
            configuration: configuracion(),
            transport: transporte,
            clock: reloj,
            makeNonce: { "nonce-fijo" },
            onSessionUpdated: { sesionGuardada = $0 }
        )

        do {
            // connect() sin sesión dispara la petición de código solo.
            try await proveedor.connect()
            XCTFail("Sin sesión debe pedir código")
        } catch AqaraError.necesitaCodigo {}
        XCTAssertEqual(transporte.intents, ["config.auth.getAuthCode"])

        let estado = await proveedor.state
        XCTAssertEqual(estado, .necesitaCodigo)
        // La petición pide token de 30 días y no lleva Accesstoken.
        let datos = transporte.cuerpos.last?["data"] as? [String: Any]
        XCTAssertEqual(datos?["accessTokenValidity"] as? String, "30d")
        XCTAssertNil(transporte.cabeceras.last?["Accesstoken"])
        XCTAssertNotNil(transporte.cabeceras.last?["Sign"])

        // Reenvío inmediato: espera mínima.
        do {
            try await proveedor.solicitarCodigo()
            XCTFail("El reenvío debe esperar")
        } catch AqaraError.esperaReenvio(let segundos) {
            XCTAssertEqual(segundos, 60)
        }

        try await proveedor.confirmarCodigo("123456")
        let estadoFinal = await proveedor.state
        XCTAssertEqual(estadoFinal, .conectado)
        XCTAssertEqual(sesionGuardada?.accessToken, "token-acceso")
        XCTAssertEqual(
            sesionGuardada?.expiresAt,
            reloj.fecha.addingTimeInterval(2_592_000)
        )
    }

    func testListadoPaginadoConHijosYTraits() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        transporte.respuestas["query.device.info"] = [
            """
            {"code":0,"message":"Success","result":{"totalCount":3,"data":[
              {"did":"hub.1","parentDid":"","positionId":"casa.1","model":"lumi.gateway.agl001","modelType":1,"state":1,"firmwareVersion":"1.0","deviceName":"Concentrador"},
              {"did":"luz.1","parentDid":"hub.1","positionId":"casa.1","model":"lumi.light.agl001","modelType":3,"state":1,"firmwareVersion":"2.0","deviceName":"Luz salón"}
            ]}}
            """,
            """
            {"code":0,"message":"Success","result":{"totalCount":3,"data":[
              {"did":"sensor.1","parentDid":"hub.1","positionId":"casa.1","model":"lumi.sensor.agl001","modelType":3,"state":0,"firmwareVersion":"1.5","deviceName":"Sensor puerta"}
            ]}}
            """,
        ]
        transporte.respuestas["spec.query.qlinkmodel.config"] = [
            """
            {"code":0,"message":"Success","result":{"data":{
              "lumi.light.agl001":{"model":"lumi.light.agl001","deviceTypesList":["Light"],"endpoints":[
                {"endpointId":1,"deviceType":"Light","functions":[{"functionCode":"Output","traits":[
                  {"traitCode":"OnOff","parameter":{"readable":true,"writable":true,"type":"Bool"}},
                  {"traitCode":"CurrentLevel","parameter":{"readable":true,"writable":true,"type":"Integer","min":0,"max":100}},
                  {"traitCode":"ModoInventado","parameter":{"readable":true,"writable":true,"type":"Enum","supportedValues":[{"key":"suave","value":"Suave"},{"key":"fuerte","value":"Fuerte"}]}}
                ]}]}
              ]},
              "lumi.sensor.agl001":{"model":"lumi.sensor.agl001","deviceTypesList":["ContactSensor"],"endpoints":[
                {"endpointId":1,"deviceType":"ContactSensor","functions":[{"functionCode":"Sensor","traits":[
                  {"traitCode":"ContactSensorState","parameter":{"readable":true,"writable":false,"type":"Bool"}},
                  {"traitCode":"BatteryPercentage","parameter":{"readable":true,"writable":false,"type":"Integer","min":0,"max":100}}
                ]}]}
              ]},
              "lumi.gateway.agl001":{"model":"lumi.gateway.agl001","deviceTypesList":["Gateway"],"endpoints":[]}
            }}}
            """
        ]
        transporte.respuestas["spec.query.trait"] = [
            """
            {"code":0,"message":"Success","result":{"data":[
              {"deviceId":"luz.1","endpointId":1,"functionCode":"Output","traitCode":"OnOff","value":true},
              {"deviceId":"luz.1","endpointId":1,"functionCode":"Output","traitCode":"CurrentLevel","value":70},
              {"deviceId":"luz.1","endpointId":1,"functionCode":"Output","traitCode":"ModoInventado","value":"suave"},
              {"deviceId":"sensor.1","endpointId":1,"functionCode":"Sensor","traitCode":"ContactSensorState","value":false},
              {"deviceId":"sensor.1","endpointId":1,"functionCode":"Sensor","traitCode":"BatteryPercentage","value":88}
            ]}}
            """
        ]
        let proveedor = AqaraProvider(
            configuration: configuracion(),
            session: sesion(expiraEn: 30 * 86_400, desde: reloj.fecha),
            transport: transporte,
            clock: reloj,
            makeNonce: { "nonce-fijo" }
        )

        let dispositivos = try await proveedor.discoverDevices()
        XCTAssertEqual(dispositivos.count, 3)
        XCTAssertEqual(
            transporte.intents.filter { $0 == "query.device.info" }.count, 2
        )

        let luz = try XCTUnwrap(dispositivos.first { $0.id == "luz.1" })
        XCTAssertEqual(luz.parentID, "hub.1")
        XCTAssertEqual(luz.homeName, "casa.1")
        XCTAssertTrue(luz.capabilities.contains {
            if case .power(_, _, let isOn) = $0 { return isOn == true }
            return false
        })
        XCTAssertTrue(luz.capabilities.contains {
            if case .brightness(_, _, let value) = $0 { return value == 70 }
            return false
        })
        // Trait desconocido de tipo Enum: control genérico con sus valores.
        XCTAssertTrue(luz.capabilities.contains {
            if case .genericEnum(_, let value, let values, let writable) = $0 {
                return value == "suave" && values == ["suave", "fuerte"] && writable
            }
            return false
        })

        let sensor = try XCTUnwrap(dispositivos.first { $0.id == "sensor.1" })
        XCTAssertEqual(sensor.isOnline, false)
        XCTAssertTrue(sensor.capabilities.contains {
            if case .battery(_, let percentage) = $0 { return percentage == 88 }
            return false
        })
    }

    func testCuotaDegradaIntervaloYSeExpone() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        let proveedor = AqaraProvider(
            configuration: configuracion(cuotaUsada: 90_000),
            session: sesion(expiraEn: 30 * 86_400, desde: reloj.fecha),
            transport: transporte,
            clock: reloj
        )
        let cuota = await proveedor.cuotaActual()
        XCTAssertEqual(cuota.used, 90_000)
        XCTAssertEqual(cuota.limit, 100_000)
        XCTAssertEqual(cuota.remaining, 10_000)
        let intervalo = await proveedor.intervaloSondeoRecomendado()
        XCTAssertEqual(intervalo, 900)

        await proveedor.setPollingPaused(true)
        let pausado = await proveedor.intervaloSondeoRecomendado()
        XCTAssertNil(pausado)
    }

    func testRenovacionAnticipadaAlConectar() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        transporte.respuestas["config.auth.refreshToken"] = [
            #"{"code":0,"message":"Success","result":{"expiresIn":"2592000","openId":"open-1","accessToken":"token-nuevo","refreshToken":"refresco-nuevo"}}"#
        ]
        var sesionGuardada: AqaraSession?
        let proveedor = AqaraProvider(
            configuration: configuracion(),
            // Caduca en una hora: debe renovar antes de usarla.
            session: sesion(expiraEn: 3_600, desde: reloj.fecha),
            transport: transporte,
            clock: reloj,
            onSessionUpdated: { sesionGuardada = $0 }
        )
        try await proveedor.connect()
        XCTAssertEqual(transporte.intents, ["config.auth.refreshToken"])
        XCTAssertEqual(sesionGuardada?.accessToken, "token-nuevo")
        XCTAssertEqual(sesionGuardada?.refreshToken, "refresco-nuevo")
    }

    /// Entrar con la cuenta: URL oficial con usuario y contraseña en la
    /// página de Aqara y cambio del código por la sesión de siempre.
    func testAutorizacionConCuentaEIdentidadInyectada() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        transporte.respuestas["oauth.access_token"] = [
            #"{"access_token":"token-cuenta","refresh_token":"refresco-cuenta","openId":"open-9","expires_in":604800}"#
        ]
        var sesionGuardada: AqaraSession?
        let identidad = AqaraAppIdentity(
            appId: "app-de-prueba", keyId: "clave-de-prueba",
            appKey: "secreto-de-prueba")
        XCTAssertTrue(identidad.estaCompleta)
        let proveedor = AqaraProvider(
            configuration: AqaraConfiguration(
                identity: identidad, account: ""),
            transport: transporte,
            clock: reloj,
            onSessionUpdated: { sesionGuardada = $0 }
        )
        let url = await proveedor.urlAutorizacionCuenta(
            redirectURI: "housecontrol://aqara", state: "estado-1")
        XCTAssertEqual(url.host, "open-ger.aqara.com")
        XCTAssertEqual(url.path, "/v3.0/open/authorize")
        XCTAssertTrue(url.absoluteString.contains("client_id=app-de-prueba"))
        XCTAssertTrue(url.absoluteString.contains("response_type=code"))
        try await proveedor.completarAutorizacionCuenta(
            codigo: "codigo-1", redirectURI: "housecontrol://aqara")
        XCTAssertEqual(transporte.intents, ["oauth.access_token"])
        XCTAssertEqual(sesionGuardada?.accessToken, "token-cuenta")
        XCTAssertEqual(sesionGuardada?.openId, "open-9")
        let estado = await proveedor.state
        XCTAssertEqual(estado, .conectado)
    }

    func testVideoNoDisponiblePorAPIOficial() async {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let proveedor = AqaraProvider(
            configuration: configuracion(),
            session: sesion(expiraEn: 30 * 86_400, desde: reloj.fecha),
            transport: AqaraTransporteFalso(),
            clock: reloj
        )
        do {
            _ = try await proveedor.videoURL(for: "camara.1")
            XCTFail("El vídeo debe dar error explícito")
        } catch AqaraError.videoNoDisponible {
            // Esperado.
        } catch {
            XCTFail("Error inesperado: \(error)")
        }
    }
}

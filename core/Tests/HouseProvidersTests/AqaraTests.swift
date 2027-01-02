import XCTest
import Security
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
        // El positionId crudo no es el nombre de la casa.
        XCTAssertNil(luz.homeName)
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

    /// Termómetro legible: temperatura/humedad/batería con la unidad
    /// declarada y nada inventado; otra unidad declarada o una medida
    /// desconocida quedan como dato genérico de solo lectura.
    func testTermometroConUnidadesDeclaradas() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        transporte.respuestas["query.device.info"] = [
            """
            {"code":0,"message":"Success","result":{"totalCount":2,"data":[
              {"did":"termo.1","parentDid":"","positionId":"casa.1","model":"lumi.sensor_ht.agl001","modelType":3,"state":1,"firmwareVersion":"1.0","deviceName":"Termómetro salón"},
              {"did":"termo.2","parentDid":"","positionId":"casa.1","model":"lumi.sensor_ht.agl002","modelType":3,"state":1,"firmwareVersion":"1.0","deviceName":"Termómetro cocina"}
            ]}}
            """
        ]
        transporte.respuestas["spec.query.qlinkmodel.config"] = [
            """
            {"code":0,"message":"Success","result":{"data":{
              "lumi.sensor_ht.agl001":{"model":"lumi.sensor_ht.agl001","deviceTypesList":["TemperatureSensor"],"endpoints":[
                {"endpointId":1,"deviceType":"TemperatureSensor","functions":[{"functionCode":"Sensor","traits":[
                  {"traitCode":"CurrentTemperature","parameter":{"readable":true,"writable":false,"type":"Float","unit":"°C","min":-40,"max":60}},
                  {"traitCode":"CurrentHumidity","parameter":{"readable":true,"writable":false,"type":"Float","unit":"%","min":0,"max":100}},
                  {"traitCode":"BatteryPercentage","parameter":{"readable":true,"writable":false,"type":"Integer","min":0,"max":100}},
                  {"traitCode":"MedidaDeclarada","parameter":{"readable":true,"writable":false,"type":"Float","unit":"hPa","min":0,"max":2000}}
                ]}]}
              ]},
              "lumi.sensor_ht.agl002":{"model":"lumi.sensor_ht.agl002","deviceTypesList":["TemperatureSensor"],"endpoints":[
                {"endpointId":1,"deviceType":"TemperatureSensor","functions":[{"functionCode":"Sensor","traits":[
                  {"traitCode":"CurrentTemperature","parameter":{"readable":true,"writable":false,"type":"Float"}},
                  {"traitCode":"CurrentHumidity","parameter":{"readable":true,"writable":false,"type":"Float","unit":"%RH","min":0,"max":100}}
                ]}]}
              ]}
            }}}
            """
        ]
        transporte.respuestas["spec.query.trait"] = [
            """
            {"code":0,"message":"Success","result":{"data":[
              {"deviceId":"termo.1","endpointId":1,"functionCode":"Sensor","traitCode":"CurrentTemperature","value":21.5},
              {"deviceId":"termo.1","endpointId":1,"functionCode":"Sensor","traitCode":"CurrentHumidity","value":45},
              {"deviceId":"termo.1","endpointId":1,"functionCode":"Sensor","traitCode":"BatteryPercentage","value":88},
              {"deviceId":"termo.1","endpointId":1,"functionCode":"Sensor","traitCode":"MedidaDeclarada","value":1013},
              {"deviceId":"termo.2","endpointId":1,"functionCode":"Sensor","traitCode":"CurrentTemperature","value":19},
              {"deviceId":"termo.2","endpointId":1,"functionCode":"Sensor","traitCode":"CurrentHumidity","value":50}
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
        let termo = try XCTUnwrap(dispositivos.first { $0.id == "termo.1" })
        XCTAssertTrue(termo.capabilities.contains {
            if case .temperature(_, let value, let unit) = $0 {
                return value == 21.5 && unit == "°C"
            }
            return false
        })
        XCTAssertTrue(termo.capabilities.contains {
            if case .humidity(_, let value) = $0 { return value == 45 }
            return false
        })
        XCTAssertTrue(termo.capabilities.contains {
            if case .battery(_, let percentage) = $0 { return percentage == 88 }
            return false
        })
        // Medida desconocida declarada: dato genérico de solo lectura
        // con su unidad y rango, no un control escribible.
        XCTAssertTrue(termo.capabilities.contains {
            if case .genericNumber(let code, let value, let range,
                                   let unit, let writable) = $0 {
                return code.hasSuffix("MedidaDeclarada") && value == 1013
                    && range == 0...2000 && unit == "hPa" && !writable
            }
            return false
        })

        let cocina = try XCTUnwrap(dispositivos.first { $0.id == "termo.2" })
        // Sin unidad declarada no se inventa «°C».
        XCTAssertTrue(cocina.capabilities.contains {
            if case .temperature(_, let value, let unit) = $0 {
                return value == 19 && unit == nil
            }
            return false
        })
        // Humedad con otra unidad declarada no se disfraza de %:
        // queda como dato genérico con «%RH».
        XCTAssertFalse(cocina.capabilities.contains {
            if case .humidity = $0 { return true }
            return false
        })
        XCTAssertTrue(cocina.capabilities.contains {
            if case .genericNumber(let code, let value, _, let unit,
                                   let writable) = $0 {
                return code.hasSuffix("CurrentHumidity") && value == 50
                    && unit == "%RH" && !writable
            }
            return false
        })
        // En el perfil va con las medidas del termómetro, con su
        // unidad declarada, y no se duplica en «Más controles»;
        // la temperatura sin unidad declarada queda sin unidad
        // también en el perfil (la vista no inventa «°C»).
        XCTAssertTrue(cocina.perfil.sensores.contains {
            $0.codigo.hasSuffix("CurrentHumidity") && $0.valor == 50
                && $0.unidad == "%RH"
        })
        XCTAssertFalse(cocina.perfil.genericos.contains {
            $0.code?.hasSuffix("CurrentHumidity") == true
        })
        XCTAssertEqual(cocina.perfil.temperatura?.valor, 19)
        XCTAssertNil(cocina.perfil.temperatura?.unidad)
    }

    /// Vía privada: un sensor de contacto no recibe termómetro y el
    /// termómetro no lleva unidad inventada.
    func testCapacidadesCuentaSinTermometroFalso() {
        let puerta = AqaraCuentaProvider.capacidades(
            modelo: "lumi.sensor_magnet.aq2")
        XCTAssertFalse(puerta.contains {
            if case .temperature = $0 { return true }
            return false
        })
        XCTAssertFalse(puerta.contains {
            if case .humidity = $0 { return true }
            return false
        })
        let termo = AqaraCuentaProvider.capacidades(
            modelo: "lumi.sensor_ht.agl001")
        XCTAssertTrue(termo.contains {
            if case .temperature(_, _, let unit) = $0 { return unit == nil }
            return false
        })
        // Presencia declarada sin valor: el perfil la conserva para
        // que la vista enseñe «sin dato» en vez de ocultarla.
        let perfil = PerfilDispositivo(dispositivo: ProviderDevice(
            provider: .aqara, id: "termo.1", name: "Termómetro",
            capabilities: [
                .humidity(code: "humedad", value: nil),
                .battery(code: "bateria", percentage: nil),
            ]))
        XCTAssertTrue(perfil.humedadDeclarada)
        XCTAssertTrue(perfil.bateriaDeclarada)
        XCTAssertNil(perfil.humedad)
        XCTAssertNil(perfil.bateria)
        // Sin firmware declarado en el listado no hay versión que
        // enseñar, y sin privacidad declarada no se promete.
        XCTAssertNil(perfil.firmware)
        XCTAssertFalse(perfil.privacidadCamaraDeclarada)
    }

    /// Seguridad vía privada: sin clave RSA inyectada o con una no
    /// válida, cifrar lanza y el login ni siquiera toca la red; el
    /// MD5 en claro nunca se envía con encryptType 2.
    func testCuentaSinRSAFallaSinEnviarMD5() async {
        for clave in ["", "   ", "no-es-base64!!",
                      Data("no es una clave".utf8).base64EncodedString()] {
            XCTAssertThrowsError(
                try AqaraCuentaProvider.cifrar(
                    "secreto", clavePublicaRSA: clave)
            ) { error in
                XCTAssertTrue(
                    "\(error)".contains("no se envió la contraseña"),
                    "error sin aviso claro: \(error)")
            }
        }
        let transporte = AqaraTransporteFalso()
        let proveedor = AqaraCuentaProvider(
            cuenta: "persona@ejemplo.es", contrasena: "secreto",
            identidad: AqaraIdentidadCuenta(
                appId: "app-de-prueba", appKey: "clave-de-prueba"),
            transport: transporte)
        do {
            try await proveedor.connect()
            XCTFail("connect() sin RSA debe fallar antes de la red")
        } catch {
            XCTAssertTrue("\(error)".contains("no se envió la contraseña"))
        }
        XCTAssertTrue(transporte.intents.isEmpty,
                      "sin RSA no debe salir ninguna petición")
    }

    /// Con RSA inyectada válida se mantiene el comportamiento:
    /// encryptType 2 lleva el MD5 cifrado en base64, no el MD5.
    func testCuentaConRSAValidaCifraElMD5() throws {
        var error: Unmanaged<CFError>?
        let privada = try XCTUnwrap(SecKeyCreateRandomKey([
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits: 2048,
        ] as CFDictionary, &error))
        let publica = try XCTUnwrap(SecKeyCopyPublicKey(privada))
        let der = try XCTUnwrap(
            SecKeyCopyExternalRepresentation(publica, &error) as Data?)
        let cifrada = try AqaraCuentaProvider.cifrar(
            "secreto", clavePublicaRSA: der.base64EncodedString())
        XCTAssertNotEqual(cifrada, AqaraCuentaProvider.md5("secreto"))
        XCTAssertEqual(Data(base64Encoded: cifrada)?.count, 256)
    }

    /// Auditoría sin datos falsos: texto no booleano, porcentaje
    /// imposible y rango no declarado quedan «sin dato» o genéricos,
    /// nunca apagado/sin contacto/porcentaje inventados. Y sin vía
    /// de historial constatada, historial y eventos vienen vacíos.
    func testSinDatosFalsosNiHistorialInventado() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        transporte.respuestas["query.device.info"] = [
            """
            {"code":0,"message":"Success","result":{"totalCount":3,"data":[
              {"did":"enchufe.1","parentDid":"","positionId":"casa.1","model":"lumi.plug.agl001","modelType":3,"state":2,"firmwareVersion":"1.0","deviceName":"Enchufe"},
              {"did":"puerta.1","parentDid":"","positionId":"casa.1","model":"lumi.sensor_magnet.agl001","modelType":3,"state":1,"firmwareVersion":"1.0","deviceName":"Puerta"},
              {"did":"camara.1","parentDid":"","positionId":"casa.1","model":"lumi.camera.agl001","modelType":3,"firmwareVersion":"1.0","deviceName":"Cámara"}
            ]}}
            """
        ]
        transporte.respuestas["spec.query.qlinkmodel.config"] = [
            """
            {"code":0,"message":"Success","result":{"data":{
              "lumi.plug.agl001":{"model":"lumi.plug.agl001","deviceTypesList":["Plug"],"endpoints":[
                {"endpointId":1,"deviceType":"Plug","functions":[{"functionCode":"Output","traits":[
                  {"traitCode":"OnOff","parameter":{"readable":true,"writable":true,"type":"Bool"}},
                  {"traitCode":"CurrentPower","parameter":{"readable":true,"writable":false,"type":"Float"}},
                  {"traitCode":"CurrentLevel","parameter":{"readable":true,"writable":true,"type":"Integer"}}
                ]}]}
              ]},
              "lumi.sensor_magnet.agl001":{"model":"lumi.sensor_magnet.agl001","deviceTypesList":["ContactSensor"],"endpoints":[
                {"endpointId":1,"deviceType":"ContactSensor","functions":[{"functionCode":"Sensor","traits":[
                  {"traitCode":"ContactSensorState","parameter":{"readable":true,"writable":false,"type":"Bool"}},
                  {"traitCode":"BatteryPercentage","parameter":{"readable":true,"writable":false,"type":"Integer","min":0,"max":100}}
                ]}]}
              ]},
              "lumi.camera.agl001":{"model":"lumi.camera.agl001","deviceTypesList":["Camera"],"endpoints":[
                {"endpointId":1,"deviceType":"Camera","functions":[{"functionCode":"Camera","traits":[
                  {"traitCode":"CameraActiveStatus","parameter":{"readable":true,"writable":true,"type":"Bool"}}
                ]}]}
              ]}
            }}}
            """
        ]
        transporte.respuestas["spec.query.trait"] = [
            """
            {"code":0,"message":"Success","result":{"data":[
              {"deviceId":"enchufe.1","endpointId":1,"functionCode":"Output","traitCode":"OnOff","value":"encendido"},
              {"deviceId":"enchufe.1","endpointId":1,"functionCode":"Output","traitCode":"CurrentPower","value":12},
              {"deviceId":"enchufe.1","endpointId":1,"functionCode":"Output","traitCode":"CurrentLevel","value":70},
              {"deviceId":"puerta.1","endpointId":1,"functionCode":"Sensor","traitCode":"ContactSensorState","value":"abierta"},
              {"deviceId":"puerta.1","endpointId":1,"functionCode":"Sensor","traitCode":"BatteryPercentage","value":140},
              {"deviceId":"camara.1","endpointId":1,"functionCode":"Camera","traitCode":"CameraActiveStatus","value":"si"}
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

        let enchufe = try XCTUnwrap(dispositivos.first { $0.id == "enchufe.1" })
        XCTAssertNil(enchufe.isOnline)
        XCTAssertTrue(enchufe.capabilities.contains {
            if case .power(_, _, let isOn) = $0 { return isOn == nil }
            return false
        })
        XCTAssertTrue(enchufe.capabilities.contains {
            if case .energy(_, .power, let value, let unit) = $0 {
                return value == 12 && unit == nil
            }
            return false
        })
        // Sin rango declarado no hay brillo con 0–100 inventado.
        XCTAssertFalse(enchufe.capabilities.contains {
            if case .brightness = $0 { return true }
            return false
        })
        XCTAssertTrue(enchufe.capabilities.contains {
            if case .genericNumber(let code, let value, let range, _, _) = $0 {
                return code.hasSuffix("CurrentLevel") && value == 70
                    && range == nil
            }
            return false
        })

        let puerta = try XCTUnwrap(dispositivos.first { $0.id == "puerta.1" })
        XCTAssertTrue(puerta.capabilities.contains {
            if case .genericBool(let code, let value, let writable) = $0 {
                return code.hasSuffix("ContactSensorState")
                    && value == nil && !writable
            }
            return false
        })
        XCTAssertTrue(puerta.capabilities.contains {
            if case .battery(_, let percentage) = $0 {
                return percentage == nil
            }
            return false
        })

        let camara = try XCTUnwrap(dispositivos.first { $0.id == "camara.1" })
        XCTAssertNil(camara.isOnline)
        XCTAssertTrue(camara.capabilities.contains {
            if case .camera(let privacidad, _, _, _, _) = $0 {
                return privacidad == nil
            }
            return false
        })
        // Privacidad declarada con valor no booleano: el perfil la
        // conserva declarada para que la vista enseñe «sin dato»
        // en vez de ocultar la fila.
        XCTAssertTrue(camara.perfil.privacidadCamaraDeclarada)
        XCTAssertNil(camara.perfil.camara?.privacidad)

        // Firmware ya leído del listado, visible en el perfil para
        // Datos en enchufe, puerta y cámara; es el declarado, sin
        // convertir ni inventar actualización.
        XCTAssertEqual(enchufe.perfil.firmware, "1.0")
        XCTAssertEqual(puerta.perfil.firmware, "1.0")
        XCTAssertEqual(camara.perfil.firmware, "1.0")

        // Sin vía constatada en el código, no hay historial que dar.
        let consulta = HistoryQuery(
            from: reloj.fecha.addingTimeInterval(-86_400),
            to: reloj.fecha, resolution: .hour)
        let historial = try await proveedor.history(
            deviceID: "puerta.1", code: nil, query: consulta)
        XCTAssertNil(historial)
        let eventos = try await proveedor.doorEvents(
            deviceID: "camara.1", query: consulta)
        XCTAssertTrue(eventos.isEmpty)

        // Vía privada: interruptor sin medidor supuesto, enchufe con
        // energía sin unidad inventada.
        let interruptor = AqaraCuentaProvider.capacidades(
            modelo: "lumi.switch.agl001")
        XCTAssertFalse(interruptor.contains {
            if case .energy = $0 { return true }
            return false
        })
        let enchufePrivado = AqaraCuentaProvider.capacidades(
            modelo: "lumi.plug.agl001")
        XCTAssertTrue(enchufePrivado.contains {
            if case .energy(_, .power, let value, let unit) = $0 {
                return value == nil && unit == nil
            }
            return false
        })
    }

    /// Un `OnOff` declarado de solo lectura es un dato, no un
    /// interruptor: no entra como encendido común (que la vista
    /// pinta escribible) y escribirlo se rechaza sin petición.
    func testOnOffSoloLecturaNoEsInterruptor() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        transporte.respuestas["query.device.info"] = [
            """
            {"code":0,"message":"Success","result":{"totalCount":1,"data":[
              {"did":"rele.1","parentDid":"","positionId":"casa.1","model":"lumi.relay.agl001","modelType":3,"state":1,"firmwareVersion":"1.0","deviceName":"Relé"}
            ]}}
            """
        ]
        transporte.respuestas["spec.query.qlinkmodel.config"] = [
            """
            {"code":0,"message":"Success","result":{"data":{
              "lumi.relay.agl001":{"model":"lumi.relay.agl001","deviceTypesList":["Switch"],"endpoints":[
                {"endpointId":1,"deviceType":"Switch","functions":[{"functionCode":"Output","traits":[
                  {"traitCode":"OnOff","parameter":{"readable":true,"writable":false,"type":"Bool"}}
                ]}]}
              ]}
            }}}
            """
        ]
        transporte.respuestas["spec.query.trait"] = [
            """
            {"code":0,"message":"Success","result":{"data":[
              {"deviceId":"rele.1","endpointId":1,"functionCode":"Output","traitCode":"OnOff","value":true}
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
        let rele = try XCTUnwrap(dispositivos.first { $0.id == "rele.1" })
        XCTAssertFalse(rele.capabilities.contains {
            if case .power = $0 { return true }
            return false
        })
        XCTAssertTrue(rele.capabilities.contains {
            if case .genericBool(let code, let value, let writable) = $0 {
                return code.hasSuffix("OnOff") && value == true && !writable
            }
            return false
        })
        let escriturasAntes = transporte.intents.filter {
            $0 == "spec.write.trait"
        }.count
        do {
            try await proveedor.perform(
                .setPower(channel: nil, isOn: false), on: "rele.1")
            XCTFail("escribir un OnOff de solo lectura debe fallar")
        } catch {
            // Rechazado antes de enviar nada.
        }
        XCTAssertEqual(
            transporte.intents.filter { $0 == "spec.write.trait" }.count,
            escriturasAntes)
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

    /// Persiana con objetivo y actual: una sola capacidad, con la
    /// posición actual y escribible por el objetivo. Sin actual,
    /// manda el objetivo; sin rango declarado, genérico honesto.
    func testPersianaUnaSolaCapacidad() async throws {
        let reloj = AqaraRelojFalso(Date(timeIntervalSince1970: 1_700_000_000))
        let transporte = AqaraTransporteFalso()
        transporte.respuestas["query.device.info"] = [
            """
            {"code":0,"message":"Success","result":{"totalCount":2,"data":[
              {"did":"persiana.1","parentDid":"hub.1","positionId":"casa.1","model":"lumi.curtain.agl001","modelType":3,"state":1,"firmwareVersion":"1.0","deviceName":"Persiana salón"},
              {"did":"persiana.2","parentDid":"hub.1","positionId":"casa.1","model":"lumi.curtain.agl002","modelType":3,"state":1,"firmwareVersion":"1.0","deviceName":"Persiana cocina"}
            ]}}
            """
        ]
        transporte.respuestas["spec.query.qlinkmodel.config"] = [
            """
            {"code":0,"message":"Success","result":{"data":{
              "lumi.curtain.agl001":{"model":"lumi.curtain.agl001","deviceTypesList":["Curtain"],"endpoints":[
                {"endpointId":1,"deviceType":"Curtain","functions":[{"functionCode":"Cover","traits":[
                  {"traitCode":"TargetPositionPercentage","parameter":{"readable":true,"writable":true,"type":"Integer","min":0,"max":100}},
                  {"traitCode":"CurrentPositionPercentage","parameter":{"readable":true,"writable":false,"type":"Integer","min":0,"max":100}}
                ]}]}
              ]},
              "lumi.curtain.agl002":{"model":"lumi.curtain.agl002","deviceTypesList":["Curtain"],"endpoints":[
                {"endpointId":1,"deviceType":"Curtain","functions":[{"functionCode":"Cover","traits":[
                  {"traitCode":"TargetPositionPercentage","parameter":{"readable":true,"writable":true,"type":"Integer"}}
                ]}]}
              ]}
            }}}
            """
        ]
        transporte.respuestas["spec.query.trait"] = [
            """
            {"code":0,"message":"Success","result":{"data":[
              {"deviceId":"persiana.1","endpointId":1,"functionCode":"Cover","traitCode":"TargetPositionPercentage","value":80},
              {"deviceId":"persiana.1","endpointId":1,"functionCode":"Cover","traitCode":"CurrentPositionPercentage","value":35},
              {"deviceId":"persiana.2","endpointId":1,"functionCode":"Cover","traitCode":"TargetPositionPercentage","value":50}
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
        let persiana = try XCTUnwrap(dispositivos.first { $0.id == "persiana.1" })
        let cubiertas = persiana.capabilities.filter {
            if case .cover = $0 { return true }
            return false
        }
        XCTAssertEqual(cubiertas.count, 1)
        XCTAssertTrue(cubiertas.contains {
            if case .cover(_, let position, let range, let writable) = $0 {
                return position == 35 && range == 0...100 && writable
            }
            return false
        })
        let sinRango = try XCTUnwrap(dispositivos.first { $0.id == "persiana.2" })
        XCTAssertFalse(sinRango.capabilities.contains {
            if case .cover = $0 { return true }
            return false
        })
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

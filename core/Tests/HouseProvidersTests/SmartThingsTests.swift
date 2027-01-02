import XCTest
@testable import HouseProviders

/// Reloj falso controlable.
final class SmartThingsRelojFalso: SmartThingsClock, @unchecked Sendable {
    var fecha: Date
    init(_ fecha: Date) { self.fecha = fecha }
    func now() -> Date { fecha }
}

/// Transporte falso que responde por ruta y guarda las peticiones.
final class SmartThingsTransporteFalso: SmartThingsHTTPTransport, @unchecked Sendable {
    /// Respuestas en cola por «MÉTODO /ruta»; la última se repite.
    var respuestas: [String: [String]] = [:]
    private(set) var peticiones: [String] = []
    private(set) var autorizaciones: [String] = []
    private(set) var cuerpos: [String] = []

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url?.path ?? ""
        let key = "\(request.httpMethod ?? "GET") \(path)"
        peticiones.append(key)
        autorizaciones.append(
            request.value(forHTTPHeaderField: "Authorization") ?? ""
        )
        cuerpos.append(
            String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
        )
        guard var cola = respuestas[key], !cola.isEmpty else {
            throw SmartThingsError.respuestaInvalida(
                "sin respuesta falsa para \(key)"
            )
        }
        let texto = cola.count > 1 ? cola.removeFirst() : cola[0]
        respuestas[key] = cola
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil
        )!
        return (Data(texto.utf8), response)
    }
}

final class SmartThingsTests: XCTestCase {
    private let fecha = Date(timeIntervalSince1970: 1_800_000_000)

    private func configuracion(
        cuotaUsada: Int = 0,
        limite: Int = 100_000
    ) -> SmartThingsConfiguration {
        SmartThingsConfiguration(
            clientID: "cliente-de-prueba",
            clientSecret: "secreto-de-prueba",
            redirectURI: "housecontrol://smartthings",
            quotaLimit: limite,
            quotaUsedInitially: cuotaUsada
        )
    }

    private func sesion(expiraEn segundos: TimeInterval) -> SmartThingsSession {
        SmartThingsSession(
            accessToken: "token-acceso",
            refreshToken: "token-refresco",
            installedAppID: "app-instalada-1",
            expiresAt: fecha.addingTimeInterval(segundos)
        )
    }

    private func proveedor(
        transporte: SmartThingsTransporteFalso,
        sesion: SmartThingsSession?,
        cuotaUsada: Int = 0,
        limite: Int = 100_000,
        alActualizar: @escaping @Sendable (SmartThingsSession?) -> Void = { _ in }
    ) -> SmartThingsProvider {
        SmartThingsProvider(
            configuration: configuracion(cuotaUsada: cuotaUsada, limite: limite),
            session: sesion,
            transport: transporte,
            clock: SmartThingsRelojFalso(fecha),
            onSessionUpdated: alActualizar
        )
    }

    /// OAuth completo: código → sesión con installed_app_id, y renovación
    /// anticipada al conectar con rotación notificada.
    func testOAuthYRenovacion() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["POST /v1/oauth/token"] = [
            """
            {"access_token":"acceso-1","refresh_token":"refresco-1",
             "installed_app_id":"app-1","expires_in":86400}
            """,
            """
            {"access_token":"acceso-2","refresh_token":"refresco-2",
             "expires_in":86400}
            """
        ]
        var guardadas: [SmartThingsSession?] = []
        let provider = proveedor(
            transporte: transporte, sesion: nil,
            alActualizar: { guardadas.append($0) }
        )
        let url = await provider.authorizationURL(state: "estado-1")
        XCTAssertTrue(url.absoluteString.contains("response_type=code"))
        XCTAssertTrue(url.absoluteString.contains("client_id=cliente-de-prueba"))

        try await provider.completarAutorizacion(codigo: "codigo-1")
        let estado = await provider.state
        XCTAssertEqual(estado, .conectado)
        XCTAssertEqual(guardadas.last??.accessToken, "acceso-1")
        XCTAssertEqual(guardadas.last??.installedAppID, "app-1")
        XCTAssertTrue(transporte.cuerpos[0].contains("grant_type=authorization_code"))
        XCTAssertTrue(transporte.autorizaciones[0].hasPrefix("Basic "))

        try await provider.renovarSesion()
        XCTAssertEqual(guardadas.last??.accessToken, "acceso-2")
        XCTAssertEqual(guardadas.last??.refreshToken, "refresco-2")
        // Sin installed_app_id en la renovación se conserva el anterior.
        XCTAssertEqual(guardadas.last??.installedAppID, "app-1")
        XCTAssertTrue(transporte.cuerpos[1].contains("grant_type=refresh_token"))
    }

    /// Listado paginado con _links, dispositivo multicomponente, casa y
    /// habitación resueltas y capacidades semánticas.
    func testListadoPaginadoMulticomponente() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = [
            """
            {"items":[{"locationId":"casa-1","name":"Casa de prueba"}]}
            """
        ]
        transporte.respuestas["GET /v1/locations/casa-1/rooms"] = [
            """
            {"items":[{"roomId":"salon","name":"Salón"}]}
            """
        ]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"luz-1","label":"Luz salón","locationId":"casa-1",
               "roomId":"salon","health":{"state":"ONLINE"},
               "components":[{"id":"main","categories":[{"name":"Light"}],
                 "capabilities":[{"id":"switch"},{"id":"switchLevel"}]}]}
            ],
             "_links":{"next":{"href":"https://api.smartthings.com/v1/devices?page=2"}}}
            """,
            """
            {"items":[
              {"deviceId":"regleta-1","label":"Regleta","locationId":"casa-1",
               "components":[
                 {"id":"main","categories":[{"name":"Switch"}],
                  "capabilities":[{"id":"switch"}]},
                 {"id":"outlet1","capabilities":[{"id":"switch"},
                   {"id":"powerMeter"}]}
               ]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/luz-1/status"] = [
            """
            {"components":{"main":{
              "switch":{"switch":{"value":"on"}},
              "switchLevel":{"level":{"value":70,"unit":"%"}}
            }}}
            """
        ]
        transporte.respuestas["GET /v1/devices/regleta-1/status"] = [
            """
            {"components":{
              "main":{"switch":{"switch":{"value":"off"}}},
              "outlet1":{
                "switch":{"switch":{"value":"on"}},
                "powerMeter":{"power":{"value":42.5,"unit":"W"}}
              }
            }}
            """
        ]
        let provider = proveedor(transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 2)
        XCTAssertEqual(devices[0].homeName, "Casa de prueba")
        XCTAssertEqual(devices[0].roomName, "Salón")
        XCTAssertEqual(devices[0].isOnline, true)
        XCTAssertTrue(devices[0].capabilities.contains(
            .power(code: "main:switch:switch", channel: nil, isOn: true)
        ))
        XCTAssertTrue(devices[0].capabilities.contains(
            .brightness(code: "main:switchLevel:level", range: 0...100, value: 70)
        ))
        // Multicomponente: dos interruptores y energía del segundo.
        let powers = devices[1].capabilities.filter {
            if case .power = $0 { return true }
            return false
        }
        XCTAssertEqual(powers.count, 2)
        XCTAssertTrue(devices[1].capabilities.contains(
            .energy(
                code: "outlet1:powerMeter:power", kind: .power,
                value: 42.5, unit: "W"
            )
        ))
        XCTAssertEqual(
            transporte.peticiones.filter { $0 == "GET /v1/devices" }.count, 2
        )
    }

    /// Comando ACCEPTED: pendiente hasta que la relectura lo refleja.
    func testComandoPendienteYConfirmado() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"luz-1","label":"Luz",
               "components":[{"id":"main","capabilities":[{"id":"switch"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/luz-1/status"] = [
            // Descubrimiento: apagada. Relectura tras comando: encendida.
            """
            {"components":{"main":{"switch":{"switch":{"value":"off"}}}}}
            """,
            """
            {"components":{"main":{"switch":{"switch":{"value":"on"}}}}}
            """
        ]
        transporte.respuestas["POST /v1/devices/luz-1/commands"] = [
            "{\"results\":[{\"status\":\"ACCEPTED\"}]}"
        ]
        let provider = proveedor(transporte: transporte, sesion: sesion(expiraEn: 3600))
        _ = try await provider.discoverDevices()
        try await provider.perform(.setPower(channel: nil, isOn: true), on: "luz-1")
        let pendiente = await provider.accionPendiente(deviceID: "luz-1")
        XCTAssertFalse(pendiente)
        XCTAssertTrue(transporte.cuerpos.contains { $0.contains("\"command\":\"on\"") })
    }

    /// Comando sin confirmación explícita: una respuesta sin `results`,
    /// con `results` vacío o con estado desconocido no es éxito.
    func testComandoSinConfirmacionNoEsExito() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","label":"Enchufe",
               "components":[{"id":"main","capabilities":[{"id":"switch"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/enchufe-1/status"] = [
            """
            {"components":{"main":{"switch":{"switch":{"value":"off"}}}}}
            """
        ]
        transporte.respuestas["POST /v1/devices/enchufe-1/commands"] = [
            "{}",
            "{\"results\":[]}",
            "{\"results\":[{\"status\":\"DESCONOCIDO\"}]}",
            "{\"results\":[{\"status\":\"COMPLETED\"}]}"
        ]
        let provider = proveedor(transporte: transporte, sesion: sesion(expiraEn: 3600))
        _ = try await provider.discoverDevices()
        for _ in 0..<3 {
            do {
                try await provider.perform(
                    .setPower(channel: nil, isOn: true), on: "enchufe-1"
                )
                XCTFail("debía lanzar accionNoDisponible sin confirmación")
            } catch SmartThingsError.accionNoDisponible {
            }
        }
        // Con confirmación explícita sí es éxito.
        try await provider.perform(
            .setPower(channel: nil, isOn: true), on: "enchufe-1"
        )
    }

    /// Capacidad desconocida: genérica de solo lectura con payload crudo, y
    /// cámara sin URL reproducible con error explícito.
    func testDesconocidoYVideoNoDisponible() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"raro-1","label":"Aparato raro",
               "components":[{"id":"main","capabilities":[
                 {"id":"custom.raro"},{"id":"videoCamera"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/raro-1/status"] = [
            """
            {"components":{"main":{
              "custom.raro":{"nivel":{"value":3},"modo":{"value":"eco"}},
              "videoCamera":{"video":{"value":null}}
            }}}
            """
        ]
        let provider = proveedor(transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        XCTAssertEqual(devices.count, 1)
        XCTAssertTrue(devices[0].capabilities.contains(
            .genericNumber(
                code: "main:custom.raro:nivel", value: 3,
                range: nil, unit: nil, writable: false
            )
        ))
        XCTAssertTrue(devices[0].capabilities.contains(
            .genericEnum(
                code: "main:custom.raro:modo", value: "eco",
                values: ["eco"], writable: false
            )
        ))
        do {
            _ = try await provider.videoURL(for: "raro-1")
            XCTFail("debía lanzar videoNoDisponible")
        } catch SmartThingsError.videoNoDisponible {
            // Esperado: sin URL en el estado no se finge vídeo.
        }
        // Escribir un genérico desconocido se rechaza sin enviar nada.
        do {
            try await provider.perform(
                .genericNumber(code: "main:custom.raro:nivel", value: 5),
                on: "raro-1"
            )
            XCTFail("debía rechazar el genérico desconocido")
        } catch SmartThingsError.accionNoDisponible {
            // Esperado.
        }
    }

    /// Cuota agotada: no sale ninguna petición y el sondeo se detiene.
    func testCuotaAgotada() async throws {
        let transporte = SmartThingsTransporteFalso()
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600),
            cuotaUsada: 100_000, limite: 100_000
        )
        let cuota = await provider.cuotaActual()
        XCTAssertEqual(cuota.remaining, 0)
        let intervalo = await provider.intervaloSondeoRecomendado()
        XCTAssertNil(intervalo)
        do {
            _ = try await provider.discoverDevices()
            XCTFail("debía lanzar cuotaAgotada")
        } catch SmartThingsError.cuotaAgotada {
            // Esperado.
        }
        XCTAssertTrue(transporte.peticiones.isEmpty)
    }

    /// Escenas: listado con casa declarada y ejecución. Sin ámbito
    /// de lectura de escenas la cuenta no las enseñaría: la
    /// configuración por defecto lo pide junto al de ejecución.
    func testEscenas() async throws {
        XCTAssertTrue(configuracion().scopes.contains("r:scenes:*"))
        XCTAssertTrue(configuracion().scopes.contains("x:scenes:*"))
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = [
            "{\"items\":[{\"locationId\":\"casa-1\",\"name\":\"Casa\"}]}"
        ]
        transporte.respuestas["GET /v1/locations/casa-1/rooms"] = [
            "{\"items\":[]}"
        ]
        transporte.respuestas["GET /v1/scenes"] = [
            """
            {"items":[{"sceneId":"escena-1","sceneName":"Buenas noches",
                        "locationId":"casa-1"},
                       {"sceneId":"escena-2","locationId":"otra"}]}
            """
        ]
        transporte.respuestas["POST /v1/scenes/escena-1/execute"] = ["{}"]
        let provider = proveedor(transporte: transporte, sesion: sesion(expiraEn: 3600))
        let scenes = try await provider.listarEscenas()
        XCTAssertEqual(scenes.first?.name, "Buenas noches")
        XCTAssertEqual(scenes.first?.locationName, "Casa")
        // Sin nombre ni casa declarados no se inventa ninguno: el
        // identificador no se enseña como si fuera la casa.
        XCTAssertEqual(scenes.last?.name, "Escena sin nombre")
        XCTAssertNil(scenes.last?.locationName)
        try await provider.ejecutarEscena(id: "escena-1")
        XCTAssertEqual(transporte.peticiones.last, "POST /v1/scenes/escena-1/execute")
        // Un identificador vacío no sale a la red ni gasta cuota.
        let peticiones = transporte.peticiones.count
        do {
            try await provider.ejecutarEscena(id: "  ")
            XCTFail("debía lanzar accionNoDisponible")
        } catch SmartThingsError.accionNoDisponible {
            // Esperado.
        }
        XCTAssertEqual(transporte.peticiones.count, peticiones)
    }

    /// Histórico de energía y eventos de cámara desde
    /// `history/devices`: una capacidad `energyHistory` por magnitud
    /// declarada (la pantalla las pide por código), muestras con su
    /// fecha y unidad, eventos de movimiento/botón con su fecha, y
    /// lo de otro dispositivo o sin señal no entra. Sin cuenta real:
    /// transporte falso, no verificado contra Samsung.
    func testHistorialEnergiaYEventosCamara() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = [
            "{\"items\":[{\"locationId\":\"casa-1\",\"name\":\"Casa\"}]}"
        ]
        transporte.respuestas["GET /v1/locations/casa-1/rooms"] = [
            "{\"items\":[]}"
        ]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","label":"Enchufe",
               "locationId":"casa-1",
               "components":[{"id":"main",
                 "categories":[{"name":"Plug"}],
                 "capabilities":[{"id":"switch"},{"id":"powerMeter"},
                   {"id":"energyMeter"}]}]},
              {"deviceId":"camara-1","label":"Cámara",
               "locationId":"casa-1",
               "components":[{"id":"main",
                 "categories":[{"name":"Camera"}],
                 "capabilities":[{"id":"videoStream"},
                   {"id":"motionSensor"},{"id":"button"}]}]},
              {"deviceId":"sensor-1","label":"Puerta salón",
               "locationId":"casa-1",
               "components":[{"id":"main",
                 "categories":[{"name":"ContactSensor"}],
                 "capabilities":[{"id":"contactSensor"},
                   {"id":"temperatureMeasurement"},
                   {"id":"relativeHumidityMeasurement"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/enchufe-1/status"] = [
            """
            {"components":{"main":{
              "switch":{"switch":{"value":"on"}},
              "powerMeter":{"power":{"value":42,"unit":"W"}},
              "energyMeter":{"energy":{"value":1.5,"unit":"kWh"}}
            }}}
            """
        ]
        transporte.respuestas["GET /v1/devices/sensor-1/status"] = [
            """
            {"components":{"main":{
              "contactSensor":{"contact":{"value":"closed"}},
              "temperatureMeasurement":{
                "temperature":{"value":21,"unit":"C"}},
              "relativeHumidityMeasurement":{
                "humidity":{"value":45,"unit":"%"}}
            }}}
            """
        ]
        transporte.respuestas["GET /v1/devices/camara-1/status"] = [
            """
            {"components":{"main":{
              "motionSensor":{"motion":{"value":"inactive"}}
            }}}
            """
        ]
        // Epoch en milisegundos: una y dos horas antes de `fecha`.
        let hora = Int64(fecha.timeIntervalSince1970 * 1000)
        transporte.respuestas["GET /v1/history/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","component":"main",
               "capability":"powerMeter","attribute":"power",
               "value":10,"unit":"W","epoch":\(hora - 7_200_000),
               "hash":1},
              {"deviceId":"enchufe-1","component":"main",
               "capability":"powerMeter","attribute":"power",
               "value":20,"unit":"W","epoch":\(hora - 3_600_000),
               "hash":2},
              {"deviceId":"enchufe-1","component":"main",
               "capability":"energyMeter","attribute":"energy",
               "value":1.5,"unit":"kWh","epoch":\(hora - 3_600_000),
               "hash":3},
              {"deviceId":"otro-1","component":"main",
               "capability":"powerMeter","attribute":"power",
               "value":999,"unit":"W","epoch":\(hora - 3_600_000),
               "hash":4},
              {"deviceId":"camara-1","component":"main",
               "capability":"motionSensor","attribute":"motion",
               "value":"active","epoch":\(hora - 3_600_000),
               "hash":5},
              {"deviceId":"camara-1","component":"main",
               "capability":"motionSensor","attribute":"motion",
               "value":"inactive","epoch":\(hora - 1_800_000),
               "hash":6},
              {"deviceId":"camara-1","component":"main",
               "capability":"button","attribute":"button",
               "value":"pushed","epoch":\(hora - 900_000),
               "hash":7},
              {"deviceId":"sensor-1","component":"main",
               "capability":"temperatureMeasurement",
               "attribute":"temperature",
               "value":20,"unit":"C","epoch":\(hora - 7_200_000),
               "hash":8},
              {"deviceId":"sensor-1","component":"main",
               "capability":"contactSensor","attribute":"contact",
               "value":"open","epoch":\(hora - 3_600_000),
               "hash":9},
              {"deviceId":"sensor-1","component":"main",
               "capability":"contactSensor","attribute":"contact",
               "value":"closed","epoch":\(hora - 1_800_000),
               "hash":10},
              {"deviceId":"sensor-1","component":"main",
               "capability":"relativeHumidityMeasurement",
               "attribute":"humidity",
               "value":45,"unit":"%","epoch":\(hora - 3_600_000),
               "hash":11}
            ]}
            """
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        let enchufe = try XCTUnwrap(
            devices.first { $0.id == "enchufe-1" })
        // Una capacidad de histórico por magnitud: el perfil ofrece
        // potencia y consumo total en la pantalla de energía.
        XCTAssertEqual(enchufe.perfil.historialEnergia.count, 2)
        XCTAssertTrue(enchufe.perfil.historiales.isEmpty)
        let camara = try XCTUnwrap(
            devices.first { $0.id == "camara-1" })
        XCTAssertEqual(camara.perfil.mirilla?.hasEventHistory, true)

        let consulta = HistoryQuery(
            from: fecha.addingTimeInterval(-7 * 86_400), to: fecha,
            resolution: .hour)
        let potencia = try await provider.history(
            deviceID: "enchufe-1", code: "main:powerMeter:power",
            query: consulta)
        XCTAssertEqual(potencia?.unit, "W")
        XCTAssertEqual(potencia?.samples.map(\.value), [10, 20])
        XCTAssertEqual(
            potencia?.samples.last?.date,
            fecha.addingTimeInterval(-3600))
        let consumo = try await provider.history(
            deviceID: "enchufe-1", code: "main:energyMeter:energy",
            query: consulta)
        XCTAssertEqual(consumo?.samples.map(\.value), [1.5])
        // Magnitud no declarada: nil, sin serie inventada.
        let noDeclarada = try await provider.history(
            deviceID: "enchufe-1", code: "main:voltageMeasurement:voltage",
            query: consulta)
        XCTAssertNil(noDeclarada)

        // Termómetro y contacto: el mismo histórico da su serie
        // fechada; contacto 1 = abierta, 0 = cerrada.
        let sensor = try XCTUnwrap(
            devices.first { $0.id == "sensor-1" })
        XCTAssertEqual(sensor.perfil.subtipoSensor,
                       .termometroYContacto)
        XCTAssertEqual(sensor.perfil.historiales.count, 3)
        let temperatura = try await provider.history(
            deviceID: "sensor-1",
            code: "main:temperatureMeasurement:temperature",
            query: consulta)
        XCTAssertEqual(temperatura?.samples.map(\.value), [20])
        XCTAssertEqual(temperatura?.unit, "C")
        let contacto = try await provider.history(
            deviceID: "sensor-1", code: "main:contactSensor:contact",
            query: consulta)
        XCTAssertEqual(contacto?.samples.map(\.value), [1, 0])
        let humedad = try await provider.history(
            deviceID: "sensor-1",
            code: "main:relativeHumidityMeasurement:humidity",
            query: consulta)
        XCTAssertEqual(humedad?.samples.map(\.value), [45])

        let eventos = try await provider.doorEvents(
            deviceID: "camara-1", query: consulta)
        XCTAssertEqual(eventos.map(\.kind), ["button", "motion"])
        XCTAssertEqual(
            eventos.first?.date, fecha.addingTimeInterval(-900))
    }

    /// Informe `powerConsumptionReport` sin medidores: potencia y
    /// consumo acumulado tienen serie histórica propia, cada una
    /// con su código y unidad (el acumulado en kWh desde los Wh
    /// del objeto); `deltaEnergy` no es consumo total y su código
    /// no devuelve serie. Sin cuenta real: transporte falso, no
    /// verificado contra Samsung.
    func testHistorialConsumoTotalInforme() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = [
            "{\"items\":[{\"locationId\":\"casa-1\",\"name\":\"Casa\"}]}"
        ]
        transporte.respuestas["GET /v1/locations/casa-1/rooms"] = [
            "{\"items\":[]}"
        ]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","label":"Enchufe",
               "locationId":"casa-1",
               "components":[{"id":"main",
                 "categories":[{"name":"Plug"}],
                 "capabilities":[{"id":"switch"},
                   {"id":"powerConsumptionReport"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/enchufe-1/status"] = [
            """
            {"components":{"main":{
              "switch":{"switch":{"value":"on"}},
              "powerConsumptionReport":{"powerConsumption":{"value":
                {"power":80,"energy":2000,"deltaEnergy":50}}}
            }}}
            """
        ]
        let hora = Int64(fecha.timeIntervalSince1970 * 1000)
        transporte.respuestas["GET /v1/history/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","component":"main",
               "capability":"powerConsumptionReport",
               "attribute":"powerConsumption",
               "value":{"power":60,"energy":1500,"deltaEnergy":40},
               "epoch":\(hora - 3_600_000),"hash":1},
              {"deviceId":"enchufe-1","component":"main",
               "capability":"powerConsumptionReport",
               "attribute":"powerConsumption",
               "value":{"power":80,"deltaEnergy":50},
               "epoch":\(hora - 1_800_000),"hash":2},
              {"deviceId":"enchufe-1","component":"main",
               "capability":"powerConsumptionReport",
               "attribute":"powerConsumption",
               "value":{"power":70,"energy":2000,"deltaEnergy":50},
               "epoch":\(hora),"hash":3}
            ]}
            """
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        let enchufe = try XCTUnwrap(
            devices.first { $0.id == "enchufe-1" })
        // Las dos magnitudes en el perfil, sin pisarse.
        XCTAssertEqual(enchufe.perfil.historialEnergia.count, 2)
        XCTAssertEqual(enchufe.perfil.historialEnergia.first?.magnitud,
                       .power)
        XCTAssertEqual(enchufe.perfil.historialEnergia.last?.magnitud,
                       .totalConsumption)
        XCTAssertEqual(enchufe.perfil.historialEnergia.last?.unidad,
                       "kWh")

        let consulta = HistoryQuery(
            from: fecha.addingTimeInterval(-86_400), to: fecha,
            resolution: .hour)
        let potencia = try await provider.history(
            deviceID: "enchufe-1",
            code: "main:powerConsumptionReport:powerConsumption",
            query: consulta)
        XCTAssertEqual(potencia?.unit, "W")
        XCTAssertEqual(potencia?.samples.map(\.value), [60, 80, 70])
        // Acumulado: Wh del objeto a kWh; el informe sin `energy`
        // no aporta muestra y `deltaEnergy` no se cuela como total.
        let consumo = try await provider.history(
            deviceID: "enchufe-1",
            code: "main:powerConsumptionReport:energy",
            query: consulta)
        XCTAssertEqual(consumo?.code,
                       "main:powerConsumptionReport:energy")
        XCTAssertEqual(consumo?.unit, "kWh")
        XCTAssertEqual(consumo?.samples.map(\.value), [1.5, 2])
        let delta = try await provider.history(
            deviceID: "enchufe-1",
            code: "main:powerConsumptionReport:deltaEnergy",
            query: consulta)
        XCTAssertNil(delta)
    }

    /// Histórico de tensión y corriente del enchufe: el actual ya
    /// se enseñaba, pero `history()` no las declaraba y su código
    /// devolvía `nil`, y el perfil no las ofrecía por periodo.
    /// Ahora cada una tiene su serie con su unidad (V/A, también
    /// sin unidad en el evento: nunca la de otra magnitud).
    /// Sin cuenta real: transporte falso, no verificado contra
    /// Samsung.
    func testHistorialTensionYCorriente() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = [
            "{\"items\":[{\"locationId\":\"casa-1\",\"name\":\"Casa\"}]}"
        ]
        transporte.respuestas["GET /v1/locations/casa-1/rooms"] = [
            "{\"items\":[]}"
        ]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","label":"Enchufe",
               "locationId":"casa-1",
               "components":[{"id":"main",
                 "categories":[{"name":"Plug"}],
                 "capabilities":[{"id":"switch"},
                   {"id":"powerMeter"},
                   {"id":"voltageMeasurement"},
                   {"id":"currentMeasurement"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/enchufe-1/status"] = [
            """
            {"components":{"main":{
              "switch":{"switch":{"value":"on"}},
              "powerMeter":{"power":{"value":80,"unit":"W"}},
              "voltageMeasurement":{"voltage":{"value":230,"unit":"V"}},
              "currentMeasurement":{"current":{"value":0.4,"unit":"A"}}
            }}}
            """
        ]
        let hora = Int64(fecha.timeIntervalSince1970 * 1000)
        transporte.respuestas["GET /v1/history/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","component":"main",
               "capability":"voltageMeasurement",
               "attribute":"voltage",
               "value":228,"epoch":\(hora - 3_600_000),"hash":1},
              {"deviceId":"enchufe-1","component":"main",
               "capability":"voltageMeasurement",
               "attribute":"voltage",
               "value":231,"unit":"V","epoch":\(hora),"hash":2},
              {"deviceId":"enchufe-1","component":"main",
               "capability":"currentMeasurement",
               "attribute":"current",
               "value":0.3,"epoch":\(hora - 3_600_000),"hash":3},
              {"deviceId":"enchufe-1","component":"main",
               "capability":"currentMeasurement",
               "attribute":"current",
               "value":0.4,"unit":"A","epoch":\(hora),"hash":4}
            ]}
            """
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        let enchufe = try XCTUnwrap(
            devices.first { $0.id == "enchufe-1" })
        // Potencia, tensión y corriente ofrecidas por periodo,
        // cada una con su magnitud y unidad.
        XCTAssertEqual(
            enchufe.perfil.historialEnergia.map(\.magnitud),
            [.power, .voltage, .current])
        XCTAssertEqual(
            enchufe.perfil.historialEnergia.map(\.unidad),
            ["W", "V", "A"])

        let consulta = HistoryQuery(
            from: fecha.addingTimeInterval(-86_400), to: fecha,
            resolution: .hour)
        let tension = try await provider.history(
            deviceID: "enchufe-1",
            code: "main:voltageMeasurement:voltage",
            query: consulta)
        XCTAssertEqual(tension?.unit, "V")
        XCTAssertEqual(tension?.samples.map(\.value), [228, 231])
        let corriente = try await provider.history(
            deviceID: "enchufe-1",
            code: "main:currentMeasurement:current",
            query: consulta)
        XCTAssertEqual(corriente?.unit, "A")
        XCTAssertEqual(corriente?.samples.map(\.value), [0.3, 0.4])
    }

    /// Sensores de seguridad y movimiento de cámara: solo el
    /// atributo principal de cada capacidad, afirmativo/negativo
    /// oficiales como sí/no y cualquier otro texto («tested», un
    /// valor nuevo) como sin dato, nunca como «no». Sin cuenta
    /// real: transporte falso, no verificado contra Samsung.
    func testSensoresSeguridadSoloAtributoPrincipal() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = [
            "{\"items\":[]}"
        ]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"camara-1","label":"Cámara",
               "components":[{"id":"main",
                 "categories":[{"name":"Camera"}],
                 "capabilities":[{"id":"videoStream"},
                   {"id":"motionSensor"}]}]},
              {"deviceId":"sensor-1","label":"Sensor",
               "components":[{"id":"main",
                 "capabilities":[{"id":"contactSensor"},
                   {"id":"waterSensor"},{"id":"smokeDetector"},
                   {"id":"carbonMonoxideDetector"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/camara-1/status"] = [
            """
            {"components":{"main":{
              "motionSensor":{"motion":{"value":"active"},
                "secundario":{"value":"inactive"}}
            }}}
            """
        ]
        transporte.respuestas["GET /v1/devices/sensor-1/status"] = [
            """
            {"components":{"main":{
              "contactSensor":{"contact":{"value":"closed"}},
              "waterSensor":{"water":{"value":"wet"}},
              "smokeDetector":{"smoke":{"value":"tested"}},
              "carbonMonoxideDetector":
                {"carbonMonoxide":{"value":"clear"}}
            }}}
            """
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        let camara = try XCTUnwrap(
            devices.first { $0.id == "camara-1" })
        XCTAssertTrue(camara.capabilities.contains(
            .genericBool(
                code: "main:motionSensor:motion",
                value: true, writable: false)))
        // El atributo secundario no entra como dato fingido.
        XCTAssertFalse(camara.capabilities.contains {
            if case .genericBool(let codigo, _, _) = $0 {
                return codigo.contains("secundario")
            }
            return false
        })
        let sensor = try XCTUnwrap(
            devices.first { $0.id == "sensor-1" })
        XCTAssertTrue(sensor.capabilities.contains(
            .genericBool(
                code: "main:contactSensor:contact",
                value: false, writable: false)))
        XCTAssertTrue(sensor.capabilities.contains(
            .genericBool(
                code: "main:waterSensor:water",
                value: true, writable: false)))
        // «tested» no es «sin humo»: sin dato.
        XCTAssertTrue(sensor.capabilities.contains(
            .genericBool(
                code: "main:smokeDetector:smoke",
                value: nil, writable: false)))
        XCTAssertTrue(sensor.capabilities.contains(
            .genericBool(
                code: "main:carbonMonoxideDetector:carbonMonoxide",
                value: false, writable: false)))
    }

    /// TV Samsung como tipo completo: volumen, silencio, fuente,
    /// reproducción, canal y pista llegan en capacidades separadas
    /// y salen como un solo reproductor tipado en familia
    /// televisión; la escritura usa los comandos constatados de
    /// cada capacidad y la fuente solo entre las declaradas.
    func testTelevisionTipoCompleto() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"tv-1","label":"TV salón",
               "components":[{"id":"main",
                 "categories":[{"name":"Television"}],
                 "capabilities":[{"id":"switch"},{"id":"audioVolume"},
                   {"id":"audioMute"},{"id":"mediaInputSource"},
                   {"id":"mediaPlayback"},{"id":"mediaTrackControl"},
                   {"id":"tvChannel"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/tv-1/status"] = [
            """
            {"components":{"main":{
              "switch":{"switch":{"value":"on"}},
              "audioVolume":{"volume":{"value":18,"unit":"%"}},
              "audioMute":{"mute":{"value":"muted"}},
              "mediaInputSource":{
                "inputSource":{"value":"HDMI1"},
                "supportedInputSources":{"value":["HDMI1","digitalTv"]}},
              "mediaPlayback":{"playbackStatus":{"value":"paused"}},
              "tvChannel":{"tvChannel":{"value":"7"}}
            }}}
            """,
            // Relectura tras cambiar la fuente: ya refleja digitalTv.
            """
            {"components":{"main":{
              "switch":{"switch":{"value":"on"}},
              "mediaInputSource":{"inputSource":{"value":"digitalTv"}}
            }}}
            """
        ]
        transporte.respuestas["POST /v1/devices/tv-1/commands"] = [
            "{\"results\":[{\"status\":\"ACCEPTED\"}]}"
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        let tv = try XCTUnwrap(devices.first { $0.id == "tv-1" })
        XCTAssertEqual(tv.familia, .television)
        let reproductor = try XCTUnwrap(tv.perfil.reproductor)
        XCTAssertEqual(reproductor.volumen, 18)
        XCTAssertEqual(reproductor.silencio, true)
        XCTAssertEqual(reproductor.fuente, "HDMI1")
        XCTAssertEqual(reproductor.fuentes, ["HDMI1", "digitalTv"])
        XCTAssertEqual(reproductor.canal, "7")
        XCTAssertEqual(reproductor.textoReproduccion, "en pausa")
        XCTAssertNotNil(reproductor.codigoPista)
        XCTAssertTrue(tv.perfil.genericos.isEmpty)
        XCTAssertEqual(tv.perfil.resumenListado,
                       ["HDMI1", "canal 7", "en pausa", "silencio"])
        // Sin definiciones pedidas: todo el tipo está mapeado a mano.
        XCTAssertFalse(transporte.peticiones.contains {
            $0.contains("/capabilities/")
        })

        // Cambiar fuente: comando constatado y confirmación por
        // relectura, sin quedar pendiente.
        try await provider.perform(
            .genericEnum(
                code: "main:mediaInputSource:inputSource",
                value: "digitalTv"),
            on: "tv-1")
        let cuerpo = try XCTUnwrap(transporte.cuerpos.last {
            $0.contains("setInputSource")
        })
        XCTAssertTrue(cuerpo.contains("digitalTv"))
        let pendiente = await provider.accionPendiente(deviceID: "tv-1")
        XCTAssertFalse(pendiente)

        // Reproducción y canal: valores de estado a su comando.
        try await provider.perform(
            .genericEnum(code: "main:mediaPlayback:playbackStatus",
                         value: "playing"),
            on: "tv-1")
        XCTAssertTrue(transporte.cuerpos.contains {
            $0.contains("\"play\"")
        })
        try await provider.perform(
            .genericEnum(code: "main:tvChannel:tvChannel", value: "up"),
            on: "tv-1")
        XCTAssertTrue(transporte.cuerpos.contains {
            $0.contains("channelUp")
        })
        // Valor de reproducción no constatado: se rechaza sin enviar.
        do {
            try await provider.perform(
                .genericEnum(code: "main:mediaPlayback:playbackStatus",
                             value: "inventado"),
                on: "tv-1")
            XCTFail("debió rechazar el valor inventado")
        } catch {
            // Esperado: sin comando inventado.
        }
    }

    /// Enchufe SmartThings: un valor de `switch` que no es
    /// «on»/«off» es sin dato, nunca un apagado fingido.
    func testEnchufeSwitchDesconocidoSinDato() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","label":"Enchufe",
               "components":[{"id":"main",
                 "capabilities":[{"id":"switch"}]}]},
              {"deviceId":"enchufe-2","label":"Enchufe 2",
               "components":[{"id":"main",
                 "capabilities":[{"id":"switch"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/enchufe-1/status"] = [
            """
            {"components":{"main":{
              "switch":{"switch":{"value":"desconocido"}}}}}
            """
        ]
        transporte.respuestas["GET /v1/devices/enchufe-2/status"] = [
            """
            {"components":{"main":{
              "switch":{"switch":{"value":"off"}}}}}
            """
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        let sinDato = try XCTUnwrap(
            devices.first { $0.id == "enchufe-1" })
        XCTAssertTrue(sinDato.capabilities.contains {
            if case .power(_, _, let encendido) = $0 {
                return encendido == nil
            }
            return false
        })
        let apagado = try XCTUnwrap(
            devices.first { $0.id == "enchufe-2" })
        XCTAssertTrue(apagado.capabilities.contains {
            if case .power(_, _, let encendido) = $0 {
                return encendido == false
            }
            return false
        })
    }

    func testCerraduraYPresenciaTextoDesconocidoSinDato() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"cerradura-1","label":"Cerradura",
               "components":[{"id":"main",
                 "capabilities":[{"id":"lock"},
                                 {"id":"presenceSensor"}]}]},
              {"deviceId":"cerradura-2","label":"Cerradura 2",
               "components":[{"id":"main",
                 "capabilities":[{"id":"lock"},
                                 {"id":"presenceSensor"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/cerradura-1/status"] = [
            """
            {"components":{"main":{
              "lock":{"lock":{"value":"unknown"}},
              "presenceSensor":{"presence":{"value":"desconocido"}}}}}
            """
        ]
        transporte.respuestas["GET /v1/devices/cerradura-2/status"] = [
            """
            {"components":{"main":{
              "lock":{"lock":{"value":"unlocked"}},
              "presenceSensor":{"presence":{"value":"not present"}}}}}
            """
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        let sinDato = try XCTUnwrap(
            devices.first { $0.id == "cerradura-1" })
        XCTAssertTrue(sinDato.capabilities.contains {
            if case .lock(_, let cerrada, _) = $0 {
                return cerrada == nil
            }
            return false
        })
        XCTAssertTrue(sinDato.capabilities.contains {
            if case .presence(let estado) = $0 {
                return estado.occupied == nil
            }
            return false
        })
        let conocida = try XCTUnwrap(
            devices.first { $0.id == "cerradura-2" })
        XCTAssertTrue(conocida.capabilities.contains {
            if case .lock(_, let cerrada, _) = $0 {
                return cerrada == false
            }
            return false
        })
        XCTAssertTrue(conocida.capabilities.contains {
            if case .presence(let estado) = $0 {
                return estado.occupied == false
            }
            return false
        })
    }

    /// Refresco con estado ilegible: lanza en vez de enseñar el
    /// estado anterior como actual; salud desconocida es «sin
    /// dato» (`isOnline` nil), no «sin conexión», y OFFLINE sí.
    func testRefrescoIlegibleYSaludDesconocida() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"enchufe-1","label":"Enchufe",
               "health":{"state":"UNKNOWN"},
               "components":[{"id":"main",
                 "capabilities":[{"id":"switch"}]}]},
              {"deviceId":"enchufe-2","label":"Enchufe 2",
               "health":{"state":"OFFLINE"},
               "components":[{"id":"main",
                 "capabilities":[{"id":"switch"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/enchufe-1/status"] = [
            "{\"components\":{\"main\":{\"switch\":{\"switch\":{\"value\":\"on\"}}}}}",
            "{}"
        ]
        transporte.respuestas["GET /v1/devices/enchufe-2/status"] = [
            "{\"components\":{\"main\":{\"switch\":{\"switch\":{\"value\":\"off\"}}}}}"
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        XCTAssertNil(devices.first { $0.id == "enchufe-1" }?.isOnline)
        XCTAssertEqual(
            devices.first { $0.id == "enchufe-2" }?.isOnline, false)
        do {
            _ = try await provider.refresh(deviceIDs: ["enchufe-1"])
            XCTFail("debía lanzar respuestaInvalida")
        } catch SmartThingsError.respuestaInvalida {
        }
    }

    /// Un listado ilegible no es una cuenta vacía: no borra los
    /// dispositivos conocidos, un `deviceId` vacío no crea un
    /// fantasma y un repetido entre páginas entra una sola vez.
    func testListadoIlegibleNoBorraConocidosNiCreaFantasma() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        let enchufe = """
            {"deviceId":"enchufe-1","label":"Enchufe",
             "components":[{"id":"main",
               "capabilities":[{"id":"switch"}]}]}
            """
        transporte.respuestas["GET /v1/devices"] = [
            "{\"items\":[\(enchufe)]}",
            // Página sin `items` legible.
            "{\"items\":\"ilegible\"}",
            // Solo una entrada con el identificador vacío.
            "{\"items\":[{\"deviceId\":\"\",\"label\":\"Fantasma\"}]}",
            // Repetido y fantasma mezclados con el bueno.
            "{\"items\":[\(enchufe),\(enchufe),"
                + "{\"deviceId\":\"  \",\"label\":\"Fantasma\"}]}",
            // Cuenta vacía legible: esto sí limpia.
            "{\"items\":[]}"
        ]
        transporte.respuestas["GET /v1/devices/enchufe-1/status"] = [
            "{\"components\":{\"main\":{\"switch\":"
                + "{\"switch\":{\"value\":\"on\"}}}}}"
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let conocidos = try await provider.discoverDevices()
        XCTAssertEqual(conocidos.map(\.id), ["enchufe-1"])

        for _ in 0..<2 {
            do {
                _ = try await provider.discoverDevices()
                XCTFail("debía lanzar respuestaInvalida")
            } catch SmartThingsError.respuestaInvalida {
            }
            // Los conocidos siguen ahí tras el listado ilegible.
            let conservados = try await provider.refresh(deviceIDs: [])
            XCTAssertEqual(conservados.map(\.id), ["enchufe-1"])
        }

        let sinDuplicados = try await provider.discoverDevices()
        XCTAssertEqual(sinDuplicados.map(\.id), ["enchufe-1"])

        let vacio = try await provider.discoverDevices()
        XCTAssertTrue(vacio.isEmpty)
    }

    /// Componente con id vacío o repetido en una regleta: no es otra
    /// salida. Antes contaban como canales y tocar el canal 2
    /// escribía en la salida 1; el repetido fusiona sus capacidades.
    func testComponenteVacioODuplicadoNoDesplazaCanales() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"regleta-1","label":"Regleta",
               "components":[
                 {"id":"main","capabilities":[{"id":"switch"}]},
                 {"id":"","capabilities":[{"id":"switch"}]},
                 {"id":"main","capabilities":[
                   {"id":"switch"},{"id":"powerMeter"}]},
                 {"id":"outlet2","capabilities":[{"id":"switch"}]}
               ]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/regleta-1/status"] = [
            """
            {"components":{
              "main":{"switch":{"switch":{"value":"on"}},
                      "powerMeter":{"power":{"value":12,"unit":"W"}}},
              "outlet2":{"switch":{"switch":{"value":"off"}}}
            }}
            """
        ]
        transporte.respuestas["POST /v1/devices/regleta-1/commands"] = [
            "{\"results\":[{\"status\":\"COMPLETED\"}]}"
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        let devices = try await provider.discoverDevices()
        let regleta = try XCTUnwrap(devices.first { $0.id == "regleta-1" })
        let canales = regleta.capabilities.compactMap { capacidad -> Int? in
            if case .power(_, let canal, _) = capacidad { return canal }
            return nil
        }
        XCTAssertEqual(canales, [1, 2])
        // La capacidad del componente repetido no se pierde.
        XCTAssertTrue(regleta.capabilities.contains {
            if case .energy = $0 { return true }
            return false
        })
        // El canal 2 escribe en su componente, no en la salida 1.
        try await provider.perform(
            .setPower(channel: 2, isOn: true), on: "regleta-1")
        XCTAssertTrue(transporte.cuerpos.contains {
            $0.contains("\"component\":\"outlet2\"")
                || $0.contains("\"component\": \"outlet2\"")
        })
        // Y no hay un canal 3 fantasma que tocar.
        do {
            try await provider.perform(
                .setPower(channel: 3, isOn: true), on: "regleta-1")
            XCTFail("debía lanzar accionNoDisponible sin canal 3")
        } catch SmartThingsError.accionNoDisponible {
        }
    }

    /// Cámara sin confirmación: `startStream`/`take` con respuesta
    /// sin `results`, vacía o desconocida no son éxito, aunque el
    /// estado traiga una URL o una foto anteriores que enseñar.
    func testCamaraSinConfirmacionNoEsExito() async throws {
        let transporte = SmartThingsTransporteFalso()
        transporte.respuestas["GET /v1/locations"] = ["{\"items\":[]}"]
        transporte.respuestas["GET /v1/devices"] = [
            """
            {"items":[
              {"deviceId":"camara-1","label":"Cámara",
               "components":[{"id":"main","capabilities":[
                 {"id":"videoStream"},{"id":"imageCapture"}]}]}
            ]}
            """
        ]
        transporte.respuestas["GET /v1/devices/camara-1/status"] = [
            // Descubrimiento: sin directo, con foto anterior.
            """
            {"components":{"main":{
              "videoStream":{"stream":{"value":null}},
              "imageCapture":{"image":{"value":
                "https://ejemplo.invalid/anterior.jpg"}}
            }}}
            """,
            // Tras `startStream` confirmado: directo declarado.
            """
            {"components":{"main":{
              "videoStream":{"stream":{"value":
                {"OutHomeURL":"https://ejemplo.invalid/directo.m3u8"}}},
              "imageCapture":{"image":{"value":null}}
            }}}
            """,
            // Tras `take` confirmado: sin imagen que descargar.
            """
            {"components":{"main":{
              "videoStream":{"stream":{"value":null}},
              "imageCapture":{"image":{"value":null}}
            }}}
            """
        ]
        transporte.respuestas["POST /v1/devices/camara-1/commands"] = [
            "{}",
            "{\"results\":[]}",
            "{\"results\":[{\"status\":\"COMPLETED\"}]}",
            "{\"results\":[{\"status\":\"DESCONOCIDO\"}]}",
            "{\"results\":[{\"status\":\"COMPLETED\"}]}"
        ]
        let provider = proveedor(
            transporte: transporte, sesion: sesion(expiraEn: 3600))
        _ = try await provider.discoverDevices()
        for _ in 0..<2 {
            do {
                _ = try await provider.videoURL(for: "camara-1")
                XCTFail("debía lanzar sin confirmación de startStream")
            } catch SmartThingsError.accionNoDisponible {
            }
        }
        let directo = try await provider.videoURL(for: "camara-1")
        XCTAssertEqual(
            directo?.absoluteString,
            "https://ejemplo.invalid/directo.m3u8")
        do {
            _ = try await provider.snapshotImage(deviceID: "camara-1")
            XCTFail("debía lanzar sin confirmación de take")
        } catch SmartThingsError.accionNoDisponible(let detalle) {
            XCTAssertEqual(detalle, "sin confirmación de Samsung")
        }
        // Confirmado el `take`, el fallo ya es otro: no hay imagen.
        do {
            _ = try await provider.snapshotImage(deviceID: "camara-1")
            XCTFail("debía lanzar sin instantánea descargable")
        } catch SmartThingsError.accionNoDisponible(let detalle) {
            XCTAssertEqual(
                detalle,
                "la cuenta no devolvió una instantánea descargable")
        }
    }
}

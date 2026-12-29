import XCTest
@testable import HouseProviders

// Pruebas del cliente Ariston NET con transporte falso y fixtures
// anonimizados: sin red, sin cuentas y sin credenciales reales.

final class AristonNetTests: XCTestCase {

    // MARK: - Dobles de prueba

    struct Peticion {
        var metodo: String
        var ruta: String
        var cabeceras: [String: String]
        var cuerpo: String
    }

    final class TransporteFalso: AristonHTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private(set) var peticiones: [Peticion] = []
        var manejador: (String, String) -> AristonHTTPResponse

        init(manejador: @escaping (String, String) -> AristonHTTPResponse) {
            self.manejador = manejador
        }

        func send(
            method: String, url: URL, headers: [String: String], body: Data?
        ) async throws -> AristonHTTPResponse {
            let ruta = url.path + (url.query.map { "?\($0)" } ?? "")
            lock.lock()
            peticiones.append(Peticion(
                metodo: method, ruta: ruta, cabeceras: headers,
                cuerpo: body.map { String(decoding: $0, as: UTF8.self) } ?? ""
            ))
            lock.unlock()
            return manejador(method, ruta)
        }
    }

    final class RelojFalso: AristonClock, @unchecked Sendable {
        private let lock = NSLock()
        private var fecha = Date(timeIntervalSince1970: 1_800_000_000)

        func now() -> Date {
            lock.lock(); defer { lock.unlock() }
            return fecha
        }

        func sleep(seconds: TimeInterval) async {
            avanzar(seconds)
        }

        func avanzar(_ segundos: TimeInterval) {
            lock.lock(); fecha = fecha.addingTimeInterval(segundos); lock.unlock()
        }
    }

    private func respuesta(_ codigo: Int, _ json: String) -> AristonHTTPResponse {
        AristonHTTPResponse(statusCode: codigo, body: Data(json.utf8))
    }

    private func hacerProveedor(
        _ transporte: TransporteFalso, reloj: RelojFalso = RelojFalso()
    ) -> AristonNetProvider {
        AristonNetProvider(
            username: "persona@ejemplo.es",
            password: "contraseña-de-prueba",
            transport: transporte,
            clock: reloj,
            minRequestInterval: 0,
            minRefreshInterval: 0
        )
    }

    private func termostato(
        de dispositivo: ProviderDevice
    ) -> (actual: Double?, consigna: Double?, rango: ClosedRange<Double>?, modo: String?)? {
        for capacidad in dispositivo.capabilities {
            if case .thermostat(let actual, let consigna, let rango, let modo, _) = capacidad {
                return (actual, consigna, rango, modo)
            }
        }
        return nil
    }

    // MARK: - GALEVO con zonas

    func testLoginYListadoGalevoConZonas() async throws {
        let transporte = TransporteFalso { [self] _, ruta in
            switch true {
            case ruta.hasSuffix("accounts/login"):
                return respuesta(200, #"{"token":"token-de-prueba"}"#)
            case ruta.hasSuffix("remote/plants"):
                return respuesta(200, #"[{"gw":"gw1","name":"Caldera","sys":3}]"#)
            case ruta.hasSuffix("velis/plants"):
                return respuesta(200, "[]")
            case ruta.hasSuffix("remote/plants/gw1/features"):
                return respuesta(200, #"{"hasBoiler":true,"zones":[{"num":1,"name":"Salón"}]}"#)
            case ruta.contains("remote/dataItems/gw1/get"):
                return respuesta(200, """
                {"items":[
                  {"id":"PlantMode","zone":0,"value":1,"options":[0,1,5]},
                  {"id":"DhwTemp","zone":0,"value":50,"min":40,"max":65},
                  {"id":"DhwStorageTemperature","zone":0,"value":48},
                  {"id":"ZoneMeasuredTemp","zone":1,"value":20.5},
                  {"id":"ZoneComfortTemp","zone":1,"value":21,"min":5,"max":30},
                  {"id":"ZoneMode","zone":1,"value":2,"options":[0,2,3]},
                  {"id":"ZoneHeatRequest","zone":1,"value":1}
                ]}
                """)
            default:
                return respuesta(404, "")
            }
        }
        let proveedor = hacerProveedor(transporte)
        let dispositivos = try await proveedor.discoverDevices()

        XCTAssertEqual(dispositivos.count, 2)
        let planta = try XCTUnwrap(dispositivos.first { $0.id == "gw1" })
        XCTAssertEqual(planta.category, "GALEVO")
        XCTAssertTrue(planta.capabilities.contains {
            if case .genericEnum(let code, let value, _, let writable) = $0 {
                return code == "PlantMode" && value == "invierno" && writable
            }
            return false
        })
        // La consigna de agua caliente sale como termostato de la planta.
        let termostatoPlanta = try XCTUnwrap(termostato(de: planta))
        XCTAssertEqual(termostatoPlanta.actual, 48)
        XCTAssertEqual(termostatoPlanta.consigna, 50)
        XCTAssertEqual(termostatoPlanta.rango, 40...65)

        let zona = try XCTUnwrap(dispositivos.first { $0.id == "gw1#zona-1" })
        XCTAssertEqual(zona.parentID, "gw1")
        XCTAssertEqual(zona.name, "Salón")
        let termostatoZona = try XCTUnwrap(termostato(de: zona))
        XCTAssertEqual(termostatoZona.actual, 20.5)
        XCTAssertEqual(termostatoZona.consigna, 21)
        XCTAssertEqual(termostatoZona.modo, "manual")

        // El token viaja en la cabecera propia de Ariston, no en la URL.
        let listado = try XCTUnwrap(
            transporte.peticiones.first { $0.ruta.hasSuffix("remote/plants") }
        )
        XCTAssertEqual(listado.cabeceras["ar.authToken"], "token-de-prueba")

        // Acciones: consigna de zona con valor anterior y modo de planta.
        try await proveedor.perform(.setThermostatTarget(22), on: "gw1#zona-1")
        let escritura = try XCTUnwrap(
            transporte.peticiones.last { $0.ruta.contains("dataItems/gw1/set") }
        )
        XCTAssertTrue(escritura.cuerpo.contains("ZoneComfortTemp"))
        XCTAssertTrue(escritura.cuerpo.contains("\"prevValue\":21"))

        try await proveedor.perform(.setThermostatMode("verano"), on: "gw1")
        let modo = try XCTUnwrap(
            transporte.peticiones.last { $0.ruta.contains("dataItems/gw1/set") }
        )
        XCTAssertTrue(modo.cuerpo.contains("PlantMode"))
        XCTAssertTrue(modo.cuerpo.contains("\"value\":0"))
    }

    // MARK: - VELIS

    func testTermoVelis() async throws {
        let transporte = TransporteFalso { [self] _, ruta in
            switch true {
            case ruta.hasSuffix("accounts/login"):
                return respuesta(200, #"{"token":"t"}"#)
            case ruta.hasSuffix("remote/plants"):
                return respuesta(200, "[]")
            case ruta.hasSuffix("velis/plants"):
                return respuesta(200, #"[{"gw":"gw2","name":"Termo","sys":4,"wheType":6}]"#)
            case ruta.hasSuffix("velis/medPlantData/gw2"):
                return respuesta(200, #"{"on":true,"mode":1,"temp":52,"reqTemp":55,"eco":false,"avShw":3}"#)
            case ruta.hasSuffix("velis/medPlantData/gw2/switch"),
                 ruta.hasSuffix("velis/medPlantData/gw2/mode"),
                 ruta.hasSuffix("velis/medPlantData/gw2/temperature"):
                return respuesta(200, "")
            default:
                return respuesta(404, "")
            }
        }
        let proveedor = hacerProveedor(transporte)
        let dispositivos = try await proveedor.discoverDevices()

        XCTAssertEqual(dispositivos.count, 1)
        let termo = try XCTUnwrap(dispositivos.first)
        XCTAssertEqual(termo.category, "VELIS")
        XCTAssertTrue(termo.capabilities.contains {
            if case .power(_, _, let isOn) = $0 { return isOn == true }
            return false
        })
        let termostatoTermo = try XCTUnwrap(termostato(de: termo))
        XCTAssertEqual(termostatoTermo.actual, 52)
        XCTAssertEqual(termostatoTermo.consigna, 55)
        XCTAssertEqual(termostatoTermo.modo, "manual")

        try await proveedor.perform(.setPower(channel: nil, isOn: false), on: "gw2")
        XCTAssertEqual(
            transporte.peticiones.last?.ruta, "/api/v2/velis/medPlantData/gw2/switch"
        )
        XCTAssertEqual(transporte.peticiones.last?.cuerpo, "false")

        try await proveedor.perform(.setThermostatMode("programa"), on: "gw2")
        XCTAssertTrue(transporte.peticiones.last?.cuerpo.contains("\"new\":5") ?? false)

        try await proveedor.perform(.setThermostatTarget(60), on: "gw2")
        XCTAssertTrue(
            transporte.peticiones.last?.ruta.hasSuffix("temperature") ?? false
        )
        XCTAssertTrue(transporte.peticiones.last?.cuerpo.contains("\"new\":60") ?? false)
    }

    // MARK: - BSB

    func testPlantaBsbConZonas() async throws {
        let transporte = TransporteFalso { [self] _, ruta in
            switch true {
            case ruta.hasSuffix("accounts/login"):
                return respuesta(200, #"{"token":"t"}"#)
            case ruta.hasSuffix("remote/plants"):
                return respuesta(200, #"[{"gw":"gw3","name":"Bomba","sys":5}]"#)
            case ruta.hasSuffix("velis/plants"):
                return respuesta(200, "[]")
            case ruta.hasSuffix("remote/bsbPlantData/gw3"):
                return respuesta(200, """
                {"dhwTemp":47,"dhwComfTemp":{"value":50,"min":40,"max":65},
                 "dhwMode":{"value":1},"outTemp":8,
                 "zones":{"1":{"roomTemp":19,
                               "chComfTemp":{"value":20,"min":10,"max":30},
                               "mode":{"value":3}}}}
                """)
            default:
                return respuesta(404, "")
            }
        }
        let dispositivos = try await hacerProveedor(transporte).discoverDevices()
        XCTAssertEqual(dispositivos.count, 2)
        let zona = try XCTUnwrap(dispositivos.first { $0.id == "gw3#zona-1" })
        XCTAssertEqual(zona.parentID, "gw3")
        let termostatoZona = try XCTUnwrap(termostato(de: zona))
        XCTAssertEqual(termostatoZona.actual, 19)
        XCTAssertEqual(termostatoZona.consigna, 20)
        XCTAssertEqual(termostatoZona.modo, "manual")
    }

    // MARK: - 405 con re-login

    func testTokenCaducado405VuelveAIniciarSesion() async throws {
        var logins = 0
        var listados = 0
        let transporte = TransporteFalso { [self] _, ruta in
            switch true {
            case ruta.hasSuffix("accounts/login"):
                logins += 1
                return respuesta(200, "{\"token\":\"token-\(logins)\"}")
            case ruta.hasSuffix("remote/plants"):
                listados += 1
                return listados == 1
                    ? respuesta(405, "")
                    : respuesta(200, "[]")
            case ruta.hasSuffix("velis/plants"):
                return respuesta(200, "[]")
            default:
                return respuesta(404, "")
            }
        }
        let dispositivos = try await hacerProveedor(transporte).discoverDevices()
        XCTAssertEqual(dispositivos.count, 0)
        XCTAssertEqual(logins, 2)
        let ultimoListado = try XCTUnwrap(
            transporte.peticiones.last { $0.ruta.hasSuffix("remote/plants") }
        )
        XCTAssertEqual(ultimoListado.cabeceras["ar.authToken"], "token-2")
    }

    // MARK: - 429 con espera

    func testBloqueo429SeRespetaSinReintentarAntes() async throws {
        let reloj = RelojFalso()
        var bloqueado = true
        let transporte = TransporteFalso { [self] _, ruta in
            switch true {
            case ruta.hasSuffix("accounts/login"):
                return respuesta(200, #"{"token":"t"}"#)
            case ruta.hasSuffix("remote/plants") && bloqueado:
                bloqueado = false
                return respuesta(429, "Requests are blocked for 66 seconds")
            case ruta.hasSuffix("remote/plants"), ruta.hasSuffix("velis/plants"):
                return respuesta(200, "[]")
            default:
                return respuesta(404, "")
            }
        }
        let proveedor = hacerProveedor(transporte, reloj: reloj)

        do {
            _ = try await proveedor.discoverDevices()
            XCTFail("El 429 debería lanzar error de bloqueo")
        } catch AristonNetError.bloqueado(let segundos) {
            XCTAssertEqual(segundos, 66)
        }

        // Antes de que pase el bloqueo no se hace ninguna petición nueva.
        let peticionesAntes = transporte.peticiones.count
        reloj.avanzar(10)
        do {
            _ = try await proveedor.discoverDevices()
            XCTFail("Seguir bloqueado debería lanzar error")
        } catch AristonNetError.bloqueado {
            // Esperado.
        }
        XCTAssertEqual(transporte.peticiones.count, peticionesAntes)

        // Pasado el bloqueo, el listado funciona.
        reloj.avanzar(60)
        let dispositivos = try await proveedor.discoverDevices()
        XCTAssertEqual(dispositivos.count, 0)
    }

    // MARK: - Familia desconocida, solo lectura

    func testFamiliaDesconocidaSoloLectura() async throws {
        let transporte = TransporteFalso { [self] _, ruta in
            switch true {
            case ruta.hasSuffix("accounts/login"):
                return respuesta(200, #"{"token":"t"}"#)
            case ruta.hasSuffix("remote/plants"):
                return respuesta(200, #"[{"gw":"gw9","name":"Misterio","sys":99,"algo":true}]"#)
            case ruta.hasSuffix("velis/plants"):
                return respuesta(200, "[]")
            default:
                return respuesta(404, "")
            }
        }
        let proveedor = hacerProveedor(transporte)
        let dispositivos = try await proveedor.discoverDevices()

        XCTAssertEqual(dispositivos.count, 1)
        let dispositivo = try XCTUnwrap(dispositivos.first)
        XCTAssertEqual(dispositivo.category, "desconocida")
        XCTAssertFalse(dispositivo.capabilities.isEmpty)
        XCTAssertTrue(dispositivo.capabilities.allSatisfy { !$0.isWritable })

        do {
            try await proveedor.perform(.setPower(channel: nil, isOn: true), on: "gw9")
            XCTFail("Una familia desconocida no debe aceptar acciones")
        } catch AristonNetError.accionNoDisponible {
            // Esperado: error claro en español.
        }
    }

    /// El token se notifica para persistirlo y se reanuda sin re-login.
    func testTokenPersistidoYReanudado() async throws {
        var sesiones: [AristonSession?] = []
        let transporte = TransporteFalso { [self] _, ruta in
            if ruta.hasSuffix("accounts/login") {
                return respuesta(200, #"{"token":"token-guardado"}"#)
            }
            return respuesta(200, "[]")
        }
        let proveedor = AristonNetProvider(
            username: "persona@ejemplo.es",
            password: "secreta-de-prueba",
            transport: transporte,
            clock: RelojFalso(),
            minRequestInterval: 0,
            minRefreshInterval: 0,
            onSessionUpdated: { sesiones.append($0) }
        )
        try await proveedor.connect()
        XCTAssertEqual(sesiones.last??.token, "token-guardado")

        // Con la sesión guardada no hay segundo login.
        let transporte2 = TransporteFalso { [self] _, ruta in
            if ruta.hasSuffix("accounts/login") {
                return respuesta(200, #"{"token":"no-debe-usarse"}"#)
            }
            return respuesta(200, "[]")
        }
        let reanudado = AristonNetProvider(
            username: "persona@ejemplo.es",
            password: "secreta-de-prueba",
            transport: transporte2,
            clock: RelojFalso(),
            minRequestInterval: 0,
            minRefreshInterval: 0,
            session: sesiones.last ?? nil
        )
        _ = try await reanudado.discoverDevices()
        XCTAssertFalse(transporte2.peticiones.contains {
            $0.ruta.hasSuffix("accounts/login")
        })
    }

}

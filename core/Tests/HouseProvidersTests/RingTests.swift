import XCTest
@testable import HouseProviders

// Pruebas del cliente Ring con transporte falso y fixtures anonimizados:
// sin red, sin cuentas y sin credenciales reales.

final class RingTests: XCTestCase {

    // MARK: - Dobles de prueba

    struct Peticion {
        var metodo: String
        var url: String
        var cabeceras: [String: String]
        var cuerpo: String
    }

    final class TransporteFalso: RingHTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private(set) var peticiones: [Peticion] = []
        var manejador: (String, String) -> RingHTTPResponse

        init(manejador: @escaping (String, String) -> RingHTTPResponse) {
            self.manejador = manejador
        }

        func send(
            method: String, url: URL, headers: [String: String], body: Data?
        ) async throws -> RingHTTPResponse {
            lock.lock()
            peticiones.append(Peticion(
                metodo: method, url: url.absoluteString, cabeceras: headers,
                cuerpo: body.map { String(decoding: $0, as: UTF8.self) } ?? ""
            ))
            lock.unlock()
            return manejador(method, url.absoluteString)
        }
    }

    final class RelojFalso: RingClock, @unchecked Sendable {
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

    final class CajaTokens: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var tokens: [String] = []

        func guardar(_ token: String) {
            lock.lock(); tokens.append(token); lock.unlock()
        }
    }

    private func respuesta(
        _ codigo: Int, _ json: String, cabeceras: [String: String] = [:]
    ) -> RingHTTPResponse {
        RingHTTPResponse(statusCode: codigo, headers: cabeceras, body: Data(json.utf8))
    }

    private func tokenJSON(refresco: String) -> String {
        #"{"access_token":"acceso-de-prueba","refresh_token":"\#(refresco)","expires_in":3600}"#
    }

    private func hacerProveedor(
        _ transporte: TransporteFalso,
        reloj: RelojFalso = RelojFalso(),
        caja: CajaTokens = CajaTokens(),
        refrescoInicial: String? = nil
    ) -> RingProvider {
        RingProvider(
            refreshToken: refrescoInicial,
            hardwareID: "hardware-estable-de-prueba",
            transport: transporte,
            clock: reloj,
            minPollInterval: 60,
            onRefreshTokenUpdated: { caja.guardar($0) }
        )
    }

    private var listadoJSON: String {
        """
        {
          "doorbots": [{
            "id": 101, "description": "Puerta", "kind": "lpd_v4",
            "battery_life": 80, "location_id": "casa1",
            "settings": {
              "motion_detection_enabled": true,
              "doorbell_volume": 7,
              "chime_settings": {"enable": 1, "type": 0}
            },
            "features": {"show_recordings": true},
            "subscribed_motions": true
          }],
          "authorized_doorbots": [{
            "id": 102, "description": "Puerta compartida", "kind": "doorbell_v5",
            "settings": {"motion_detection_enabled": false}
          }],
          "stickup_cams": [{
            "id": 201, "description": "Jardín", "kind": "hp_cam_v1",
            "led_status": "on", "siren_status": {"seconds_remaining": 0},
            "health": {"latest_signal_strength": -55},
            "settings": {"motion_detection_enabled": true}
          }],
          "chimes": [{
            "id": 301, "description": "Pasillo", "kind": "chime_v2",
            "settings": {"volume": 5}
          }],
          "other": [
            {
              "id": 401, "description": "Portero", "kind": "intercom_handset_video",
              "battery_life": 60,
              "settings": {
                "doorbell_volume": 6,
                "intercom_settings": {"config": "{}"}
              }
            },
            {
              "id": 402, "description": "Misterio", "kind": "cosa_nueva_v1",
              "campo_raro": {"x": 1}
            }
          ]
        }
        """
    }

    private func transporteCompleto(
        caja: CajaTokens = CajaTokens()
    ) -> TransporteFalso {
        TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/session"):
                return respuesta(200, #"{"profile":{"id":1}}"#)
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listadoJSON)
            case url.hasSuffix("/clients_api/dings/active"):
                return respuesta(200, #"[{"id":9001,"doorbot_id":101,"kind":"ding"}]"#)
            case url.contains("/history"):
                return respuesta(200, #"[{"id":9001,"doorbot_id":101,"kind":"motion"}]"#)
            case url.contains("/share/play"):
                return respuesta(200, #"{"url":"https://ejemplo.invalid/grabacion.mp4"}"#)
            case url.contains("app-snaps.ring.com"):
                return RingHTTPResponse(statusCode: 200, body: Data([0xFF, 0xD8, 0xFF]))
            case url.contains("/device_rpc"):
                return respuesta(200, #"{"result":{"code":0}}"#)
            default:
                return respuesta(200, "{}")
            }
        }
    }

    // MARK: - Login con 2FA

    func testLoginPideCodigoYReintentaConCodigo() async throws {
        var intentos = 0
        let caja = CajaTokens()
        let transporte = TransporteFalso { [self] _, url in
            if url.contains("oauth.ring.com") {
                intentos += 1
                if intentos == 1 { return respuesta(412, "{}") }
                return respuesta(200, tokenJSON(refresco: "refresco-2fa"))
            }
            return respuesta(200, "{}")
        }
        let proveedor = hacerProveedor(transporte, caja: caja)

        do {
            try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
            XCTFail("Debía pedir código de verificación")
        } catch let error as RingError {
            XCTAssertEqual(error, .necesitaCodigoVerificacion)
        }

        try await proveedor.login(
            username: "persona@ejemplo.es", password: "secreta", code: "123456"
        )
        let segunda = transporte.peticiones.filter { $0.url.contains("oauth") }[1]
        XCTAssertEqual(segunda.cabeceras["2fa-support"], "true")
        XCTAssertEqual(segunda.cabeceras["2fa-code"], "123456")
        XCTAssertEqual(segunda.cabeceras["hardware_id"], "hardware-estable-de-prueba")
        XCTAssertEqual(caja.tokens, ["refresco-2fa"])
        // La contraseña solo viaja en el cuerpo OAuth, nunca se persiste.
        XCTAssertFalse(caja.tokens.contains { $0.contains("secreta") })
    }

    // MARK: - Renovación con rotación

    func testRenovacionNotificaRotacion() async throws {
        let caja = CajaTokens()
        var renovaciones = 0
        let transporte = TransporteFalso { [self] _, url in
            if url.contains("oauth.ring.com") {
                renovaciones += 1
                return respuesta(200, tokenJSON(refresco: "refresco-rotado-\(renovaciones)"))
            }
            return respuesta(200, "{}")
        }
        let proveedor = hacerProveedor(
            transporte, caja: caja, refrescoInicial: "refresco-viejo"
        )
        try await proveedor.connect()
        XCTAssertEqual(caja.tokens, ["refresco-rotado-1"])
        let cuerpo = transporte.peticiones.first { $0.url.contains("oauth") }?.cuerpo ?? ""
        XCTAssertTrue(cuerpo.contains("grant_type=refresh_token"))
        XCTAssertTrue(cuerpo.contains("refresh_token=refresco-viejo"))
    }

    /// Rotación vacía o solo espacios en un 200 de renovación:
    /// se ignora y la sesión guardada sigue siendo el token
    /// anterior (sin notificación que lo sobrescriba al
    /// persistir). Un access_token vacío es respuesta inválida,
    /// y un token inicial vacío no es sesión que reanudar.
    func testRotacionVaciaNoDestruyeLaSesion() async throws {
        for refrescoVacio in ["", "   "] {
            let caja = CajaTokens()
            let transporte = TransporteFalso { [self] _, url in
                if url.contains("oauth.ring.com") {
                    return respuesta(200, tokenJSON(refresco: refrescoVacio))
                }
                return respuesta(200, "{}")
            }
            let proveedor = hacerProveedor(
                transporte, caja: caja, refrescoInicial: "refresco-viejo"
            )
            try await proveedor.connect()
            XCTAssertTrue(caja.tokens.isEmpty)
            XCTAssertEqual(proveedor.session?.refreshToken, "refresco-viejo")
        }
        let transporteSinAcceso = TransporteFalso { [self] _, url in
            if url.contains("oauth.ring.com") {
                return respuesta(
                    200,
                    #"{\"access_token\":\"\",\"refresh_token\":\"nuevo\"}"#
                )
            }
            return respuesta(200, "{}")
        }
        let sinAcceso = hacerProveedor(
            transporteSinAcceso, refrescoInicial: "refresco-viejo"
        )
        do {
            try await sinAcceso.connect()
            XCTFail("Un access_token vacío no es una sesión válida")
        } catch let error as RingError {
            XCTAssertEqual(error, .respuestaInvalida)
        }
        XCTAssertEqual(sinAcceso.session?.refreshToken, "refresco-viejo")
        let sinSesion = hacerProveedor(
            TransporteFalso { [self] _, _ in respuesta(200, "{}") },
            refrescoInicial: "   "
        )
        XCTAssertNil(sinSesion.session)
        do {
            try await sinSesion.connect()
            XCTFail("Sin token guardado no hay sesión que reanudar")
        } catch let error as RingError {
            XCTAssertEqual(error, .faltaConexion)
        }
    }

    // MARK: - Listado completo

    func testListadoCincoCategoriasYDesconocido() async throws {
        let proveedor = hacerProveedor(transporteCompleto())
        try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()

        XCTAssertEqual(dispositivos.count, 6)
        XCTAssertEqual(
            Set(dispositivos.compactMap(\.category)),
            ["doorbots", "authorized_doorbots", "stickup_cams", "chimes", "other"]
        )
        let puerta = try XCTUnwrap(dispositivos.first { $0.id == "101" })
        XCTAssertEqual(puerta.productName, "lpd_v4")
        XCTAssertTrue(puerta.capabilities.contains(.battery(code: "battery_life", percentage: 80)))
        XCTAssertTrue(puerta.capabilities.contains {
            if case .camera(_, _, let motion, _, _) = $0 { return motion == true }
            return false
        })
        let jardin = try XCTUnwrap(dispositivos.first { $0.id == "201" })
        XCTAssertTrue(jardin.capabilities.contains(
            .power(code: "ring_light", channel: nil, isOn: true)
        ))
        XCTAssertTrue(jardin.capabilities.contains(
            .sensor(code: "wifi_rssi", value: -55, unit: "dBm")
        ))
        let portero = try XCTUnwrap(dispositivos.first { $0.id == "401" })
        XCTAssertTrue(portero.capabilities.contains(
            .lock(code: "ring_intercom_open", isLocked: nil, writable: true)
        ))
        let misterio = try XCTUnwrap(dispositivos.first { $0.id == "402" })
        XCTAssertEqual(misterio.capabilities.count, 1)
        if case .unknown(let code, _, _) = misterio.capabilities[0] {
            XCTAssertEqual(code, "cosa_nueva_v1")
        } else {
            XCTFail("El desconocido debe quedar como genérico solo lectura")
        }
        XCTAssertNotNil(misterio.raw["campo_raro"])
    }

    /// Salud y actual de cámara declarados sin valor válido:
    /// señal wifi, luz y sirena entran «sin dato» en vez de
    /// desaparecer o fingirse apagadas; sin el campo, no hay fila.
    func testSaludDeclaradaSinValorNoDesaparece() async throws {
        let listado = """
        {"stickup_cams": [
          {"id": 201, "description": "Jardín", "kind": "hp_cam_v1",
           "led_status": "desconocido", "siren_status": {},
           "health": {"latest_signal_strength": "fuerte"},
           "settings": {"motion_detection_enabled": true}},
          {"id": 202, "description": "Garaje", "kind": "hp_cam_v1",
           "settings": {"motion_detection_enabled": true}}
        ]}
        """
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listado)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(
            username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()

        let jardin = try XCTUnwrap(dispositivos.first { $0.id == "201" })
        XCTAssertTrue(jardin.capabilities.contains(
            .sensor(code: "wifi_rssi", value: nil, unit: "dBm")))
        XCTAssertTrue(jardin.capabilities.contains(.genericBool(
            code: "ring_light", value: nil, writable: false)))
        XCTAssertTrue(jardin.capabilities.contains {
            if case .siren(let estado) = $0 {
                return estado.encendida == nil
                    && estado.codigo == nil
            }
            return false
        })
        // En el perfil la señal queda como medida sin dato con
        // su código, para enseñarla «sin dato» con título legible.
        XCTAssertTrue(jardin.perfil.sensores.contains {
            $0.codigo == "wifi_rssi" && $0.valor == nil
        })

        let garaje = try XCTUnwrap(dispositivos.first { $0.id == "202" })
        XCTAssertFalse(garaje.capabilities.contains {
            if case .sensor = $0 { return true }
            if case .power = $0 { return true }
            if case .siren = $0 { return true }
            return false
        })
    }

    /// Ajustes de cámara declarados en `settings` y antes
    /// descartados: sensibilidad, grabación de audio, aviso de
    /// voz y directo desactivado entran en solo lectura; campo
    /// presente sin valor válido entra «sin dato» y sin el campo
    /// no hay fila. Nada de eso se ofrece escribible.
    func testAjustesCamaraDeclaradosEnSoloLectura() async throws {
        let listado = """
        {"doorbots": [
          {"id": 101, "description": "Puerta", "kind": "lpd_v4",
           "settings": {"motion_detection_enabled": true,
             "motion_zones": {"sensitivity": 7},
             "enable_audio_recording": false,
             "motion_announcement": true,
             "live_view_disabled": false}},
          {"id": 102, "description": "Otra", "kind": "lpd_v4",
           "settings": {"motion_detection_enabled": true,
             "motion_zones": {"sensitivity": "alta"},
             "enable_audio_recording": null}},
          {"id": 103, "description": "Sin ajustes", "kind": "lpd_v4",
           "settings": {"motion_detection_enabled": true}}
        ]}
        """
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listado)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(
            username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()

        let puerta = try XCTUnwrap(dispositivos.first { $0.id == "101" })
        XCTAssertTrue(puerta.capabilities.contains(.genericNumber(
            code: "ring_motion_sensitivity", value: 7,
            range: nil, unit: nil, writable: false)))
        XCTAssertTrue(puerta.capabilities.contains(.genericBool(
            code: "ring_audio_recording", value: false,
            writable: false)))
        XCTAssertTrue(puerta.capabilities.contains(.genericBool(
            code: "ring_motion_warning", value: true,
            writable: false)))
        XCTAssertTrue(puerta.capabilities.contains(.genericBool(
            code: "ring_live_view_disabled", value: false,
            writable: false)))

        let otra = try XCTUnwrap(dispositivos.first { $0.id == "102" })
        XCTAssertTrue(otra.capabilities.contains(.genericNumber(
            code: "ring_motion_sensitivity", value: nil,
            range: nil, unit: nil, writable: false)))
        XCTAssertTrue(otra.capabilities.contains(.genericBool(
            code: "ring_audio_recording", value: nil,
            writable: false)))
        XCTAssertFalse(otra.capabilities.contains {
            $0.code == "ring_motion_warning"
                || $0.code == "ring_live_view_disabled"
        })

        let sin = try XCTUnwrap(dispositivos.first { $0.id == "103" })
        XCTAssertFalse(sin.capabilities.contains {
            $0.code == "ring_motion_sensitivity"
                || $0.code == "ring_audio_recording"
                || $0.code == "ring_motion_warning"
                || $0.code == "ring_live_view_disabled"
        })
    }


    /// `features.show_recordings` declara que la cuenta muestra
    /// grabaciones, no que la cámara esté grabando ahora: no
    /// entra como estado actual de grabación y sí como dato de
    /// solo lectura con su papel, que es lo que habilita
    /// reproducir el vídeo de un evento. Sin booleano, «sin
    /// dato»; sin el campo, no hay fila.
    func testGrabacionesDisponiblesNoEsGrabandoAhora() async throws {
        let listado = """
        {"doorbots": [
          {"id": 101, "description": "Puerta", "kind": "lpd_v4",
           "settings": {"motion_detection_enabled": true},
           "features": {"show_recordings": true}},
          {"id": 102, "description": "Otra", "kind": "lpd_v4",
           "settings": {"motion_detection_enabled": true},
           "features": {"show_recordings": null}},
          {"id": 103, "description": "Sin campo", "kind": "lpd_v4",
           "settings": {"motion_detection_enabled": true}}
        ]}
        """
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listado)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(
            username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()

        let puerta = try XCTUnwrap(dispositivos.first { $0.id == "101" })
        XCTAssertTrue(puerta.capabilities.contains(.genericBool(
            code: "ring_show_recordings", value: true,
            writable: false)))
        // Ni la capacidad de cámara ni el perfil afirman que
        // esté grabando ahora.
        XCTAssertFalse(puerta.capabilities.contains {
            if case .camera(_, _, _, let grabando, _) = $0 {
                return grabando != nil
            }
            return false
        })
        let estado = try XCTUnwrap(puerta.perfil.estadoCamara)
        XCTAssertNil(estado.grabacion)
        XCTAssertEqual(
            estado.control(.grabacionesDisponibles)?.valorBool, true)
        XCTAssertEqual(
            estado.control(.grabacionesDisponibles)?.escribible, false)

        let otra = try XCTUnwrap(dispositivos.first { $0.id == "102" })
        XCTAssertTrue(otra.capabilities.contains(.genericBool(
            code: "ring_show_recordings", value: nil,
            writable: false)))

        let sin = try XCTUnwrap(dispositivos.first { $0.id == "103" })
        XCTAssertFalse(sin.capabilities.contains {
            $0.code == "ring_show_recordings"
        })
    }

    /// Ajustes de movimiento declarados sin booleano: la
    /// detección base, la avanzada y «solo personas» constan
    /// en `settings` pero sin valor legible. No desaparecen
    /// ni se ofrecen como interruptor: «sin dato» en solo
    /// lectura, y escribirlos se rechaza sin petición. Con
    /// booleano siguen escribibles y sin el campo no hay fila.
    func testMovimientoDeclaradoSinBooleanoNoSeEscribe() async throws {
        let listado = """
        {"doorbots": [
          {"id": 101, "description": "Puerta", "kind": "lpd_v4",
           "settings": {"motion_detection_enabled": null,
             "advanced_motion_detection_enabled": "sí",
             "advanced_motion_detection_human_only_mode": null}},
          {"id": 102, "description": "Otra", "kind": "lpd_v4",
           "settings": {"motion_detection_enabled": true,
             "advanced_motion_detection_enabled": false}},
          {"id": 103, "description": "Sin campos", "kind": "lpd_v4",
           "settings": {}}
        ],
         "other": [
          {"id": 401, "description": "Genérico", "kind": "cosa_v1",
           "settings": {"motion_detection_enabled": null}}
        ]}
        """
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listado)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(
            username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()

        let puerta = try XCTUnwrap(dispositivos.first { $0.id == "101" })
        for codigo in ["ring_motion_detection",
                       "ring_advanced_motion_detection",
                       "ring_people_only_motion"] {
            XCTAssertTrue(puerta.capabilities.contains(.genericBool(
                code: codigo, value: nil, writable: false)), codigo)
        }
        let antes = transporte.peticiones.count
        for accion in [DeviceAction.setCameraMotionDetection(true),
                       .genericBool(code: "ring_motion_detection",
                                    value: true),
                       .genericBool(
                           code: "ring_advanced_motion_detection",
                           value: true),
                       .genericBool(code: "ring_people_only_motion",
                                    value: true)] {
            do {
                try await proveedor.perform(accion, on: "101")
                XCTFail("Sin booleano declarado no se escribe: \(accion)")
            } catch let error as RingError {
                guard case .accionNoDisponible = error else {
                    return XCTFail("Error inesperado: \(error)")
                }
            }
        }
        XCTAssertEqual(transporte.peticiones.count, antes)

        // Con booleano: interruptor de cámara y avanzada
        // escribible, sin fila duplicada de la base.
        let otra = try XCTUnwrap(dispositivos.first { $0.id == "102" })
        XCTAssertTrue(otra.capabilities.contains(.genericBool(
            code: "ring_advanced_motion_detection",
            value: false, writable: true)))
        XCTAssertFalse(otra.capabilities.contains {
            $0.code == "ring_motion_detection"
        })

        let sin = try XCTUnwrap(dispositivos.first { $0.id == "103" })
        XCTAssertFalse(sin.capabilities.contains {
            $0.code == "ring_motion_detection"
                || $0.code == "ring_advanced_motion_detection"
                || $0.code == "ring_people_only_motion"
        })

        // Fuera de familia de vídeo, la base sin booleano
        // también queda en solo lectura.
        let generico = try XCTUnwrap(dispositivos.first { $0.id == "401" })
        XCTAssertTrue(generico.capabilities.contains(.genericBool(
            code: "ring_motion_detection", value: nil,
            writable: false)))
    }

    // MARK: - Acciones

    func testAccionesVerificadas() async throws {
        let transporte = transporteCompleto()
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
        _ = try await proveedor.discoverDevices()

        try await proveedor.perform(.setPower(channel: nil, isOn: false), on: "201")
        try await proveedor.perform(.genericBool(code: "ring_siren", value: true), on: "201")
        try await proveedor.perform(.setCameraMotionDetection(false), on: "101")
        try await proveedor.perform(.genericNumber(code: "ring_volume", value: 9), on: "301")
        try await proveedor.perform(.genericEnum(code: "ring_chime_sound", value: "ding"), on: "301")
        try await proveedor.perform(.setLock(isLocked: false), on: "401")

        let urls = transporte.peticiones.map { "\($0.metodo) \($0.url)" }
        XCTAssertTrue(urls.contains { $0.contains("PUT") && $0.contains("floodlight_light_off") })
        XCTAssertTrue(urls.contains { $0.contains("siren_on?duration=30") })
        XCTAssertTrue(urls.contains { $0.contains("PATCH") && $0.contains("/devices/v1/devices/101/settings") })
        XCTAssertTrue(urls.contains { $0.contains("/clients_api/chimes/301?") && $0.contains("volume%5D=9") })
        XCTAssertTrue(urls.contains { $0.contains("play_sound?kind=ding") })
        XCTAssertTrue(urls.contains { $0.contains("/commands/v1/devices/401/device_rpc") })
        let rpc = transporte.peticiones.first { $0.url.contains("device_rpc") }
        XCTAssertTrue(rpc?.cuerpo.contains("unlock_door") == true)
    }

    /// Luz y sirena declaradas sin valor válido («sin dato» en
    /// solo lectura) tampoco se escriben por la acción tipada:
    /// se rechazan sin enviar ninguna petición.
    func testLuzYSirenaSinDatoNoSeEscriben() async throws {
        let listado = """
        {"stickup_cams": [
          {"id": 201, "description": "Jardín", "kind": "hp_cam_v1",
           "led_status": "desconocido", "siren_status": {},
           "settings": {"motion_detection_enabled": true}},
          {"id": 203, "description": "Patio", "kind": "hp_cam_v1",
           "siren_status": {"seconds_remaining": -5},
           "settings": {"motion_detection_enabled": true}}
        ]}
        """
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listado)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(
            username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()
        // Segundos negativos no son «apagada»: «sin dato» sin
        // código escribible, igual que sin segundos.
        let patio = try XCTUnwrap(dispositivos.first { $0.id == "203" })
        XCTAssertTrue(patio.capabilities.contains {
            if case .siren(let estado) = $0 {
                return estado.encendida == nil
                    && estado.codigo == nil
            }
            return false
        })
        let antes = transporte.peticiones.count
        do {
            try await proveedor.perform(
                .setPower(channel: nil, isOn: true), on: "201")
            XCTFail("Luz sin dato no se escribe")
        } catch let error as RingError {
            guard case .accionNoDisponible = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
        do {
            try await proveedor.perform(
                .genericBool(code: "ring_siren", value: true), on: "201")
            XCTFail("Sirena sin dato no se escribe")
        } catch let error as RingError {
            guard case .accionNoDisponible = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
        do {
            try await proveedor.perform(
                .genericBool(code: "ring_siren", value: true), on: "203")
            XCTFail("Sirena con segundos negativos no se escribe")
        } catch let error as RingError {
            guard case .accionNoDisponible = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
        XCTAssertEqual(transporte.peticiones.count, antes)
    }

    func testTimbreInteriorSinValorValidoNoSeEscribe() async throws {
        let listado = """
        {"doorbots": [
          {"id": 401, "description": "Puerta", "kind": "doorbell_v5",
           "settings": {"chime_settings": {"enable": "si"}}}
        ]}
        """
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listado)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(
            username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()
        XCTAssertTrue(dispositivos[0].capabilities.contains(
            .genericBool(code: "ring_in_home_chime", value: nil,
                         writable: false)))
        let antes = transporte.peticiones.count
        do {
            try await proveedor.perform(
                .genericBool(code: "ring_in_home_chime", value: true),
                on: "401")
            XCTFail("Timbre interior sin dato no se escribe")
        } catch let error as RingError {
            guard case .accionNoDisponible = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
        XCTAssertEqual(transporte.peticiones.count, antes)
    }

    func testAccionNoDeclaradaFallaEnEspanol() async throws {
        let proveedor = hacerProveedor(transporteCompleto())
        try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
        _ = try await proveedor.discoverDevices()
        do {
            try await proveedor.perform(.setPower(channel: nil, isOn: true), on: "301")
            XCTFail("Un chime no declara luz")
        } catch let error as RingError {
            guard case .accionNoDisponible = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
    }

    func testVolumenTimbreSoloLecturaNoSeEscribe() async throws {
        let transporte = transporteCompleto()
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()

        // El timbre declara el valor sin rango: solo lectura.
        let puerta = try XCTUnwrap(dispositivos.first { $0.id == "101" })
        XCTAssertTrue(puerta.capabilities.contains(.genericNumber(
            code: "ring_volume", value: 7, range: nil, unit: nil,
            writable: false)))
        let antes = transporte.peticiones.count
        do {
            try await proveedor.perform(
                .genericNumber(code: "ring_volume", value: 999), on: "101")
            XCTFail("El volumen del timbre no debe escribirse sin rango declarado")
        } catch let error as RingError {
            guard case .accionNoDisponible = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
        XCTAssertEqual(transporte.peticiones.count, antes)

        // El Chime sí declara rango 0–11: dentro se escribe (ya
        // cubierto en testAccionesVerificadas) y fuera se rechaza
        // sin enviar nada.
        do {
            try await proveedor.perform(
                .genericNumber(code: "ring_volume", value: 12), on: "301")
            XCTFail("Volumen de chime fuera de 0 a 11")
        } catch let error as RingError {
            guard case .accionNoDisponible = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
        XCTAssertEqual(transporte.peticiones.count, antes)
    }

    // MARK: - Eventos, instantánea, grabación y directo pendiente

    func testEventosInstantaneaGrabacionYDirecto() async throws {
        let reloj = RelojFalso()
        let transporte = transporteCompleto()
        let proveedor = hacerProveedor(transporte, reloj: reloj)
        try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
        _ = try await proveedor.discoverDevices()

        let eventos = try await proveedor.pollEvents()
        XCTAssertEqual(eventos.map(\.id), ["9001"])
        XCTAssertEqual(eventos.first?.kind, "ding")
        // Segundo sondeo inmediato: no pide nada más a Ring.
        let antes = transporte.peticiones.count
        _ = try await proveedor.pollEvents()
        XCTAssertEqual(transporte.peticiones.count, antes)
        // Push futuro deduplicado por id.
        await proveedor.ingestPushEvent(RingEvent(id: "9001", deviceID: "101", kind: "ding"))
        await proveedor.ingestPushEvent(RingEvent(id: "9002", deviceID: "101", kind: "motion"))
        reloj.avanzar(61)
        let despues = try await proveedor.pollEvents()
        XCTAssertEqual(Set(despues.map(\.id)), ["9001", "9002"])

        let foto = try await proveedor.snapshot(deviceID: "101")
        XCTAssertEqual(foto.count, 3)
        let grabacion = try await proveedor.lastRecordingURL(deviceID: "101")
        XCTAssertEqual(grabacion?.absoluteString, "https://ejemplo.invalid/grabacion.mp4")
        do {
            _ = try await proveedor.videoURL(for: "101")
            XCTFail("El directo debe declarar pendiente")
        } catch let error as RingError {
            XCTAssertEqual(error, .videoEnDirectoPendiente)
        }
    }

    /// Un 200 ilegible (objeto de error o no-JSON) no es «sin
    /// eventos»: lanza, no borra los conocidos ni consume el
    /// intervalo de sondeo. Un `[]` legítimo sigue siendo vacío.
    func testEventosIlegiblesNoSonSinEventos() async throws {
        let reloj = RelojFalso()
        var cuerpoActivo = #"[{"id":9001,"doorbot_id":101,"kind":"ding"}]"#
        var cuerpoHistorial = #"{"error":"ilegible"}"#
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/session"):
                return respuesta(200, #"{"profile":{"id":1}}"#)
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listadoJSON)
            case url.hasSuffix("/clients_api/dings/active"):
                return respuesta(200, cuerpoActivo)
            case url.contains("/history"):
                return respuesta(200, cuerpoHistorial)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte, reloj: reloj)
        try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
        _ = try await proveedor.discoverDevices()
        let activos = try await proveedor.pollEvents()
        XCTAssertEqual(activos.map(\.id), ["9001"])

        // Historial ilegible: error, no vacío.
        do {
            _ = try await proveedor.history(deviceID: "101")
            XCTFail("Historial ilegible debe lanzar")
        } catch let error as RingError {
            XCTAssertEqual(error, .respuestaInvalida)
        }
        // Historial con entradas y ninguna legible: tampoco vacío.
        cuerpoHistorial = #"[{"kind":"ding"},"ilegible",42]"#
        do {
            _ = try await proveedor.history(deviceID: "101")
            XCTFail("Historial con entradas ilegibles debe lanzar")
        } catch let error as RingError {
            XCTAssertEqual(error, .respuestaInvalida)
        }
        // Identificador de evento no entero o vacío: tampoco es un
        // evento legible (truncarlo apuntaría a otro evento).
        cuerpoHistorial = #"[{"id":9001.5,"kind":"ding"},{"id":"","kind":"ding"}]"#
        do {
            _ = try await proveedor.history(deviceID: "101")
            XCTFail("Historial con identificadores ilegibles debe lanzar")
        } catch let error as RingError {
            XCTAssertEqual(error, .respuestaInvalida)
        }
        // `doorbot_id` no entero no se trunca al dispositivo 101:
        // el evento entra sin dispositivo atribuido.
        cuerpoHistorial = #"[{"id":9002,"doorbot_id":101.5,"kind":"ding"}]"#
        let sinDispositivo = try await proveedor.history(deviceID: "101")
        XCTAssertEqual(sinDispositivo.map(\.id), ["9002"])
        XCTAssertNil(sinDispositivo.first?.deviceID)
        cuerpoHistorial = "[]"
        let historialVacio = try await proveedor.history(deviceID: "101")
        XCTAssertTrue(historialVacio.isEmpty)

        // Sondeo ilegible tras el intervalo: lanza y el reintento
        // inmediato vuelve a pedir red en vez de devolver vacío.
        reloj.avanzar(61)
        cuerpoActivo = "<html>no json</html>"
        do {
            _ = try await proveedor.pollEvents()
            XCTFail("Sondeo ilegible debe lanzar")
        } catch let error as RingError {
            XCTAssertEqual(error, .respuestaInvalida)
        }
        // Sondeo con entradas y ninguna legible: lanza igual y
        // no consume el intervalo ni borra los activos conocidos.
        cuerpoActivo = #"[{"kind":"ding"},null]"#
        do {
            _ = try await proveedor.pollEvents()
            XCTFail("Sondeo con entradas ilegibles debe lanzar")
        } catch let error as RingError {
            XCTAssertEqual(error, .respuestaInvalida)
        }
        cuerpoActivo = "[]"
        let antes = transporte.peticiones.count
        let reintento = try await proveedor.pollEvents()
        XCTAssertTrue(reintento.isEmpty)
        XCTAssertGreaterThan(transporte.peticiones.count, antes)
    }

    /// Un 200 que no es imagen en la vía principal no bloquea el
    /// respaldo ni se devuelve como foto; si tampoco el respaldo
    /// trae imagen, error claro en vez de bytes ilegibles.
    func testInstantaneaNoImagenCaeAlRespaldo() async throws {
        var cuerpoRespaldo = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/session"):
                return respuesta(200, #"{"profile":{"id":1}}"#)
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listadoJSON)
            case url.contains("app-snaps.ring.com"):
                return respuesta(200, #"{"error":"sin imagen"}"#)
            case url.contains("/clients_api/snapshots/image/"):
                return RingHTTPResponse(statusCode: 200, body: cuerpoRespaldo)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
        _ = try await proveedor.discoverDevices()

        let foto = try await proveedor.snapshot(deviceID: "101")
        XCTAssertEqual(foto, cuerpoRespaldo)

        cuerpoRespaldo = Data("<html>no imagen</html>".utf8)
        do {
            _ = try await proveedor.snapshot(deviceID: "101")
            XCTFail("Sin imagen en ninguna vía debe lanzar")
        } catch let error as RingError {
            guard case .accionNoDisponible = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
    }

    /// Un listado ilegible (objeto de error o categorías
    /// no-array) no es «sin dispositivos»: lanza y conserva los
    /// conocidos. Categorías con arrays vacíos sí son una
    /// cuenta sin dispositivos.
    func testListadoIlegibleNoEsSinDispositivos() async throws {
        var cuerpoListado = listadoJSON
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/session"):
                return respuesta(200, #"{"profile":{"id":1}}"#)
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, cuerpoListado)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(username: "persona@ejemplo.es", password: "secreta")
        let conocidos = try await proveedor.discoverDevices()
        XCTAssertFalse(conocidos.isEmpty)

        // También: categorías con entradas y ninguna legible
        // (sin identificador o no-objetos) no borran conocidos.
        for ilegible in [#"{"error":"ilegible"}"#, #"{"doorbots":{}}"#,
                         #"{"doorbots":[{"description":"sin id"},"ilegible",42],"stickup_cams":[null]}"#,
                         // Identificador no entero, enorme o vacío: no
                         // identifica a ningún dispositivo (truncarlo
                         // apuntaría a otro y el enorme tumbaría la app).
                         #"{"doorbots":[{"id":101.5},{"id":1e30},{"id":0},{"id":"  "}]}"#] {
            cuerpoListado = ilegible
            do {
                _ = try await proveedor.discoverDevices()
                XCTFail("Listado ilegible debe lanzar: \(ilegible)")
            } catch let error as RingError {
                XCTAssertEqual(error, .respuestaInvalida)
            }
        }

        // Los conocidos siguen ahí: el refresco dentro del
        // intervalo los devuelve sin pedir otro listado.
        let antes = transporte.peticiones.count
        let refresco = try await proveedor.refresh(deviceIDs: ["101"])
        XCTAssertEqual(refresco.map(\.id), ["101"])
        XCTAssertEqual(transporte.peticiones.count, antes)

        cuerpoListado = #"{"doorbots":[],"stickup_cams":[]}"#
        let vacio = try await proveedor.discoverDevices()
        XCTAssertTrue(vacio.isEmpty)
    }

    // MARK: - 429 con backoff

    func test429BloqueaSinReintentar() async throws {
        var llamadasOAuth = 0
        let transporte = TransporteFalso { [self] _, url in
            if url.contains("oauth.ring.com") {
                llamadasOAuth += 1
                return respuesta(429, "{}", cabeceras: ["Retry-After": "120"])
            }
            return respuesta(200, "{}")
        }
        let proveedor = hacerProveedor(transporte, refrescoInicial: "refresco-viejo")
        do {
            try await proveedor.connect()
            XCTFail("Debía bloquear por 429")
        } catch let error as RingError {
            XCTAssertEqual(error, .bloqueado(segundos: 120))
        }
        do {
            try await proveedor.connect()
            XCTFail("Seguía bloqueado")
        } catch let error as RingError {
            guard case .bloqueado = error else {
                return XCTFail("Error inesperado: \(error)")
            }
        }
        XCTAssertEqual(llamadasOAuth, 1)
    }

    /// La sesión persistida lleva refresh token y hardwareID juntos.
    func testSesionConHardwareID() async throws {
        var sesiones: [RingSession?] = []
        let transporte = TransporteFalso { [self] _, url in
            if url.contains("oauth.ring.com") {
                return respuesta(200, tokenJSON(refresco: "refresco-nuevo"))
            }
            return respuesta(200, "{}")
        }
        let proveedor = RingProvider(
            refreshToken: "refresco-viejo",
            hardwareID: "hardware-estable-de-prueba",
            transport: transporte,
            clock: RelojFalso(),
            onSessionUpdated: { sesiones.append($0) }
        )
        try await proveedor.connect()
        XCTAssertEqual(sesiones.last??.refreshToken, "refresco-nuevo")
        XCTAssertEqual(
            sesiones.last??.hardwareID, "hardware-estable-de-prueba"
        )
        let actual = await proveedor.session
        XCTAssertEqual(actual?.hardwareID, "hardware-estable-de-prueba")
    }

    /// `intercom_settings` presente sin objeto (`null`,
    /// `false`, texto vacío) no declara un intercom: no se
    /// ofrece abrir la puerta ni se envía `unlock_door`. Con
    /// objeto de ajustes sí, como en el listado completo.
    func testIntercomSinObjetoNoAbrePuerta() async throws {
        let listado = """
        {"stickup_cams": [
          {"id": 201, "description": "Jardín", "kind": "hp_cam_v1",
           "settings": {"motion_detection_enabled": true,
                        "intercom_settings": null}},
          {"id": 202, "description": "Garaje", "kind": "hp_cam_v1",
           "settings": {"motion_detection_enabled": true,
                        "intercom_settings": false}},
          {"id": 203, "description": "Patio", "kind": "hp_cam_v1",
           "settings": {"motion_detection_enabled": true,
                        "intercom_settings": ""}},
          {"id": 204, "description": "Portero", "kind": "hp_cam_v1",
           "settings": {"motion_detection_enabled": true,
                        "intercom_settings": {"config": "{}"}}}
        ]}
        """
        let transporte = TransporteFalso { [self] _, url in
            switch true {
            case url.contains("oauth.ring.com"):
                return respuesta(200, tokenJSON(refresco: "refresco-1"))
            case url.hasSuffix("/clients_api/ring_devices"):
                return respuesta(200, listado)
            case url.contains("/device_rpc"):
                return respuesta(200, #"{"result":{"code":0}}"#)
            default:
                return respuesta(200, "{}")
            }
        }
        let proveedor = hacerProveedor(transporte)
        try await proveedor.login(
            username: "persona@ejemplo.es", password: "secreta")
        let dispositivos = try await proveedor.discoverDevices()
        for id in ["201", "202", "203"] {
            let camara = try XCTUnwrap(
                dispositivos.first { $0.id == id })
            XCTAssertFalse(camara.capabilities.contains {
                $0.code == "ring_intercom_open"
            }, "Sin objeto no hay apertura en \(id)")
            do {
                try await proveedor.perform(
                    .setLock(isLocked: false), on: id)
                XCTFail("Debía rechazar la apertura en \(id)")
            } catch let error as RingError {
                guard case .accionNoDisponible = error else {
                    return XCTFail("Error inesperado: \(error)")
                }
            }
        }
        XCTAssertFalse(transporte.peticiones.contains {
            $0.url.contains("/device_rpc")
        })
        // Con objeto declarado sigue ofreciéndose y abriendo.
        let portero = try XCTUnwrap(
            dispositivos.first { $0.id == "204" })
        XCTAssertTrue(portero.capabilities.contains(
            .lock(code: "ring_intercom_open",
                  isLocked: nil, writable: true)))
        try await proveedor.perform(.setLock(isLocked: false), on: "204")
        XCTAssertTrue(transporte.peticiones.contains {
            $0.url.contains("/commands/v1/devices/204/device_rpc")
                && $0.cuerpo.contains("unlock_door")
        })
    }

}

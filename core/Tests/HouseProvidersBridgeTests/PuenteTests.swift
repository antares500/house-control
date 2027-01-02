import XCTest
import HouseCore
import HouseProviders
@testable import HouseProvidersBridge

/// Puente entre HouseProviders y las aplicaciones: almacén sobre el secreto
/// de siempre, fábrica sin fingir conexión, correspondencia con el plano y
/// casas multifabricante del gestor.
final class PuenteTests: XCTestCase {

    /// El almacén de marcas vive en un solo secreto y desconectar una marca
    /// borra solo lo suyo.
    func testAlmacenSobreSecretoExistente() throws {
        let secreto = MemorySecretStore()
        let almacen = AlmacenSeguroEnSecretStore(secreto: secreto)
        try almacen.guardarTexto("token-aqara", marca: .aqara, nombre: "sesion")
        try almacen.guardarTexto("token-ring", marca: .ring, nombre: "sesion")
        XCTAssertEqual(
            try almacen.leerTexto(marca: .aqara, nombre: "sesion"), "token-aqara")
        try almacen.borrarMarca(.aqara)
        XCTAssertNil(try almacen.leerTexto(marca: .aqara, nombre: "sesion"))
        XCTAssertEqual(
            try almacen.leerTexto(marca: .ring, nombre: "sesion"), "token-ring")
        XCTAssertEqual(almacen.claves, ["ring|sesion"])
        // Otro almacén sobre el mismo secreto ve lo mismo (otro proceso).
        let otro = AlmacenSeguroEnSecretStore(secreto: secreto)
        XCTAssertEqual(
            try otro.leerTexto(marca: .ring, nombre: "sesion"), "token-ring")
    }

    /// Sin claves ni identidad la fábrica no construye nada ni toca la red:
    /// cada marca queda en su estado honesto.
    func testFabricaSinConfigurarNoFinge() {
        let almacen = AlmacenSeguroEnMemoria()
        for marca in [ProviderID.aqara, .tapo, .ring, .smartThings,
                      .fourHeat, .aristonNet] {
            XCTAssertThrowsError(
                try FabricaProveedores.construir(marca: marca, almacen: almacen)
            ) { error in
                XCTAssertTrue(error is ProveedorNoConfigurado, "\(marca): \(error)")
            }
            XCTAssertFalse(FabricaProveedores.estaConfigurada(marca, almacen: almacen))
        }
        // Xiaomi se construye sin sesión: conectar pedirá el QR, sin red.
        XCTAssertNoThrow(
            try FabricaProveedores.construir(marca: .xiaomi, almacen: almacen))
    }

    /// Sesión privada de Aqara persistida: con identidad inyectada la
    /// autoconexión construye la nube privada sin contraseña; sin
    /// identidad no se finge configurada, y su nombre guardado no pisa
    /// la sesión de la Open API.
    func testSesionPrivadaAqaraPersistida() throws {
        let almacen = AlmacenSeguroEnMemoria()
        let identidad = AqaraIdentidadCuenta(appId: "app", appKey: "clave")
        FabricaProveedores.guardarSesionCuentaAqara(
            AqaraSesionCuenta(token: "token", userId: "u1", phoneId: "p1"),
            cuenta: "a@b.c", almacen: almacen)
        XCTAssertEqual(
            FabricaProveedores.sesionCuentaAqara(almacen)?.cuenta, "a@b.c")
        XCTAssertNil(try almacen.leerCodable(
            AqaraSession.self, marca: .aqara,
            nombre: GuardadoProveedor.sesion))
        XCTAssertTrue(FabricaProveedores.estaConfigurada(
            .aqara, almacen: almacen, identidadCuentaAqara: identidad))
        XCTAssertFalse(FabricaProveedores.estaConfigurada(
            .aqara, almacen: almacen, identidadCuentaAqara: nil))
        let proveedor = try FabricaProveedores.construirAqara(
            almacen, identidadCuenta: identidad)
        XCTAssertTrue(proveedor is AqaraCuentaProvider)
        // Sin identidad inyectada ni claves Open API no se construye.
        XCTAssertThrowsError(try FabricaProveedores.construirAqara(
            almacen, identidadCuenta: nil))
        // Al borrarla (conectar por Open API o desconectar) deja de
        // contar como configurada por la vía privada.
        FabricaProveedores.guardarSesionCuentaAqara(
            nil, cuenta: "", almacen: almacen)
        XCTAssertNil(FabricaProveedores.sesionCuentaAqara(almacen))
        XCTAssertFalse(FabricaProveedores.estaConfigurada(
            .aqara, almacen: almacen, identidadCuentaAqara: identidad))
    }

    /// Identidad privada de Aqara guardada en pantalla: se guarda en
    /// el almacén seguro, manda sobre la inyectada, no se filtra en
    /// descripción ni resumen, y borrarla deja la inyectada o nada.
    @MainActor
    func testIdentidadCuentaAqaraGuardadaSinFiltrar() async throws {
        let almacen = AlmacenSeguroEnMemoria()
        let guardada = IdentidadAqaraCuentaGuardada(
            appId: "app-que-no-sale", appKey: "clave-que-no-sale",
            area: "EU", host: "https://rpc-ger.aqara.com",
            clavePublicaRSA: "cnNhLXF1ZS1uby1zYWxl")
        XCTAssertFalse(guardada.description.contains("app-que-no-sale"))
        XCTAssertFalse(guardada.description.contains("clave-que-no-sale"))
        XCTAssertFalse(guardada.description.contains("cnNhLXF1ZS1uby1zYWxl"))
        XCTAssertTrue(try FabricaProveedores.guardarIdentidadCuentaAqara(
            guardada, almacen: almacen))
        // Guardar lo mismo no es un cambio: no invalida sesión.
        XCTAssertFalse(try FabricaProveedores.guardarIdentidadCuentaAqara(
            guardada, almacen: almacen))
        let inyectada = AqaraIdentidadCuenta(
            appId: "otra", appKey: "otra", clavePublicaRSA: "b3RyYQ==")
        XCTAssertEqual(
            FabricaProveedores.identidadCuentaAqara(
                almacen, inyectada: inyectada)?.appId,
            "app-que-no-sale")
        XCTAssertEqual(
            FabricaProveedores.fuenteIdentidadCuentaAqara(
                almacen, inyectada: inyectada), "guardada")
        // Incompleta (sin RSA) no se guarda como si lo fuera.
        XCTAssertThrowsError(try FabricaProveedores.guardarIdentidadCuentaAqara(
            IdentidadAqaraCuentaGuardada(
                appId: "a", appKey: "b", clavePublicaRSA: "  "),
            almacen: almacen))
        // El resumen para la pantalla solo da estado, región y host.
        let gestor = GestorProveedoresDirectos(
            almacen: almacen,
            organizacionURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("casas-\(UUID().uuidString).json"),
            fuentes: [])
        let resumen = gestor.resumenConfiguracion(.aqara)
        XCTAssertEqual(resumen["identidadCuentaConfigurada"], "si")
        XCTAssertEqual(resumen["identidadCuentaFuente"], "guardada")
        XCTAssertEqual(resumen["identidadCuentaArea"], "EU")
        XCTAssertFalse(resumen.values.contains("app-que-no-sale"))
        XCTAssertFalse(resumen.values.contains("clave-que-no-sale"))
        XCTAssertFalse(resumen.values.contains("cnNhLXF1ZS1uby1zYWxl"))
        // Cambiarla invalida la sesión privada y conserva la Open API.
        FabricaProveedores.guardarSesionCuentaAqara(
            AqaraSesionCuenta(token: "token", userId: "u1", phoneId: "p1"),
            cuenta: "a@b.c", almacen: almacen)
        try almacen.guardarCodable(
            CredencialesAqara(appId: "open", keyId: "key",
                              appKey: "open-secreta", cuenta: "a@b.c"),
            marca: .aqara, nombre: GuardadoProveedor.credenciales)
        try await gestor.guardarIdentidadAqaraCuenta(
            appId: "", appKey: "", area: "EU",
            host: "https://rpc-ger.aqara.com", clavePublicaRSA: "bnVldmE=")
        XCTAssertNil(FabricaProveedores.sesionCuentaAqara(almacen))
        XCTAssertEqual(
            try almacen.leerCodable(
                CredencialesAqara.self, marca: .aqara,
                nombre: GuardadoProveedor.credenciales)?.appId, "open")
        // Borrarla: sin inyectada no queda identidad ni se finge.
        try await gestor.borrarIdentidadAqaraCuenta()
        XCTAssertNil(FabricaProveedores.identidadCuentaAqara(
            almacen, inyectada: nil))
        XCTAssertEqual(
            FabricaProveedores.fuenteIdentidadCuentaAqara(
                almacen, inyectada: nil), "ninguna")
    }

    /// Sin identidad privada no se construye la vía de cuenta ni se
    /// toca la red: conectar devuelve «faltan claves» sin pedir nada.
    @MainActor
    func testAqaraCuentaSinIdentidadNoTocaRed() async throws {
        let almacen = AlmacenSeguroEnMemoria()
        // Sesión guardada pero sin identidad: no cuenta configurada
        // por la privada y la fábrica no construye esa vía.
        FabricaProveedores.guardarSesionCuentaAqara(
            AqaraSesionCuenta(token: "token", userId: "u1", phoneId: "p1"),
            cuenta: "a@b.c", almacen: almacen)
        XCTAssertFalse(FabricaProveedores.estaConfigurada(
            .aqara, almacen: almacen, identidadCuentaAqara: nil))
        XCTAssertThrowsError(try FabricaProveedores.construirAqara(
            almacen, identidadCuenta: nil))
        let gestor = GestorProveedoresDirectos(
            almacen: almacen,
            organizacionURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("casas-\(UUID().uuidString).json"),
            fuentes: [])
        // Sin identidad guardada ni inyectada en el bundle de tests,
        // conectar no envía la contraseña a ninguna parte.
        if FabricaProveedores.identidadCuentaAqara(almacen) == nil {
            let paso = try await gestor.conectarAqaraCuenta(
                cuenta: "a@b.c", contrasena: "secreta")
            guard case .necesitaClaves = paso else {
                return XCTFail("debía faltar identidad, llegó \(paso)")
            }
        }
    }

    /// Tapo con cuenta pero sin identidad: falta identidad, dicho claro.
    func testTapoSinIdentidad() throws {
        let almacen = AlmacenSeguroEnMemoria()
        try almacen.guardarCodable(
            CredencialesTapo(correo: "a@b.c", contrasena: "secreta"),
            marca: .tapo, nombre: GuardadoProveedor.credenciales)
        XCTAssertThrowsError(
            try FabricaProveedores.construir(marca: .tapo, almacen: almacen)
        ) { error in
            guard case ProveedorNoConfigurado.faltaIdentidad = error else {
                return XCTFail("se esperaba faltaIdentidad, llegó \(error)")
            }
        }
        XCTAssertFalse(FabricaProveedores.estaConfigurada(.tapo, almacen: almacen))
    }

    /// Un canal de regleta se enlaza como luz con su padre en features; un
    /// termostato como aire; un sensor de temperatura como sensor.
    func testCorrespondenciaConElPlano() {
        let canal = ProviderDevice(
            provider: .tapo, id: "regleta#2", parentID: "regleta",
            name: "Regleta · canal 2", homeName: "Casa", roomName: "Salón",
            category: "pc", isOnline: true,
            capabilities: [
                .power(code: "switch_2", channel: 2, isOn: true),
                .energy(code: "cur_power", kind: .power, value: 42, unit: "W"),
            ])
        XCTAssertEqual(ServicioProveedorDirecto.tipoServicio(canal), .light)
        let servicio = ServicioProveedorDirecto.dispositivoServicio(canal)
        XCTAssertEqual(servicio.room, "Salón")
        XCTAssertEqual(servicio.homeName, "Casa")
        XCTAssertEqual(servicio.features?["parentId"] as? String, "regleta")
        XCTAssertEqual(
            ServicioProveedorDirecto.lectura(canal).light?["on"] as? Bool, true)
        XCTAssertEqual(
            ServicioProveedorDirecto.acciones(
                patch: ["on": false], dispositivo: canal),
            [.setPower(channel: 2, isOn: false)])

        let termostato = ProviderDevice(
            provider: .aristonNet, id: "zona-1", name: "Zona 1",
            capabilities: [
                .thermostat(currentTemperature: 19, targetTemperature: 21,
                            targetRange: 5...30, mode: "heat",
                            availableModes: ["heat", "off"]),
            ])
        XCTAssertEqual(ServicioProveedorDirecto.tipoServicio(termostato), .ac)
        XCTAssertEqual(
            ServicioProveedorDirecto.lectura(termostato).ac?["target"] as? Double,
            21)
        XCTAssertEqual(
            ServicioProveedorDirecto.acciones(
                patch: ["target": 22.0], dispositivo: termostato),
            [.setThermostatTarget(22)])

        let sensor = ProviderDevice(
            provider: .aqara, id: "temp-1", name: "Termómetro",
            capabilities: [.temperature(code: "temperature", value: 20.5, unit: "°C")])
        XCTAssertEqual(ServicioProveedorDirecto.tipoServicio(sensor), .sensor)
        XCTAssertEqual(ServicioProveedorDirecto.lectura(sensor).temperature, 20.5)
    }

    /// El brillo del panel (0…1) se escala al rango que declara la marca.
    func testBrilloEscaladoAlRangoDeclarado() {
        let luz = ProviderDevice(
            provider: .xiaomi, id: "luz-1", name: "Luz",
            capabilities: [
                .power(code: "switch", channel: nil, isOn: true),
                .brightness(code: "bright_value_v2", range: 10...1000, value: 505),
            ])
        let lectura = ServicioProveedorDirecto.lectura(luz)
        XCTAssertEqual(lectura.light?["brightness"] as? Double ?? 0, 0.5, accuracy: 0.01)
        XCTAssertEqual(
            ServicioProveedorDirecto.acciones(
                patch: ["brightness": 0.5], dispositivo: luz),
            [.setBrightness(505)])
    }

    /// Casas multifabricante: la propuesta importa sin pisar lo organizado,
    /// y mover un dispositivo entre casas no toca al proveedor.
    @MainActor
    func testCasasMultifabricanteDelGestor() throws {
        let directorio = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directorio, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directorio) }
        let gestor = GestorProveedoresDirectos(
            almacen: AlmacenSeguroEnMemoria(),
            organizacionURL: directorio.appendingPathComponent("casas.json"),
            fuentes: [])
        gestor.crearCasa(nombre: "Casa principal")
        let casa = try XCTUnwrap(gestor.organizacion.casas.first)
        gestor.crearHabitacion(casaID: casa.id, nombre: "Salón")
        let habitacion = try XCTUnwrap(gestor.organizacion.habitaciones.first)

        let enchufe = ProviderDevice(
            provider: .tapo, id: "enchufe-1", name: "Enchufe",
            homeName: "Otra casa", roomName: "Cocina")
        gestor.asignar(enchufe, aCasa: casa.id, habitacionID: habitacion.id)
        // La propuesta del proveedor no pisa la asignación manual.
        var organizacion = gestor.organizacion
        organizacion.importarPropuesta(de: [enchufe])
        XCTAssertEqual(
            organizacion.asignacion(de: enchufe)?.casaID, casa.id)
        XCTAssertEqual(gestor.organizacion.casas.count, 1)

        // La organización persiste sin secretos y se relee igual.
        let releido = GestorProveedoresDirectos(
            almacen: AlmacenSeguroEnMemoria(),
            organizacionURL: directorio.appendingPathComponent("casas.json"),
            fuentes: [])
        XCTAssertEqual(releido.organizacion, gestor.organizacion)

        gestor.asignar(enchufe, aCasa: nil)
        XCTAssertNil(gestor.organizacion.asignacion(de: enchufe))
    }

    /// El resumen de configuración nunca enseña secretos guardados.
    @MainActor
    func testResumenSinSecretos() throws {
        let almacen = AlmacenSeguroEnMemoria()
        try almacen.guardarCodable(
            CredencialesAqara(appId: "app", keyId: "key",
                              appKey: "secreto-que-no-sale",
                              cuenta: "a@b.c"),
            marca: .aqara, nombre: GuardadoProveedor.credenciales)
        let gestor = GestorProveedoresDirectos(
            almacen: almacen,
            organizacionURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("casas-\(UUID().uuidString).json"),
            fuentes: [])
        let resumen = gestor.resumenConfiguracion(.aqara)
        XCTAssertEqual(resumen["appId"], "app")
        XCTAssertFalse(resumen.values.contains("secreto-que-no-sale"))
    }

    /// Proveedor Tuya falso para el login inyectado del gestor.
    @MainActor
    private final class ProveedorTuyaFalso: DeviceProvider {
        var providerID: ProviderID { .tuya }
        func connect() async throws {}
        func discoverDevices() async throws -> [ProviderDevice] {
            [ProviderDevice(provider: .tuya, id: "lampara-1",
                            name: "Lámpara", homeName: "Casa",
                            isOnline: true,
                            capabilities: [.power(code: "switch_led",
                                                  channel: nil,
                                                  isOn: true)])]
        }
        func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
            try await discoverDevices()
        }
        func perform(_ action: DeviceAction, on deviceID: String) async throws {}
        func disconnect() async {}
    }

    /// Tuya con usuario y contraseña: el cierre inyectado entra, el
    /// proveedor se adopta al momento y la contraseña no se guarda.
    @MainActor
    func testConectarTuyaAdoptaYNoGuardaContrasena() async throws {
        let almacen = AlmacenSeguroEnMemoria()
        let gestor = GestorProveedoresDirectos(
            almacen: almacen,
            organizacionURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("casas-\(UUID().uuidString).json"),
            fuentes: [])
        var intentos: [(String, String, String, String, String?)] = []
        gestor.anadirProveedorTuya(
            ProveedorTuyaFalso(),
            conectar: { usuario, contrasena, pais, app, codigo in
                intentos.append((usuario, contrasena, pais, app, codigo))
                return codigo == nil
                    ? .necesitaCodigo(detalle: "código")
                    : .conectado
            })
        let pasoCodigo = try await gestor.conectarTuya(
            usuario: "persona@ejemplo.es", contrasena: "secreta",
            pais: "34", app: "smartLife")
        guard case .necesitaCodigo = pasoCodigo else {
            return XCTFail("debía pedir código, llegó \(pasoCodigo)")
        }
        let paso = try await gestor.conectarTuya(
            usuario: "persona@ejemplo.es", contrasena: "secreta",
            pais: "34", app: "smartLife", codigo: "123456")
        XCTAssertEqual(paso, .conectado)
        XCTAssertEqual(intentos.count, 2)
        XCTAssertTrue(gestor.estaConectada(.tuya))
        XCTAssertEqual(gestor.dispositivos(de: .tuya).count, 1)
        let resumen = gestor.resumenConfiguracion(.tuya)
        XCTAssertEqual(resumen["usuario"], "persona@ejemplo.es")
        XCTAssertEqual(resumen["pais"], "34")
        XCTAssertFalse(resumen.values.contains("secreta"))
        let guardado = try almacen.leerCodable(
            CredencialesTuya.self, marca: .tuya,
            nombre: GuardadoProveedor.credenciales)
        XCTAssertEqual(guardado?.app, "smartLife")
    }
}

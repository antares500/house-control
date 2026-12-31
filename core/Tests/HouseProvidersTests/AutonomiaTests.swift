import XCTest
@testable import HouseProviders

/// Proveedor falso para el coordinador: conecta si hay token guardado,
/// renueva si caducó y puede fallar a propósito.
actor ProveedorFalso: DeviceProvider {
    let marca: ProviderID
    var providerID: ProviderID { marca }
    private let almacen: AlmacenSeguroEnMemoria
    private let fallaAlConectar: Bool
    private(set) var renovaciones = 0
    private(set) var desconectado = false

    init(
        marca: ProviderID,
        almacen: AlmacenSeguroEnMemoria,
        fallaAlConectar: Bool = false
    ) {
        self.marca = marca
        self.almacen = almacen
        self.fallaAlConectar = fallaAlConectar
    }

    func connect() async throws {
        if fallaAlConectar {
            throw AqaraError.necesitaCodigo
        }
        guard let token = try almacen.leerTexto(marca: marca, nombre: "token")
        else {
            throw XiaomiError.necesitaLogin
        }
        if token == "caducado" {
            // Renueva antes de seguir y guarda el token nuevo.
            renovaciones += 1
            try almacen.guardarTexto("renovado", marca: marca, nombre: "token")
        }
    }

    func discoverDevices() async throws -> [ProviderDevice] {
        [ProviderDevice(provider: marca, id: "disp-1", name: "Dispositivo")]
    }

    func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        try await discoverDevices()
    }

    func perform(_ action: DeviceAction, on deviceID: String) async throws {}

    func disconnect() async {
        desconectado = true
    }
}

final class AutonomiaTests: XCTestCase {
    /// Arranque: restaura lo guardado y conecta solo, en paralelo.
    func testArranqueRestauraYConectaSolo() async throws {
        let almacen = AlmacenSeguroEnMemoria()
        try almacen.guardarTexto("token-tapo", marca: .tapo, nombre: "token")
        try almacen.guardarTexto("uuid-1", marca: .tapo, nombre: "terminalUUID")
        try almacen.guardarTexto("token-ring", marca: .ring, nombre: "token")
        try almacen.guardarTexto("hw-1", marca: .ring, nombre: "hardwareID")

        let coordinador = CoordinadorAutoconexion(
            fuentes: [
                FuenteMarca(marca: .tapo) { almacen in
                    ProveedorFalso(
                        marca: .tapo,
                        almacen: almacen as! AlmacenSeguroEnMemoria
                    )
                },
                FuenteMarca(marca: .ring) { almacen in
                    ProveedorFalso(
                        marca: .ring,
                        almacen: almacen as! AlmacenSeguroEnMemoria
                    )
                }
            ],
            almacen: almacen,
            sleep: { _ in }
        )
        let estados = await coordinador.arrancar()
        XCTAssertEqual(estados[.tapo], .conectado)
        XCTAssertEqual(estados[.ring], .conectado)
        let dispositivos = await coordinador.dispositivos
        XCTAssertEqual(dispositivos[.tapo]?.count, 1)
        XCTAssertEqual(dispositivos[.ring]?.count, 1)
    }

    /// Una marca falla (necesita código) y las demás conectan igual.
    func testUnaMarcaFallaYLasDemasConectan() async throws {
        let almacen = AlmacenSeguroEnMemoria()
        try almacen.guardarTexto("token", marca: .xiaomi, nombre: "token")
        let coordinador = CoordinadorAutoconexion(
            fuentes: [
                FuenteMarca(marca: .aqara) { almacen in
                    ProveedorFalso(
                        marca: .aqara,
                        almacen: almacen as! AlmacenSeguroEnMemoria,
                        fallaAlConectar: true
                    )
                },
                FuenteMarca(marca: .xiaomi) { almacen in
                    ProveedorFalso(
                        marca: .xiaomi,
                        almacen: almacen as! AlmacenSeguroEnMemoria
                    )
                }
            ],
            almacen: almacen,
            sleep: { _ in }
        )
        let estados = await coordinador.arrancar()
        XCTAssertEqual(estados[.aqara], .necesitaCodigo)
        XCTAssertEqual(estados[.xiaomi], .conectado)
    }

    /// Token caducado: renueva al conectar y guarda el nuevo.
    func testTokenCaducadoRenueva() async throws {
        let almacen = AlmacenSeguroEnMemoria()
        try almacen.guardarTexto("caducado", marca: .smartThings, nombre: "token")
        let coordinador = CoordinadorAutoconexion(
            fuentes: [
                FuenteMarca(marca: .smartThings) { almacen in
                    ProveedorFalso(
                        marca: .smartThings,
                        almacen: almacen as! AlmacenSeguroEnMemoria
                    )
                }
            ],
            almacen: almacen,
            sleep: { _ in }
        )
        let estados = await coordinador.arrancar()
        XCTAssertEqual(estados[.smartThings], .conectado)
        XCTAssertEqual(
            try almacen.leerTexto(marca: .smartThings, nombre: "token"),
            "renovado"
        )
    }

    /// Desconectar borra los secretos de esa marca y solo de esa marca.
    func testDesconectarBorraSecretos() async throws {
        let almacen = AlmacenSeguroEnMemoria()
        try almacen.guardarTexto("token", marca: .tapo, nombre: "token")
        try almacen.guardarTexto("clave", marca: .tapo, nombre: "password")
        try almacen.guardarTexto("token", marca: .ring, nombre: "token")
        let coordinador = CoordinadorAutoconexion(
            fuentes: [
                FuenteMarca(marca: .tapo) { almacen in
                    ProveedorFalso(
                        marca: .tapo,
                        almacen: almacen as! AlmacenSeguroEnMemoria
                    )
                }
            ],
            almacen: almacen,
            sleep: { _ in }
        )
        _ = await coordinador.arrancar()
        await coordinador.desconectar(marca: .tapo)
        XCTAssertNil(try almacen.leerTexto(marca: .tapo, nombre: "token"))
        XCTAssertNil(try almacen.leerTexto(marca: .tapo, nombre: "password"))
        XCTAssertEqual(
            try almacen.leerTexto(marca: .ring, nombre: "token"), "token"
        )
        let estados = await coordinador.estados
        XCTAssertEqual(estados[.tapo], .desconectado)
    }

    /// Marca en error al arrancar (corte de red): el sondeo la reconecta
    /// sola cuando pasa el backoff, sin reiniciar la aplicación. Antes
    /// quedaba muerta hasta el siguiente arranque.
    func testMarcaEnErrorSeReconectaSola() async throws {
        actor ProveedorInestable: DeviceProvider {
            var providerID: ProviderID { .tapo }
            private(set) var intentos = 0
            func connect() async throws {
                intentos += 1
                if intentos == 1 {
                    throw URLError(.notConnectedToInternet)
                }
            }
            func discoverDevices() async throws -> [ProviderDevice] {
                [ProviderDevice(provider: .tapo, id: "disp-1", name: "Enchufe")]
            }
            func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
                try await discoverDevices()
            }
            func perform(_ action: DeviceAction, on deviceID: String) async throws {}
            func disconnect() async {}
        }
        final class Reloj: @unchecked Sendable {
            var ahora = Date(timeIntervalSince1970: 1_000_000)
        }
        let reloj = Reloj()
        let proveedor = ProveedorInestable()
        let coordinador = CoordinadorAutoconexion(
            fuentes: [
                FuenteMarca(marca: .tapo, intervaloSondeo: 60) { _ in proveedor }
            ],
            almacen: AlmacenSeguroEnMemoria(),
            sleep: { _ in },
            now: { reloj.ahora }
        )
        var estados = await coordinador.arrancar()
        guard case .error = estados[.tapo] else {
            return XCTFail("debía quedar en error, quedó \(String(describing: estados[.tapo]))")
        }
        // Sin que pase el backoff no se reintenta.
        await coordinador.sondearSiToca()
        var intentos = await proveedor.intentos
        XCTAssertEqual(intentos, 1)
        // Pasado el backoff (60 s × 2 por el fallo), reconecta sola.
        reloj.ahora.addTimeInterval(121)
        await coordinador.sondearSiToca()
        intentos = await proveedor.intentos
        XCTAssertEqual(intentos, 2)
        estados = await coordinador.estados
        XCTAssertEqual(estados[.tapo], .conectado)
        let dispositivos = await coordinador.dispositivos
        XCTAssertEqual(dispositivos[.tapo]?.count, 1)
    }

    /// Reintento de lecturas acotado con espera; al tercer intento entra.
    func testReintentoLecturaAcotado() async throws {
        final class Contador: @unchecked Sendable {
            var intentos = 0
            var esperas: [TimeInterval] = []
        }
        let contador = Contador()
        let resultado = try await conReintentoLectura(
            intentos: 3,
            esperaBase: 1,
            sleep: { contador.esperas.append($0) }
        ) { () async throws -> String in
            contador.intentos += 1
            if contador.intentos < 3 {
                throw XiaomiError.presupuestoAgotado
            }
            return "ok"
        }
        XCTAssertEqual(resultado, "ok")
        XCTAssertEqual(contador.intentos, 3)
        XCTAssertEqual(contador.esperas, [1, 2])
    }

    /// -999 «Operación cancelada» no es un error de la cuenta: queda
    /// reconectando y el mensaje es humano, sin volcado técnico.
    func testCanceladaNoEsError() {
        let estado = CoordinadorAutoconexion.clasificar(
            URLError(.cancelled), now: { Date() })
        XCTAssertEqual(estado, .reconectando)
        let mensaje = CoordinadorAutoconexion.mensajeHumano(
            URLError(.notConnectedToInternet))
        XCTAssertFalse(mensaje.contains("NSURLError"))
        XCTAssertTrue(mensaje.contains("internet"))
    }
}

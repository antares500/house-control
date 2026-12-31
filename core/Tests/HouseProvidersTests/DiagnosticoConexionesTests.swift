import XCTest
@testable import HouseProviders

/// Panel de salud y diagnóstico saneado: el informe se puede pegar en
/// soporte sin filtrar la cuenta, y el semáforo no inventa problemas.
final class DiagnosticoConexionesTests: XCTestCase {

    func testSaneadorTapaSecretosYDatosDeCuenta() {
        let sucio = "401 en https://api.ejemplo.com/v1?token=abc123 para "
            + "persona@ejemplo.com Bearer xyz987 password=hunter2 "
            + "desde 192.168.1.40 aa:bb:cc:dd:ee:ff "
            + "id 0123456789abcdef0123456789abcdef"
        let limpio = SaneadorDiagnostico.sanear(sucio)
        XCTAssertFalse(limpio.contains("abc123"))
        XCTAssertFalse(limpio.contains("persona@ejemplo.com"))
        XCTAssertFalse(limpio.contains("xyz987"))
        XCTAssertFalse(limpio.contains("hunter2"))
        XCTAssertFalse(limpio.contains("192.168.1.40"))
        XCTAssertFalse(limpio.contains("aa:bb:cc"))
        XCTAssertFalse(limpio.contains("0123456789abcdef"))
        XCTAssertTrue(limpio.contains("401"))
    }

    func testSaneadorAcotaYDejaUnaLinea() {
        let limpio = SaneadorDiagnostico.sanear(
            String(repeating: "fallo\n", count: 200), maximo: 50)
        XCTAssertLessThanOrEqual(limpio.count, 51)
        XCTAssertFalse(limpio.contains("\n"))
    }

    func testInformeSinSecretosYConUltimaSincronizacion() {
        let fecha = Date(timeIntervalSince1970: 1_700_000_000)
        let informe = InformeSaludConexiones(
            generado: fecha.addingTimeInterval(180),
            plataforma: "iPhone",
            versionApp: "1.0 (1)",
            marcas: [
                SaludMarca(
                    marca: .tapo, estado: .conectado, configurada: true,
                    dispositivos: [
                        ProviderDevice(provider: .tapo, id: "a", name: "Luz",
                                       isOnline: true),
                        ProviderDevice(provider: .tapo, id: "b", name: "Enchufe",
                                       isOnline: false),
                    ],
                    foto: FotoSaludMarca(ultimaSincronizacion: fecha)),
                SaludMarca(
                    marca: .ring,
                    estado: .error("timeout token=secreto123"),
                    configurada: true,
                    foto: FotoSaludMarca(fallosSeguidos: 2)),
                SaludMarca(marca: .aqara, estado: .desconectado,
                           configurada: false),
            ],
            casas: 1, habitaciones: 3, dispositivosSinAsignar: 1)
        let texto = informe.texto()
        XCTAssertFalse(texto.contains("secreto123"))
        XCTAssertTrue(texto.contains("Tapo (tapo): Conectado"))
        XCTAssertTrue(texto.contains("hace 3 min"))
        XCTAssertTrue(texto.contains("Fallos seguidos: 2"))
        XCTAssertTrue(texto.contains("Aqara (aqara): Sin conectar"))
        XCTAssertEqual(informe.conectadas, 1)
        XCTAssertEqual(informe.conProblemas, 1)
    }

    func testDetalleYSingular() {
        let salud = SaludMarca(
            marca: .tapo, estado: .conectado, configurada: true,
            dispositivos: [
                ProviderDevice(provider: .tapo, id: "a", name: "Luz",
                               isOnline: true),
            ],
            foto: FotoSaludMarca(fallosSeguidos: 1))
        XCTAssertTrue(salud.textoDetalle.contains(
            "1 dispositivo (1 en línea, 0 sin conexión)"))
        XCTAssertTrue(salud.textoDetalle.contains("1 fallo seguido"))
        XCTAssertFalse(salud.textoDetalle.contains("1 dispositivos"))
        XCTAssertFalse(salud.textoDetalle.contains("1 fallos"))
        // Con un fallo seguido la marca pide atención, no «todo conectado».
        let conFallo = InformeSaludConexiones(
            plataforma: "iPhone", versionApp: "1.0 (1)", marcas: [salud])
        XCTAssertEqual(conFallo.resumen,
                       "1 de 1 marca conectada · 1 con algo pendiente")
        let limpia = SaludMarca(
            marca: .tapo, estado: .conectado, configurada: true,
            dispositivos: [
                ProviderDevice(provider: .tapo, id: "a", name: "Luz",
                               isOnline: true),
            ])
        let informe = InformeSaludConexiones(
            plataforma: "iPhone", versionApp: "1.0 (1)", marcas: [limpia])
        XCTAssertEqual(informe.resumen, "Todo conectado · 1 dispositivo")
    }

    func testNivelSinCuentaNoEsError() {
        let salud = SaludMarca(
            marca: .xiaomi, estado: .error("sin sesión"), configurada: false)
        XCTAssertEqual(salud.nivel, .sinConectar)
        XCTAssertNil(salud.errorSaneado)
    }

    func testAntiguedad() {
        let ahora = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(
            InformeSaludConexiones.textoAntiguedad(
                desde: ahora.addingTimeInterval(-10), ahora: ahora),
            "ahora mismo")
        XCTAssertEqual(
            InformeSaludConexiones.textoAntiguedad(
                desde: ahora.addingTimeInterval(-7200), ahora: ahora),
            "hace 2 h")
        XCTAssertEqual(
            InformeSaludConexiones.textoAntiguedad(
                desde: ahora.addingTimeInterval(-86_400), ahora: ahora),
            "hace 1 día")
    }
}

import XCTest
@testable import HouseCore

/// El plano de Roborock: bloques «rr» sintéticos construidos aquí, el descifrado del
/// protocolo 301 contra un vector generado fuera (gzip + OpenSSL AES-128-CBC) y la
/// creación de la casa con la disposición real. Nada de esto habla con Roborock.
final class RoborockMapaTests: XCTestCase {
    /// Rejilla de 10×6: segmento 16 en un rectángulo (columnas 1–4, filas 1–3),
    /// segmento 17 en L (columnas 6–8, filas 1–4, sin la esquina inferior derecha),
    /// una pared, suelo sin segmentar (255) y suelo sin clasificar (7).
    private let rrHex = "727214000000000000000000000000000000000001000800080000000a28000005140000020018003c00000064000000c8000000060000000a0000000100000000ff000000000787878787008f8f8f000087878787008f8f8f000087878787008f0000000000000000008f00000000000000000000000000080008000c00000004290000501400005a00000009000a00100000000100e803e803d007e803d007d007e803d007"

    private func mapa() throws -> RoborockMapa {
        try RoborockMapa.analizar(try XCTUnwrap(RoborockProtocol.data(hex: rrHex)))
    }

    func testAnalizaBloquesBaseRobotYZonas() throws {
        let mapa = try mapa()
        XCTAssertEqual(mapa.ancho, 10)
        XCTAssertEqual(mapa.alto, 6)
        XCTAssertEqual(mapa.izquierda, 200)
        XCTAssertEqual(mapa.arriba, 100)
        XCTAssertEqual(mapa.rejilla.count, 60)
        XCTAssertEqual(mapa.base, RoborockMapa.Punto(x: 10250, y: 5125))
        XCTAssertEqual(mapa.robot, RoborockMapa.Punto(x: 10500, y: 5200, angulo: 90))
        XCTAssertEqual(mapa.zonas.count, 1)
        XCTAssertEqual(mapa.zonas.first?.tipo, 9)
        XCTAssertEqual(mapa.zonas.first?.puntos.first, RoborockMapa.Punto(x: 1000, y: 1000))
        XCTAssertEqual(mapa.zonas.first?.puntos.count, 4)
    }

    func testSegmentosCajaCentroideYSuperficie() throws {
        let mapa = try mapa()
        XCTAssertEqual(mapa.segmentos.map(\.id), [16, 17])

        let salon = try XCTUnwrap(mapa.segmentos.first { $0.id == 16 })
        XCTAssertEqual(salon.columna, 1)
        XCTAssertEqual(salon.fila, 1)
        XCTAssertEqual(salon.anchoCeldas, 4)
        XCTAssertEqual(salon.altoCeldas, 3)
        XCTAssertEqual(salon.celdas, 12)
        XCTAssertEqual(salon.area, 0.03, accuracy: 0.0001) // 12 celdas de 50 mm
        XCTAssertEqual(salon.centroideColumna, 2.5, accuracy: 0.001)
        XCTAssertEqual(salon.centroideFila, 2.0, accuracy: 0.001)
        // Rectángulo del plano en metros, con la Y invertida (alto de rejilla 6).
        XCTAssertEqual(salon.rect(altoRejilla: mapa.alto), [0.05, 0.1, 0.2, 0.15])

        let cocina = try XCTUnwrap(mapa.segmentos.first { $0.id == 17 })
        XCTAssertEqual(cocina.celdas, 8) // la L: 3×2 + 2, sin la esquina
        XCTAssertEqual(cocina.anchoCeldas, 3)
        XCTAssertEqual(cocina.altoCeldas, 4)
        XCTAssertEqual(cocina.rect(altoRejilla: mapa.alto), [0.3, 0.05, 0.15, 0.2])
    }

    func testContornoSimplificado() throws {
        let mapa = try mapa()
        let salon = try XCTUnwrap(mapa.segmentos.first { $0.id == 16 })
        // Un rectángulo: cuatro esquinas en metros, con la Y ya invertida.
        XCTAssertEqual(salon.contorno.count, 4)
        XCTAssertEqual(Set(salon.contorno.map { "\($0[0]),\($0[1])" }),
                       ["0.05,0.25", "0.25,0.25", "0.25,0.1", "0.05,0.1"])

        let cocina = try XCTUnwrap(mapa.segmentos.first { $0.id == 17 })
        // Una L: seis esquinas, incluida la del entrante.
        XCTAssertEqual(cocina.contorno.count, 6)
        XCTAssertTrue(cocina.contorno.contains([0.35, 0.15]))
    }

    func testMapaSinSegmentarNoInventaEstancias() throws {
        // Solo suelo sin segmentar (255) y paredes: ningún segmento.
        var rejilla = [UInt8](repeating: 255, count: 12)
        rejilla[0] = 1
        let segmentos = RoborockMapa.segmentos(rejilla: rejilla, ancho: 4, alto: 3)
        XCTAssertTrue(segmentos.isEmpty)
    }

    func testErroresClaros() {
        XCTAssertThrowsError(try RoborockMapa.analizar(Data([0x72]))) { error in
            XCTAssertEqual(error as? RoborockMapa.ErrorMapa, .corto)
        }
        XCTAssertThrowsError(try RoborockMapa.analizar(Data(repeating: 0, count: 20))) { error in
            XCTAssertEqual(error as? RoborockMapa.ErrorMapa, .cabecera)
        }
        // Cabecera «rr» sin bloque de imagen.
        var sinImagen = Data("rr".utf8)
        sinImagen.append(contentsOf: [20, 0])
        sinImagen.append(Data(count: 16))
        XCTAssertThrowsError(try RoborockMapa.analizar(sinImagen)) { error in
            XCTAssertEqual(error as? RoborockMapa.ErrorMapa, .sinImagen)
        }
    }

    /// Vector del transporte 301 generado fuera de Swift: cabecera de 24 bytes con el
    /// identificador 12345, cuerpo AES-128-CBC (clave = nonce 00…0f, IV cero, PKCS#7)
    /// de un gzip con el mismo «rr» sintético de arriba.
    func testDescifraYDescomprimeElProtocolo301() throws {
        let cargaHex = "454e44504f494e54000000000000000039300000000000004710b9d50250add45223f877f791bf38e1f625a11b24eed9be99f32ceb73f626c20684b2b29ce76c5cf34fbfe945b8fe4630e806eb284c0c71760ba848627f2948c37e500e18085ddfb67282340ed17707c2be602df0869c12129a9b9081d95262d58db9255c7ab9c84517fd664c8af4"
        let carga = try XCTUnwrap(RoborockProtocol.data(hex: cargaHex))
        XCTAssertEqual(RoborockMapa.identificadorPeticion(carga301: carga), 12345)
        let nonce = Data((0..<16).map { UInt8($0) })
        let datos = try RoborockMapa.datosRR(carga301: carga, nonce: nonce)
        XCTAssertEqual(RoborockProtocol.hex(datos), rrHex)
        XCTAssertEqual(try RoborockMapa.analizar(datos).segmentos.map(\.id), [16, 17])

        // Con otro nonce no hay plano: el error es claro, no un mapa a medias.
        XCTAssertThrowsError(try RoborockMapa.datosRR(carga301: carga, nonce: Data(count: 16)))
        XCTAssertThrowsError(try RoborockMapa.datosRR(carga301: carga.prefix(10), nonce: nonce))
    }

    func testCrearCasaConLaDisposicionReal() throws {
        let mapa = try mapa()
        let habitaciones = mapa.segmentos.map { segmento in
            PropuestaHabitaciones.HabitacionConPlano(
                nombre: segmento.id == 16 ? "Salón" : "Cocina",
                dispositivos: segmento.id == 16
                    ? [["service": "hue", "id": "luz-1", "name": "Lámpara", "kind": "light"]]
                    : [],
                rect: segmento.rect(altoRejilla: mapa.alto),
                poligono: segmento.contorno,
                origen: ["service": "roborock", "duid": "robot-1", "segment": segmento.id])
        }
        let plan = PropuestaHabitaciones.crearPlano(nombre: "Casa", habitacionesConPlano: habitaciones)
        let rooms = try XCTUnwrap(plan["rooms"] as? [[String: Any]])
        XCTAssertEqual(rooms.count, 2)

        // La casa se traslada al origen: el salón, que estaba en x=0,05, nace en x=0,
        // y la cocina conserva su sitio relativo a la derecha y más al fondo.
        let salon = try XCTUnwrap(rooms.first { $0["name"] as? String == "Salón" })
        XCTAssertEqual((salon["rect"] as? [NSNumber])?.map(\.doubleValue), [0, 0.05, 0.2, 0.15])
        XCTAssertEqual(salon["approxRect"] as? Bool, true)
        XCTAssertEqual((salon["polygon"] as? [[NSNumber]])?.count, 4)
        let origen = try XCTUnwrap(salon["source"] as? [String: Any])
        XCTAssertEqual(origen["service"] as? String, "roborock")
        XCTAssertEqual(origen["duid"] as? String, "robot-1")
        XCTAssertEqual((origen["segment"] as? NSNumber)?.intValue, 16)

        let cocina = try XCTUnwrap(rooms.first { $0["name"] as? String == "Cocina" })
        XCTAssertEqual((cocina["rect"] as? [NSNumber])?.map(\.doubleValue), [0.25, 0, 0.15, 0.2])
        XCTAssertEqual((cocina["polygon"] as? [[NSNumber]])?.count, 6)

        // La luz del salón nace enlazada dentro de su habitación, como en la propuesta.
        let lights = try XCTUnwrap(plan["lights"] as? [[String: Any]])
        XCTAssertEqual(lights.count, 1)
        XCTAssertEqual(lights.first?["room"] as? String, salon["id"] as? String)
        XCTAssertEqual((lights.first?["link"] as? [String: Any])?["service"] as? String, "hue")
    }

    func testNormalizarQuitaMuebleYEstrias() {
        // Rectángulo 4x3 con un mueble pegado abajo (entrante 0,8x0,5) y estría.
        let crudo: [[Double]] = [[0,0],[1.6,0],[1.6,0.5],[2.4,0.5],[2.4,0],[4,0],[4,3],[0.05,3],[0,2.9]]
        let recto = RoborockMapa.normalizar(crudo)
        XCTAssertLessThan(recto.count, crudo.count)
        XCTAssertFalse(recto.contains { $0[1] == 0.5 })
    }

    func testDispositivosDeLaPropuestaPorNombre() {
        let propuesta = PropuestaHabitaciones.agrupar(dispositivos: [
            ["service": "hue", "id": "1", "name": "Lámpara", "kind": "light", "room": "SALÓN"],
            ["service": "hue", "id": "2", "name": "Foco", "kind": "light", "room": "Cocina"],
        ])
        XCTAssertEqual(propuesta.dispositivos(enHabitacion: "Salón").count, 1)
        XCTAssertEqual(propuesta.dispositivos(enHabitacion: "Baño").count, 0)
    }
}

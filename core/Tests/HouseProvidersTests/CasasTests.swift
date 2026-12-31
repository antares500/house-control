import XCTest
@testable import HouseProviders

final class CasasTests: XCTestCase {
    private func dispositivo(
        _ proveedor: ProviderID,
        _ id: String,
        casa: String? = nil,
        habitacion: String? = nil
    ) -> ProviderDevice {
        ProviderDevice(
            provider: proveedor, id: id, name: id,
            homeName: casa, roomName: habitacion
        )
    }

    /// Una casa de House Control con dispositivos de marcas distintas y lo
    /// no asignado en «Sin asignar».
    func testCasaMultifabricanteYSinAsignar() {
        var organizacion = OrganizacionCasas()
        let casa = organizacion.crearCasa(nombre: "Casa principal")
        let salon = organizacion.crearHabitacion(
            casaID: casa.id, nombre: "Salón"
        )!
        let luz = dispositivo(.tapo, "luz-1")
        let sensor = dispositivo(.aqara, "sensor-1")
        let caldera = dispositivo(.fourHeat, "caldera-1")
        let suelto = dispositivo(.ring, "timbre-1")
        XCTAssertTrue(organizacion.asignar(luz, aCasa: casa.id, habitacionID: salon.id))
        XCTAssertTrue(organizacion.asignar(sensor, aCasa: casa.id, habitacionID: salon.id))
        XCTAssertTrue(organizacion.asignar(caldera, aCasa: casa.id))

        let todos = [luz, sensor, caldera, suelto]
        XCTAssertEqual(
            organizacion.dispositivos(enCasa: casa.id, de: todos).map(\.id),
            ["luz-1", "sensor-1", "caldera-1"]
        )
        XCTAssertEqual(
            organizacion.dispositivos(enHabitacion: salon.id, de: todos).count, 2
        )
        XCTAssertEqual(
            organizacion.sinAsignar(de: todos).map(\.id), ["timbre-1"]
        )
        XCTAssertEqual(OrganizacionCasas.sinAsignar, "Sin asignar")
    }

    /// Importar del proveedor es solo propuesta: no pisa lo organizado ni
    /// duplica al repetir; unir y mover no toca cuentas de proveedor.
    func testImportarPropuestaUnirYMover() {
        var organizacion = OrganizacionCasas()
        let deXiaomi = [
            dispositivo(.xiaomi, "de|luz-1", casa: "Casa Xiaomi", habitacion: "Salón"),
            dispositivo(.xiaomi, "sg|luz-1", casa: "Casa Singapur", habitacion: "Salón")
        ]
        organizacion.importarPropuesta(de: deXiaomi)
        XCTAssertEqual(organizacion.casas.count, 2)
        XCTAssertEqual(organizacion.habitaciones.count, 2)

        // Repetir la importación no duplica nada.
        organizacion.importarPropuesta(de: deXiaomi)
        XCTAssertEqual(organizacion.casas.count, 2)
        XCTAssertEqual(organizacion.habitaciones.count, 2)

        // El usuario une ambas casas en una suya y renombra.
        let destino = organizacion.casas[0]
        let absorbida = organizacion.casas[1]
        XCTAssertTrue(organizacion.unirCasas(
            destinoID: destino.id, absorbidaID: absorbida.id
        ))
        organizacion.renombrarCasa(id: destino.id, nombre: "Mi casa")
        XCTAssertEqual(organizacion.casas.map(\.nombre), ["Mi casa"])
        XCTAssertEqual(
            organizacion.dispositivos(enCasa: destino.id, de: deXiaomi).count, 2
        )

        // Reimportar no deshace la unión ni pisa la asignación del usuario.
        organizacion.importarPropuesta(de: deXiaomi)
        XCTAssertEqual(organizacion.casas.count, 1)

        // Mover a otra casa y desasignar.
        let segunda = organizacion.crearCasa(nombre: "Segunda residencia")
        XCTAssertTrue(organizacion.asignar(deXiaomi[0], aCasa: segunda.id))
        XCTAssertEqual(
            organizacion.asignacion(de: deXiaomi[0])?.casaID, segunda.id
        )
        organizacion.desasignar(ClaveDispositivo(deXiaomi[0]))
        XCTAssertNil(organizacion.asignacion(de: deXiaomi[0]))
    }

    /// Persistencia Codable con identificadores estables y clave con región.
    func testPersistenciaCodable() throws {
        var organizacion = OrganizacionCasas()
        let casa = organizacion.crearCasa(nombre: "Casa")
        let habitacion = organizacion.crearHabitacion(
            casaID: casa.id, nombre: "Cocina"
        )!
        let luz = dispositivo(.xiaomi, "de|luz-1")
        organizacion.asignar(luz, aCasa: casa.id, habitacionID: habitacion.id)

        let data = try JSONEncoder().encode(organizacion)
        let restored = try JSONDecoder().decode(
            OrganizacionCasas.self, from: data
        )
        XCTAssertEqual(restored, organizacion)
        XCTAssertEqual(
            ClaveDispositivo(texto: "xiaomi|de|luz-1"),
            ClaveDispositivo(luz)
        )
        // Borrar la casa deja el dispositivo sin asignar, sin borrarlo.
        var copia = restored
        copia.borrarCasa(id: casa.id)
        XCTAssertTrue(copia.casas.isEmpty)
        XCTAssertNil(copia.asignacion(de: luz))
    }

    /// Enlazar a un plano es opcional y persistente; desenlazar no
    /// borra la casa ni las asignaciones.
    func testEnlacePlanoOpcional() throws {
        var organizacion = OrganizacionCasas()
        let casa = organizacion.crearCasa(nombre: "Casa Ring")
        XCTAssertNil(organizacion.casa(id: casa.id)?.planoID)
        organizacion.enlazarCasa(id: casa.id, planoID: "custom")
        let data = try JSONEncoder().encode(organizacion)
        let restored = try JSONDecoder().decode(
            OrganizacionCasas.self, from: data)
        XCTAssertEqual(restored.casa(id: casa.id)?.planoID, "custom")
        var copia = restored
        copia.enlazarCasa(id: casa.id, planoID: nil)
        XCTAssertNil(copia.casa(id: casa.id)?.planoID)
        XCTAssertEqual(copia.casas.count, 1)
    }

    /// El singular se dice bien en todas partes: «1 dispositivo»,
    /// nunca «1 dispositivos».
    func testTextoCantidadDispositivos() {
        XCTAssertEqual(textoCantidadDispositivos(0), "0 dispositivos")
        XCTAssertEqual(textoCantidadDispositivos(1), "1 dispositivo")
        XCTAssertEqual(textoCantidadDispositivos(2), "2 dispositivos")
        XCTAssertEqual(
            textoCantidadDispositivos(1, asignados: true),
            "1 dispositivo asignado")
        XCTAssertEqual(
            textoCantidadDispositivos(3, asignados: true),
            "3 dispositivos asignados")
    }

    /// La espera de bloqueo/reenvío también: «1 segundo», nunca
    /// «1 segundos».
    func testTextoCantidadSegundos() {
        XCTAssertEqual(textoCantidadSegundos(0), "0 segundos")
        XCTAssertEqual(textoCantidadSegundos(1), "1 segundo")
        XCTAssertEqual(textoCantidadSegundos(2), "2 segundos")
        XCTAssertEqual(textoCantidadSegundos(60), "60 segundos")
    }
}

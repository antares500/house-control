import XCTest
@testable import HouseCore

/// La propuesta de habitaciones: agrupar lo que ya saben las cuentas conectadas y crear el
/// plano desde las habitaciones aceptadas, sin interfaz de por medio.
final class PropuestaHabitacionesTests: XCTestCase {
    private func dispositivo(_ servicio: String, _ id: String, _ nombre: String,
                             tipo: String = "light", habitacion: String? = nil,
                             casa: String? = nil) -> [String: Any] {
        var dispositivo: [String: Any] = ["service": servicio, "id": id, "name": nombre, "kind": tipo]
        if let habitacion { dispositivo["room"] = habitacion }
        if let casa { dispositivo["homeName"] = casa }
        return dispositivo
    }

    func testAgrupaSinDistinguirMayusculasNiAcentos() {
        let propuesta = PropuestaHabitaciones.agrupar(dispositivos: [
            dispositivo("hue", "h1", "Techo", habitacion: "Salón"),
            dispositivo("homeassistant", "light.sofa", "Sofá", habitacion: "salon"),
            dispositivo("hue", "h2", "Encimera", habitacion: "COCINA"),
            dispositivo("homebridge", "b1", "Nevera", habitacion: "Cocina"),
        ])
        XCTAssertEqual(propuesta.habitaciones.map(\.nombre), ["COCINA", "Salón"])
        let salon = propuesta.habitaciones.first { $0.nombre == "Salón" }
        XCTAssertEqual(salon?.dispositivos.count, 2)
        XCTAssertEqual(salon?.servicios, ["hue", "homeassistant"])
        XCTAssertEqual(salon?.enlazables, 2)
        XCTAssertTrue(propuesta.sinAsignar.isEmpty)
    }

    func testQuitaElPrefijoDeCasaDeAppleHome() {
        let propuesta = PropuestaHabitaciones.agrupar(dispositivos: [
            dispositivo("homekit", "k1", "Techo", habitacion: "Casa de Andrés · Cocina", casa: "Casa de Andrés"),
            dispositivo("homekit", "k2", "Espejo", habitacion: "Casa de Andrés · Baño"),
            dispositivo("hue", "h1", "Encimera", habitacion: "cocina"),
            // En otro servicio el «·» es parte del nombre y se respeta entero.
            dispositivo("homeassistant", "light.x", "X", habitacion: "Cocina · planta baja"),
        ])
        XCTAssertEqual(propuesta.nombreCasaSugerido, "Casa de Andrés")
        XCTAssertEqual(propuesta.habitaciones.map(\.nombre), ["Baño", "Cocina", "Cocina · planta baja"])
        XCTAssertEqual(propuesta.habitaciones.first { $0.nombre == "Cocina" }?.dispositivos.count, 2)
    }

    func testProveedorFuturoConRoomNameYHomeName() {
        // Así entrarán los dispositivos de HouseProviders cuando tengan interfaz: su
        // `roomName`/`homeName` se agrupan igual que el `room` de los servicios de hoy.
        var dispositivo = dispositivo("aqara", "a1", "Sensor", tipo: "sensor")
        dispositivo["roomName"] = "Dormitorio"
        dispositivo["homeName"] = "Mi piso"
        let propuesta = PropuestaHabitaciones.agrupar(dispositivos: [dispositivo])
        XCTAssertEqual(propuesta.habitaciones.map(\.nombre), ["Dormitorio"])
        XCTAssertEqual(propuesta.habitaciones.first?.servicios, ["aqara"])
        XCTAssertEqual(propuesta.habitaciones.first?.enlazables, 0)
        XCTAssertEqual(propuesta.nombreCasaSugerido, "Mi piso")
    }

    func testHabitacionesDeRoborockAunqueEstenVacias() {
        var aspiradora = dispositivo("roborock", "r1", "Robot", tipo: "vacuum")
        aspiradora["features"] = ["rooms": [["id": "16", "name": "Cocina"],
                                            ["id": "17", "name": "Dormitorio"]]]
        let propuesta = PropuestaHabitaciones.agrupar(dispositivos: [
            aspiradora,
            dispositivo("hue", "h1", "Encimera", habitacion: "cocina"),
        ])
        XCTAssertEqual(propuesta.habitaciones.map(\.nombre), ["Cocina", "Dormitorio"])
        let dormitorio = propuesta.habitaciones.first { $0.nombre == "Dormitorio" }
        XCTAssertEqual(dormitorio?.dispositivos.count, 0)
        XCTAssertEqual(dormitorio?.servicios, ["roborock"])
        // La aspiradora en sí no tiene habitación: queda visible en «Sin asignar».
        XCTAssertEqual(propuesta.sinAsignar.map { $0["id"] as? String }, ["r1"])
    }

    func testSinAsignarYDuplicados() {
        let propuesta = PropuestaHabitaciones.agrupar(dispositivos: [
            dispositivo("smartlife", "s1", "Lámpara"),
            dispositivo("smartlife", "s1", "Lámpara"), // listado dos veces: cuenta una
            dispositivo("tv", "t1", "Tele", tipo: "tv", habitacion: "  "),
            dispositivo("hue", "h1", "Techo", habitacion: "Salón"),
        ])
        XCTAssertEqual(propuesta.habitaciones.map(\.nombre), ["Salón"])
        XCTAssertEqual(propuesta.sinAsignar.map { $0["id"] as? String }, ["s1", "t1"])
    }

    func testCrearPlanoEnFilasDeTresConDispositivosEnlazados() throws {
        let nombres = ["Salón", "Cocina", "Baño", "Dormitorio", "Estudio", "Pasillo", "Terraza"]
        let plano = PropuestaHabitaciones.crearPlano(nombre: "Mi casa", habitaciones: nombres.map { nombre in
            (nombre: nombre, dispositivos: [
                dispositivo("hue", "h-\(nombre)", "Techo de \(nombre)", habitacion: nombre),
                dispositivo("homeassistant", "climate.\(nombre)", "Aire de \(nombre)", tipo: "ac", habitacion: nombre),
                dispositivo("hue", "s-\(nombre)", "Sensor de \(nombre)", tipo: "sensor", habitacion: nombre),
            ])
        })
        let editor = PlanEditor(plan: plano)
        XCTAssertEqual(editor.name, "Mi casa")
        // Sin la habitación inicial de la casa vacía: solo las aceptadas.
        XCTAssertEqual(editor.rooms.map(\.name), nombres)
        let rects = (plano["rooms"] as! [[String: Any]]).map { ($0["rect"] as! [NSNumber]).map(\.doubleValue) }
        XCTAssertEqual(rects.map { $0[0] }, [0, 4.2, 8.4, 0, 4.2, 8.4, 0]) // filas de tres
        XCTAssertEqual(rects.map { $0[1] }, [0, 0, 0, 3.6, 3.6, 3.6, 7.2])
        // Luces y aires quedan colocados y enlazados; los sensores no entran todavía.
        XCTAssertEqual(editor.items.count, nombres.count * 2)
        XCTAssertTrue(editor.items.allSatisfy { $0.link != nil })
        _ = try PlanStore.validate(PlanStore.encode(plano))
    }

    func testCrearPlanoSinHabitacionesEsLaCasaVacia() {
        let plano = PropuestaHabitaciones.crearPlano(nombre: "Mi casa", habitaciones: [])
        XCTAssertEqual(PlanEditor(plan: plano).rooms.map(\.name), ["Living room"])
    }
}

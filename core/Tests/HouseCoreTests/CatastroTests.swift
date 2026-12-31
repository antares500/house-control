import XCTest
@testable import HouseCore

/// Cartografía pública: análisis puro con datos de ejemplo, sin red.
final class CatastroTests: XCTestCase {

    func testReferencia() {
        XCTAssertEqual(Catastro.normalizarReferencia(" 5225043de7052n "), "5225043DE7052N")
        XCTAssertNil(Catastro.normalizarReferencia("calle mayor"))
        XCTAssertTrue(Catastro.pareceReferencia("5225043DE7052N0001PQ"))
        XCTAssertFalse(Catastro.pareceReferencia("Calle Mayor 2"))
    }

    func testCandidatos() {
        // Recorte de la respuesta real de CartoCiudad para Plaza de Cibeles 1,
        // Madrid: el municipio viene en «muni»/«poblacion», no «municipality».
        let json = """
        [{"address":"PLAZA CIBELES 1, Madrid","muni":"Madrid","poblacion":"Madrid",
          "postalCode":"28014","lat":40.41897093930806,"lng":-3.692142764863085,
          "refCatastral":"1446401VK4714E"}]
        """
        let candidatos = Catastro.analizarCandidatos(Data(json.utf8))
        XCTAssertEqual(candidatos.count, 1)
        XCTAssertEqual(candidatos[0].municipio, "Madrid")
        XCTAssertEqual(candidatos[0].codigoPostal, "28014")
        XCTAssertEqual(candidatos[0].referencia, "1446401VK4714E")
        XCTAssertEqual(candidatos[0].punto?.lat ?? 0, 40.41897093930806, accuracy: 0.0000001)
    }

    func testParcelaYEdificiosGML() {
        let gml = """
        <cp:CadastralParcel><gml:posList>40.419432 -3.691323 40.419400 -3.691300 40.419350 -3.691350 40.419432 -3.691323</gml:posList></cp:CadastralParcel>
        """
        XCTAssertEqual(Catastro.analizarParcela(Data(gml.utf8)).count, 4)
        // Recorte del GML BU real de esa parcela: la geometría va en
        // BuildingGeometry y los metadatos tras ella; officialArea y
        // dateOfConstruction son elementos complejos (value/beginning) y
        // numberOfFloorsAboveGround viene xsi:nil en origen.
        let bu = """
        <wfs:member><bu-ext2d:Building gml:id="ES.SDGC.BU.1446401VK4714E">
        <bu-ext2d:geometry><bu-core2d:BuildingGeometry><bu-core2d:geometry>
        <gml:Polygon><gml:exterior><gml:LinearRing>
        <gml:posList>40.419432 -3.691323 40.419400 -3.691300 40.419350 -3.691350 40.419432 -3.691323</gml:posList>
        </gml:LinearRing></gml:exterior></gml:Polygon>
        </bu-core2d:geometry></bu-core2d:BuildingGeometry></bu-ext2d:geometry>
        <bu-ext2d:currentUse>4_1_office</bu-ext2d:currentUse>
        <bu-ext2d:numberOfFloorsAboveGround xsi:nil="true" nilReason="unpopulated"/>
        <bu-ext2d:officialArea><bu-ext2d:OfficialArea>
        <bu-ext2d:value uom="m2">52949</bu-ext2d:value>
        </bu-ext2d:OfficialArea></bu-ext2d:officialArea>
        <bu-core2d:dateOfConstruction><bu-core2d:DateOfEvent>
        <bu-core2d:beginning>1975-01-01T00:00:00</bu-core2d:beginning>
        </bu-core2d:DateOfEvent></bu-core2d:dateOfConstruction>
        </bu-ext2d:Building></wfs:member>
        """
        let edificios = Catastro.analizarEdificios(Data(bu.utf8))
        XCTAssertEqual(edificios.count, 1)
        XCTAssertEqual(edificios[0].contorno.count, 4)
        XCTAssertNil(edificios[0].plantas)
        XCTAssertEqual(edificios[0].superficie, 52949)
        XCTAssertEqual(edificios[0].uso, "Oficinas")
        XCTAssertEqual(edificios[0].ano, 1975)
    }

    func testEntornoOSM() {
        let json = """
        {"elements":[
          {"type":"way","tags":{"highway":"residential","name":"Calle Mayor"},
           "geometry":[{"lat":39.47,"lon":-0.37},{"lat":39.471,"lon":-0.37}]},
          {"type":"way","tags":{"building":"yes","building:levels":"4"},
           "geometry":[{"lat":39.47,"lon":-0.37},{"lat":39.47,"lon":-0.369},{"lat":39.471,"lon":-0.369}]},
          {"type":"node","tags":{"natural":"tree"},"lat":39.4705,"lon":-0.3695}
        ]}
        """
        let entorno = Catastro.analizarEntorno(Data(json.utf8))
        XCTAssertEqual(entorno.calles.first?.nombre, "Calle Mayor")
        XCTAssertEqual(entorno.vecinos.first?.plantas, 4)
        XCTAssertEqual(entorno.arboles.count, 1)
    }

    func testContornoNoPisaLoDibujado() {
        var casa = Catastro.CasaCompleta(referencia: "5225043DE7052N")
        casa.parcela = [
            .init(lat: 39.4700, lon: -0.3700), .init(lat: 39.4700, lon: -0.3698),
            .init(lat: 39.4702, lon: -0.3698), .init(lat: 39.4700, lon: -0.3700),
        ]
        let actual = PlanEditor.blank(name: "Mi casa")
        let plan = Catastro.planoConContorno(actual: actual, nombre: "Mi casa", casa: casa)
        let habitaciones = plan?["rooms"] as? [[String: Any]]
        XCTAssertEqual(habitaciones?.count, 2)
        XCTAssertEqual(habitaciones?.first?["name"] as? String, "Salón")
        XCTAssertEqual(habitaciones?.last?["name"] as? String, "Contorno catastral")
        // Sin casa previa nace solo con el contorno.
        let nuevo = Catastro.planoConContorno(actual: nil, nombre: "Nueva", casa: casa)
        XCTAssertEqual((nuevo?["rooms"] as? [[String: Any]])?.count, 1)
    }

    func testViviendasPisoPuertaYCasaUnica() {
        let bloque = """
        <consulta_dnp><lrcdnp>
        <rcdnp><rc><pc1>5225043</pc1><pc2>DE7052N</pc2><car>0001</car><cc1>A</cc1><cc2>B</cc2></rc>
        <dt><locs><lous><lourb><loint><es>1</es><pt>03</pt><pu>A</pu></loint></lourb></lous></locs></dt>
        <debi><luso>Vivienda</luso><sfc>92</sfc></debi></rcdnp>
        <rcdnp><rc><pc1>5225043</pc1><pc2>DE7052N</pc2><car>0002</car><cc1>C</cc1><cc2>D</cc2></rc>
        <dt><locs><lous><lourb><loint><es>1</es><pt>03</pt><pu>B</pu></loint></lourb></lous></locs></dt>
        <debi><luso>Vivienda</luso><sfc>88</sfc></debi></rcdnp>
        <rcdnp><rc><pc1>5225043</pc1><pc2>DE7052N</pc2><car>0003</car><cc1>E</cc1><cc2>F</cc2></rc>
        <debi><luso>Almacén-Estacionamiento</luso><sfc>12</sfc></debi></rcdnp>
        </lrcdnp></consulta_dnp>
        """
        let viviendas = Catastro.analizarViviendas(Data(bloque.utf8))
        XCTAssertEqual(viviendas.count, 2)
        XCTAssertEqual(viviendas.first?.etiqueta,
                       "Escalera 1 · Planta 03 · Puerta A")
        XCTAssertEqual(viviendas.first?.numeroPlanta, 3)
        let unica = """
        <consulta_dnp><lrcdnp><rcdnp>
        <rc><pc1>5225043</pc1><pc2>DE7052N</pc2><car>0001</car><cc1>A</cc1><cc2>B</cc2></rc>
        <debi><luso>Vivienda</luso><sfc>140</sfc></debi>
        </rcdnp></lrcdnp></consulta_dnp>
        """
        XCTAssertEqual(Catastro.analizarViviendas(Data(unica.utf8))
            .first?.etiqueta, "Casa única")
    }

    func testPropuestaHabitacionesPorSuperficie() {
        XCTAssertEqual(Catastro.habitacionesPropuestas(superficie: 40),
                       ["Salón", "Cocina", "Dormitorio", "Baño"])
        XCTAssertTrue(Catastro.habitacionesPropuestas(superficie: 92)
            .contains("Dormitorio 3"))
        XCTAssertTrue(Catastro.habitacionesPropuestas(superficie: 200)
            .contains("Terraza"))
    }

    func testPlanoConPropuestaReparteElContorno() {
        var casa = Catastro.CasaCompleta(referencia: "5225043DE7052N")
        casa.parcela = [
            .init(lat: 39.4700, lon: -0.3700), .init(lat: 39.4700, lon: -0.3698),
            .init(lat: 39.4702, lon: -0.3698), .init(lat: 39.4702, lon: -0.3700),
        ]
        let nombres = ["Salón", "Cocina", "Dormitorio", "Baño"]
        let plan = Catastro.planoConPropuesta(
            actual: nil, nombre: "Mi casa", casa: casa,
            habitaciones: nombres, superficieVivienda: 80)
        let habitaciones = plan?["rooms"] as? [[String: Any]] ?? []
        // Las estancias pedidas más el pasillo que las cose.
        XCTAssertEqual(habitaciones.compactMap { $0["name"] as? String },
                       nombres + ["Pasillo"])
        // El reparto suma la superficie de la vivienda, no la huella
        // (menos los chaflanes de las esquinas).
        func areaPoligono(_ puntos: [[NSNumber]]) -> Double {
            var suma = 0.0
            for i in puntos.indices {
                let a = puntos[i].map(\.doubleValue)
                let b = puntos[(i + 1) % puntos.count].map(\.doubleValue)
                suma += a[0] * b[1] - b[0] * a[1]
            }
            return abs(suma) / 2
        }
        let area = habitaciones.compactMap {
            $0["polygon"] as? [[NSNumber]]
        }.map(areaPoligono).reduce(0, +)
        XCTAssertEqual(area, 80, accuracy: 4)
        // Cada estancia abre al pasillo y el pasillo a la calle.
        let puertas = plan?["openings"] as? [[String: Any]] ?? []
        XCTAssertEqual(puertas.count, nombres.count + 1)
        // Con casa previa entra al este sin pisar lo dibujado.
        let conPrevia = Catastro.planoConPropuesta(
            actual: PlanEditor.blank(name: "Mi casa"), nombre: "Mi casa",
            casa: casa, habitaciones: nombres, superficieVivienda: 80)
        let todas = conPrevia?["rooms"] as? [[String: Any]] ?? []
        XCTAssertEqual(todas.count, nombres.count + 2)
        let minX = todas.dropFirst().compactMap {
            ($0["rect"] as? [NSNumber])?.map(\.doubleValue).first
        }.min() ?? 0
        XCTAssertGreaterThan(minX, 5)
    }

    func testPasillosConFormaYEstanciasPoligonales() {
        let nombres = ["Salón", "Cocina", "Dormitorio", "Dormitorio 2",
                       "Dormitorio 3", "Baño", "Baño 2", "Estudio"]
        // Cada forma: pasillo de una pieza con su contorno (L=6
        // vértices, T=8, U=12, Z=10, Y=10), estancias alrededor sin
        // huecos salvo chaflanes, y alguna no rectangular.
        let verticesPasillo: [Catastro.FormaPasillo: Int] = [
            .recto: 4, .ele: 6, .te: 8, .u: 12, .zeta: 10, .ye: 10,
        ]
        for (forma, vertices) in verticesPasillo {
            let piezas = Catastro.repartoPropuesta(
                habitaciones: nombres, ancho: 12, fondo: 8,
                forma: forma)
            XCTAssertEqual(piezas.count, nombres.count + 1, "\(forma)")
            let pasillo = piezas.first { $0.nombre == "Pasillo" }
            XCTAssertEqual(pasillo?.poligono.count, vertices, "\(forma)")
            let area = piezas.map {
                Catastro.areaPoligono($0.poligono)
            }.reduce(0, +)
            XCTAssertEqual(area, 96, accuracy: 3, "\(forma)")
            XCTAssertTrue(piezas.contains {
                $0.nombre != "Pasillo" && $0.poligono.count != 4
            }, "alguna estancia poligonal en \(forma)")
            // El salón toca esquina con medio hexágono.
            let salon = piezas.first { $0.nombre == "Salón" }
            XCTAssertGreaterThanOrEqual(salon?.poligono.count ?? 0, 5,
                                        "\(forma)")
        }
        // Automática según tamaño y estancias; huella girada igual.
        XCTAssertEqual(Catastro.formaAutomatica(
            habitaciones: 4, ancho: 10, fondo: 8), .ele)
        XCTAssertEqual(Catastro.formaAutomatica(
            habitaciones: 8, ancho: 12, fondo: 8), .ye)
        let girado = Catastro.repartoPropuesta(
            habitaciones: nombres, ancho: 8, fondo: 12, forma: .zeta)
        XCTAssertEqual(girado.count, nombres.count + 1)
        // Si la lista ya trae pasillo, no se duplica.
        let conPasillo = Catastro.repartoPropuesta(
            habitaciones: nombres + ["Pasillo"], ancho: 12, fondo: 8,
            forma: .ele)
        XCTAssertEqual(conPasillo.filter {
            $0.nombre == "Pasillo"
        }.count, 1)
    }

    func testNombreNuncaDireccionNiReferenciaYEntornoEnElPlan() {
        var casa = Catastro.CasaCompleta(
            referencia: "5225043DE7052N",
            direccion: "Calle Mayor 12, 28001 Madrid",
            centro: .init(lat: 40.4168, lon: -3.7038))
        casa.direccionFuente = "CartoCiudad"
        casa.parcela = [
            .init(lat: 40.4167, lon: -3.7039),
            .init(lat: 40.4167, lon: -3.7037),
            .init(lat: 40.4169, lon: -3.7037),
            .init(lat: 40.4169, lon: -3.7039),
        ]
        casa.edificios = [Catastro.Edificio(
            contorno: casa.parcela, plantas: 5, superficie: 900,
            uso: "Residencial", ano: 1960)]
        casa.calles = [Catastro.Calle(
            nombre: "Calle Mayor",
            linea: [.init(lat: 40.4166, lon: -3.7040),
                    .init(lat: 40.4170, lon: -3.7036)])]
        casa.vecinos = [Catastro.Vecino(
            contorno: casa.parcela, altura: nil, plantas: 4)]
        casa.arboles = [.init(lat: 40.4168, lon: -3.7035)]
        let vivienda = Catastro.Vivienda(
            referencia: "5225043DE7052N0001AB", escalera: "1",
            planta: "03", puerta: "A", uso: "Vivienda",
            superficie: 92)

        // Ni la dirección ni la referencia valen como nombre.
        XCTAssertEqual(Catastro.nombrePropio(
            casa.direccion, direccion: casa.direccion,
            referencia: casa.referencia), "Mi casa")
        XCTAssertEqual(Catastro.nombrePropio(
            casa.referencia, direccion: casa.direccion,
            referencia: casa.referencia), "Mi casa")
        XCTAssertEqual(Catastro.nombrePropio(
            "Casa de la abuela", direccion: casa.direccion,
            referencia: casa.referencia), "Casa de la abuela")
        XCTAssertEqual(Catastro.calleDeDireccion(casa.direccion),
                       "Calle Mayor")
        // Un plano antiguo trae la dirección como nombre sin traer
        // `direccion`/`entorno`: se reconoce por su forma. Un nombre
        // de persona con número no se toca.
        XCTAssertEqual(Catastro.nombrePropio(
            "CL EJEMPLO 12, 28001 MADRID"), "Mi casa")
        XCTAssertEqual(Catastro.nombrePropio(
            "Calle de la Luna 3"), "Mi casa")
        XCTAssertEqual(Catastro.nombrePropio("Casa 12"), "Casa 12")
        XCTAssertEqual(Catastro.nombrePropio("Plaza"), "Plaza")

        // Aunque se pida la dirección como nombre, el plano nace
        // con nombre propio y la dirección secundaria; el entorno
        // (calle CartoCiudad/OSM, vecinos, planta y altura) queda
        // guardado para dibujarlo o sobrevolarlo sin repedirlo.
        let plan = Catastro.planoConPropuesta(
            actual: nil, nombre: casa.direccion ?? "",
            casa: casa, habitaciones: ["Salón", "Cocina"],
            superficieVivienda: 92, vivienda: vivienda)
        XCTAssertEqual(plan?["name"] as? String, "Mi casa")
        XCTAssertEqual(plan?["direccion"] as? String, casa.direccion)
        let entorno = plan?["entorno"] as? [String: Any]
        XCTAssertEqual(entorno?["calle"] as? String, "Calle Mayor")
        XCTAssertEqual(entorno?["direccionFuente"] as? String,
                       "CartoCiudad")
        let calles = entorno?["calles"] as? [[String: Any]]
        XCTAssertEqual(calles?.first?["nombre"] as? String,
                       "Calle Mayor")
        XCTAssertFalse((calles?.first?["lineaMetros"]
            as? [[NSNumber]])?.isEmpty ?? true)
        let edificio = entorno?["edificio"] as? [String: Any]
        XCTAssertEqual(edificio?["plantas"] as? Int, 5)
        XCTAssertEqual((edificio?["altura"] as? NSNumber)?.doubleValue,
                       15)
        let vecinos = entorno?["vecinos"] as? [[String: Any]]
        XCTAssertEqual((vecinos?.first?["altura"] as? NSNumber)?
            .doubleValue, 12)
        let guardada = entorno?["vivienda"] as? [String: Any]
        XCTAssertEqual(guardada?["numeroPlanta"] as? Int, 3)
        XCTAssertEqual((guardada?["alturaSobreSuelo"] as? NSNumber)?
            .doubleValue, 9)
        let vuelo = entorno?["vuelo"] as? [String: Any]
        XCTAssertEqual(vuelo?["planta"] as? Int, 3)
        XCTAssertEqual((vuelo?["alturaCamara"] as? NSNumber)?
            .doubleValue, 30)
        // Y el plano lleva «building» para la web (planta de la
        // vivienda, plantas y altura del edificio), que es de
        // donde config.js saca la planta alta sobre la calle.
        let building = plan?["building"] as? [String: Any]
        XCTAssertEqual(building?["floor"] as? Int, 3)
        XCTAssertEqual(building?["floors"] as? Int, 5)
        XCTAssertEqual((building?["height"] as? NSNumber)?.doubleValue,
                       15)
        XCTAssertEqual((building?["floorHeight"] as? NSNumber)?
            .doubleValue, Catastro.alturaPorPlanta)
    }

    /// La dirección como campo secundario de una casa ya
    /// dibujada: no toca las habitaciones, guarda referencia,
    /// edificios y locales del modelo bruto, y el modo elegido
    /// (realista o a ras de tierra) viaja en entorno y building.
    func testDireccionSecundariaYModoEntorno() {
        var casa = Catastro.CasaCompleta(
            referencia: "5225043DE7052N",
            direccion: "Calle Mayor 12, 28001 Madrid",
            centro: .init(lat: 40.4168, lon: -3.7038))
        casa.direccionFuente = "CartoCiudad"
        casa.parcela = [
            .init(lat: 40.4167, lon: -3.7039),
            .init(lat: 40.4167, lon: -3.7037),
            .init(lat: 40.4169, lon: -3.7037),
            .init(lat: 40.4169, lon: -3.7039),
        ]
        casa.edificios = [Catastro.Edificio(
            contorno: casa.parcela, plantas: 5, superficie: 600,
            uso: "Residencial", ano: 1960)]
        casa.viviendas = [
            Catastro.Vivienda(
                referencia: "5225043DE7052N0001AB", escalera: "1",
                planta: "00", puerta: "01", uso: "Comercial",
                superficie: 80),
            Catastro.Vivienda(
                referencia: "5225043DE7052N0002CD", escalera: "1",
                planta: "04", puerta: "B", uso: "Vivienda",
                superficie: 92),
        ]
        let actual: [String: Any] = [
            "name": "Casa de la abuela",
            "rooms": [["id": "salon"]],
        ]
        let plan = Catastro.aplicarDireccionAPlan(
            actual, nombre: "Casa de la abuela",
            direccion: casa.direccion ?? "", casa: casa,
            vivienda: casa.viviendas[1], modo: .suelo)
        XCTAssertEqual(plan["name"] as? String, "Casa de la abuela")
        XCTAssertEqual(plan["direccion"] as? String, casa.direccion)
        XCTAssertEqual((plan["rooms"] as? [[String: Any]])?.count, 1)
        let entorno = plan["entorno"] as? [String: Any]
        XCTAssertEqual(entorno?["referencia"] as? String,
                       "5225043DE7052N")
        XCTAssertEqual(entorno?["modo"] as? String, "suelo")
        XCTAssertEqual((entorno?["edificios"]
            as? [[String: Any]])?.count, 1)
        let locales = entorno?["locales"] as? [[String: Any]]
        XCTAssertEqual(locales?.count, 2)
        XCTAssertEqual(locales?.first?["uso"] as? String, "Comercial")
        XCTAssertEqual(locales?.last?["elegido"] as? Bool, true)
        let building = plan["building"] as? [String: Any]
        XCTAssertEqual(building?["modo"] as? String, "suelo")
        XCTAssertEqual(building?["floor"] as? Int, 4)
        XCTAssertEqual(building?["floors"] as? Int, 5)

        // Borrar la dirección retira el entorno: ya no describe
        // esta casa y no se inventa calle ninguna.
        let sinDireccion = Catastro.aplicarDireccionAPlan(
            plan, nombre: "Casa de la abuela", direccion: "",
            casa: nil, vivienda: nil, modo: .realista)
        XCTAssertNil(sinDireccion["direccion"])
        XCTAssertNil(sinDireccion["entorno"])
    }

    func testLocalesPorPlantaYCruceRoborockCartoCiudad() {
        // Como el visor del Catastro: PB comercial, 1º A/B/C/D,
        // patio de luces y escalera comunes en la planta 1.
        func local(_ car: String, _ pt: String, _ pu: String,
                   _ uso: String, _ sfc: Int) -> String {
            "<rcdnp><rc><pc1>5225043</pc1><pc2>DE7052N</pc2>"
            + "<car>\(car)</car><cc1>A</cc1><cc2>B</cc2></rc>"
            + "<dt><locs><lous><lourb><loint><es>1</es><pt>\(pt)</pt>"
            + "<pu>\(pu)</pu></loint></lourb></lous></locs></dt>"
            + "<debi><luso>\(uso)</luso><sfc>\(sfc)</sfc></debi></rcdnp>"
        }
        let xml = "<consulta_dnp><lrcdnp>"
            + local("0001", "00", "01", "Comercial", 120)
            + local("0002", "01", "A", "Vivienda", 92)
            + local("0003", "01", "B", "Vivienda", 45)
            + local("0004", "01", "C", "Vivienda", 88)
            + local("0005", "01", "", "Elementos comunes", 19)
            + "</lrcdnp></consulta_dnp>"
        let locales = Catastro.analizarLocales(Data(xml.utf8))
        XCTAssertEqual(locales.count, 5)
        XCTAssertEqual(Catastro.analizarViviendas(Data(xml.utf8)).count, 3)
        let plantas = Catastro.plantasDelInmueble(locales)
        XCTAssertEqual(plantas.map(\.etiqueta),
                       ["Planta baja", "Planta 01"])
        XCTAssertEqual(plantas[1].locales.map(\.etiquetaCorta),
                       ["1º A", "1º B", "1º C", "1º"])
        XCTAssertEqual(plantas[1].comunes.count, 1)

        // Robot que recorre 74 m²: encaja con 1º A (92 m², 80 %),
        // no con 1º B (45 m², recorrería más de lo construido).
        var casa = Catastro.CasaCompleta(
            referencia: "5225043DE7052N",
            direccion: "Calle Mayor 12, Madrid",
            centro: Catastro.Punto(lat: 40.4169, lon: -3.7038))
        casa.locales = locales
        casa.viviendas = locales.filter(\.esHabitable)
        casa.edificios = [Catastro.Edificio(
            contorno: [
                Catastro.Punto(lat: 40.4168, lon: -3.7039),
                Catastro.Punto(lat: 40.4168, lon: -3.7036),
                Catastro.Punto(lat: 40.4170, lon: -3.7036),
                Catastro.Punto(lat: 40.4170, lon: -3.7039),
            ], plantas: 2, superficie: 400, uso: "Residencial",
            ano: 1960)]
        let segmento = RoborockMapa.Segmento(
            id: 1, columna: 0, fila: 0, anchoCeldas: 200,
            altoCeldas: 160, centroideColumna: 100,
            centroideFila: 80, celdas: 29600, contorno: [])
        let mapa = RoborockMapa(
            ancho: 200, alto: 160, izquierda: 0, arriba: 0,
            rejilla: [], segmentos: [segmento])
        let cruce = Catastro.cruceConRoborock(mapa: mapa, casa: casa)
        XCTAssertEqual(cruce.candidatas.first?.vivienda.etiquetaCorta,
                       "1º A")
        XCTAssertGreaterThan(cruce.candidatas.first?.confianza ?? 0, 0.7)
        XCTAssertEqual(cruce.comunesDeSuPlanta.count, 1)
        // Portal de CartoCiudad al sur del centro: fachada sur.
        XCTAssertEqual(cruce.orientacion?.calle, "Calle Mayor")
        XCTAssertTrue(cruce.resumen.contains("1º A"))
        XCTAssertEqual(
            Catastro.urlFotoFachada(
                referencia: "5225043DE7052N0001AB")?.absoluteString,
            "https://ovc.catastro.meh.es/OVCServWeb/OVCWcfLibres/OVCFotoFachada.svc/RecuperarFotoFachadaGet?ReferenciaCatastral=5225043DE7052N")
    }

    func testModeloDescargadoGuardaDireccionYAlrededores() throws {
        var casa = Catastro.CasaCompleta(
            referencia: "5225043DE7052N",
            direccion: "Calle Mayor 12, Madrid",
            direccionFuente: "CartoCiudad",
            centro: Catastro.Punto(lat: 40.4169, lon: -3.7038))
        casa.edificios = [Catastro.Edificio(
            contorno: [Catastro.Punto(lat: 40.4168, lon: -3.7039)],
            plantas: 6, superficie: 900, uso: "Residencial", ano: 1960)]
        casa.calles = [
            Catastro.Calle(nombre: "Calle Mayor", linea: [
                Catastro.Punto(lat: 40.4168, lon: -3.7040),
                Catastro.Punto(lat: 40.4168, lon: -3.7036)]),
            Catastro.Calle(nombre: "Calle Mayor", linea: []),
            Catastro.Calle(nombre: nil, linea: []),
        ]
        casa.vecinos = [Catastro.Vecino(
            contorno: [Catastro.Punto(lat: 40.4171, lon: -3.7039)],
            plantas: 4)]
        casa.arboles = [Catastro.Punto(lat: 40.4167, lon: -3.7038)]

        // Ida y vuelta del modelo descargado: dirección con su
        // fuente y alrededores reales, sin red.
        let modelo = Catastro.ModeloDescargado(casa: casa)
        let datos = try JSONEncoder().encode(modelo)
        let leido = try JSONDecoder().decode(
            Catastro.ModeloDescargado.self, from: datos)
        let vuelta = leido.aCasaCompleta()
        XCTAssertEqual(vuelta.direccion, "Calle Mayor 12, Madrid")
        XCTAssertEqual(vuelta.direccionFuente, "CartoCiudad")
        XCTAssertEqual(vuelta.callesConNombre, ["Calle Mayor"])
        XCTAssertEqual(vuelta.vecinos.count, 1)
        XCTAssertEqual(vuelta.arboles.count, 1)
        XCTAssertTrue(vuelta.resumenAlrededores?
            .contains("Calle Mayor") == true)
        XCTAssertTrue(vuelta.resumenAlrededores?
            .contains("1 edificio vecino") == true)
        XCTAssertTrue(vuelta.resumenInmueble?
            .contains("1 edificio en la parcela de 6 plantas") == true)

        // Un modelo descargado antes de guardar alrededores sigue
        // leyéndose, y sin datos no se inventa resumen.
        let antiguo = """
        {"referencia":"5225043DE7052N","parcela":[],
         "edificios":[],"locales":[],"descargadoEl":"2026-12-31",
         "atribucion":"x"}
        """
        let viejo = try JSONDecoder().decode(
            Catastro.ModeloDescargado.self, from: Data(antiguo.utf8))
        XCTAssertNil(viejo.aCasaCompleta().resumenAlrededores)
        XCTAssertNil(viejo.aCasaCompleta().resumenInmueble)
    }

    func testTextoCantidadSingularYPlural() {
        XCTAssertEqual(
            textoCantidad(0, singular: "planta", plural: "plantas"),
            "0 plantas")
        XCTAssertEqual(
            textoCantidad(1, singular: "planta", plural: "plantas"),
            "1 planta")
        XCTAssertEqual(
            textoCantidad(2, singular: "planta", plural: "plantas"),
            "2 plantas")
        XCTAssertEqual(
            textoCantidad(1, singular: "árbol", plural: "árboles"),
            "1 árbol")
        XCTAssertEqual(
            textoCantidad(1, singular: "edificio vecino",
                          plural: "edificios vecinos"),
            "1 edificio vecino")
    }
}

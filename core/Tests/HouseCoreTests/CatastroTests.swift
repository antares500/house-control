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
        let json = """
        [{"address":"PLAZA ESPAÑA 1, Lorca","municipality":"Lorca",
          "postalCode":"30800","lat":37.67,"lng":-1.70,
          "refCatastral":"5225043DE7052N"}]
        """
        let candidatos = Catastro.analizarCandidatos(Data(json.utf8))
        XCTAssertEqual(candidatos.count, 1)
        XCTAssertEqual(candidatos[0].referencia, "5225043DE7052N")
        XCTAssertEqual(candidatos[0].punto?.lat, 37.67)
    }

    func testParcelaYEdificiosGML() {
        let gml = """
        <cp:CadastralParcel><gml:posList>39.47 -0.37 39.47 -0.369 39.471 -0.369 39.47 -0.37</gml:posList></cp:CadastralParcel>
        """
        XCTAssertEqual(Catastro.analizarParcela(Data(gml.utf8)).count, 4)
        let bu = """
        <bu:Building><bu:numberOfFloorsAboveGround>3</bu:numberOfFloorsAboveGround>
        <bu:officialArea>240</bu:officialArea><bu:currentUse>residential</bu:currentUse>
        <gml:posList>39.47 -0.37 39.47 -0.3695 39.4705 -0.3695 39.47 -0.37</gml:posList></bu:Building>
        """
        let edificios = Catastro.analizarEdificios(Data(bu.utf8))
        XCTAssertEqual(edificios.count, 1)
        XCTAssertEqual(edificios[0].plantas, 3)
        XCTAssertEqual(edificios[0].superficie, 240)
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
}

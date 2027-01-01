import XCTest
@testable import HouseProviders

/// Datos en su sitio del modelo 3D: intervalos de puerta emparejados
/// solo desde eventos fechados y sensor sin histórico inventado.
final class DatosEnSuSitioTests: XCTestCase {
    private var calendario: Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendario
    }

    private func fecha(_ hora: Int, _ minuto: Int = 0, dia: Int = 1) -> Date {
        calendario.date(from: DateComponents(
            year: 2027, month: 1, day: dia, hour: hora, minute: minuto))!
    }

    func testEmparejaAperturaYCierreDelDia() {
        let datos = DatosPuertaEnSuSitio(
            dispositivoID: "puerta.1", abiertaAhora: false,
            eventos: [
                EventoContactoPuerta(fecha: fecha(9, 30), abierta: false),
                EventoContactoPuerta(fecha: fecha(8), abierta: true),
                EventoContactoPuerta(fecha: fecha(18), abierta: true),
                EventoContactoPuerta(fecha: fecha(18, 5), abierta: false),
            ])
        XCTAssertEqual(datos.ultimaApertura, fecha(18))
        XCTAssertEqual(datos.ultimoCierre, fecha(18, 5))
        XCTAssertEqual(datos.intervalos.count, 2)
        XCTAssertEqual(datos.intervalos.first?.duracion, 5_400)
        let segmentos = datos.segmentos(
            delDia: fecha(12), calendario: calendario)
        XCTAssertEqual(segmentos.count, 2)
        XCTAssertEqual(segmentos.first?.inicio, fecha(8))
        XCTAssertEqual(segmentos.first?.fin, fecha(9, 30))
        XCTAssertEqual(segmentos.first?.inicioRecortado, false)
        XCTAssertEqual(segmentos.first?.finRecortado, false)
    }

    func testSinEventosFechadosNoHayHorasNiGrafico() {
        // Así llega hoy una puerta Aqara: estado actual sin fecha.
        let datos = DatosPuertaEnSuSitio(
            dispositivoID: "puerta.1", abiertaAhora: true, eventos: [])
        XCTAssertEqual(datos.abiertaAhora, true)
        XCTAssertNil(datos.ultimaApertura)
        XCTAssertNil(datos.ultimoCierre)
        XCTAssertTrue(datos.intervalos.isEmpty)
        XCTAssertTrue(datos.segmentos(
            delDia: fecha(12), calendario: calendario).isEmpty)
    }

    func testExtremosDesconocidosNoSeRellenan() {
        let datos = DatosPuertaEnSuSitio(
            dispositivoID: "puerta.1", abiertaAhora: nil,
            eventos: [
                // Cierre sin apertura registrada y apertura repetida
                // sin cierre: ningún extremo se inventa.
                EventoContactoPuerta(fecha: fecha(7), abierta: false),
                EventoContactoPuerta(fecha: fecha(20), abierta: true),
                EventoContactoPuerta(fecha: fecha(21), abierta: true),
            ])
        XCTAssertEqual(datos.intervalos.count, 2)
        XCTAssertNil(datos.intervalos.first?.apertura)
        XCTAssertEqual(datos.intervalos.first?.cierre, fecha(7))
        XCTAssertNil(datos.intervalos.first?.duracion)
        XCTAssertEqual(datos.intervalos.last?.apertura, fecha(20))
        XCTAssertNil(datos.intervalos.last?.cierre)
        let segmentos = datos.segmentos(
            delDia: fecha(12), calendario: calendario)
        XCTAssertEqual(segmentos.count, 2)
        XCTAssertEqual(segmentos.first?.inicioRecortado, true)
        XCTAssertEqual(segmentos.last?.finRecortado, true)
        XCTAssertEqual(segmentos.last?.fin, fecha(0, dia: 2))
    }

    func testSensorActualSinHistoricoInventado() {
        let dispositivo = ProviderDevice(
            provider: .aqara, id: "termo.1", name: "Termómetro",
            capabilities: [
                .temperature(code: "1:Sensor:CurrentTemperature",
                             value: 21.5, unit: "°C"),
            ])
        let datos = DatosSensorEnSuSitio(termometro: dispositivo)
        XCTAssertEqual(datos.valorActual, 21.5)
        XCTAssertEqual(datos.unidadActual, "°C")
        XCTAssertTrue(datos.historico.isEmpty)
        XCTAssertNil(datos.minimoHistorico)
        XCTAssertNil(datos.maximoHistorico)

        let conSerie = DatosSensorEnSuSitio(
            dispositivoID: "termo.1", valorActual: nil, unidadActual: nil,
            historico: [
                HistorySample(date: fecha(10), value: 22),
                HistorySample(date: fecha(9), value: 20),
            ],
            unidadHistorico: "°C")
        XCTAssertEqual(conSerie.historico.map(\.value), [20, 22])
        XCTAssertEqual(conSerie.minimoHistorico, 20)
        XCTAssertEqual(conSerie.maximoHistorico, 22)
    }
}

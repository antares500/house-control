import XCTest
@testable import HouseProviders

/// Familias canónicas: el mismo tipo de dispositivo, lo llame como lo
/// llame cada marca, cae en la misma familia y comparte pantalla.
final class FamiliasTests: XCTestCase {
    private func dispositivo(
        _ marca: ProviderID, categoria: String? = nil,
        modelo: String? = nil, nombre: String = "Dispositivo",
        capacidades: [Capability] = []
    ) -> ProviderDevice {
        ProviderDevice(
            provider: marca, id: "1", name: nombre, category: categoria,
            productName: modelo, capabilities: capacidades)
    }

    func testCamaraEnTodasLasMarcas() {
        XCTAssertEqual(dispositivo(.tuya, categoria: "sp").familia, .camara)
        XCTAssertEqual(
            dispositivo(.xiaomi, modelo: "chuangmi.camera.029a02").familia,
            .camara)
        XCTAssertEqual(
            dispositivo(.aqara, categoria: "camera").familia, .camara)
        XCTAssertEqual(
            dispositivo(.tapo, categoria: "SMART.IPCAMERA").familia, .camara)
        XCTAssertEqual(
            dispositivo(.ring, categoria: "stickup_cams").familia, .camara)
        // Sin pista: la capacidad cámara manda.
        XCTAssertEqual(
            dispositivo(.smartThings, capacidades: [
                .camera(privacy: nil, nightVision: nil,
                        motionDetection: true, recording: nil, panTilt: false)
            ]).familia, .camara)
    }

    func testEnchufeRegletaInterruptorLuz() {
        XCTAssertEqual(dispositivo(.tuya, categoria: "cz").familia, .enchufe)
        XCTAssertEqual(dispositivo(.tuya, categoria: "pc").familia, .regleta)
        XCTAssertEqual(dispositivo(.tuya, categoria: "kg").familia, .interruptor)
        XCTAssertEqual(dispositivo(.tuya, categoria: "dj").familia, .luz)
        XCTAssertEqual(
            dispositivo(.xiaomi, modelo: "yeelink.light.color8").familia, .luz)
        XCTAssertEqual(
            dispositivo(.xiaomi, modelo: "chuangmi.plug.v3").familia, .enchufe)
        // Encendido con energía medida, sin categoría: enchufe.
        XCTAssertEqual(
            dispositivo(.tapo, capacidades: [
                .power(code: "on", channel: nil, isOn: true),
                .energy(code: "power", kind: .power, value: 12, unit: "W"),
            ]).familia, .enchufe)
        // Encendido a secas: interruptor.
        XCTAssertEqual(
            dispositivo(.aqara, capacidades: [
                .power(code: "on", channel: nil, isOn: false)
            ]).familia, .interruptor)
        // Brillo: luz aunque la marca no diga nada más.
        XCTAssertEqual(
            dispositivo(.smartThings, capacidades: [
                .brightness(code: "level", range: 0...100, value: 50)
            ]).familia, .luz)
    }

    func testRestoDeFamilias() {
        XCTAssertEqual(dispositivo(.tuya, categoria: "sd").familia, .aspirador)
        XCTAssertEqual(
            dispositivo(.xiaomi, modelo: "roborock.vacuum.a15").familia,
            .aspirador)
        XCTAssertEqual(dispositivo(.tuya, categoria: "ms").familia, .cerradura)
        XCTAssertEqual(dispositivo(.tuya, categoria: "cl").familia, .persiana)
        XCTAssertEqual(dispositivo(.tuya, categoria: "kt").familia, .clima)
        XCTAssertEqual(dispositivo(.fourHeat).familia, .caldera)
        XCTAssertEqual(
            dispositivo(.ring, categoria: "doorbots").familia, .mirilla)
        XCTAssertEqual(
            dispositivo(.smartThings, categoria: "Washer").familia,
            .electrodomestico)
        XCTAssertEqual(
            dispositivo(.smartThings, categoria: "Television").familia,
            .television)
        XCTAssertEqual(
            dispositivo(.xiaomi, modelo: "xiaomi.speaker.lx06").familia,
            .altavoz)
        XCTAssertEqual(
            dispositivo(.aqara, categoria: "gateway").familia, .concentrador)
        XCTAssertEqual(
            dispositivo(.aqara, capacidades: [
                .temperature(code: "temp", value: 21, unit: "°C"),
                .humidity(code: "hum", value: 40),
            ]).familia, .sensor)
        XCTAssertEqual(dispositivo(.tuya, categoria: "inventada").familia,
                       .generico)
    }

    /// El perfil agrupa lo presente y deja ausente lo que la marca no
    /// declara: misma pantalla, menos secciones.
    func testPerfilUnificado() {
        let enchufe = dispositivo(.tuya, categoria: "cz", capacidades: [
            .power(code: "switch_1", channel: nil, isOn: true),
            .energy(code: "cur_power", kind: .power, value: 42, unit: "W"),
        ]).perfil
        XCTAssertEqual(enchufe.familia, .enchufe)
        XCTAssertEqual(enchufe.canales.count, 1)
        XCTAssertEqual(enchufe.energia.first?.valor, 42)
        XCTAssertNil(enchufe.brillo)
        XCTAssertNil(enchufe.camara)

        let altavoz = dispositivo(.smartThings, categoria: "Speaker",
                                  capacidades: [
            .genericNumber(code: "volume", value: 30, range: 0...100,
                           unit: nil, writable: true),
            .genericBool(code: "mute", value: false, writable: true),
        ]).perfil
        XCTAssertEqual(altavoz.familia, .altavoz)
        XCTAssertEqual(altavoz.volumen?.valor, 30)
        XCTAssertEqual(altavoz.genericos.count, 1)
    }

    /// Histórico de energía en el perfil: la magnitud declarada con
    /// histórico y unidad entra por periodo (la pantalla la pide a
    /// `historico`) y no se repite en el historial genérico; sin
    /// unidad no entra por periodo y queda consultable como
    /// «sin dato» en el genérico. Antes `energiaPorCodigo` nunca se
    /// rellenaba y `historialEnergia` salía siempre vacío.
    func testHistorialEnergiaEnPerfil() {
        let enchufe = dispositivo(.smartThings, categoria: "Plug",
                                  capacidades: [
            .power(code: "main:switch:switch", channel: nil,
                   isOn: true),
            .energy(code: "main:powerMeter:power", kind: .power,
                    value: 42, unit: "W"),
            .energy(code: "main:energyMeter:energy",
                    kind: .totalConsumption, value: 1.5, unit: "kWh"),
            .energyHistory(EnergyHistoryState(
                code: "main:powerMeter:power", kinds: [.power])),
            .energyHistory(EnergyHistoryState(
                code: "main:energyMeter:energy",
                kinds: [.totalConsumption])),
        ]).perfil
        XCTAssertEqual(enchufe.historialEnergia.count, 2)
        XCTAssertEqual(enchufe.historialEnergia.first?.codigo,
                       "main:powerMeter:power")
        XCTAssertEqual(enchufe.historialEnergia.first?.unidad, "W")
        XCTAssertEqual(enchufe.historialEnergia.last?.magnitud,
                       .totalConsumption)
        XCTAssertTrue(enchufe.historiales.isEmpty)

        // Mismo código con dos magnitudes (informe SmartThings):
        // manda la primera, la potencia en W que devuelve la serie.
        let informe = dispositivo(.smartThings, capacidades: [
            .energy(code: "main:powerConsumptionReport:powerConsumption",
                    kind: .power, value: 80, unit: "W"),
            .energy(code: "main:powerConsumptionReport:powerConsumption",
                    kind: .totalConsumption, value: 2, unit: "kWh"),
            .energyHistory(EnergyHistoryState(
                code: "main:powerConsumptionReport:powerConsumption",
                kinds: [.power])),
        ]).perfil
        XCTAssertEqual(informe.historialEnergia.count, 1)
        XCTAssertEqual(informe.historialEnergia.first?.magnitud, .power)
        XCTAssertEqual(informe.historialEnergia.first?.unidad, "W")

        // Sin unidad declarada: no se ofrece por periodo.
        let sinUnidad = dispositivo(.smartThings, capacidades: [
            .energy(code: "main:powerMeter:power", kind: .power,
                    value: nil, unit: nil),
            .energyHistory(EnergyHistoryState(
                code: "main:powerMeter:power", kinds: [.power])),
        ]).perfil
        XCTAssertTrue(sinUnidad.historialEnergia.isEmpty)
        XCTAssertEqual(sinUnidad.historiales.count, 1)
    }
}

extension FamiliasTests {
    /// Variantes de cámara: PTZ solo horizontal, nocturno automático,
    /// grabación en SD y formato de vídeo por marca, sin inventar.
    func testVariantesCamara() {
        let camara = ProviderDevice(
            provider: .tapo, id: "1", name: "Cámara patio",
            category: "SMART.IPCAMERA",
            capabilities: [
                .camera(privacy: false, nightVision: true,
                        motionDetection: true, recording: true, panTilt: true),
                .cameraControl(CameraControlState(
                    code: "ptz",
                    ptz: PTZState(canPan: true, canTilt: false,
                                  panRange: -90...90),
                    tracking: true,
                    intercom: IntercomState(session: .idle, canTalk: true),
                    detections: ["persona"])),
                .genericEnum(code: "nightvision_mode", value: "auto",
                             values: ["auto", "on", "off"], writable: true),
                .genericEnum(code: "record_storage", value: "sd",
                             values: ["sd", "cloud"], writable: true),
            ])
        let variantes = camara.variantesCamara
        XCTAssertEqual(variantes.ptz?.canPan, true)
        XCTAssertEqual(variantes.ptz?.canTilt, false)
        XCTAssertEqual(variantes.ptz?.panRange, -90...90)
        XCTAssertEqual(variantes.nocturno, .automatico)
        XCTAssertEqual(variantes.almacenamiento, .tarjetaSD)
        XCTAssertEqual(variantes.intercomunicacion, .bidireccional)
        XCTAssertEqual(variantes.formatoVideo, .mpegTS)
        XCTAssertEqual(FormatoVideo.esperado(marca: .ring), .webRTC)
        XCTAssertEqual(FormatoVideo.esperado(marca: .aqara), .sinDirecto)
    }
}

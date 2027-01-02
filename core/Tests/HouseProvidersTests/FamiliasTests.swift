import Foundation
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

        // Altavoz de cualquier marca: volumen y silencio genéricos
        // se agrupan en el reproductor tipado y salen de «Más
        // controles»; el volumen suelto ya no se duplica.
        let altavoz = dispositivo(.smartThings, categoria: "Speaker",
                                  capacidades: [
            .genericNumber(code: "volume", value: 30, range: 0...100,
                           unit: nil, writable: true),
            .genericBool(code: "mute", value: false, writable: true),
        ]).perfil
        XCTAssertEqual(altavoz.familia, .altavoz)
        XCTAssertEqual(altavoz.reproductor?.volumen, 30)
        XCTAssertEqual(altavoz.reproductor?.silencio, false)
        XCTAssertNil(altavoz.volumen)
        XCTAssertTrue(altavoz.genericos.isEmpty)
        XCTAssertEqual(altavoz.resumenListado, ["volumen 30 %"])
    }


    /// Televisión como tipo completo sin importar la marca: los
    /// papeles genéricos conocidos (fuente, canal, reproducción,
    /// volumen y silencio en dialecto «muted») se agrupan en el
    /// reproductor y resumen en la fila; lo no conocido sigue
    /// genérico y un timbre con volumen no se convierte en altavoz.
    func testTelevisionTipoCompleto() {
        let tv = dispositivo(.tuya, nombre: "TV salón", capacidades: [
            .power(code: "switch", channel: nil, isOn: true),
            .genericNumber(code: "volume", value: 18, range: 0...100,
                           unit: "%", writable: true),
            .genericEnum(code: "mute", value: "muted",
                         values: ["muted", "unmuted"], writable: true),
            .genericEnum(code: "inputSource", value: "HDMI1",
                         values: ["HDMI1", "digitalTv"],
                         writable: true),
            .genericText(code: "tvChannel", value: "7",
                         writable: false),
            .genericEnum(code: "playbackStatus", value: "paused",
                         values: ["playing", "paused"],
                         writable: true),
            .genericBool(code: "sleep_timer", value: false,
                         writable: true),
        ]).perfil
        XCTAssertEqual(tv.familia, .television)
        XCTAssertEqual(tv.reproductor?.fuente, "HDMI1")
        XCTAssertEqual(tv.reproductor?.canal, "7")
        XCTAssertEqual(tv.reproductor?.silencio, true)
        XCTAssertEqual(tv.reproductor?.textoReproduccion, "en pausa")
        XCTAssertEqual(tv.genericos.count, 1)
        XCTAssertEqual(tv.resumenListado,
                       ["HDMI1", "canal 7", "en pausa", "silencio"])

        // Sin pista de nombre: reproductor con fuente es TV y solo
        // con volumen es altavoz; no se afirma TV sin papel de TV.
        XCTAssertEqual(dispositivo(.smartThings, capacidades: [
            .mediaPlayer(MediaPlayerState(
                codigoFuente: "main:mediaInputSource:inputSource"))
        ]).familia, .television)
        XCTAssertEqual(dispositivo(.smartThings, capacidades: [
            .mediaPlayer(MediaPlayerState(
                volumen: 10, rangoVolumen: 0...100,
                codigoVolumen: "main:audioVolume:volume"))
        ]).familia, .altavoz)

        // Timbre con volumen: sigue en `volumen`, sin reproductor.
        let timbre = dispositivo(.ring, categoria: "chimes",
                                 capacidades: [
            .genericNumber(code: "ring_volume", value: 5, range: nil,
                           unit: nil, writable: false),
        ]).perfil
        XCTAssertEqual(timbre.familia, .mirilla)
        XCTAssertNil(timbre.reproductor)
        XCTAssertEqual(timbre.volumen?.valor, 5)
    }

    /// Resto de familias como tipo: persiana en palabras solo con
    /// lo declarado, luz con porcentaje solo si el rango es 0–100,
    /// clima de aire agrupado sin termostato tipado y
    /// electrodoméstico fusionado desde fragmentos.
    func testRestoFamiliasTipoCompleto() {
        let persiana = dispositivo(.tuya, categoria: "cl",
                                   capacidades: [
            .cover(code: "percent_control", position: 40,
                   range: 0...100, writable: true),
        ]).perfil
        XCTAssertEqual(persiana.textoPersiana, "abierta al 40 %")
        XCTAssertEqual(persiana.resumenListado, ["abierta al 40 %"])
        let persianaSinDato = dispositivo(.smartThings, capacidades: [
            .cover(code: "main:windowShade:windowShade",
                   position: nil, range: 0...100, writable: false),
        ]).perfil
        XCTAssertEqual(persianaSinDato.textoPersiana, "sin dato")

        let luz = dispositivo(.tuya, categoria: "dj", capacidades: [
            .brightness(code: "bright_value_v2", range: 10...1000,
                        value: 500),
        ]).perfil
        // Rango Tuya 10–1000: valor a secas, sin «%» supuesto.
        XCTAssertEqual(luz.resumenListado, ["brillo 500"])

        let aire = dispositivo(.smartThings,
                               categoria: "AirConditioner",
                               capacidades: [
            .power(code: "main:switch:switch", channel: nil,
                   isOn: true),
            .temperature(code: "main:temperatureMeasurement:temperature",
                         value: 24, unit: "°C"),
            .genericEnum(
                code: "main:airConditionerMode:airConditionerMode",
                value: "cool", values: ["cool", "heat", "dry"],
                writable: true),
            .genericEnum(code: "main:airConditionerFanMode:fanMode",
                         value: "auto", values: ["auto", "high"],
                         writable: true),
        ]).perfil
        XCTAssertEqual(aire.familia, .clima)
        XCTAssertEqual(aire.clima?.modo, "cool")
        XCTAssertEqual(aire.clima?.modoVentilador, "auto")
        XCTAssertTrue(aire.genericos.isEmpty)
        XCTAssertEqual(aire.resumenListado,
                       ["frío", "ventilador automático", "24 °C"])

        // Fragmentos Xiaomi: tiempo restante y puerta en
        // capacidades separadas no se pisan.
        let lavadora = dispositivo(.xiaomi, modelo: "xiaomi.washer.v1",
                                   capacidades: [
            .appliance(ApplianceState(remainingSeconds: 3900,
                                      isRunning: true)),
            .appliance(ApplianceState(doorOpen: false)),
        ]).perfil
        XCTAssertEqual(lavadora.electrodomestico?.textoRestante,
                       "1 h 05 min")
        XCTAssertEqual(lavadora.electrodomestico?.doorOpen, false)
        XCTAssertEqual(lavadora.resumenListado,
                       ["en marcha", "quedan 1 h 05 min"])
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

        // Informe SmartThings: potencia y acumulado con códigos
        // propios, las dos series en el perfil, cada una con su
        // unidad (antes compartían código y el acumulado quedaba
        // sin serie).
        let informe = dispositivo(.smartThings, capacidades: [
            .energy(code: "main:powerConsumptionReport:powerConsumption",
                    kind: .power, value: 80, unit: "W"),
            .energy(code: "main:powerConsumptionReport:energy",
                    kind: .totalConsumption, value: 2, unit: "kWh"),
            .energyHistory(EnergyHistoryState(
                code: "main:powerConsumptionReport:powerConsumption",
                kinds: [.power])),
            .energyHistory(EnergyHistoryState(
                code: "main:powerConsumptionReport:energy",
                kinds: [.totalConsumption])),
        ]).perfil
        XCTAssertEqual(informe.historialEnergia.count, 2)
        XCTAssertEqual(informe.historialEnergia.first?.magnitud, .power)
        XCTAssertEqual(informe.historialEnergia.first?.unidad, "W")
        XCTAssertEqual(informe.historialEnergia.last?.magnitud,
                       .totalConsumption)
        XCTAssertEqual(informe.historialEnergia.last?.unidad, "kWh")
        XCTAssertEqual(informe.historialEnergia.last?.codigo,
                       "main:powerConsumptionReport:energy")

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

extension FamiliasTests {
    /// Caldera 4HEAT: la segunda consigna declarada (ambiente y
    /// agua/ACS en una hydro) no se descarta, queda como circuito
    /// adicional en solo lectura; la alarma y el estado como código
    /// numérico se conservan tal cual sin afirmar bloqueo; y el
    /// valor de una capacidad extra se conserva sin interpretar.
    func testCalderaSegundaConsignaYAlarmaNumerica() {
        let perfil = dispositivo(.fourHeat, capacidades: [
            .power(code: "power", channel: nil, isOn: true),
            .thermostat(currentTemperature: 21, targetTemperature: 22,
                        targetRange: 5...35, mode: nil,
                        availableModes: []),
            .thermostat(currentTemperature: 55, targetTemperature: 60,
                        targetRange: 40...80, mode: nil,
                        availableModes: []),
            .genericNumber(code: "alarm", value: 7, range: nil,
                           unit: nil, writable: false),
            .genericNumber(code: "state", value: 3, range: nil,
                           unit: nil, writable: false),
            .unknown(code: "DhwMode",
                     type: "código leído sin interpretar",
                     value: .number(2)),
        ]).perfil
        XCTAssertEqual(perfil.familia, .caldera)
        XCTAssertEqual(perfil.termostato?.consigna, 22)
        XCTAssertEqual(perfil.caldera?.circuitos.count, 1)
        XCTAssertEqual(
            perfil.caldera?.circuitos.first?.targetTemperature, 60)
        XCTAssertEqual(
            perfil.caldera?.circuitos.first?.writable, false)
        XCTAssertNil(perfil.caldera?.alarma)
        XCTAssertEqual(perfil.caldera?.alarmaTexto, "código 7")
        XCTAssertEqual(perfil.caldera?.enAlarma, false)
        XCTAssertEqual(perfil.caldera?.estado, "código 3")
        XCTAssertEqual(perfil.capacidadesExtra.first?.codigo, "DhwMode")
        XCTAssertEqual(perfil.capacidadesExtra.first?.valor, "2")
        XCTAssertTrue(perfil.genericos.isEmpty)
    }
}

extension FamiliasTests {
    /// Cámara como tipo completo: controles agrupados por papel con
    /// su rango o valores declarados (fuera de «Más controles»),
    /// PTZ con su recorrido y actual narrativo solo con lo
    /// declarado. Sin capacidades no hay estado que enseñar y en
    /// otra familia tampoco.
    func testEstadoCamaraTipoCompleto() {
        let camara = ProviderDevice(
            provider: .tuya, id: "1", name: "Cámara patio",
            category: "sp",
            capabilities: [
                .camera(privacy: false, nightVision: true,
                        motionDetection: true, recording: nil,
                        panTilt: true),
                .cameraControl(CameraControlState(
                    code: "ptz",
                    ptz: PTZState(canPan: true, canTilt: false,
                                  panRange: -90...90),
                    tracking: true, detections: ["persona"])),
                .genericBool(code: "record_switch", value: true,
                             writable: true),
                .genericBool(code: "cruise_switch", value: false,
                             writable: true),
                .genericBool(code: "basic_flip", value: false,
                             writable: true),
                .genericEnum(code: "motion_sensitivity", value: "1",
                             values: ["0", "1", "2"], writable: true),
                .genericNumber(code: "alarm-interval", value: 30,
                               range: 0...300, unit: "s",
                               writable: true),
                .genericEnum(code: "nightvision_mode", value: "auto",
                             values: ["auto", "on", "off"],
                             writable: true),
                .battery(code: "battery", percentage: 64),
            ])
        let perfil = camara.perfil
        let estado = perfil.estadoCamara
        XCTAssertEqual(estado?.esMirilla, false)
        XCTAssertEqual(estado?.privacidad, false)
        XCTAssertEqual(estado?.control(.grabacion)?.codigo,
                       "record_switch")
        XCTAssertEqual(estado?.control(.grabacion)?.escribible, true)
        XCTAssertEqual(estado?.control(.patrulla)?.valorBool, false)
        XCTAssertEqual(estado?.control(.imagenInvertida)?.codigo,
                       "basic_flip")
        XCTAssertEqual(
            estado?.control(.sensibilidadMovimiento)?.valores,
            ["0", "1", "2"])
        XCTAssertEqual(
            estado?.control(.intervaloAvisos)?.rango, 0...300)
        XCTAssertEqual(estado?.ptz?.panRange, -90...90)
        XCTAssertEqual(estado?.ptz?.canTilt, false)
        XCTAssertEqual(estado?.detecciones, ["persona"])
        // Agrupados: ya no quedan crudos en «Más controles».
        XCTAssertTrue(perfil.genericos.isEmpty)
        XCTAssertEqual(
            estado?.resumenActual,
            "Viendo · grabando · detección de movimiento activada"
                + " · con seguimiento · visión nocturna activada")
        XCTAssertTrue(estado?.resumenListado.contains(
            "batería 64 %") == true)

        // Sin nada declarado no hay sección vacía ni «en directo».
        let muda = dispositivo(.smartThings, categoria: "Camera")
        XCTAssertNil(muda.perfil.estadoCamara)
        // En otra familia, un código de cámara no crea estado.
        let enchufe = dispositivo(.tuya, categoria: "cz",
                                  capacidades: [
            .genericBool(code: "record_switch", value: true,
                         writable: true),
        ])
        XCTAssertNil(enchufe.perfil.estadoCamara)
        XCTAssertEqual(enchufe.perfil.genericos.count, 1)
    }

    /// Mirilla/timbre: mismo tipo con instantánea e historial
    /// declarados y último evento con fecha en el resumen; un
    /// tipo de evento desconocido no enseña el código crudo.
    func testEstadoMirillaEventos() {
        let fecha = Date(timeIntervalSince1970: 1_735_000_000)
        let mirilla = ProviderDevice(
            provider: .ring, id: "2", name: "Timbre",
            category: "doorbots",
            capabilities: [
                .camera(privacy: nil, nightVision: nil,
                        motionDetection: true, recording: true,
                        panTilt: false),
                .doorViewer(DoorViewerState(
                    recentEvents: [
                        DoorEvent(id: "a", date: fecha,
                                  kind: "ding", hasSnapshot: true,
                                  hasRecording: true),
                        DoorEvent(
                            id: "b",
                            date: fecha.addingTimeInterval(600),
                            kind: "codigo_raro"),
                    ],
                    hasEventHistory: true, hasSnapshot: true,
                    hasActiveEvents: true)),
            ])
        let estado = mirilla.perfil.estadoCamara
        XCTAssertEqual(estado?.esMirilla, true)
        XCTAssertEqual(estado?.instantanea, true)
        XCTAssertEqual(estado?.historialEventos, true)
        XCTAssertEqual(estado?.eventosActivos, true)
        XCTAssertEqual(estado?.ultimoEvento?.id, "b")
        XCTAssertEqual(EstadoCamara.textoEvento("ding"),
                       "Han llamado al timbre")
        XCTAssertEqual(EstadoCamara.textoEvento("codigo_raro"),
                       "Otro evento")
        XCTAssertTrue(estado?.resumenListado.contains {
            $0.hasPrefix("otro evento ")
        } == true)
        // Privacidad no declarada: no se promete el control.
        XCTAssertEqual(estado?.privacidadDeclarada, false)
        XCTAssertNil(estado?.privacidad)
    }
}

extension FamiliasTests {
    /// Enchufe/regleta como tipo completo, sin importar la marca:
    /// canales, potencia ahora, consumos, histórico declarado y
    /// cuenta atrás por canal salen del mismo perfil; lo no
    /// declarado no aparece ni se inventa.
    func testEnchufeTipoCompletoEnTodasLasMarcas() {
        // Tuya: regleta de dos canales con cuenta atrás declarada
        // en el segundo, potencia y consumo con histórico local.
        let regleta = dispositivo(.tuya, categoria: "pc", capacidades: [
            .power(code: "switch_1", channel: 1, isOn: true),
            .power(code: "switch_2", channel: 2, isOn: false),
            .energy(code: "cur_power", kind: .power,
                    value: 42, unit: "W"),
            .energy(code: "add_ele", kind: .totalConsumption,
                    value: 1.5, unit: "kWh"),
            .energyHistory(EnergyHistoryState(
                code: "cur_power", kinds: [.power])),
            .genericNumber(code: "countdown_2", value: 300,
                           range: 0...86_400, unit: "s",
                           writable: true),
        ]).perfil
        XCTAssertEqual(regleta.familia, .regleta)
        XCTAssertEqual(regleta.enchufe?.esRegleta, true)
        XCTAssertEqual(regleta.enchufe?.canales.count, 2)
        XCTAssertEqual(regleta.enchufe?.canalesEncendidos, 1)
        XCTAssertEqual(regleta.enchufe?.potenciaAhora?.valor, 42)
        XCTAssertEqual(regleta.enchufe?.consumos.first?.magnitud,
                       .totalConsumption)
        XCTAssertEqual(regleta.enchufe?.historial.first?.codigo,
                       "cur_power")
        XCTAssertEqual(regleta.enchufe?.historial.first?.unidad, "W")
        let cuenta = regleta.enchufe?.canales.last?.cuentaAtras
        XCTAssertEqual(cuenta?.canal, 2)
        XCTAssertEqual(cuenta?.segundos, 300)
        XCTAssertEqual(cuenta?.texto, "5 min")
        XCTAssertEqual(cuenta?.programable, true)
        // La cuenta atrás ya no queda como genérico crudo.
        XCTAssertTrue(regleta.genericos.isEmpty)
        XCTAssertTrue(regleta.enchufe?.resumenListado.contains {
            $0.contains("cuenta atrás canal 2: 5 min")
        } ?? false)

        // Tapo: hoy, mes y total son magnitudes propias, cada una
        // con su nombre; sin histórico declarado no se ofrece serie.
        let tapo = dispositivo(.tapo, categoria: "SMART.TAPOPLUG",
                               capacidades: [
            .power(code: "on", channel: nil, isOn: true),
            .energy(code: "current_power", kind: .power,
                    value: 12.5, unit: "W"),
            .energy(code: "today_energy", kind: .todayConsumption,
                    value: 0.34, unit: "kWh"),
            .energy(code: "month_energy", kind: .monthConsumption,
                    value: nil, unit: "kWh"),
            .energy(code: "total_wh", kind: .totalConsumption,
                    value: 9.1, unit: "kWh"),
        ]).perfil
        XCTAssertEqual(tapo.familia, .enchufe)
        XCTAssertEqual(tapo.enchufe?.consumos.map(\.nombre),
                       ["Consumo de hoy", "Consumo del mes",
                        "Consumo total"])
        XCTAssertNil(tapo.enchufe?.medida(.monthConsumption)?.valor)
        XCTAssertTrue(tapo.enchufe?.historial.isEmpty ?? false)
        XCTAssertTrue(tapo.enchufe?.cuentasAtras.isEmpty ?? false)

        // Xiaomi/Aqara/SmartThings: la misma sección con lo que
        // cada cuenta declare; sin unidad no hay histórico por
        // periodo y sin valor no hay resumen fingido.
        let xiaomi = dispositivo(.xiaomi, modelo: "chuangmi.plug.v3",
                                 capacidades: [
            .power(code: "2:1:on", channel: nil, isOn: nil),
            .energy(code: "3:1:electric-power", kind: .power,
                    value: nil, unit: nil),
        ]).perfil
        XCTAssertEqual(xiaomi.enchufe?.canales.first?.encendido, nil)
        XCTAssertNil(xiaomi.enchufe?.potenciaAhora?.valor)
        XCTAssertTrue(xiaomi.enchufe?.resumenListado.isEmpty ?? false)

        // Cuenta atrás sin unidad de segundos declarada: se enseña
        // tal cual y no se programa; `countdown` a secas no entra.
        let sinUnidad = dispositivo(.tuya, categoria: "cz",
                                    capacidades: [
            .power(code: "switch_1", channel: 1, isOn: true),
            .genericNumber(code: "countdown_1", value: 5,
                           range: nil, unit: nil, writable: true),
            .genericNumber(code: "countdown", value: 60,
                           range: 0...3600, unit: "s", writable: true),
        ]).perfil
        XCTAssertEqual(sinUnidad.enchufe?.cuentasAtras.count, 1)
        XCTAssertNil(sinUnidad.enchufe?.cuentasAtras.first?.segundos)
        XCTAssertEqual(
            sinUnidad.enchufe?.cuentasAtras.first?.programable, false)
        XCTAssertEqual(sinUnidad.genericos.count, 1)

        // Otra familia no gana sección de enchufe aunque mida
        // energía (una luz con medición sigue siendo luz).
        let luz = dispositivo(.tuya, categoria: "dj", capacidades: [
            .power(code: "switch_led", channel: nil, isOn: true),
            .energy(code: "cur_power", kind: .power,
                    value: 9, unit: "W"),
            .genericNumber(code: "countdown_1", value: 60,
                           range: 0...3600, unit: "s", writable: true),
        ]).perfil
        XCTAssertNil(luz.enchufe)
        XCTAssertEqual(luz.genericos.count, 1)
    }
}

extension FamiliasTests {
    /// Termómetro y contacto como tipo único sin importar la marca:
    /// misma identidad y mismo estado abierta/cerrada aunque cada
    /// marca declare el contacto con su código y su polaridad.
    func testSensorTermometroYContactoEnTodasLasMarcas() {
        // Xiaomi: contacto MIoT, verdadero = cerrada.
        let xiaomi = dispositivo(.xiaomi, nombre: "Puerta", capacidades: [
            .genericBool(code: "2:1012:contact-state", value: false,
                         writable: false),
            .battery(code: "battery", percentage: 90),
        ]).perfil
        XCTAssertEqual(xiaomi.familia, .sensor)
        XCTAssertEqual(xiaomi.subtipoSensor, .contacto)
        XCTAssertEqual(xiaomi.contactoAbierta, true)
        XCTAssertTrue(xiaomi.genericos.isEmpty)

        // Aqara: trait de contacto, verdadero = cerrada; con
        // temperatura y humedad es termómetro y contacto a la vez.
        let aqara = dispositivo(.aqara, nombre: "Sensor", capacidades: [
            .temperature(code: "CurrentTemperature", value: 21.5,
                         unit: "°C"),
            .humidity(code: "CurrentHumidity", value: 45),
            .genericBool(code: "1:Contact:ContactSensorState",
                         value: true, writable: false),
        ]).perfil
        XCTAssertEqual(aqara.subtipoSensor, .termometroYContacto)
        XCTAssertEqual(aqara.contactoAbierta, false)

        // SmartThings: «open» ya viene convertido a verdadero.
        let smartThings = dispositivo(
            .smartThings, nombre: "Ventana", capacidades: [
                .genericBool(code: "main:contactSensor:contact",
                             value: true, writable: false),
            ]).perfil
        XCTAssertEqual(smartThings.familia, .sensor)
        XCTAssertEqual(smartThings.subtipoSensor, .contacto)
        XCTAssertEqual(smartThings.contactoAbierta, true)

        // Tuya: contacto como sensor 0/1, 1 = abierta; no queda
        // como medida «1 contacto» entre los sensores.
        let tuya = dispositivo(.tuya, categoria: "wsdcg",
                               nombre: "Sensor", capacidades: [
            .temperature(code: "va_temperature", value: 20, unit: "°C"),
            .sensor(code: "doorcontact_state", value: 1,
                    unit: "contacto"),
        ]).perfil
        XCTAssertEqual(tuya.subtipoSensor, .termometroYContacto)
        XCTAssertEqual(tuya.contactoAbierta, true)
        XCTAssertTrue(tuya.sensores.isEmpty)

        // Termómetro a secas y sensor de otra magnitud: el segundo
        // no gana identidad de termómetro ni de contacto.
        let termometro = dispositivo(.xiaomi, nombre: "Termómetro",
                                     capacidades: [
            .temperature(code: "temperature", value: nil, unit: "°C"),
        ]).perfil
        XCTAssertEqual(termometro.subtipoSensor, .termometro)
        XCTAssertFalse(termometro.contactoDeclarado)
        let humo = dispositivo(.aqara, nombre: "Humo", capacidades: [
            .genericBool(code: "SmokeDetected", value: false,
                         writable: false),
        ]).perfil
        XCTAssertNil(humo.subtipoSensor)
        XCTAssertFalse(humo.contactoDeclarado)

        // Contacto hijo de hub Tapo: categoría subg declarada y
        // campo nativo «open» verdadero = abierta, en su sitio del
        // supercomponente de sensores y no como genérico crudo.
        let tapo = dispositivo(
            .tapo, categoria: "subg.trigger.contact-sensor",
            nombre: "Puerta", capacidades: [
                .genericBool(code: "tapo:open", value: true,
                             writable: false),
            ])
        XCTAssertEqual(tapo.familia, .sensor)
        XCTAssertEqual(tapo.perfil.subtipoSensor, .contacto)
        XCTAssertEqual(tapo.perfil.contactoAbierta, true)
        XCTAssertTrue(tapo.perfil.genericos.isEmpty)

        // Polaridad: un número que no es 0/1 no es un estado, y un
        // código desconocido no se interpreta.
        XCTAssertNil(ContactoPuertaVentana.abierta(
            codigo: "doorcontact_state", valorNumerico: 2))
        XCTAssertNil(ContactoPuertaVentana.abierta(
            codigo: "otro_contacto", valor: true))
    }

    /// Lectura fechada y serie del día: la fecha solo consta si
    /// el proveedor la declara, y el resumen de hoy no mezcla
    /// muestras de ayer, de mañana ni duplicadas.
    func testSensorFechaLecturaYSerieDelDia() {
        let puerta = ProviderDevice(
            provider: .xiaomi, id: "puerta-1", name: "Puerta",
            capabilities: [
                .genericBool(code: "2:1012:contact-state",
                             value: true, writable: false),
            ],
            raw: ["ultima_lectura": .number(1_700_000_120)])
        XCTAssertEqual(
            puerta.perfil.fechaLectura,
            Date(timeIntervalSince1970: 1_700_000_120))
        let termometro = ProviderDevice(
            provider: .aqara, id: "termo-1", name: "Termómetro",
            capabilities: [
                .temperature(code: "CurrentTemperature",
                             value: 21, unit: "°C"),
            ],
            raw: ["ultimaLectura": .string("2027-01-02T01:00:00Z")])
        XCTAssertNotNil(termometro.perfil.fechaLectura)
        // Sin fecha declarada no se inventa ninguna.
        XCTAssertNil(dispositivo(.tuya, categoria: "wsdcg",
                                 capacidades: [
            .temperature(code: "va_temperature", value: 20,
                         unit: "°C"),
        ]).perfil.fechaLectura)

        let inicio = Date(timeIntervalSince1970: 1_700_000_000)
        let serie = HistorySeries(
            code: "temperature", unit: "°C", resolution: .hour,
            samples: [
                HistorySample(date: inicio.addingTimeInterval(-3600),
                              value: 5),
                HistorySample(date: inicio.addingTimeInterval(7200),
                              value: 24),
                HistorySample(date: inicio.addingTimeInterval(3600),
                              value: 18),
                // Duplicada con la misma fecha: manda la última.
                HistorySample(date: inicio.addingTimeInterval(3600),
                              value: 19),
                HistorySample(date: inicio.addingTimeInterval(90_000),
                              value: 30),
            ])
        let deHoy = serie.muestras(
            desde: inicio, hasta: inicio.addingTimeInterval(86_400))
        XCTAssertEqual(deHoy.map(\.value), [19, 24])
        let resumen = serie.textoResumen(
            desde: inicio, hasta: inicio.addingTimeInterval(86_400))
        XCTAssertTrue(resumen.hasPrefix("2 muestras"))
        XCTAssertTrue(resumen.contains("mínimo 19"))
        XCTAssertTrue(resumen.contains("máximo 24"))
    }
}

extension FamiliasTests {
    /// Caldera 4HEAT: una medida técnica declarada sin valor se
    /// conserva (la vista la enseña «sin dato», no la omite) y la
    /// fecha de lectura por sí sola ya es contenido de la sección
    /// Caldera, para no perder cuándo se leyó una placa sin
    /// valores enseñables.
    func testCalderaMedidaSinValorYFechaLectura() {
        let perfil = dispositivo(.fourHeat, capacidades: [
            .power(code: "power", channel: nil, isOn: false),
            .sensor(code: "presion", value: nil, unit: "bar"),
        ]).perfil
        XCTAssertEqual(perfil.caldera?.medidasTecnicas.count, 1)
        XCTAssertEqual(
            perfil.caldera?.medidasTecnicas.first?.codigo, "presion")
        XCTAssertNil(perfil.caldera?.medidasTecnicas.first?.valor)
        XCTAssertTrue(
            EstadoCaldera(fechaLectura: Date()).tieneContenido)
        XCTAssertFalse(EstadoCaldera().tieneContenido)
    }
}

extension FamiliasTests {
    /// Caldera 4HEAT: una segunda alarma o estado declarado (texto,
    /// enumerado o código numérico) no se descarta en silencio: la
    /// primera manda en la sección Caldera y la segunda queda en
    /// «Más controles» en solo lectura; y una declarada sin valor
    /// tampoco desaparece ni pisa a la que sí trae dato.
    func testCalderaSegundaAlarmaYEstadoNoSePierden() {
        let perfil = dispositivo(.fourHeat, capacidades: [
            .genericText(code: "alarm", value: "E1", writable: false),
            .genericNumber(code: "alarm", value: 7, range: nil,
                           unit: nil, writable: false),
            .genericEnum(code: "state", value: "en marcha",
                         values: ["en marcha", "bloqueo"],
                         writable: false),
            .genericText(code: "state", value: nil, writable: false),
            .genericNumber(code: "state", value: nil, range: nil,
                           unit: nil, writable: false),
        ]).perfil
        XCTAssertEqual(perfil.caldera?.alarmaTexto, "E1")
        XCTAssertEqual(perfil.caldera?.estado, "en marcha")
        XCTAssertEqual(perfil.genericos.count, 3)
    }
}

extension FamiliasTests {
    /// Narrativa de cámara sin marca: detecciones legibles sin
    /// repetir ni enseñar códigos crudos, intercomunicación y
    /// giro solo si se declaran, recorrido PTZ con el zoom sin
    /// grados inventados, rango de control solo si se declara y
    /// desactivada/tapa/sonido/patrulla en el actual. Lo no
    /// declarado sigue sin aparecer.
    func testNarrativaCamaraSinMarca() {
        var estado = EstadoCamara(
            privacidad: false, giroDeclarado: true,
            ptz: PTZState(canPan: true, canTilt: false,
                          canZoom: true, panRange: -90...90,
                          zoomRange: 1...4),
            intercom: IntercomState(session: .idle, canTalk: false),
            detecciones: ["person", "human", "vehicle", "codigo_raro"],
            controles: [
                ControlCamara(papel: .intervaloAvisos,
                              codigo: "alarm-interval",
                              valorNumero: 30, rango: 0...300,
                              unidad: "s", escribible: true),
                ControlCamara(papel: .deteccionSonido,
                              codigo: "decibel_switch",
                              valorBool: true, escribible: true),
                ControlCamara(papel: .patrulla,
                              codigo: "cruise_switch",
                              valorBool: true, escribible: true),
            ])
        XCTAssertEqual(estado.deteccionesTexto,
                       ["persona", "vehículo", "otra detección"])
        XCTAssertEqual(estado.textoIntercomunicacion,
                       "solo escuchar")
        XCTAssertEqual(estado.textoGiro,
                       "gira y acerca la imagen")
        XCTAssertEqual(estado.textoRecorridoPTZ,
                       "giro -90°…90° · zoom 1…4")
        XCTAssertEqual(
            estado.control(.intervaloAvisos)?.textoRango,
            "0…300 s")
        XCTAssertEqual(
            estado.resumenActual,
            "Viendo · detección de sonido activada · de patrulla")

        // Giro declarado sin ejes: se dice, sin ejes inventados.
        estado.ptz = nil
        XCTAssertEqual(estado.textoGiro,
                       "giro declarado, ejes sin dato")
        XCTAssertNil(estado.textoRecorridoPTZ)
        // Sin giro ni intercomunicación declarados: nada.
        estado.giroDeclarado = false
        estado.intercom = nil
        XCTAssertNil(estado.textoGiro)
        XCTAssertNil(estado.textoIntercomunicacion)
        // Sin rango declarado no hay recorrido que enseñar.
        XCTAssertNil(ControlCamara(
            papel: .sensibilidadMovimiento,
            codigo: "motion_sensitivity",
            valorNumero: 1).textoRango)
        // Desactivada manda en el actual aunque conste viendo.
        estado.controles.append(ControlCamara(
            papel: .activa, codigo: "CameraActiveStatus",
            valorBool: false))
        XCTAssertTrue(estado.resumenActual?
            .hasPrefix("Cámara desactivada") == true)
    }
}

extension FamiliasTests {
    /// Filas fijas e histórico del enchufe sin datos falsos: hoy,
    /// mes y total se rotulan aunque no se declaren, una medida
    /// sin valor no tapa el dato de otro código, lo duplicado no
    /// se repite, un valor no finito es «sin dato», los canales
    /// sin leer no cuentan como apagados y un código con dos
    /// magnitudes de histórico ofrece las dos series.
    func testEnchufeFilasFijasEHistorialPorMagnitud() {
        XCTAssertEqual(EstadoEnchufe.magnitudesConsumo.map {
            MedidaEnchufe.nombre($0)
        }, ["Consumo de hoy", "Consumo del mes", "Consumo total"])

        let perfil = dispositivo(.smartThings, categoria: "Plug",
                                 capacidades: [
            .power(code: "main:switch:switch", channel: 1, isOn: true),
            .power(code: "outlet2:switch:switch", channel: 2,
                   isOn: nil),
            // Misma medida dos veces y otra sin valor delante del
            // dato real de otro componente.
            .energy(code: "main:powerMeter:power", kind: .power,
                    value: nil, unit: "W"),
            .energy(code: "main:powerMeter:power", kind: .power,
                    value: nil, unit: "W"),
            .energy(code: "outlet2:powerMeter:power", kind: .power,
                    value: 7, unit: "W"),
            .energy(code: "main:energyMeter:energy",
                    kind: .totalConsumption, value: .nan, unit: "kWh"),
            .energyHistory(EnergyHistoryState(
                code: "main:powerMeter:power",
                kinds: [.power, .totalConsumption])),
            .energy(code: "main:powerMeter:total",
                    kind: .totalConsumption, value: 3, unit: "kWh"),
        ]).perfil
        let enchufe = perfil.enchufe
        XCTAssertEqual(enchufe?.medidas.count, 4)
        XCTAssertEqual(enchufe?.potenciaAhora?.valor, 7)
        // El total con valor manda sobre el no finito, que queda
        // declarado sin valor y nunca se pinta «nan kWh».
        XCTAssertEqual(enchufe?.medida(.totalConsumption)?.valor, 3)
        XCTAssertEqual(EstadoEnchufe.numeroConsumo(
            .nan, unidad: "kWh"), "sin dato")
        XCTAssertNil(enchufe?.medida(.todayConsumption))
        XCTAssertNil(enchufe?.medida(.monthConsumption))
        XCTAssertEqual(enchufe?.textoCanales,
                       "2 · 1 encendidos · 1 sin dato")
        XCTAssertTrue(enchufe?.resumenListado.contains {
            $0.contains("1 sin dato")
        } ?? false)
        // Histórico: potencia con su unidad; el consumo total del
        // mismo código no tiene medida de ese código y magnitud
        // con unidad (la suya es otro código), así que no se le
        // presta la unidad ni se ofrece serie inventada.
        XCTAssertEqual(enchufe?.historial.map(\.nombre), ["Potencia"])
        XCTAssertEqual(enchufe?.textoHistorial, "Potencia")

        // Con las dos magnitudes medidas bajo el código del
        // histórico, las dos series se ofrecen.
        let completo = dispositivo(.tuya, categoria: "cz",
                                   capacidades: [
            .power(code: "switch_1", channel: 1, isOn: true),
            .energy(code: "cur_power", kind: .power,
                    value: 10, unit: "W"),
            .energy(code: "cur_power", kind: .totalConsumption,
                    value: 2, unit: "kWh"),
            .energyHistory(EnergyHistoryState(
                code: "cur_power",
                kinds: [.power, .totalConsumption])),
        ]).perfil
        XCTAssertEqual(completo.enchufe?.historial.map(\.nombre),
                       ["Potencia", "Consumo total"])
        XCTAssertEqual(completo.historialEnergia.count, 2)
        XCTAssertEqual(completo.enchufe?.textoHistorial,
                       "Potencia · Consumo total")
        XCTAssertTrue(completo.historiales.isEmpty)
    }

    /// Papeles con guiones (dialecto MIoT: `input-source`,
    /// `fan-level`) se agrupan igual que sin ellos, sin cambiar
    /// el código de escritura; y el ventilador del aire convive
    /// con el termostato tipado en vez de perderse al agrupar.
    func testPapelesConGuionesYVentiladorConTermostato() {
        let tv = dispositivo(.xiaomi, modelo: "ejemplo.tv.1",
                             capacidades: [
            .genericEnum(code: "2:1:input-source", value: "HDMI1",
                         values: ["HDMI1", "HDMI2"], writable: true),
            .genericEnum(code: "2:2:playback-status",
                         value: "playing",
                         values: ["playing", "paused"],
                         writable: true),
        ]).perfil
        XCTAssertEqual(tv.reproductor?.fuente, "HDMI1")
        XCTAssertEqual(tv.reproductor?.reproduciendo, true)
        XCTAssertTrue(tv.genericos.isEmpty)

        let aire = dispositivo(.xiaomi,
                               modelo: "ejemplo.aircondition.1",
                               capacidades: [
            .thermostat(currentTemperature: 24,
                        targetTemperature: 22, targetRange: 16...30,
                        mode: "Cool", availableModes: ["Cool", "Heat"]),
            .genericEnum(code: "2:5:fan-level", value: "Auto",
                         values: ["Auto", "Low", "High"],
                         writable: true),
        ]).perfil
        XCTAssertEqual(aire.familia, .clima)
        XCTAssertEqual(aire.termostato?.consigna, 22)
        XCTAssertEqual(aire.clima?.modoVentilador, "Auto")
        XCTAssertEqual(aire.clima?.codigoModoVentilador,
                       "2:5:fan-level")
        XCTAssertTrue(aire.genericos.isEmpty)
    }

    /// Intervalos de apertura desde muestras normalizadas
    /// (0 = abierta, 1 = cerrada): si la primera ya viene
    /// abierta su apertura es nil (venía abierta, sin fingir
    /// hora), y sin muestra de cierre el cierre es nil.
    func testIntervalosAperturaPrimeraMuestraAbierta() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        func muestra(_ minutos: Double, _ valor: Double)
            -> HistorySample {
            HistorySample(
                date: t0.addingTimeInterval(minutos * 60),
                value: valor)
        }
        // Venía abierta, cierra, abre y sigue abierta.
        let intervalos = IntervaloApertura.intervalos(desde: [
            muestra(0, 0), muestra(10, 0), muestra(20, 1),
            muestra(30, 1), muestra(40, 0),
        ])
        XCTAssertEqual(intervalos.count, 2)
        XCTAssertNil(intervalos[0].apertura)
        XCTAssertEqual(intervalos[0].cierre,
                       t0.addingTimeInterval(20 * 60))
        XCTAssertEqual(intervalos[1].apertura,
                       t0.addingTimeInterval(40 * 60))
        XCTAssertNil(intervalos[1].cierre)
        // Cerrada todo el rato: ningún intervalo. Un valor que
        // no es 0/1 no es un estado y no abre nada.
        XCTAssertTrue(IntervaloApertura.intervalos(desde: [
            muestra(0, 1), muestra(10, 2), muestra(20, 1),
        ]).isEmpty)
        XCTAssertTrue(
            IntervaloApertura.intervalos(desde: []).isEmpty)
    }

    /// Cámara Tapo: la tapa de lente declarada (`lens_mask`, solo
    /// lectura) se agrupa por su papel en la especificación de
    /// cámara, no queda cruda en «Más controles» ni nace escribible.
    func testTapaLenteTapoAgrupada() {
        let perfil = dispositivo(.tapo, categoria: "SMART.IPCAMERA",
                                 capacidades: [
            .camera(privacy: nil, nightVision: nil,
                    motionDetection: nil, recording: nil,
                    panTilt: false),
            .genericBool(code: "lens_mask", value: true,
                         writable: false),
        ]).perfil
        let tapa = perfil.estadoCamara?.control(.tapaFisica)
        XCTAssertEqual(tapa?.codigo, "lens_mask")
        XCTAssertEqual(tapa?.valorBool, true)
        XCTAssertEqual(tapa?.escribible, false)
        XCTAssertTrue(perfil.genericos.isEmpty)
    }
}

extension FamiliasTests {
    /// Actual e historial de cámara y enchufe sin datos falsos:
    /// historial declarado sin eventos leídos es «sin dato» (no
    /// «sin eventos») y sin declarar no aparece; el «Ahora» del
    /// enchufe dice canales apagados y sin dato sin darlos por
    /// apagados, y sin ningún dato es nil; batería y cuenta
    /// atrás no finitas o fuera de rango quedan sin dato.
    func testActualEHistorialCamaraEnchufeSinDatosFalsos() {
        XCTAssertNil(EstadoCamara().textoHistorial)
        XCTAssertEqual(
            EstadoCamara(historialEventos: true).textoHistorial,
            "sin dato")
        let conEvento = EstadoCamara(
            historialEventos: true,
            eventosRecientes: [DoorEvent(
                id: "1",
                date: Date(timeIntervalSince1970: 1_700_000_000),
                kind: "motion")])
        XCTAssertTrue(conEvento.textoHistorial?
            .hasPrefix("1 evento leído · último: "
                + "movimiento detectado") == true)
        XCTAssertNil(EstadoCamara(
            bateria: 140, bateriaDeclarada: true).bateria)
        XCTAssertNil(EstadoCamara(
            bateria: .nan, bateriaDeclarada: true).bateria)
        XCTAssertTrue(EstadoCamara(
            bateria: .nan, bateriaDeclarada: true)
            .resumenListado.contains("batería sin dato"))

        let regleta = EstadoEnchufe(
            esRegleta: true,
            canales: [
                CanalEnchufe(canal: 1, encendido: true),
                CanalEnchufe(canal: 2, encendido: false),
                CanalEnchufe(canal: 3, encendido: nil),
            ],
            medidas: [MedidaEnchufe(
                codigo: "cur_power", magnitud: .power,
                valor: 12, unidad: "W")])
        XCTAssertEqual(
            regleta.resumenActual,
            "1 canal encendido · 1 apagado · 1 sin dato"
                + " · potencia 12 W")
        XCTAssertEqual(
            EstadoEnchufe(canales: [
                CanalEnchufe(canal: 1, encendido: false),
            ]).resumenActual, "Apagado")
        XCTAssertNil(EstadoEnchufe(canales: [
            CanalEnchufe(canal: 1, encendido: nil),
        ]).resumenActual)

        let cuenta = CuentaAtrasEnchufe(
            codigo: "countdown_1", canal: 1, valor: .nan,
            unidad: "s", rango: 0...Double.infinity,
            escribible: true)
        XCTAssertNil(cuenta.valor)
        XCTAssertNil(cuenta.rango)
        XCTAssertFalse(cuenta.programable)
        XCTAssertEqual(cuenta.texto, "sin dato")
        XCTAssertEqual(
            CuentaAtrasEnchufe.textoDuracion(segundos: .nan),
            "sin dato")
        XCTAssertNil(ControlCamara(
            papel: .intervaloAvisos, codigo: "alarm-interval",
            valorNumero: 30, rango: 0...Double.infinity,
            unidad: "s").textoRango)
    }

    /// Identidad y actual del supercomponente (termómetro/puerta,
    /// persiana, clima, TV): dato real declarado o «sin dato»,
    /// nunca un estado supuesto, igual sea la marca que sea.
    func testIdentidadYActualSupercomponente() {
        let puerta = dispositivo(.aqara, nombre: "Puerta",
                                 capacidades: [
            .genericBool(code: "1:Contact:ContactSensorState",
                         value: false, writable: false),
        ]).perfil
        XCTAssertEqual(puerta.identidadSupercomponente,
                       "Sensor de puerta / ventana")
        XCTAssertEqual(puerta.textoActualSupercomponente, "abierta")

        let termometroSinValor = dispositivo(
            .tuya, categoria: "wsdcg", capacidades: [
                .temperature(code: "va_temperature", value: nil,
                             unit: "°C"),
                .humidity(code: "va_humidity", value: nil),
            ]).perfil
        XCTAssertEqual(termometroSinValor.identidadSupercomponente,
                       "Termómetro")
        XCTAssertEqual(termometroSinValor.textoActualSupercomponente,
                       "temperatura sin dato · humedad sin dato")

        let persianaSinPosicion = dispositivo(
            .tuya, categoria: "cl", capacidades: [
                .cover(code: "percent_control", position: nil,
                       range: 0...100, writable: true),
            ]).perfil
        XCTAssertEqual(persianaSinPosicion.identidadSupercomponente,
                       "Persiana / cortina")
        XCTAssertEqual(persianaSinPosicion.textoActualSupercomponente,
                       "sin dato")

        let climaSinDato = dispositivo(.tuya, categoria: "kt").perfil
        XCTAssertEqual(climaSinDato.identidadSupercomponente, "Clima")
        XCTAssertEqual(climaSinDato.textoActualSupercomponente,
                       "sin dato")

        let tvSinDato = dispositivo(
            .smartThings, categoria: "Television").perfil
        XCTAssertEqual(tvSinDato.identidadSupercomponente,
                       "Televisión")
        XCTAssertEqual(tvSinDato.textoActualSupercomponente,
                       "sin dato")

        // Otra familia no gana un actual de este contrato.
        let luz = dispositivo(.tuya, categoria: "dj").perfil
        XCTAssertNil(luz.textoActualSupercomponente)
    }

    /// Humedad y batería declaradas dos veces (alias o segundo
    /// endpoint, p. ej. Aqara `CurrentHumidity` + `Humidity`): la
    /// primera con valor manda, la otra queda como medida visible y
    /// una sin valor no borra la válida ni deja «sin dato» falso.
    func testHumedadYBateriaDuplicadasNoSePisan() {
        let termometro = dispositivo(.aqara, nombre: "Termómetro",
                                     capacidades: [
            .temperature(code: "CurrentTemperature", value: 21.5,
                         unit: "°C"),
            .humidity(code: "1:Humidity:CurrentHumidity", value: 45),
            .humidity(code: "2:Humidity:Humidity", value: nil),
            .battery(code: "1:Battery:BatteryPercentage",
                     percentage: 88),
            .battery(code: "1:Battery:RemainingBattery",
                     percentage: nil),
        ]).perfil
        XCTAssertEqual(termometro.humedad, 45)
        XCTAssertEqual(termometro.bateria, 88)
        XCTAssertEqual(termometro.sensores.count, 2)
        XCTAssertEqual(termometro.sensores.first?.codigo,
                       "2:Humidity:Humidity")
        XCTAssertNil(termometro.sensores.first?.valor)
        XCTAssertEqual(termometro.sensores.last?.codigo,
                       "1:Battery:RemainingBattery")

        // Primera sin valor y segunda con valor: manda la que lo
        // trae y la primera queda visible «sin dato», no se pierde.
        let puerta = dispositivo(.aqara, nombre: "Puerta",
                                 capacidades: [
            .genericBool(code: "1:Contact:ContactSensorState",
                         value: true, writable: false),
            .battery(code: "1:Battery:BatteryLevel", percentage: nil),
            .battery(code: "1:Battery:BatteryPercentage",
                     percentage: 64),
            .humidity(code: "1:Humidity:Humidity", value: nil),
            .humidity(code: "1:Humidity:CurrentHumidity", value: 40),
        ]).perfil
        XCTAssertEqual(puerta.bateria, 64)
        XCTAssertEqual(puerta.humedad, 40)
        XCTAssertEqual(puerta.sensores.map { $0.codigo }, [
            "1:Battery:BatteryLevel", "1:Humidity:Humidity",
        ])
        XCTAssertTrue(puerta.sensores.allSatisfy { $0.valor == nil })
    }

    /// Temperatura declarada dos veces (segundo endpoint Aqara
    /// `CurrentTemperature`): la primera sin valor no tapa la
    /// válida posterior ni una posterior sin valor borra la
    /// principal; la que no manda queda visible con su código,
    /// igual que humedad y batería duplicadas.
    func testTemperaturaDuplicadaNoSePisa() {
        let termometro = dispositivo(.aqara, nombre: "Termómetro",
                                     capacidades: [
            .temperature(code: "1:Temperature:CurrentTemperature",
                         value: nil, unit: "°C"),
            .temperature(code: "2:Temperature:CurrentTemperature",
                         value: 21.5, unit: "°C"),
        ]).perfil
        XCTAssertEqual(termometro.temperatura?.valor, 21.5)
        XCTAssertEqual(termometro.sensores.map { $0.codigo },
                       ["1:Temperature:CurrentTemperature"])
        XCTAssertTrue(termometro.sensores.allSatisfy {
            $0.valor == nil
        })

        let conValor = dispositivo(.aqara, nombre: "Termómetro",
                                   capacidades: [
            .temperature(code: "1:Temperature:CurrentTemperature",
                         value: 20, unit: "°C"),
            .temperature(code: "2:Temperature:CurrentTemperature",
                         value: nil, unit: "°C"),
        ]).perfil
        XCTAssertEqual(conValor.temperatura?.valor, 20)
        XCTAssertEqual(conValor.sensores.map { $0.codigo },
                       ["2:Temperature:CurrentTemperature"])
    }

    /// Dos contactos declarados (segundo endpoint Aqara): el
    /// segundo no desaparece; queda visible como extra con su
    /// código y su estado. Si el primero no trae estado y el
    /// segundo sí, manda el que lo trae y el primero queda extra
    /// «sin dato», igual que humedad y batería duplicadas.
    func testSegundoContactoNoSePierde() {
        let puerta = dispositivo(.aqara, nombre: "Puerta",
                                 capacidades: [
            .genericBool(code: "1:Contact:ContactSensorState",
                         value: true, writable: false),
            .genericBool(code: "2:Contact:ContactSensorState",
                         value: false, writable: false),
        ]).perfil
        XCTAssertEqual(puerta.contactoAbierta, false)
        XCTAssertEqual(puerta.contactosExtra.count, 1)
        XCTAssertEqual(puerta.contactosExtra.first?.codigo,
                       "2:Contact:ContactSensorState")
        XCTAssertEqual(puerta.contactosExtra.first?.abierta, true)
        XCTAssertTrue(puerta.genericos.isEmpty)

        let sinDato = dispositivo(.aqara, nombre: "Ventana",
                                  capacidades: [
            .genericBool(code: "1:Contact:ContactSensorState",
                         value: nil, writable: false),
            .genericBool(code: "2:Contact:ContactSensorState",
                         value: false, writable: false),
        ]).perfil
        XCTAssertEqual(sinDato.contactoAbierta, true)
        XCTAssertEqual(sinDato.contactosExtra.first?.codigo,
                       "1:Contact:ContactSensorState")
        XCTAssertNil(sinDato.contactosExtra.first?.abierta ?? nil)
    }
}

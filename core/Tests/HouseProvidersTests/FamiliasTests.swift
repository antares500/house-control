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
}

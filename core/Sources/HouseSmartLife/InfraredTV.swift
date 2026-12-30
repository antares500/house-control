import Foundation
import HouseCore

/// Televisores (y decodificadores, TV boxes, proyectores, amplificadores) controlados por un emisor IR Smart Life.
///
/// Aquí acaban dos tipos de mando:
/// - un mando de la biblioteca de Tuya (`infrared_tv` y amigos): la nube del emisor conoce
/// los códigos de la marca, y cada tecla es un comando cuyo código y valor son el nombre de
/// la tecla (`Power`, `Volume+`, `Channel-`, `OK`…), más `C` para un número de canal;
/// - un mando cuyas teclas se aprendieron (`infrared_diy`): sus teclas no son comandos en
/// absoluto, así que cada una es una escena Tap-to-Run en Smart Life que nombra el enlace del
/// plano (`tuya.keys: {"power": sceneId, …}` con `tuya.homeId`). Las escenas también añaden
/// teclas a un mando de biblioteca.
///
/// El infrarrojo va en un sentido: el televisor nunca dice si está encendido ni a qué volumen.
/// El panel conserva su propia idea de eso, y esto recuerda lo último que conmutó, para que
/// una tecla `Power` conmutadora solo se pulse cuando se cree que el televisor está en el otro estado.
@MainActor
final class InfraredTV {
    /// Segundos entre dos pulsaciones del mismo mando (el emisor necesita un respiro).
    var spacing: TimeInterval = 0.35
    /// Cuánto esperan los dígitos al siguiente antes de enviar el número de canal.
    var digitPause: TimeInterval = 1.4
    private var lastKey: [String: Date] = [:]
    private var believedOn: [String: Bool] = [:]
    private var digits: [String: (number: String, task: Task<Void, Never>)] = [:]

    struct Press {
        /// Un comando para el propio mando, o una escena que ejecutar.
        enum Action { case command([String: Any]), scene(homeId: String, sceneId: String) }
        let key: String
        let action: Action
    }

    /// Ejecuta el cambio del panel (`on`, `muted`, o una acción: `key`) en el mando.
    /// `send` envía un comando, `trigger` ejecuta una escena.
    func apply(patch: [String: Any], state: [String: Any], link: [String: Any], codes: Set<String>, to deviceId: String,
               send: @escaping ([String: Any]) async throws -> Void,
               trigger: @escaping (String, String) async throws -> Void,
               note: @escaping (String) -> Void) async throws {
        var presses: [Press] = []
        let plan = TuyaMapper.InfraredTVKeys(codes: codes, link: link)
        if let on = patch["on"] as? Bool {
            if let discrete = plan.press(on ? "powerOn" : "powerOff") {
                presses.append(discrete)
            } else if (believedOn[deviceId] ?? !on) != on, let toggle = plan.press("power") {
                presses.append(toggle)
            } else if plan.press("power") == nil {
                throw CommandRejection(message: "Este mando no tiene tecla de encendido", fields: ["on"])
            }
            believedOn[deviceId] = on
        }
        if patch["muted"] != nil {
            guard let mute = plan.press("mute") else { throw CommandRejection(message: "Este mando no tiene tecla de silencio", fields: ["muted"]) }
            presses.append(mute)
        }
        if let key = patch["key"] as? String {
            if key.count == 1, key.first?.isNumber == true, plan.press(key) == nil, plan.hasChannelNumber {
                typeDigit(key, deviceId: deviceId, send: send, note: note)
                return
            }
            if key == "power" { believedOn[deviceId] = !(believedOn[deviceId] ?? (state["on"] as? Bool ?? false)) }
            guard let press = plan.press(key) else {
                throw CommandRejection(message: "Este mando no tiene tecla «\(key)»", fields: [])
            }
            presses.append(press)
        }
        for press in presses { try await run(press, deviceId: deviceId, send: send, trigger: trigger, note: note) }
    }

    private func run(_ press: Press, deviceId: String, send: ([String: Any]) async throws -> Void,
                     trigger: (String, String) async throws -> Void, note: (String) -> Void) async throws {
        if let last = lastKey[deviceId] {
            let wait = spacing - Date().timeIntervalSince(last)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        }
        defer { lastKey[deviceId] = Date() }
        switch press.action {
        case .command(let command):
            do { try await send(command) } catch {
                if tuyaCode(of: error) == "2008" {
                    throw CommandRejection(message: "este mando no tiene código infrarrojo para «\(press.key)» (código Tuya 2008)", fields: [])
                }
                throw error
            }
        case .scene(let homeId, let sceneId):
            try await trigger(homeId, sceneId)
            note("IR \(press.key) via Smart Life scene → ok")
        }
    }

    /// Los dígitos de un número de canal salen juntos, como `C`, cuando la escritura hace pausa.
    private func typeDigit(_ digit: String, deviceId: String, send: @escaping ([String: Any]) async throws -> Void,
                           note: @escaping (String) -> Void) {
        let number = String(((digits[deviceId]?.number ?? "") + digit).suffix(3))
        digits[deviceId]?.task.cancel()
        let pause = digitPause
        let task = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.digits[deviceId] = nil
            guard let channel = Int(number), channel > 0 else { return }
            do { try await send(["code": "C", "value": channel]) } catch { note("canal \(channel) → \(error.localizedDescription)") }
        }
        digits[deviceId] = (number, task)
    }
}

extension TuyaMapper {
    /// Categorías Smart Life de mandos IR que se muestran como televisores.
    static let infraredTVCategories: Set<String> = [
        "infrared_tv", "infrared_stb", "infrared_box", "infrared_tv_box", "infrared_projector", "infrared_amplifier", "infrared_av",
    ]

    /// Los nombres de tecla del mando (tal como los escribe la biblioteca IR de Tuya) para cada
    /// tecla del vocabulario de la app, la más probable primero. Comparados sin mayúsculas, espacios, `_` ni `/`.
    static let infraredTVNames: [String: [String]] = [
        "power": ["Power", "PowerToggle", "OnOff"],
        "powerOn": ["PowerOn"], "powerOff": ["PowerOff"],
        "volumeUp": ["Volume+", "Vol+", "VolumeUp", "VolUp"],
        "volumeDown": ["Volume-", "Vol-", "VolumeDown", "VolDown"],
        "mute": ["Mute", "Silence"],
        "channelUp": ["Channel+", "Ch+", "ChannelUp", "ChUp", "Program+"],
        "channelDown": ["Channel-", "Ch-", "ChannelDown", "ChDown", "Program-"],
        "up": ["Up"], "down": ["Down"], "left": ["Left"], "right": ["Right"],
        "ok": ["OK", "Enter", "Confirm", "Select"],
        "back": ["Back", "Return", "Exit"],
        "home": ["Home"], "menu": ["Menu"],
        "info": ["Info", "Display"], "guide": ["Guide", "EPG"],
        "settings": ["Settings", "Setting", "Setup"],
        "input": ["Input", "Source", "Signal", "TV/AV", "AV/TV", "AV"],
        "playpause": ["PlayPause", "Play/Pause"], "play": ["Play"], "pause": ["Pause"], "stop": ["Stop"],
        "next": ["Next"], "previous": ["Previous", "Prev"],
        "rewind": ["Rewind", "Backward", "FastBack"], "forward": ["Forward", "FastForward", "FF"],
    ]

    private static func squash(_ s: String) -> String {
        s.lowercased().filter { !" _/".contains($0) }
    }

    /// Lo que puede hacer un mando de televisor IR: sus teclas de biblioteca (`codes`; el valor
    /// de comando de una tecla es su nombre) y las escenas que añade su enlace.
    struct InfraredTVKeys {
        private var commands: [String: [String: Any]] = [:]
        private var scenes: [String: (String, String)] = [:]
        let hasChannelNumber: Bool

        init(codes: Set<String>, link: [String: Any]) {
            let byName = Dictionary(codes.map { (TuyaMapper.squash($0), $0) }, uniquingKeysWith: { a, _ in a })
            func command(_ code: String) -> [String: Any] { ["code": code, "value": code] }
            for (key, names) in TuyaMapper.infraredTVNames {
                if let code = names.lazy.compactMap({ byName[TuyaMapper.squash($0)] }).first { commands[key] = command(code) }
            }
            for digit in 0...9 {
                let names = ["\(digit)", "Num\(digit)", "Digit\(digit)", "Key\(digit)"]
                if let code = names.lazy.compactMap({ byName[TuyaMapper.squash($0)] }).first { commands["\(digit)"] = command(code) }
            }
            hasChannelNumber = codes.contains("C")
            let homeId = link["homeId"] as? String ?? ""
            for (key, value) in link["keys"] as? [String: Any] ?? [:] {
                guard let sceneId = value as? String, !sceneId.isEmpty, !homeId.isEmpty else { continue }
                scenes[key] = (homeId, sceneId)
            }
        }

        /// Una tecla aprendida gana a la de la biblioteca: alguien la enlazó a propósito.
        func press(_ key: String) -> InfraredTV.Press? {
            if let (home, scene) = scenes[key] { return .init(key: key, action: .scene(homeId: home, sceneId: scene)) }
            if let command = commands[key] { return .init(key: key, action: .command(command)) }
            return nil
        }

        /// Las funciones del panel para este mando (ver `TVService`): solo teclas, nunca un nivel.
        var features: [String: Any] {
            var keys = TVVocabulary.keys.filter { press($0) != nil }
            if hasChannelNumber { keys += (0...9).map(String.init).filter { !keys.contains($0) } }
            let power = press("power") != nil || press("powerOn") != nil || press("powerOff") != nil
            if power, !keys.contains("power") { keys.append("power") }
            return [
                "power": power,
                "volume": press("volumeUp") != nil || press("volumeDown") != nil ? "steps" : "none",
                "mute": press("mute") != nil,
                "keys": keys, "apps": [], "sources": [], "text": false,
                // Nada vuelve por infrarrojo: lo que muestra el panel es su propia suposición.
                "estimated": true,
            ]
        }
    }
}

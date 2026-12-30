import Foundation
import HouseCore

/// Autocomprobaciones sin conexión y el diagnóstico de solo lectura tras los flags de línea
/// de comandos del binario Mac (`--selftest-mapper`, `--selftest-infrared`, `--selftest-transport`, `--diagnose`).
public enum SelfTest {
    /// Ejecuta la comprobación nombrada en `arguments` y sale; vuelve cuando no se pidió ninguna.
    @MainActor
    public static func runIfRequested(_ arguments: [String] = CommandLine.arguments) {
        // Imprime el sobre de petición Smart Life para entradas fijas, para poder comparar el
        // puerto con la implementación Python de referencia.
        if arguments.contains("--selftest-transport") {
            typealias T = SmartLifeService.Transport
            let rid = "11111111-2222-3333-4444-555555555555"
            let hashKey = T.md5Hex(rid + "refresh-token")
            let secret = T.secret(requestId: rid, hashKey: hashKey)
            let enc = try! T.encrypt("{\"homeId\":\"42\"}", secret: secret, nonce: "ABCDEFGHJKMN")
            print(hashKey, secret, enc, try! T.decrypt(enc, secret: secret),
                  T.sign(hashKey: hashKey, headers: [("X-appKey", "app"), ("X-requestId", rid), ("X-sid", ""), ("X-time", "1700000000000"), ("X-token", "tok")], query: enc, body: ""),
                  separator: "\n")
            exit(0)
        }
        // Imprime los comandos construidos para acciones típicas.
        if arguments.contains("--selftest-mapper") {
            let ir: Set<String> = ["PowerOn", "PowerOff", "T", "M", "F"]
            let bulb: Set<String> = ["switch_led", "work_mode", "bright_value_v2", "temp_value_v2", "colour_data_v2"]
            let ranges: TuyaMapper.Ranges = ["bright_value_v2": (10, 1000), "temp_value_v2": (0, 1000)]
            let cases: [(String, [[String: Any]])] = [
                ("ir encendido+calor+24", TuyaMapper.acCommands(patch: ["on": true, "mode": "heat", "target": 24.0], link: [:], codes: ir)),
                ("ir apagado", TuyaMapper.acCommands(patch: ["on": false], link: [:], codes: ir)),
                ("ir ventilador alto", TuyaMapper.acCommands(patch: ["fan": "high"], link: [:], codes: ir)),
                ("bombilla encendida 50%", TuyaMapper.lightCommands(patch: ["on": true, "brightness": 0.5], state: [:], link: [:], codes: bulb, ranges: ranges)),
                ("bombilla 2700K", TuyaMapper.lightCommands(patch: ["temp": 2700.0], state: [:], link: [:], codes: bulb, ranges: ranges)),
                ("bombilla color", TuyaMapper.lightCommands(patch: ["color": "#ff5a4f"], state: ["brightness": 0.8], link: [:], codes: bulb, ranges: ranges)),
                ("enchufe encendido (nada conocido)", TuyaMapper.lightCommands(patch: ["on": true], state: [:], link: [:], codes: [])),
            ]
            for (name, commands) in cases {
                let data = try! JSONSerialization.data(withJSONObject: commands, options: [.sortedKeys])
                print(name, "→", String(data: data, encoding: .utf8)!)
            }
            exit(0)
        }
        // Juega cambios típicos contra un mando en la nube simulado cuya temperatura es fija
        // en modo Auto, e imprime las pulsaciones.
        if arguments.contains("--selftest-infrared") {
            Task { @MainActor in
                for line in await infraredTranscript() { print(line) }
                exit(0)
            }
            RunLoop.main.run()
        }
        // `--diagnose <id> [<id>…]` imprime lo que Smart Life informa de esos dispositivos
        // (estado + especificación). Solo lee; nada se envía a los dispositivos.
        if let flag = arguments.firstIndex(of: "--diagnose") {
            let ids = Array(arguments[(flag + 1)...])
            let directory = PlanStore().directory
            let cloud = SmartLifePlatform(directory: directory) { FileSecretStore(url: directory.appendingPathComponent("\($0).json")) }
            Task { @MainActor in
                let dump = await cloud.diagnostics(for: ids)
                let data = (try? JSONSerialization.data(withJSONObject: dump, options: [.prettyPrinted, .sortedKeys])) ?? Data()
                print(String(data: data, encoding: .utf8) ?? "{}")
                exit(0)
            }
            RunLoop.main.run()
        }
    }

    /// Una línea por caso: las pulsaciones que recibió un aire infrarrojo y cómo terminó el cambio.
    @MainActor
    static func infraredTranscript() async -> [String] {
        let remote = InfraredRemote()
        remote.spacing = 0
        var cloud: [String: Any] = ["M": 2, "T": 24, "F": 0, "power": false] // lo que recuerda Tuya
        var presses: [String] = []
        let send: ([String: Any]) async throws -> Void = { command in
            let code = command["code"] as? String ?? "", value = command["value"]
            if code == "T", cloud["M"] as? Int == 2 || value as? Int == 31 {
                presses.append("\(code)=\(value ?? "") ✗")
                throw SmartLifeService.Failure(message: "command or value not support (code 2008)", code: "2008")
            }
            presses.append("\(code)=\(value ?? "")")
            if code == "PowerOn" || code == "PowerOff" { cloud["power"] = code == "PowerOn" } else { cloud[code] = value }
        }
        let cases: [(String, [String: Any], [String: Any])] = [
            ("ventilador apagado (guardado)", ["fan": "high"], ["on": false, "mode": "cool", "target": 24.0, "fan": "high"]),
            ("encender (envía el ventilador guardado)", ["on": true], ["on": true, "mode": "cool", "target": 24.0, "fan": "high"]),
            ("25° mientras la nube está en Auto", ["target": 25.0], ["on": true, "mode": "cool", "target": 25.0, "fan": "high"]),
            ("26° después", ["target": 26.0], ["on": true, "mode": "cool", "target": 26.0, "fan": "high"]),
            ("un ajuste que el mando no tiene", ["target": 31.0], ["on": true, "mode": "cool", "target": 31.0, "fan": "high"]),
            ("apagar", ["on": false], ["on": false, "mode": "cool", "target": 26.0, "fan": "high"]),
        ]
        var lines: [String] = []
        for (name, patch, state) in cases {
            presses = []
            var outcome = "ok"
            do { try await remote.apply(patch: patch, state: state, to: "remote", send: send, note: { presses.append("(\($0))") }) }
            catch let rejected as InfraredRemote.Rejection { outcome = "rechazado \(rejected.fields): \(rejected.message)" }
            catch { outcome = "\(error)" }
            lines.append("\(name) → \(presses.joined(separator: "  ")) → \(outcome)")
        }
        return lines
    }
}

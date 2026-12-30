import Foundation
import HouseCore
import HouseProviders

/// Smart Life para el concentrador de dispositivos: la cuenta enlazada por QR cuando la hay,
/// si no un proyecto Tuya Cloud («Advanced»). Las compilaciones que incluyen este módulo
/// pasan `SmartLifePlatform.init` a `DeviceHub(cloud:)`; la compilación App Store de la app
/// iPhone lo deja fuera.
@MainActor
public final class SmartLifePlatform: LinkedCloud {
    private let tuya: TuyaService
    private let smartLife: SmartLifeService
    private let infrared = InfraredRemote()
    private let infraredTV = InfraredTV()

    /// `secret("smartlife")` guarda la sesión; el proyecto Tuya Cloud vive en `directory`.
    public init(directory: URL, secret: (String) -> SecretStore) {
        tuya = TuyaService(directory: directory)
        smartLife = SmartLifeService(vault: secret("smartlife"))
    }

    /// El backend por el que se llega a los dispositivos reales: la cuenta Smart Life enlazada
    /// por QR cuando la hay, si no un proyecto Tuya Cloud, si no nada (simulación).
    private var active: DeviceCloud? {
        smartLife.isConfigured ? smartLife : (tuya.isConfigured ? tuya : nil)
    }

    public var isConnected: Bool { active != nil }

    /// Nube activa para el proveedor generalizado de Tuya, en este módulo.
    var nubeActiva: DeviceCloud? { active }

    /// Tuya en el modelo común de proveedores, reutilizando esta misma
    /// sesión QR o proyecto Tuya Cloud: no hay segundo login ni duplicado
    /// en el hub, porque Smart Life ya entra como nube enlazada.
    public func proveedorDirecto() -> any DeviceProvider {
        ProveedorTuya(plataforma: self)
    }

    public var info: [String: Any] {
        smartLife.publicInfo.merging(["connected": isConnected]) { $1 }
    }

    // MARK: - LinkedCloud

    public func command(appId id: String, kind: String, link: [String: Any], patch: [String: Any],
                        state: [String: Any], log: EventLog) async throws {
        guard let cloud = active, let deviceId = link["deviceId"] as? String else { return }
        if kind == "tv" {
            await cloud.prepare(deviceId)
            let usesScenes = (link["keys"] as? [String: Any])?.isEmpty == false
            if usesScenes, !smartLife.isConfigured {
                throw SmartLifeService.Failure(message: "Conecta Smart Life por código QR para usar teclas IR aprendidas")
            }
            let what = patch.keys.sorted().map { "\($0)=\(patch[$0] ?? "")" }.joined(separator: " ")
            do {
                try await infraredTV.apply(
                    patch: patch, state: state, link: link, codes: cloud.knownCodes[deviceId] ?? [], to: deviceId,
                    send: { command in try await cloud.send([command], to: deviceId) },
                    trigger: { [smartLife] home, scene in try await smartLife.triggerScene(homeId: home, sceneId: scene) },
                    note: { log.write("\(id) \($0)") })
                log.write("\(id) IR \(what) → ok")
            } catch {
                log.write("\(id) IR \(what) → \((error as? CommandRejection)?.message ?? error.localizedDescription)")
                throw error
            }
            return
        }
        if kind == "light", link["sceneSwitch"] != nil {
            let command = try SceneSwitch.command(link: link, patch: patch)
            guard smartLife.isConfigured else { throw SmartLifeService.Failure(message: "Conecta Smart Life para usar este interruptor IR") }
            try await smartLife.triggerScene(homeId: command.homeId, sceneId: command.sceneId)
            log.write("\(id) IR \(command.on ? "on" : "off") via Smart Life → ok")
            return
        }
        // El primer comando a un dispositivo puede llegar antes de saber nada de él.
        await cloud.prepare(deviceId)
        let codes = cloud.knownCodes[deviceId] ?? []
        if kind == "camera" {
            let commands = TuyaMapper.cameraCommands(patch: patch, codes: codes)
            guard !commands.isEmpty else { return }
            do {
                try await cloud.send(commands, to: deviceId)
                log.write("\(id) \(EventLog.describe(commands)) → ok")
            } catch {
                log.write("\(id) \(EventLog.describe(commands)) → \(error.localizedDescription)")
                throw error
            }
            // Un giro es una pulsación: la cámara se mueve hasta que se le dice parar.
            if patch["ptz"] != nil, codes.isEmpty || codes.contains("ptz_stop") {
                try? await Task.sleep(nanoseconds: 450_000_000)
                try? await cloud.send([["code": "ptz_stop", "value": true]], to: deviceId)
            }
            return
        }
        if kind == "vacuum" {
            // Tuya no tiene forma estándar de limpiar habitaciones sueltas: «rooms» simplemente empieza una limpieza.
            let commands = TuyaMapper.vacuumCommands(patch: patch, codes: codes, enums: cloud.knownEnums[deviceId] ?? [:])
            guard !commands.isEmpty else { return }
            do {
                try await cloud.send(commands, to: deviceId)
                log.write("\(id) \(EventLog.describe(commands)) → ok")
            } catch {
                log.write("\(id) \(EventLog.describe(commands)) → \(error.localizedDescription)")
                throw error
            }
            return
        }
        let send: ([[String: Any]]) async throws -> Void = { commands in
            guard !commands.isEmpty else { return }
            do {
                try await cloud.send(commands, to: deviceId)
                log.write("\(id) \(EventLog.describe(commands)) → ok")
            } catch {
                log.write("\(id) \(EventLog.describe(commands)) → \(error.localizedDescription)")
                throw error
            }
        }
        if kind == "light" {
            try await send(TuyaMapper.lightCommands(patch: patch, state: state, link: link, codes: codes,
                                                    ranges: cloud.knownRanges[deviceId] ?? [:]))
        } else if TuyaMapper.isInfraredAC(codes) {
            do {
                try await infrared.apply(patch: patch, state: state, to: deviceId,
                                         send: { try await send([$0]) }, note: { log.write("\(id) \($0)") })
            } catch let rejected as InfraredRemote.Rejection {
                throw CommandRejection(message: rejected.message, fields: rejected.fields)
            }
        } else {
            try await send(TuyaMapper.acCommands(patch: patch, link: link, codes: codes))
        }
    }

    public func poll(_ entries: [String: (kind: String, link: [String: Any])]) async -> [String: Any]? {
        guard let cloud = active, !entries.isEmpty else { return nil }
        // Dispositivos más los sensores de temperatura que hacen de lectura de habitación de un aire.
        let ids = entries.values.flatMap { [$0.link["deviceId"] as? String, $0.link["sensorId"] as? String].compactMap { $0 } }
        guard let status = try? await cloud.status(of: Array(Set(ids)).filter { !$0.isEmpty }) else { return nil }
        var lights: [String: Any] = [:]
        var acs: [String: Any] = [:]
        var features: [String: Any] = [:]
        var cameras: [String: Any] = [:]
        var cameraFeatures: [String: Any] = [:]
        var vacuums: [String: Any] = [:]
        var vacuumFeatures: [String: Any] = [:]
        var tvFeatures: [String: Any] = [:]
        for (id, entry) in entries {
            guard let deviceId = entry.link["deviceId"] as? String else { continue }
            if entry.kind == "tv" {
                // Un mando IR no informa nada de vuelta: solo lo que puede hacer.
                await cloud.prepare(deviceId)
                tvFeatures[id] = TuyaMapper.InfraredTVKeys(codes: cloud.knownCodes[deviceId] ?? [], link: entry.link).features
                continue
            }
            if entry.kind == "camera" {
                cameraFeatures[id] = TuyaMapper.cameraFeatures(codes: cloud.knownCodes[deviceId] ?? [])
                if let dps = status[deviceId] { cameras[id] = TuyaMapper.cameraState(from: dps).merging(["online": true]) { a, _ in a } }
                continue
            }
            if entry.kind == "vacuum" {
                let enums = cloud.knownEnums[deviceId] ?? [:]
                if let known = TuyaMapper.vacuumFeatures(codes: cloud.knownCodes[deviceId] ?? [], enums: enums) {
                    vacuumFeatures[id] = known
                }
                if let dps = status[deviceId] {
                    vacuums[id] = TuyaMapper.vacuumState(from: dps, enums: enums).merging(["online": true]) { a, _ in a }
                }
                continue
            }
            // Una tecla IR aprendida no tiene estado de encendido informado; conservar el último comando.
            if entry.link["sceneSwitch"] != nil { continue }
            if entry.kind == "ac", let known = TuyaMapper.acFeatures(codes: cloud.knownCodes[deviceId] ?? [],
                                                                     ranges: cloud.knownRanges[deviceId] ?? [:]) {
                features[id] = known
            }
            if entry.kind == "light" {
                if let dps = status[deviceId] {
                    lights[id] = TuyaMapper.lightState(from: dps, ranges: cloud.knownRanges[deviceId] ?? [:])
                }
                continue
            }
            var state = status[deviceId].map { TuyaMapper.acState(from: $0) } ?? [:]
            if let sensorId = entry.link["sensorId"] as? String, let dps = status[sensorId],
               let temperature = TuyaMapper.sensorTemperature(from: dps) {
                state["roomTemp"] = temperature
            }
            if !state.isEmpty { acs[id] = state }
        }
        return ["lights": lights, "acs": acs, "features": features, "cameras": cameras, "cameraFeatures": cameraFeatures,
                "vacuums": vacuums, "vacuumFeatures": vacuumFeatures, "tvFeatures": tvFeatures]
    }

    /// La emisión en directo de una cámara Smart Life, HLS (lo que reproduce WebKit).
    public func cameraStream(deviceId: String) async throws -> CameraStream? {
        guard let cloud = active else { return nil }
        guard let url = try await cloud.streamURL(deviceId, type: "hls"), !url.isEmpty else { return nil }
        return CameraStream(kind: "hls", url: url)
    }

    public func devices() async throws -> [[String: Any]] {
        try await listDevices().map(Self.device)
    }

    /// Los dispositivos de la cuenta tal como los informa Tuya (con sus códigos de punto de datos).
    public func listDevices() async throws -> [[String: Any]] {
        guard let cloud = active else { throw SmartLifeService.Failure(message: "Conecta Smart Life primero") }
        return try await cloud.listDevices()
    }

    /// Un dispositivo Smart Life con la misma forma que los de las demás plataformas (más sus códigos Tuya).
    static func device(_ d: [String: Any]) -> [String: Any] {
        let codes = Set(d["codes"] as? [String] ?? [])
        let category = d["category"] as? String ?? ""
        let kind: DeviceKind
        if TuyaMapper.infraredTVCategories.contains(category) {
            kind = .tv
        } else if TuyaMapper.isCamera(category: category, codes: codes) {
            kind = .camera
        } else if TuyaMapper.isVacuum(category: category, codes: codes) {
            kind = .vacuum
        } else if ["kt", "ktkzq", "infrared_ac"].contains(category) || TuyaMapper.isInfraredAC(codes) || codes.contains("temp_set") {
            kind = .ac
        } else if ["wsdcg", "wk", "wnykq"].contains(category) || (codes.contains("temp_current") && !codes.contains("switch_led")) {
            kind = .sensor
        } else {
            kind = .light
        }
        var caps: [String] = []
        if codes.contains("bright_value") || codes.contains("bright_value_v2") { caps.append("brightness") }
        if codes.contains("temp_value") || codes.contains("temp_value_v2") { caps.append("temp") }
        if codes.contains("colour_data") || codes.contains("colour_data_v2") { caps.append("color") }
        var out = d
        out["service"] = "smartlife"
        out["kind"] = kind.rawValue
        out["capabilities"] = caps
        // Un mando aprendido puede ser el interruptor de una lámpara o las teclas de un televisor (como escenas Tap-to-Run).
        if category == "infrared_diy" { out["also"] = ["tv"] }
        if kind == .tv || category == "infrared_diy" { out["infrared"] = true }
        out["room"] = nil
        out["detail"] = [d["product"] as? String, category].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return out
    }

    /// Instantánea de solo lectura de lo que Smart Life informa de los dispositivos dados.
    public func diagnostics(for ids: [String]) async -> [String: Any] {
        await smartLife.diagnostics(for: ids)
    }

    // MARK: - Cuenta Smart Life

    /// Lo que la interfaz puede saber de la sesión: nunca los tokens.
    public var smartLifeInfo: [String: Any] { smartLife.publicInfo }
    public var isSmartLifeConnected: Bool { smartLife.isConfigured }
    /// Verdadero cuando Smart Life ya no acepta la sesión: la cuenta necesita un inicio QR nuevo.
    public var isSmartLifeExpired: Bool { smartLife.isExpired }
    /// Se llama con true cuando la sesión muere, false cuando vuelve a funcionar (o tras un inicio nuevo).
    public var onSmartLifeExpiredChange: ((Bool) -> Void)? {
        get { smartLife.onExpiredChange }
        set { smartLife.onExpiredChange = newValue }
    }
    public var userCode: String { smartLife.session?.userCode ?? "" }
    public var account: String { smartLife.session?.username ?? "" }

    /// Pide a Tuya un ticket de inicio; `qrContent` es lo que debe contener el código QR.
    public func beginLogin(userCode: String) async throws -> (token: String, qrContent: String) {
        try await smartLife.beginLogin(userCode: userCode)
    }

    /// Verdadero cuando el usuario ha confirmado el inicio en la app Smart Life.
    public func finishLogin(token: String, userCode: String) async -> Bool {
        (try? await smartLife.finishLogin(token: token, userCode: userCode)) ?? false
    }

    public func signOut() { smartLife.signOut() }

    /// Las escenas Tap-to-Run de la cuenta, para teclas aprendidas por un emisor IR.
    public func smartLifeScenes() async throws -> [[String: Any]] {
        guard smartLife.isConfigured else { throw SmartLifeService.Failure(message: "Conecta Smart Life primero") }
        return try await smartLife.scenes()
    }

    // MARK: - Proyecto Tuya Cloud («Advanced»)

    public var tuyaInfo: [String: Any] { tuya.publicInfo }

    /// Guarda las credenciales del proyecto. Un secreto vacío conserva el ya guardado;
    /// un access id vacío las quita.
    public func saveTuya(accessId: String, accessSecret: String, region: String) throws {
        let id = accessId.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = accessSecret.isEmpty ? (tuya.credentials?.accessSecret ?? "")
            : accessSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        try tuya.save(id.isEmpty ? nil : TuyaService.Credentials(accessId: id, accessSecret: secret, region: region))
    }
}

public extension DeviceHub {
    /// El lado Smart Life de este concentrador, cuando se hizo con uno.
    var smartLife: SmartLifePlatform? { cloud as? SmartLifePlatform }
}

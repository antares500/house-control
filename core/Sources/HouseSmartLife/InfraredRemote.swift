import Foundation
import HouseCore

/// Controla aires acondicionados que son un mando aprendido por un emisor infrarrojo.
///
/// Ese aire no es un dispositivo con estado propio. Tuya guarda un mando virtual en la nube;
/// cada cambio es una pulsación (`PowerOn`, `PowerOff`, `M`, `T`, `F`) que el emisor
/// transmite, y la nube calcula el código infrarrojo desde el estado que recuerda para ese
/// mando. De ahí salen tres cosas:
/// - las teclas salen de una en una, con un segundo entre ellas (varias en una petición se rechazan);
/// - nada se transmite mientras el aire está apagado: lo que cambió se envía cuando se enciende;
/// - cuando una tecla se rechaza (código 2008) la idea que la nube tiene del mando suele
/// diferir de la nuestra, p. ej. está en un modo con temperatura fija. El resto de nuestro
/// estado se repite una vez y la tecla se reintenta.
@MainActor
final class InfraredRemote {
    struct Rejection: Error {
        let message: String
        /// Las partes del cambio que no llegaron al aire.
        let fields: [String]
    }

    /// Segundos entre dos pulsaciones del mismo mando.
    var spacing: TimeInterval = 1.0
    private static let fields = ["on", "mode", "target", "fan"]
    private var lastKey: [String: Date] = [:]
    /// Ajustes cambiados mientras el aire estaba apagado, para enviarlos cuando se encienda.
    private var deferred: [String: Set<String>] = [:]

    /// Lleva el mando `deviceId` desde donde estaba hasta `state` (el estado de la app con
    /// `patch` ya aplicado). `send` transmite un comando; `note` recibe líneas de registro.
    func apply(patch: [String: Any], state: [String: Any], to deviceId: String,
               send: ([String: Any]) async throws -> Void, note: (String) -> Void) async throws {
        let isOn = state["on"] as? Bool ?? false
        var wanted = patch.filter { Self.fields.contains($0.key) }
        if !isOn, wanted["on"] == nil {
            guard !wanted.isEmpty else { return }
            deferred[deviceId, default: []].formUnion(wanted.keys)
            note("off: \(wanted.keys.sorted().joined(separator: ", ")) guardado para el próximo encendido")
            return
        }
        if wanted["on"] as? Bool == true, let kept = deferred.removeValue(forKey: deviceId) {
            for field in kept where wanted[field] == nil { wanted[field] = state[field] }
        }
        if wanted["on"] as? Bool == false { deferred[deviceId] = nil }

        let keys = TuyaMapper.infraredKeys(patch: wanted)
        var index = 0
        var replayed = false
        while index < keys.count {
            let key = keys[index]
            do {
                try await press(key, on: deviceId, send)
                index += 1
            } catch {
                let pending = keys[index...].map(\.field)
                if tuyaCode(of: error) == "2008", !replayed, isOn, key.field != "on" {
                    replayed = true
                    var rest = state.filter { Self.fields.contains($0.key) }
                    for field in pending + keys[..<index].map(\.field) { rest[field] = nil }
                    note("\(key.field) rechazada (2008): repitiendo \(rest.keys.sorted().joined(separator: ", "))")
                    for other in TuyaMapper.infraredKeys(patch: rest) { try? await press(other, on: deviceId, send) }
                    continue
                }
                let reason = tuyaCode(of: error) == "2008"
                    ? "este mando no tiene código infrarrojo para ese ajuste (código Tuya 2008)"
                    : error.localizedDescription
                throw Rejection(message: reason, fields: pending)
            }
        }
    }

    private func press(_ key: TuyaMapper.InfraredKey, on deviceId: String,
                       _ send: ([String: Any]) async throws -> Void) async throws {
        if let last = lastKey[deviceId] {
            let wait = spacing - Date().timeIntervalSince(last)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        }
        defer { lastKey[deviceId] = Date() }
        try await send(key.command)
    }
}

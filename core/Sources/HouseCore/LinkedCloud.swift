import Foundation

/// La nube que hay detrás de los enlaces `tuya` del plano (Smart Life). Es una parte opcional
/// de las apps, el módulo HouseSmartLife: una compilación sin él conserva esos enlaces en el
/// plano, pero muestra esos dispositivos como simulados.
@MainActor
public protocol LinkedCloud: AnyObject {
    /// Verdadero cuando hay una cuenta conectada y se pueden enviar comandos.
    var isConnected: Bool { get }
    /// Lo que el editor y los ajustes muestran de ella, bajo «smartlife».
    var info: [String: Any] { get }
    /// Envía el cambio del panel (`patch`; `state` es el dispositivo con el cambio aplicado) al
    /// dispositivo que nombra el enlace `tuya` de un plano. Lanza `CommandRejection` cuando parte
    /// del cambio no llegó al dispositivo.
    func command(appId: String, kind: String, link: [String: Any], patch: [String: Any],
                 state: [String: Any], log: EventLog) async throws
    /// Lo que informan los dispositivos enlazados (id de dispositivo de la app -> su enlace `tuya`),
    /// con la forma que acepta `applyRemote` del panel; nil cuando no se pudo llegar a la nube.
    func poll(_ links: [String: (kind: String, link: [String: Any])]) async -> [String: Any]?
    /// Todos los dispositivos de la cuenta, en los términos del editor.
    func devices() async throws -> [[String: Any]]
    /// La emisión en directo de una cámara (HLS), o nil cuando no tiene.
    func cameraStream(deviceId: String) async throws -> CameraStream?
    /// La imagen de una cámara ahora mismo, en JPEG.
    func cameraSnapshot(deviceId: String) async throws -> Data
}

public extension LinkedCloud {
    func cameraStream(deviceId: String) async throws -> CameraStream? { nil }
    func cameraSnapshot(deviceId: String) async throws -> Data { throw CameraUnavailable() }
}

/// Una cámara que no puede enviar una foto fija (Smart Life solo emite vídeo).
public struct CameraUnavailable: LocalizedError {
    public init() {}
    public var errorDescription: String? { "Esta cámara solo emite vídeo" }
}

/// Las partes de un cambio que no llegaron al dispositivo; el panel solo revierte esas.
public struct CommandRejection: Error {
    public let message: String
    public let fields: [String]

    public init(message: String, fields: [String]) {
        self.message = message
        self.fields = fields
    }
}

import Foundation

/// Contrato común de cada marca: conectar la cuenta, leer su listado completo de
/// dispositivos, refrescar estado, ejecutar acciones y, si hay, dar vídeo.
///
/// Pensado para implementarse como `actor` por proveedor, de modo que la sesión,
/// su renovación y los comandos de una cuenta nunca se pisen entre sí.
public protocol DeviceProvider: Sendable {
    var providerID: ProviderID { get async }

    /// Conecta o reanuda la sesión guardada. Los pasos guiados que exija la marca
    /// (código de verificación, QR, OAuth) se resuelven antes de llamar aquí o se
    /// comunican como error recuperable para que la interfaz los pida.
    func connect() async throws

    /// Lee el listado completo de dispositivos de la cuenta en la nube,
    /// incluidos los desconocidos, con sus capacidades ya interpretadas.
    func discoverDevices() async throws -> [ProviderDevice]

    /// Refresca el estado de los dispositivos indicados; lista vacía = todos.
    func refresh(deviceIDs: [String]) async throws -> [ProviderDevice]

    /// Ejecuta una acción sobre un dispositivo.
    func perform(_ action: DeviceAction, on deviceID: String) async throws

    /// URL temporal de vídeo en directo, si el dispositivo y la marca lo ofrecen.
    /// La URL puede caducar y contener credenciales: no se guarda ni se registra.
    func videoURL(for deviceID: String) async throws -> URL?

    /// Cierra la sesión en memoria sin borrar la cuenta guardada.
    func disconnect() async

    /// Serie histórica de energía o sensor por rango, si la cuenta la expone.
    /// `code` identifica la magnitud cuando el dispositivo declara varias.
    func history(
        deviceID: String, code: String?, query: HistoryQuery
    ) async throws -> HistorySeries?

    /// Eventos de presencia/ocupación en el rango, si el proveedor los da.
    func presenceEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [PresenceEvent]

    /// Eventos de visita de mirilla/timbre en el rango, si la cuenta los da.
    func doorEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [DoorEvent]

    /// Automatizaciones del propio dispositivo que expone la cuenta.
    func deviceAutomations(deviceID: String) async throws -> [DeviceAutomation]
}

public extension DeviceProvider {
    func videoURL(for deviceID: String) async throws -> URL? { nil }

    // Sin histórico declarado no se inventa: vacío/nil y la interfaz no lo ofrece.
    func history(
        deviceID: String, code: String?, query: HistoryQuery
    ) async throws -> HistorySeries? { nil }
    func presenceEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [PresenceEvent] { [] }
    func doorEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [DoorEvent] { [] }
    func deviceAutomations(deviceID: String) async throws -> [DeviceAutomation] { [] }
}

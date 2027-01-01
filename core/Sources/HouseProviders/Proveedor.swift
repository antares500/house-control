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

    /// Eventos activos ahora mismo en una mirilla/timbre/cámara
    /// (llamada o movimiento en curso), si la cuenta los expone
    /// aparte del historial. Vacío si no hay ninguno o la marca no
    /// los declara; no sustituye a un aviso push.
    func activeDoorEvents(deviceID: String) async throws -> [DoorEvent]

    /// Instantánea reciente de la cámara/mirilla como imagen (JPEG/PNG),
    /// si la cuenta la ofrece. Puede ser la última guardada por la marca,
    /// no necesariamente de este instante: la interfaz lo dice y enseña
    /// la hora de carga, sin fingir que es el directo.
    func snapshotImage(deviceID: String) async throws -> Data?

    /// URL temporal de la última grabación guardada, si la cuenta la da
    /// (suele exigir plan de grabación de la marca). Nil si no hay
    /// grabación reproducible o no consta cuál es la más reciente.
    func lastRecordingURL(deviceID: String) async throws -> URL?

    /// URL temporal de la grabación de un evento concreto del
    /// historial (`DoorEvent.id`), si la cuenta la da por evento
    /// (suele exigir plan de grabación de la marca). Nil si ese
    /// evento no tiene grabación reproducible; la marca que no
    /// declare esta vía no la ofrece y no se inventa.
    func recordingURL(deviceID: String, eventID: String) async throws -> URL?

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
    func activeDoorEvents(deviceID: String) async throws -> [DoorEvent] { [] }
    func snapshotImage(deviceID: String) async throws -> Data? { nil }
    func lastRecordingURL(deviceID: String) async throws -> URL? { nil }
    func recordingURL(deviceID: String, eventID: String) async throws -> URL? { nil }
    func deviceAutomations(deviceID: String) async throws -> [DeviceAutomation] { [] }
}

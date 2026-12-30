import Foundation

/// Proveedores que House Control puede conectar directamente, sin Home Assistant.
///
/// El valor crudo es estable y se usa para guardar la cuenta en el llavero y para
/// identificar el origen de cada dispositivo; no debe cambiar entre versiones.
public enum ProviderID: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case aqara
    case tuya
    case tapo
    case fourHeat = "4heat"
    case smartThings
    case aristonNet
    case ring
    case xiaomi

    /// Nombre visible para la persona usuaria.
    public var displayName: String {
        switch self {
        case .aqara: return "Aqara"
        case .tuya: return "Tuya / Smart Life"
        case .tapo: return "Tapo"
        case .fourHeat: return "4HEAT"
        case .smartThings: return "SmartThings"
        case .aristonNet: return "Ariston NET"
        case .ring: return "Ring"
        case .xiaomi: return "Xiaomi Mi Home"
        }
    }
}

/// Valor JSON sin esquema, para conservar el payload crudo de cada proveedor.
///
/// Conservarlo permite mostrar dispositivos desconocidos, diagnosticar cambios de
/// protocolo y ampliar la correspondencia sin perder información al descubrir.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Valor JSON no reconocido"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }

    /// Valor booleano si el JSON lo era; en caso contrario, `nil`.
    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    /// Valor numérico si el JSON lo era; en caso contrario, `nil`.
    public var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    /// Valor de texto si el JSON lo era; en caso contrario, `nil`.
    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }
}

/// Dispositivo tal como lo entiende la interfaz, venga del proveedor que venga.
///
/// La categoría y el producto son pistas del proveedor, nunca una lista blanca:
/// un modelo desconocido se representa igual, con las capacidades que declare.
public struct ProviderDevice: Identifiable, Codable, Equatable, Sendable {
    public var provider: ProviderID
    public var id: String
    /// Dispositivo padre cuando este es un canal, una salida o un hijo de pasarela.
    public var parentID: String?
    public var name: String
    public var homeName: String?
    public var roomName: String?
    /// Categoría o rama de producto que declara el proveedor, si la declara.
    public var category: String?
    public var productName: String?
    /// `nil` cuando el proveedor no dice si está en línea; no equivale a apagado.
    public var isOnline: Bool?
    public var capabilities: [Capability]
    /// Payload crudo del proveedor, sin secretos, para diagnóstico y ampliación.
    public var raw: [String: JSONValue]

    public init(
        provider: ProviderID,
        id: String,
        parentID: String? = nil,
        name: String,
        homeName: String? = nil,
        roomName: String? = nil,
        category: String? = nil,
        productName: String? = nil,
        isOnline: Bool? = nil,
        capabilities: [Capability] = [],
        raw: [String: JSONValue] = [:]
    ) {
        self.provider = provider
        self.id = id
        self.parentID = parentID
        self.name = name
        self.homeName = homeName
        self.roomName = roomName
        self.category = category
        self.productName = productName
        self.isOnline = isOnline
        self.capabilities = capabilities
        self.raw = raw
    }
}

import Foundation
import HouseCore
import HouseProviders

// Puente entre HouseProviders y las aplicaciones: HouseProviders no conoce
// HouseCore ni las pantallas, y HouseCore no conoce las marcas. Este módulo
// es el único sitio donde se encuentran, para que las actualizaciones del
// código original sigan entrando con el mínimo conflicto.

/// Almacén seguro de los proveedores sobre el `SecretStore` que ya usa cada
/// aplicación: el llavero en iPhone/iPad y el archivo privado (0600) junto
/// al plano en Mac, igual que Smart Life, Home Assistant o Roborock. Todo lo
/// de las marcas vive en un solo secreto («proveedores»), como diccionario
/// clave → datos; las claves llevan el prefijo de la marca («aqara|sesion»),
/// así desconectar una marca borra solo lo suyo.
///
/// No se usa `AlmacenLlavero` directamente porque en Mac la aplicación guarda
/// sus secretos en archivos privados, no en el llavero, y en iOS el secreto
/// debe compartir grupo de acceso y archivo de bloqueo con los widgets.
public final class AlmacenSeguroEnSecretStore: AlmacenSeguro, @unchecked Sendable {
    private let secreto: SecretStore
    private let candado = NSLock()

    public init(secreto: SecretStore) {
        self.secreto = secreto
    }

    private func leerTodo() throws -> [String: Data] {
        guard let datos = secreto.read(), !datos.isEmpty else { return [:] }
        do {
            return try JSONDecoder().decode([String: Data].self, from: datos)
        } catch {
            // No se pisa un almacén que no se entiende: podría contener las
            // sesiones de todas las marcas.
            throw AlmacenSeguroError.noDisponible
        }
    }

    private func escribirTodo(_ todo: [String: Data]) throws {
        if todo.isEmpty {
            secreto.write(nil)
            return
        }
        secreto.write(try JSONEncoder().encode(todo))
    }

    public func guardar(clave: String, datos: Data) throws {
        candado.lock()
        defer { candado.unlock() }
        var todo = try leerTodo()
        todo[clave] = datos
        try escribirTodo(todo)
    }

    public func leer(clave: String) throws -> Data? {
        candado.lock()
        defer { candado.unlock() }
        return try leerTodo()[clave]
    }

    public func borrar(clave: String) throws {
        candado.lock()
        defer { candado.unlock() }
        var todo = try leerTodo()
        todo[clave] = nil
        try escribirTodo(todo)
    }

    public func borrarTodo(prefijo: String) throws {
        candado.lock()
        defer { candado.unlock() }
        var todo = try leerTodo()
        todo = todo.filter { !$0.key.hasPrefix(prefijo) }
        try escribirTodo(todo)
    }

    /// Claves presentes, sin valores: para diagnóstico y pruebas. Nunca
    /// devuelve ningún secreto.
    public var claves: [String] {
        candado.lock()
        defer { candado.unlock() }
        return ((try? leerTodo()) ?? [:]).keys.sorted()
    }
}

/// Una marca aún no puede conectar porque falta algo que solo la persona
/// puede aportar: claves de desarrollador, identidad de aplicación o la
/// sesión inicial. La interfaz lo muestra tal cual, sin fingir conexión.
public enum ProveedorNoConfigurado: Error, Equatable, LocalizedError, Sendable {
    case faltanClaves(marca: ProviderID, detalle: String)
    case faltaIdentidad(marca: ProviderID, detalle: String)
    case faltaSesion(marca: ProviderID, detalle: String)

    public var marca: ProviderID {
        switch self {
        case .faltanClaves(let marca, _),
             .faltaIdentidad(let marca, _),
             .faltaSesion(let marca, _):
            return marca
        }
    }

    public var errorDescription: String? {
        switch self {
        case .faltanClaves(_, let detalle),
             .faltaIdentidad(_, let detalle),
             .faltaSesion(_, let detalle):
            return detalle
        }
    }
}

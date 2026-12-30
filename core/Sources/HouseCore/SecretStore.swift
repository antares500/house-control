import Foundation
import Security

/// Dónde se guarda un secreto (la sesión de Smart Life, la clave de sincronización). La app
/// del Mac usa un archivo que solo su usuario puede leer, junto al plano; la del iPhone, el llavero.
public protocol SecretStore {
    func read() -> Data?
    /// Guarda `data`; nil elimina el secreto.
    func write(_ data: Data?)
    /// Cambia cuando otro proceso reescribe el secreto. Nil cuando eso no puede pasar.
    var stamp: Date? { get }
    /// Un archivo que todo proceso que comparte el secreto puede bloquear durante una
    /// lectura-modificación-escritura (un refresco de token de Smart Life). Nil cuando ningún otro proceso lo comparte.
    var lockURL: URL? { get }
}

public extension SecretStore {
    var lockURL: URL? { nil }
}

public struct FileSecretStore: SecretStore {
    public let url: URL

    public init(url: URL) { self.url = url }

    public func read() -> Data? { try? Data(contentsOf: url) }

    public func write(_ data: Data?) {
        guard let data else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public var stamp: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// `smartlife.json.lock` junto al archivo: la app del Mac y `--diagnose` lo comparten.
    public var lockURL: URL? { URL(fileURLWithPath: url.path + ".lock") }
}

/// Un elemento de contraseña genérica del llavero que nunca sale de este dispositivo (sin
/// llavero de iCloud, no forma parte de una copia restaurada en otro móvil).
public struct KeychainSecretStore: SecretStore {
    public let service: String
    public let account: String
    /// Dónde va el archivo de bloqueo: el contenedor del App Group que la app comparte con sus widgets.
    public let lockDirectory: URL?

    public init(service: String, account: String, lockDirectory: URL? = nil) {
        self.service = service
        self.account = account
        self.lockDirectory = lockDirectory
    }

    public var lockURL: URL? { lockDirectory?.appendingPathComponent(".\(account).lock") }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func read() -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    public func write(_ data: Data?) {
        SecItemDelete(query as CFDictionary)
        guard let data else { return }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    /// Cuándo se escribió el elemento por última vez. Los widgets del iPhone comparten estos
    /// elementos con la app (un grupo de acceso al llavero), y un refresco de Smart Life en un
    /// proceso rota el token que guarda el otro.
    public var stamp: Date? {
        var q = query
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let attributes = out as? [String: Any] else { return nil }
        return attributes[kSecAttrModificationDate as String] as? Date
    }
}

/// Un `flock` exclusivo sobre un archivo, mantenido entre `await`s: la app y sus widgets
/// corren en procesos separados y no deben refrescar una sesión de Smart Life a la vez.
public final class FileLock {
    private var fd: Int32

    private init(fd: Int32) { self.fd = fd }

    /// Espera hasta `timeout` segundos por el bloqueo sin bloquear el hilo de quien llama; nil
    /// cuando el archivo no se puede abrir o el otro titular nunca suelta.
    public static func acquire(_ url: URL, timeout: TimeInterval = 15) async -> FileLock? {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard Date() < deadline else {
                close(fd)
                return nil
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return FileLock(fd: fd)
    }

    public func release() {
        guard fd >= 0 else { return }
        flock(fd, LOCK_UN)
        close(fd)
        fd = -1
    }

    deinit { release() }
}

/// Guarda un secreto solo en memoria (pruebas, ejecuciones desechables).
public final class MemorySecretStore: SecretStore {
    private var data: Data?
    public init(_ data: Data? = nil) { self.data = data }
    public func read() -> Data? { data }
    public func write(_ data: Data?) { self.data = data }
    public var stamp: Date? { nil }
}

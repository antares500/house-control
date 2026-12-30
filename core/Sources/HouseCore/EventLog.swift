import Foundation

/// Un pequeño registro de texto de lo que se envió a los dispositivos reales y de lo que
/// respondió la nube: `events.log` junto al plano. Es lo primero que mirar cuando un
/// dispositivo no reacciona. Nunca contiene tokens; se queda en este Mac.
public final class EventLog {
    private let url: URL
    private static let limit = 256 * 1024
    private let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        return f
    }()

    public init(directory: URL) { url = directory.appendingPathComponent("events.log") }

    public var fileURL: URL { url }

    public func write(_ line: String) {
        let data = Data("\(stamp.string(from: Date())) \(line)\n".utf8)
        guard let handle = try? FileHandle(forWritingTo: url) else {
            try? data.write(to: url, options: .atomic)
            return
        }
        defer { try? handle.close() }
        // Conserva la mitad más nueva cuando el archivo ha superado el límite.
        if let size = try? handle.seekToEnd(), size > Self.limit, let old = try? Data(contentsOf: url) {
            let tail = old.suffix(Self.limit / 2)
            let cut = tail.firstIndex(of: 0x0A).map { tail.suffix(from: tail.index(after: $0)) } ?? tail
            try? (cut + data).write(to: url, options: .atomic)
            return
        }
        try? handle.write(contentsOf: data)
    }

    public static func describe(_ commands: [[String: Any]]) -> String {
        commands.map { "\($0["code"] ?? "?")=\($0["value"] ?? "?")" }.joined(separator: " ")
    }
}

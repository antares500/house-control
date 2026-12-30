import Foundation
import Network

/// Los pocos paquetes MQTT 5 que necesita el broker de Roborock, en bytes: conectar,
/// suscribirse, publicar en QoS 0, ping y desconectar. Construir y analizar se mantienen
/// apartados del socket para poder comprobarlos byte a byte.
enum MQTTPacket {
    /// El «remaining length» de MQTT: siete bits por byte, el bit alto diciendo que sigue otro byte.
    static func varint(_ value: Int) -> Data {
        var out = Data(), n = value
        repeat {
            var byte = UInt8(n % 128)
            n /= 128
            if n > 0 { byte |= 0x80 }
            out.append(byte)
        } while n > 0
        return out
    }

    static func string(_ text: String) -> Data { binary(Data(text.utf8)) }

    static func binary(_ data: Data) -> Data {
        var out = Data()
        out.appendBE(UInt16(data.count))
        out.append(data)
        return out
    }

    private static func packet(_ header: UInt8, _ body: Data) -> Data {
        var out = Data([header])
        out.append(varint(body.count))
        out.append(body)
        return out
    }

    /// CONNECT, MQTT 5, arranque limpio, usuario y contraseña, sin propiedades y sin will.
    static func connect(clientId: String, username: String, password: String, keepAlive: UInt16) -> Data {
        var body = string("MQTT")
        body.append(5)            // nivel de protocolo
        body.append(0xC2)         // usuario, contraseña, arranque limpio
        body.appendBE(keepAlive)
        body.append(0)            // propiedades
        body.append(string(clientId))
        body.append(string(username))
        body.append(binary(Data(password.utf8)))
        return packet(0x10, body)
    }

    static func subscribe(packetId: UInt16, topic: String) -> Data {
        var body = Data()
        body.appendBE(packetId)
        body.append(0)            // propiedades
        body.append(string(topic))
        body.append(0)            // QoS 0
        return packet(0x82, body)
    }

    static func publish(topic: String, payload: Data) -> Data {
        var body = string(topic)
        body.append(0)            // propiedades
        body.append(payload)
        return packet(0x30, body)
    }

    static func puback(packetId: UInt16) -> Data {
        var body = Data()
        body.appendBE(packetId)
        return packet(0x40, body)
    }

    static let pingRequest = Data([0xC0, 0x00])
    static let disconnect = Data([0xE0, 0x00])

    /// Un paquete que llegó, con lo que el cliente usa para actuar.
    enum Incoming: Equatable {
        /// El código de razón de CONNACK: 0 aceptado, 134 usuario o contraseña malos, 135 no autorizado.
        case connack(reason: UInt8)
        case suback(packetId: UInt16, reasons: [UInt8])
        case publish(topic: String, payload: Data, qos: UInt8, packetId: UInt16?)
        case pingResponse
        case disconnect(reason: UInt8)
        case other(type: UInt8)
    }

    enum ParseError: Error { case malformed }

    /// Saca un paquete entero del frente de `buffer`; nil mientras no ha llegado todo.
    static func parse(_ buffer: inout Data) throws -> Incoming? {
        let bytes = [UInt8](buffer)
        guard bytes.count >= 2 else { return nil }
        var length = 0, multiplier = 1, index = 1
        while true {
            guard index < bytes.count else { return nil }
            guard index <= 4 else { throw ParseError.malformed }
            let byte = bytes[index]
            length += Int(byte & 0x7F) * multiplier
            multiplier *= 128
            index += 1
            if byte & 0x80 == 0 { break }
        }
        guard bytes.count >= index + length else { return nil }
        let body = Array(bytes[index..<index + length])
        buffer = Data(bytes[(index + length)...])
        return try decode(header: bytes[0], body: body)
    }

    private static func decode(header: UInt8, body: [UInt8]) throws -> Incoming {
        var at = 0
        func u16() throws -> UInt16 {
            guard at + 2 <= body.count else { throw ParseError.malformed }
            defer { at += 2 }
            return UInt16(body[at]) << 8 | UInt16(body[at + 1])
        }
        func skipProperties() throws {
            var length = 0, multiplier = 1
            while true {
                guard at < body.count else { throw ParseError.malformed }
                let byte = body[at]
                at += 1
                length += Int(byte & 0x7F) * multiplier
                multiplier *= 128
                if byte & 0x80 == 0 { break }
            }
            guard at + length <= body.count else { throw ParseError.malformed }
            at += length
        }
        switch header >> 4 {
        case 2:
            guard body.count >= 2 else { throw ParseError.malformed }
            return .connack(reason: body[1])
        case 3:
            let qos = (header >> 1) & 3
            let topicLength = Int(try u16())
            guard at + topicLength <= body.count else { throw ParseError.malformed }
            let topic = String(decoding: body[at..<at + topicLength], as: UTF8.self)
            at += topicLength
            let packetId = qos > 0 ? try u16() : nil
            try skipProperties()
            return .publish(topic: topic, payload: Data(body[at...]), qos: qos, packetId: packetId)
        case 9:
            let packetId = try u16()
            try skipProperties()
            return .suback(packetId: packetId, reasons: Array(body[at...]))
        case 13:
            return .pingResponse
        case 14:
            return .disconnect(reason: body.first ?? 0)
        default:
            return .other(type: header >> 4)
        }
    }
}

/// Un cliente MQTT 5 mínimo sobre TLS, suficiente para el broker de Roborock: una conexión,
/// QoS 0 en ambos sentidos, un ping mientras hay silencio. Quien lo posee decide cuándo conectar y soltarlo.
@MainActor
final class RoborockMQTT {
    /// El broker rechazó la conexión (CONNACK con una razón de fallo).
    struct Refused: Error {
        let reason: UInt8
    }

    struct Closed: LocalizedError {
        var errorDescription: String? { "La conexión con Roborock se cerró." }
    }

    let host: String
    let port: UInt16
    let tls: Bool
    let clientId: String
    let username: String
    let password: String
    let keepAlive: UInt16

    /// Cada mensaje publicado en un topic al que este cliente se suscribió.
    var onMessage: ((String, Data) -> Void)?
    /// Después de que la conexión terminó, por cualquier razón salvo `close()`.
    var onClose: (() -> Void)?

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "house.roborock.mqtt")
    private var buffer = Data()
    private var connack: CheckedContinuation<UInt8, Error>?
    private var subacks: [UInt16: CheckedContinuation<[UInt8], Error>] = [:]
    /// Respuestas que llegaron antes de que nadie las esperara (la finalización de la escritura llegó después).
    private var connackReason: UInt8?
    private var subackReasons: [UInt16: [UInt8]] = [:]
    private var nextPacketId: UInt16 = 1
    private var reader: Task<Void, Never>?
    private var pinger: Task<Void, Never>?
    private var lastHeard = Date()
    private(set) var isOpen = false

    init(host: String, port: UInt16, tls: Bool, clientId: String, username: String, password: String, keepAlive: UInt16 = 45) {
        self.host = host
        self.port = port
        self.tls = tls
        self.clientId = clientId
        self.username = username
        self.password = password
        self.keepAlive = keepAlive
    }

    /// Abre el socket e inicia sesión; lanza `Refused` cuando el broker dice no.
    func connect(timeout: TimeInterval = 10) async throws {
        guard let port = NWEndpoint.Port(rawValue: port) else { throw Closed() }
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = Int(timeout)
        let parameters = tls ? NWParameters(tls: NWProtocolTLS.Options(), tcp: tcp) : NWParameters(tls: nil, tcp: tcp)
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters)
        self.connection = connection
        do {
            try await ready(connection, timeout: timeout)
        } catch {
            if self.connection === connection { self.connection = nil }
            connection.cancel()
            throw error
        }
        isOpen = true
        lastHeard = Date()
        reader = Task { @MainActor [weak self] in await self?.readLoop(connection) }
        let reason: UInt8
        do {
            try await write(MQTTPacket.connect(clientId: clientId, username: username, password: password, keepAlive: keepAlive))
            reason = try await connackAnswer(timeout: timeout)
        } catch {
            close(sendDisconnect: false)
            throw error
        }
        guard reason == 0 else {
            close(sendDisconnect: false)
            throw Refused(reason: reason)
        }
        pinger = Task { @MainActor [weak self] in await self?.pingLoop() }
    }

    func subscribe(_ topic: String) async throws {
        let id = nextPacketId
        nextPacketId = nextPacketId == .max ? 1 : nextPacketId + 1
        try await write(MQTTPacket.subscribe(packetId: id, topic: topic))
        let reasons = try await subackAnswer(id, timeout: 10)
        if let refused = reasons.first(where: { $0 >= 0x80 }) { throw Refused(reason: refused) }
    }

    func publish(_ topic: String, _ payload: Data) async throws {
        try await write(MQTTPacket.publish(topic: topic, payload: payload))
    }

    /// Termina la conexión, educadamente cuando aún está en pie. No se llama a `onClose`.
    func close(sendDisconnect: Bool = true) {
        guard let connection else { return }
        self.connection = nil
        isOpen = false
        if sendDisconnect {
            connection.send(content: MQTTPacket.disconnect, completion: .contentProcessed { _ in connection.cancel() })
        } else {
            connection.cancel()
        }
        reader?.cancel()
        pinger?.cancel()
        failWaiters(Closed())
    }

    // MARK: - Socket

    private func ready(_ connection: NWConnection, timeout: TimeInterval) async throws {
        let once = Once()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.run { continuation.resume() }
                case .failed(let error), .waiting(let error): once.run { continuation.resume(throwing: error) }
                case .cancelled: once.run { continuation.resume(throwing: Closed()) }
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                once.run { continuation.resume(throwing: ServiceFailure("El servidor de Roborock no respondió.")) }
            }
        }
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            switch state {
            case .failed, .cancelled:
                Task { @MainActor in if let connection { self?.lost(connection) } }
            default: break
            }
        }
    }

    private func write(_ data: Data) async throws {
        guard let connection, isOpen else { throw Closed() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    private func receive(_ connection: NWConnection) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, complete, error in
                if let error { continuation.resume(throwing: error) }
                else if let data, !data.isEmpty { continuation.resume(returning: data) }
                else { continuation.resume(returning: complete ? nil : Data()) }
            }
        }
    }

    private func readLoop(_ connection: NWConnection) async {
        do {
            while connection === self.connection, let chunk = try await receive(connection) {
                buffer.append(chunk)
                lastHeard = Date()
                while let packet = try MQTTPacket.parse(&buffer) { try await handle(packet) }
            }
        } catch {}
        lost(connection)
    }

    private func handle(_ packet: MQTTPacket.Incoming) async throws {
        switch packet {
        case .connack(let reason):
            if let waiting = connack { connack = nil; waiting.resume(returning: reason) } else { connackReason = reason }
        case .suback(let id, let reasons):
            if let waiting = subacks.removeValue(forKey: id) { waiting.resume(returning: reasons) } else { subackReasons[id] = reasons }
        case .publish(let topic, let payload, let qos, let packetId):
            if qos == 1, let packetId { try await write(MQTTPacket.puback(packetId: packetId)) }
            onMessage?(topic, payload)
        case .disconnect:
            throw Closed()
        case .pingResponse, .other:
            break
        }
    }

    /// Hace ping cuando no se oyó nada durante un intervalo de keep-alive; se rinde tras uno y medio.
    private func pingLoop() async {
        let interval = TimeInterval(keepAlive)
        while isOpen, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: UInt64(interval / 3 * 1_000_000_000))
            guard isOpen, !Task.isCancelled, let connection else { return }
            let quiet = Date().timeIntervalSince(lastHeard)
            if quiet > interval * 1.5 { lost(connection); return }
            if quiet > interval * 2 / 3 { try? await write(MQTTPacket.pingRequest) }
        }
    }

    private func lost(_ connection: NWConnection) {
        guard connection === self.connection else { return }
        close(sendDisconnect: false)
        onClose?()
    }

    private func failWaiters(_ error: Error) {
        connack?.resume(throwing: error)
        connack = nil
        let waiting = subacks
        subacks = [:]
        for (_, c) in waiting { c.resume(throwing: error) }
    }

    // Cada esperante se sienta en su hueco hasta que quien llegue primero (la respuesta, el
    // temporizador, un socket cerrado) lo saca y lo reanuda, para reanudarlo exactamente una vez.

    private func connackAnswer(timeout: TimeInterval) async throws -> UInt8 {
        if let reason = connackReason { connackReason = nil; return reason }
        let timer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled, let self, let waiting = self.connack else { return }
            self.connack = nil
            waiting.resume(throwing: ServiceFailure("El servidor de Roborock no respondió."))
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { connack = $0 }
    }

    private func subackAnswer(_ id: UInt16, timeout: TimeInterval) async throws -> [UInt8] {
        if let reasons = subackReasons.removeValue(forKey: id) { return reasons }
        guard isOpen else { throw Closed() }
        let timer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled, let waiting = self?.subacks.removeValue(forKey: id) else { return }
            waiting.resume(throwing: ServiceFailure("El servidor de Roborock no respondió."))
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { subacks[id] = $0 }
    }
}

/// Ejecuta un bloque una vez, llegue el callback que llegue primero de varios.
private final class Once: @unchecked Sendable {
    private var done = false
    private let lock = NSLock()

    func run(_ block: () -> Void) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { block() }
    }
}

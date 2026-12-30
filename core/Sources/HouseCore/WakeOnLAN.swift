import Foundation

/// Despierta un televisor que duerme con la tarjeta de red a la escucha: el «magic packet»,
/// seis bytes 0xFF y después la dirección MAC del televisor dieciséis veces, difundido por UDP.
/// Nada lo responde, así que se envía unas cuantas veces, a toda la red y al /24 del propio
/// televisor, y nunca falla en voz alta: un televisor que no despierta simplemente sigue apagado.
enum WakeOnLAN {
    /// El magic packet para `mac` («aa:bb:cc:dd:ee:ff», con guiones, puntos o sin separadores).
    static func packet(mac: String) -> Data? {
        let hex = mac.filter { $0.isHexDigit }
        guard hex.count == 12 else { return nil }
        var address: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            address.append(byte)
            index = next
        }
        var out = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 { out.append(contentsOf: address) }
        return out
    }

    /// La dirección de difusión del /24 de `host` («192.168.1.255»), cuando es una dirección IPv4.
    static func broadcast(near host: String?) -> String? {
        guard let host else { return nil }
        let parts = host.split(separator: ".")
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else { return nil }
        return parts.prefix(3).joined(separator: ".") + ".255"
    }

    static func send(mac: String, host: String?) async {
        guard let packet = packet(mac: mac) else { return }
        var targets = ["255.255.255.255"]
        if let local = broadcast(near: host) { targets.append(local) }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                sendBlocking(packet, to: targets)
                continuation.resume()
            }
        }
    }

    private static func sendBlocking(_ packet: Data, to targets: [String]) {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }
        defer { Darwin.close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let bytes = [UInt8](packet)
        for round in 0..<3 {
            if round > 0 { usleep(100_000) }
            for target in targets {
                var address = sockaddr_in()
                address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                address.sin_family = sa_family_t(AF_INET)
                address.sin_port = UInt16(9).bigEndian
                guard inet_pton(AF_INET, target, &address.sin_addr) == 1 else { continue }
                _ = withUnsafePointer(to: &address) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, bytes, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }
}

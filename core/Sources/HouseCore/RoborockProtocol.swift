import CommonCrypto
import CryptoKit
import Foundation

/// Las piezas del protocolo en la nube de Roborock que son cálculo puro: las firmas de la
/// API de cuenta, las credenciales MQTT y las tramas «1.0» que hablan los robots, cifradas
/// con la clave propia de cada robot. Apartado de `RoborockService` para poder comprobar
/// cada pieza contra valores conocidos sin una cuenta.
enum RoborockProtocol {
    // MARK: - Hashes

    static func md5(_ data: Data) -> Data { Data(Insecure.MD5.hash(data: data)) }
    static func md5(_ text: String) -> Data { md5(Data(text.utf8)) }
    static func md5Hex(_ text: String) -> String { hex(md5(text)) }
    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    static func data(hex: String) -> Data? {
        var out = Data(capacity: hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        return out
    }

    /// Letras y dígitos aleatorios: la clave de firma `ks` que pide el inicio de sesión.
    static func randomAlphanumeric(_ count: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<count).map { _ in alphabet.randomElement()! })
    }

    static func randomBytes(_ count: Int) -> Data {
        Data((0..<count).map { _ in UInt8.random(in: 0...255) })
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: - API de cuenta

    /// Cómo llama la API de cuenta a esta instalación: un token aleatorio hecho una vez y
    /// guardado, para que Roborock vea un móvil que vuelve a entrar y no uno nuevo cada vez.
    static func newDeviceIdentifier() -> String { base64URL(randomBytes(16)) }

    /// `header_clientid`: base64 de md5(correo + identificador de dispositivo).
    static func clientId(email: String, deviceIdentifier: String) -> String {
        md5(Data(email.utf8) + Data(deviceIdentifier.utf8)).base64EncodedString()
    }

    /// La cabecera `Authorization` Hawk que acepta la API IoT (datos de casa), firmada con `rriot.h`.
    static func hawk(id u: String, session s: String, key h: String, path: String,
                     params: [String: String] = [:], timestamp: Int, nonce: String) -> String {
        let paramsHash = params.isEmpty ? "" : md5Hex(params.keys.sorted().map { "\($0)=\(params[$0]!)" }.joined(separator: "&"))
        let prestr = [u, s, nonce, String(timestamp), md5Hex(path), paramsHash, ""].joined(separator: ":")
        let mac = Data(HMAC<SHA256>.authenticationCode(for: Data(prestr.utf8), using: SymmetricKey(data: Data(h.utf8))))
        return "Hawk id=\"\(u)\",s=\"\(s)\",ts=\"\(timestamp)\",nonce=\"\(nonce)\",mac=\"\(mac.base64EncodedString())\""
    }

    /// Seis bytes aleatorios, como los quiere el nonce de Hawk (ocho caracteres).
    static func hawkNonce() -> String { base64URL(randomBytes(6)) }

    // MARK: - MQTT

    /// El usuario y la contraseña del broker, ambos derivados de las claves `rriot` de la cuenta.
    static func mqttCredentials(u: String, s: String, k: String) -> (username: String, password: String) {
        let user = md5Hex(u + ":" + k), pass = md5Hex(s + ":" + k)
        return (String(user.dropFirst(2).prefix(8)), String(pass.suffix(16)))
    }

    /// El `security.endpoint` que lleva cada petición: seis bytes de md5(rriot.k).
    static func endpoint(k: String) -> String {
        md5(k).subdata(in: 8..<14).base64EncodedString()
    }

    // MARK: - Tramas

    static let salt = "TXdfu$jyZ#TZHsg4"

    /// Los dígitos hexadecimales de la marca de tiempo, barajados: parte de la clave de cada trama.
    static func encodeTimestamp(_ timestamp: UInt32) -> String {
        let hex = Array(String(format: "%08x", timestamp))
        return String([5, 6, 3, 7, 1, 2, 0, 4].map { hex[$0] })
    }

    /// La clave AES de una trama: md5(marca barajada + clave local del robot + sal).
    static func frameKey(localKey: String, timestamp: UInt32) -> Data {
        md5(encodeTimestamp(timestamp) + localKey + salt)
    }

    struct Frame: Equatable {
        var seq: UInt32
        var random: UInt32
        var timestamp: UInt32
        /// 101 una petición, 102 una respuesta (o un cambio empujado), 300/301 datos de mapa.
        var proto: UInt16
        /// La carga descifrada.
        var payload: Data
    }

    enum FrameError: Error { case short, version, checksum, decrypt }

    /// "1.0" | seq | aleatorio | marca de tiempo | protocolo | longitud | carga AES-128-ECB | CRC32, big-endian.
    static func encode(_ frame: Frame, localKey: String) throws -> Data {
        let cipher = try aesECB(frame.payload, key: frameKey(localKey: localKey, timestamp: frame.timestamp), encrypt: true)
        var out = Data("1.0".utf8)
        out.appendBE(frame.seq)
        out.appendBE(frame.random)
        out.appendBE(frame.timestamp)
        out.appendBE(frame.proto)
        out.appendBE(UInt16(cipher.count))
        out.append(cipher)
        out.appendBE(crc32(out))
        return out
    }

    static func decode(_ data: Data, localKey: String) throws -> Frame {
        let bytes = [UInt8](data)
        guard bytes.count >= 23 else { throw FrameError.short }
        guard bytes[0...2] == [0x31, 0x2e, 0x30] else { throw FrameError.version }
        func be(_ at: Int, _ size: Int) -> UInt32 { bytes[at..<at + size].reduce(0) { $0 << 8 | UInt32($1) } }
        let length = Int(be(17, 2))
        guard bytes.count >= 19 + length + 4 else { throw FrameError.short }
        let body = Data(bytes[0..<19 + length])
        guard crc32(body) == be(19 + length, 4) else { throw FrameError.checksum }
        let timestamp = be(11, 4)
        let plain: Data
        do {
            plain = try aesECB(Data(bytes[19..<19 + length]), key: frameKey(localKey: localKey, timestamp: timestamp), encrypt: false)
        } catch { throw FrameError.decrypt }
        return Frame(seq: be(3, 4), random: be(7, 4), timestamp: timestamp, proto: UInt16(be(15, 2)), payload: plain)
    }

    /// AES-128-ECB con relleno PKCS#7, que CryptoKit no ofrece.
    static func aesECB(_ input: Data, key: Data, encrypt: Bool) throws -> Data {
        var out = Data(count: input.count + kCCBlockSizeAES128)
        let capacity = out.count
        var moved = 0
        let status = out.withUnsafeMutableBytes { outBytes in
            input.withUnsafeBytes { inBytes in
                key.withUnsafeBytes { keyBytes in
                    CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, key.count, nil,
                            inBytes.baseAddress, input.count, outBytes.baseAddress, capacity, &moved)
                }
            }
        }
        guard status == kCCSuccess else { throw FrameError.decrypt }
        return out.prefix(moved)
    }

    /// El CRC-32 de zlib (IEEE), con el que terminan las tramas.
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }

    /// El texto plano de una petición RPC: la llamada al método como cadena JSON bajo dps 101.
    static func requestPayload(id: Int, method: String, params: Any, timestamp: UInt32,
                               security: (endpoint: String, nonce: String)?) -> Data {
        var inner: [String: Any] = ["id": id, "method": method, "params": params]
        if let security { inner["security"] = ["endpoint": security.endpoint, "nonce": security.nonce] }
        let innerText = (try? JSONSerialization.data(withJSONObject: inner, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let outer: [String: Any] = ["dps": ["101": innerText], "t": Int(timestamp)]
        return (try? JSONSerialization.data(withJSONObject: outer, options: [.sortedKeys])) ?? Data()
    }
}

extension Data {
    mutating func appendBE<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}

// MARK: - Las palabras del robot en los términos del panel

/// Cómo se lee el `get_status` de una aspiradora Roborock V1 en el vocabulario del panel (`VacuumVocabulary`).
enum RoborockStatus {
    /// El estado del panel para un código de estado; nil para "offline" (101).
    static func panelStatus(state: Int, battery: Int) -> String? {
        switch state {
        case 4, 5, 7, 11, 16, 17, 18, 29, 6301...6310: return "cleaning"
        case 6, 15, 26: return "returning"
        case 8: return battery < 100 ? "charging" : "docked"
        case 14, 22, 23, 100: return "docked"
        case 10: return "paused"
        case 9, 12: return "error"
        case 101: return nil
        default: return "idle" // 1, 2, 3, 13, 103 (bloqueada) y códigos más nuevos que esta tabla
        }
    }

    /// Los modelos nuevos aceptan un código de modo (101…104); los viejos, un porcentaje.
    static func isPercentFan(_ value: Int) -> Bool { !(101...110).contains(value) }

    static func fan(_ value: Int) -> String? {
        switch value {
        case 101: return "quiet"
        case 102: return "balanced"
        case 103: return "turbo"
        case 104, 108: return "max"
        case 105, 106, 109, 110: return nil // off (solo fregona), custom, smart
        case ...40: return "quiet"
        case ...65: return "balanced"
        case ...80: return "turbo"
        default: return "max"
        }
    }

    static func fanValue(_ name: String, percent: Bool) -> Int? {
        let codes: [String: Int] = percent
            ? ["quiet": 38, "balanced": 60, "turbo": 75, "max": 100]
            : ["quiet": 101, "balanced": 102, "turbo": 103, "max": 104]
        return codes[name]
    }

    static func mop(_ value: Int) -> String? {
        switch value {
        case 200: return "off"
        case 201: return "low"
        case 202, 207: return "medium"
        case 203: return "high"
        default: return nil
        }
    }

    static func mopValue(_ name: String) -> Int? { ["off": 200, "low": 201, "medium": 202, "high": 203][name] }

    static func errorText(_ code: Int) -> String {
        let table: [Int: String] = [
            1: "LiDAR bloqueado", 2: "Parachoques atascado", 3: "Ruedas suspendidas", 4: "Sensor de precipicio sucio",
            5: "Cepillo principal atascado", 6: "Cepillo lateral atascado", 7: "Ruedas atascadas", 8: "Robot atrapado",
            9: "Sin depósito de polvo", 10: "Filtro bloqueado", 11: "Tira magnética detectada", 12: "Batería baja",
            13: "Error de carga", 14: "Error de batería", 15: "Sensor de pared sucio", 16: "Robot inclinado",
            17: "Error del cepillo lateral", 18: "Error del ventilador", 19: "La base no tiene corriente", 20: "Sensor óptico sucio",
            21: "Error del parachoques", 22: "No encuentra la base", 23: "No pudo volver a la base",
            24: "En una zona prohibida", 25: "Error de cámara", 26: "Error del sensor de pared", 27: "Elevación de la fregona atascada",
            28: "Sobre alfombra", 29: "Filtro bloqueado", 30: "Pared invisible", 31: "No puede cruzar la alfombra",
            32: "Error interno", 38: "Problema con el depósito de agua", 39: "Problema con el depósito de agua",
            40: "Problema con el depósito de agua", 41: "Depósito de agua limpia vacío",
        ]
        return table[code] ?? "Error \(code)"
    }

    /// El estado del panel desde una respuesta `get_status`, y si el robot está en línea.
    static func reading(_ status: [String: Any]) -> (state: [String: Any], online: Bool) {
        func int(_ key: String) -> Int? { status.double(key).map { Int($0) } }
        let code = int("state") ?? 0
        let battery = int("battery") ?? 0
        var state: [String: Any] = ["battery": battery]
        let errorCode = int("error_code") ?? 0
        let panel = panelStatus(state: code, battery: battery)
        if let panel { state["status"] = panel }
        // El fallo que el robot informa, esté en el estado que esté (pausado por un
        // cepillo atascado no es «error» en el panel, pero el dueño tiene que verlo);
        // vacío cuando ya no hay fallo, para que el panel lo quite de la tarjeta.
        state["error"] = errorCode != 0 ? errorText(errorCode) : ""
        if let fan = int("fan_power").flatMap(Self.fan) { state["fan"] = fan }
        if let mop = int("water_box_mode").flatMap(Self.mop) { state["mop"] = mop }
        if let area = status.double("clean_area") { state["area"] = (area / 1e5).rounded() / 10 }
        if let seconds = status.double("clean_time") { state["time"] = Int((seconds / 60).rounded()) }
        return (state, code != 101)
    }

    /// Lo que la aspiradora puede hacer, dado su estado (fregona solo cuando informa de un nivel de agua).
    static func features(_ status: [String: Any], rooms: [[String: String]],
                         mapa: [String: Any]? = nil) -> [String: Any] {
        var out: [String: Any] = ["fans": VacuumVocabulary.fans,
                                  "mops": status["water_box_mode"] == nil ? [] : VacuumVocabulary.mops,
                                  "locate": true, "stop": true, "rooms": rooms,
                                  // El mapa se pide solo cuando el dueño lo abre en la hoja
                                  // (patch «map»), nunca en el sondeo periódico.
                                  "mapAvailable": true]
        if let mapa { out["map"] = mapa }
        return out
    }
}

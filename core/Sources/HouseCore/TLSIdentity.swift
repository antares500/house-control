import Foundation
import Security

/// Un certificado de cliente propio, para los dispositivos que conocen sus mandos por el
/// certificado que presentan (Android TV): una clave RSA hecha aquí y un certificado
/// autofirmado para ella, construido con el DER justo para ser un X.509 v3 válido.
public struct TLSIdentity {
    /// PKCS#1 RSAPrivateKey, tal como lo da `SecKeyCopyExternalRepresentation`.
    public let keyDER: Data
    /// El certificado X.509.
    public let certificateDER: Data

    public init(keyDER: Data, certificateDER: Data) {
        self.keyDER = keyDER
        self.certificateDER = certificateDER
    }

    /// Una clave RSA nueva de 2048 bits y un certificado para ella, válido 30 años.
    public static func generate(commonName: String) throws -> TLSIdentity {
        let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(key),
              let publicDER = SecKeyCopyExternalRepresentation(publicKey, &error) as Data?,
              let privateDER = SecKeyCopyExternalRepresentation(key, &error) as Data? else {
            throw ServiceFailure("No se pudo crear una clave: \(error?.takeRetainedValue().localizedDescription ?? "desconocido")")
        }
        let now = Date()
        let name = DER.sequence([DER.set([DER.sequence([DER.oid([2, 5, 4, 3]), DER.utf8(commonName)])])])
        let algorithm = DER.sequence([DER.oid([1, 2, 840, 113549, 1, 1, 11]), DER.null]) // sha256WithRSAEncryption
        var serial = Data((0..<8).map { _ in UInt8.random(in: 0...255) })
        serial[0] &= 0x7F
        let tbs = DER.sequence([
            DER.explicit(0, DER.integer(Data([2]))), // v3
            DER.integer(serial),
            algorithm,
            name,
            DER.sequence([DER.time(now.addingTimeInterval(-86_400)), DER.time(now.addingTimeInterval(30 * 365 * 86_400))]),
            name,
            DER.sequence([DER.sequence([DER.oid([1, 2, 840, 113549, 1, 1, 1]), DER.null]), DER.bitString(publicDER)]),
        ])
        guard let signature = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, tbs as CFData, &error) as Data? else {
            throw ServiceFailure("No se pudo firmar el certificado")
        }
        let certificate = DER.sequence([tbs, algorithm, DER.bitString(signature)])
        guard SecCertificateCreateWithData(nil, certificate as CFData) != nil else { throw ServiceFailure("No se pudo crear un certificado") }
        return TLSIdentity(keyDER: privateDER, certificateDER: certificate)
    }

    public var certificate: SecCertificate? { SecCertificateCreateWithData(nil, certificateDER as CFData) }

    public var privateKey: SecKey? {
        let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPrivate]
        return SecKeyCreateWithData(keyDER as CFData, attributes as CFDictionary, nil)
    }

    /// El módulo y el exponente RSA del certificado, en bytes big-endian sin ceros delante.
    public var publicNumbers: (modulus: Data, exponent: Data)? {
        guard let certificate, let key = SecCertificateCopyKey(certificate) else { return nil }
        return Self.rsaNumbers(key)
    }

    /// Módulo y exponente de una clave pública RSA.
    public static func rsaNumbers(_ key: SecKey) -> (modulus: Data, exponent: Data)? {
        guard let der = SecKeyCopyExternalRepresentation(key, nil) as Data?,
              let outer = DER.read(der), outer.tag == 0x30, let parts = DER.readAll(outer.body), parts.count >= 2,
              parts[0].tag == 0x02, parts[1].tag == 0x02 else { return nil }
        func trimmed(_ d: Data) -> Data { Data(d.drop { $0 == 0 }) }
        return (trimmed(parts[0].body), trimmed(parts[1].body))
    }

    /// La `SecIdentity` que quiere TLS. En el Mac se hace en memoria; en iOS, donde eso exige una
    /// llamada privada, la clave y el certificado van al llavero de esta app y vuelven unidos.
    public func secIdentity() throws -> SecIdentity {
        guard let certificate, let key = privateKey else { throw ServiceFailure("El emparejamiento del televisor está dañado: emparéjalo otra vez") }
        #if os(macOS)
        typealias Create = @convention(c) (CFAllocator?, SecCertificate, SecKey) -> Unmanaged<SecIdentity>?
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecIdentityCreate") {
            let create = unsafeBitCast(symbol, to: Create.self)
            if let identity = create(nil, certificate, key)?.takeRetainedValue() { return identity }
        }
        #endif
        return try keychainIdentity(certificate: certificate, key: key)
    }

    private func keychainIdentity(certificate: SecCertificate, key: SecKey) throws -> SecIdentity {
        let label = "House Control TV " + certificateDER.prefix(64).base64EncodedString().suffix(16)
        let addKey: [String: Any] = [
            kSecClass as String: kSecClassKey, kSecValueRef as String: key, kSecAttrLabel as String: label,
            kSecAttrIsPermanent as String: true, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let keyStatus = SecItemAdd(addKey as CFDictionary, nil)
        let addCert: [String: Any] = [kSecClass as String: kSecClassCertificate, kSecValueRef as String: certificate, kSecAttrLabel as String: label]
        let certStatus = SecItemAdd(addCert as CFDictionary, nil)
        guard [errSecSuccess, errSecDuplicateItem].contains(keyStatus), [errSecSuccess, errSecDuplicateItem].contains(certStatus) else {
            throw ServiceFailure("No se pudo guardar el certificado del televisor (error de llavero \(keyStatus)/\(certStatus))")
        }
        let query: [String: Any] = [kSecClass as String: kSecClassIdentity, kSecReturnRef as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitAll]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let all = out as? [SecIdentity] else {
            throw ServiceFailure("No se encontró el certificado del televisor en el llavero")
        }
        for identity in all {
            var cert: SecCertificate?
            if SecIdentityCopyCertificate(identity, &cert) == errSecSuccess, let cert,
               SecCertificateCopyData(cert) as Data == certificateDER { return identity }
        }
        throw ServiceFailure("No se encontró el certificado del televisor en el llavero")
    }
}

/// Las pocas formas DER (ASN.1) que necesita un certificado, y un lector de estructuras TLV.
enum DER {
    static func tlv(_ tag: UInt8, _ body: Data) -> Data {
        var out = Data([tag])
        let n = body.count
        if n < 0x80 {
            out.append(UInt8(n))
        } else {
            var bytes: [UInt8] = []
            var v = n
            while v > 0 { bytes.insert(UInt8(v & 0xFF), at: 0); v >>= 8 }
            out.append(0x80 | UInt8(bytes.count))
            out.append(contentsOf: bytes)
        }
        out.append(body)
        return out
    }

    static func sequence(_ items: [Data]) -> Data { tlv(0x30, items.reduce(Data(), +)) }
    static func set(_ items: [Data]) -> Data { tlv(0x31, items.reduce(Data(), +)) }
    static let null = Data([0x05, 0x00])
    static func explicit(_ n: UInt8, _ inner: Data) -> Data { tlv(0xA0 | n, inner) }
    static func utf8(_ s: String) -> Data { tlv(0x0C, Data(s.utf8)) }
    static func bitString(_ d: Data) -> Data { tlv(0x03, Data([0]) + d) }

    /// Un INTEGER no negativo desde bytes big-endian.
    static func integer(_ bytes: Data) -> Data {
        var b = Data(bytes.drop { $0 == 0 })
        if b.isEmpty { b = Data([0]) }
        if b[b.startIndex] & 0x80 != 0 { b.insert(0, at: b.startIndex) }
        return tlv(0x02, b)
    }

    static func oid(_ parts: [UInt]) -> Data {
        var body = Data([UInt8(parts[0] * 40 + parts[1])])
        for var v in parts.dropFirst(2) {
            var chunk: [UInt8] = [UInt8(v & 0x7F)]
            v >>= 7
            while v > 0 { chunk.insert(UInt8(v & 0x7F) | 0x80, at: 0); v >>= 7 }
            body.append(contentsOf: chunk)
        }
        return tlv(0x06, body)
    }

    /// UTCTime antes de 2050, GeneralizedTime después, como quiere RFC 5280.
    static func time(_ date: Date) -> Data {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        let year = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC")!, from: date).year ?? 2000
        if year < 2050 {
            f.dateFormat = "yyMMddHHmmss'Z'"
            return tlv(0x17, Data(f.string(from: date).utf8))
        }
        f.dateFormat = "yyyyMMddHHmmss'Z'"
        return tlv(0x18, Data(f.string(from: date).utf8))
    }

    struct Element {
        var tag: UInt8
        var body: Data
        var size: Int
    }

    /// El primer elemento de `data`, o nil cuando está cortado.
    static func read(_ data: Data) -> Element? {
        let d = [UInt8](data)
        guard d.count >= 2 else { return nil }
        var length = Int(d[1])
        var header = 2
        if length & 0x80 != 0 {
            let n = length & 0x7F
            guard n > 0, n <= 4, d.count >= 2 + n else { return nil }
            length = d[2..<(2 + n)].reduce(0) { $0 << 8 | Int($1) }
            header = 2 + n
        }
        guard d.count >= header + length else { return nil }
        return Element(tag: d[0], body: Data(d[header..<(header + length)]), size: header + length)
    }

    static func readAll(_ data: Data) -> [Element]? {
        var out: [Element] = []
        var rest = data
        while !rest.isEmpty {
            guard let e = read(rest) else { return nil }
            out.append(e)
            rest = rest.dropFirst(e.size)
            rest = Data(rest)
        }
        return out
    }
}

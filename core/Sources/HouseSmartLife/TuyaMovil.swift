import Foundation
import CryptoKit
import Security
import Compression
import HouseCore
import HouseProviders

// Login de Tuya / Smart Life con usuario y contraseña, como en la aplicación
// oficial: es la vía principal en iPhone y en Mac. El QR de device-sharing
// queda como alternativa secundaria (en Mac, escaneándolo con el móvil) y el
// proyecto Tuya Cloud como opción avanzada; ninguno de los dos se pide por
// defecto, porque ninguna cuenta debe pedir más que su app oficial.
//
// Esto habla con la API móvil privada «atop» de Tuya presentándose con la
// identidad de la aplicación oficial que la persona elija (Smart Life o Tuya
// Smart, nunca se prueban ambas tras un fallo). Esa identidad es un secreto de
// Tuya: no vive en este repositorio ni se le pide a la persona en pantalla.
// Entra inyectada como `TuyaPerfilApp` desde la compilación (Info.plist /
// xcconfig fuera del repo, igual que la identidad de Tapo/Xiaomi); sin perfil
// el error es honesto: «falta identidad de aplicación».
//
// Implementación Swift propia a partir de los hechos del protocolo (sobre
// firmado, cifrado et=3, ticket RSA de un solo uso); no se copia código de
// ningún proyecto. Sin cuenta real no está verificado: en particular la forma
// exacta de `dp.publish`, el relleno RSA y la derivación de `chKey` quedan
// pendientes de comprobar contra una cuenta de verdad, y así se documenta.

/// La aplicación oficial cuya cuenta se usa. La elige la persona; tras un
/// fallo nunca se reintenta sola con la otra.
public enum TuyaApp: String, Codable, CaseIterable, Sendable {
    case smartLife
    case tuyaSmart

    public var nombre: String {
        switch self {
        case .smartLife: return "Smart Life"
        case .tuyaSmart: return "Tuya Smart"
        }
    }
}

/// Identidad de aplicación aislada en un único tipo inyectado. Todos los
/// valores salen de fuera del repositorio; aquí solo va la forma.
public struct TuyaPerfilApp: Sendable {
    public var app: TuyaApp
    /// clientId / app_id de la aplicación oficial.
    public var clientId: String
    public var appSecret: String
    /// Huella SHA-256 del certificado de firma, con o sin «:» entre bytes.
    public var certSha256: String
    /// Clave embebida de la aplicación. Puede ser binaria: se representa en
    /// base64 (o hex con prefijo «hex:») y se decodifica a bytes tal cual.
    public var claveEmbebida: String
    /// Nombre de paquete de la aplicación oficial.
    public var paquete: String
    public var appVersion: String
    public var sdkVersion: String
    public var ttid: String
    /// `chKey` del sobre. Si viene vacío se deriva del perfil (recorte HMAC
    /// de clientId sobre paquete_certificado); la derivación exacta está
    /// pendiente de verificar con cuenta real, por eso es configurable.
    public var chKey: String
    /// Tipo de cifrado del sobre; la aplicación oficial usa 3.
    public var et: Int
    /// Prefijo de las acciones atop («smartlife» / «tuya» según la app).
    public var prefijoAcciones: String
    public var os: String
    public var lang: String

    public init(app: TuyaApp, clientId: String, appSecret: String,
                certSha256: String, claveEmbebida: String, paquete: String,
                appVersion: String, sdkVersion: String, ttid: String,
                chKey: String = "", et: Int = 3, prefijoAcciones: String,
                os: String = "iOS", lang: String = "es") {
        self.app = app
        self.clientId = clientId
        self.appSecret = appSecret
        self.certSha256 = certSha256
        self.claveEmbebida = claveEmbebida
        self.paquete = paquete
        self.appVersion = appVersion
        self.sdkVersion = sdkVersion
        self.ttid = ttid
        self.chKey = chKey
        self.et = et
        self.prefijoAcciones = prefijoAcciones
        self.os = os
        self.lang = lang
    }

    public var estaCompleto: Bool {
        ![clientId, appSecret, certSha256, claveEmbebida, paquete,
          appVersion, sdkVersion, ttid, prefijoAcciones]
            .contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            && claveEmbebidaDatos != nil
    }

    /// La clave embebida como bytes: «hex:…» en hexadecimal, si no base64,
    /// y como último recurso el texto tal cual.
    var claveEmbebidaDatos: Data? {
        let texto = claveEmbebida.trimmingCharacters(in: .whitespaces)
        if texto.hasPrefix("hex:") {
            return Data(hexTuya: String(texto.dropFirst(4)))
        }
        if let datos = Data(base64Encoded: texto), !datos.isEmpty {
            return datos
        }
        return texto.isEmpty ? nil : Data(texto.utf8)
    }

    /// Certificado en mayúsculas con «:» entre bytes, como lo firma atop.
    var certConDosPuntos: String {
        let limpio = certSha256.filter { $0 != ":" && !$0.isWhitespace }
            .uppercased()
        guard limpio.count > 2, limpio.count % 2 == 0 else {
            return certSha256.uppercased()
        }
        return stride(from: 0, to: limpio.count, by: 2).map { indice in
            let inicio = limpio.index(limpio.startIndex, offsetBy: indice)
            let fin = limpio.index(inicio, offsetBy: 2)
            return String(limpio[inicio..<fin])
        }.joined(separator: ":")
    }

    /// Perfiles desde el Info.plist de la compilación (claves
    /// `TuyaPerfilSmartLifeClientId`, `TuyaPerfilTuyaSmartClientId`, …),
    /// que a su vez salen de un xcconfig fuera del repositorio. Sin claves
    /// no hay perfil y el login lo dice claro, sin pedir nada en pantalla.
    public static func desdeInfoPlist(
        _ bundle: Bundle = .main
    ) -> [TuyaApp: TuyaPerfilApp] {
        var perfiles: [TuyaApp: TuyaPerfilApp] = [:]
        for app in TuyaApp.allCases {
            let prefijo = app == .smartLife
                ? "TuyaPerfilSmartLife" : "TuyaPerfilTuyaSmart"
            func texto(_ clave: String) -> String {
                (bundle.object(forInfoDictionaryKey: prefijo + clave)
                    as? String) ?? ""
            }
            let perfil = TuyaPerfilApp(
                app: app,
                clientId: texto("ClientId"),
                appSecret: texto("AppSecret"),
                certSha256: texto("CertSha256"),
                claveEmbebida: texto("ClaveEmbebida"),
                paquete: texto("Paquete"),
                appVersion: texto("AppVersion"),
                sdkVersion: texto("SdkVersion"),
                ttid: texto("Ttid"),
                chKey: texto("ChKey"),
                et: Int(texto("Et")) ?? 3,
                prefijoAcciones: texto("PrefijoAcciones"),
                os: texto("Os").isEmpty ? "iOS" : texto("Os"),
                lang: texto("Lang").isEmpty ? "es" : texto("Lang"))
            if perfil.estaCompleto { perfiles[app] = perfil }
        }
        return perfiles
    }
}

extension Data {
    init?(hexTuya: String) {
        let limpio = hexTuya.filter { !$0.isWhitespace }
        guard limpio.count % 2 == 0 else { return nil }
        var datos = Data(capacity: limpio.count / 2)
        var indice = limpio.startIndex
        while indice < limpio.endIndex {
            let siguiente = limpio.index(indice, offsetBy: 2)
            guard let byte = UInt8(limpio[indice..<siguiente], radix: 16)
            else { return nil }
            datos.append(byte)
            indice = siguiente
        }
        self = datos
    }

    var hexTuya: String {
        map { String(format: "%02x", $0) }.joined()
    }
}

/// Errores del login móvil con mensaje listo para la interfaz. El código MFA
/// es un paso guiado, no un fallo; captcha o login social no se reintentan
/// en bucle ni se disfrazan.
public enum ErrorTuyaMovil: Error, Equatable, LocalizedError, Sendable {
    case faltaIdentidad(TuyaApp)
    case necesitaCodigoMFA
    case credencialesInvalidas
    case usuarioNoExiste
    case sesionCaducada
    case clienteNoValido
    case captchaOSocial(String)
    case fallo(String, codigo: String)

    public var errorDescription: String? {
        switch self {
        case .faltaIdentidad(let app):
            return "Falta la identidad de aplicación de \(app.nombre) en "
                + "esta compilación de House Control, así que Tuya no "
                + "aceptaría el inicio de sesión. No es algo que puedas "
                + "rellenar aquí."
        case .necesitaCodigoMFA:
            return "Tuya pide un código de verificación para esta cuenta."
        case .credencialesInvalidas:
            return "Usuario o contraseña incorrectos para esta cuenta. "
                + "Comprueba también que la aplicación elegida es la "
                + "que usas (Smart Life o Tuya Smart)."
        case .usuarioNoExiste:
            return "No existe una cuenta con ese usuario en el país "
                + "elegido. Revisa el país y la aplicación."
        case .sesionCaducada:
            return "La sesión de Tuya caducó. Vuelve a entrar con "
                + "usuario y contraseña."
        case .clienteNoValido:
            return "Tuya rechazó la identidad de aplicación de esta "
                + "compilación (ILLEGAL_CLIENT_ID). Puede haber caducado."
        case .captchaOSocial(let detalle):
            return detalle
        case .fallo(let mensaje, _):
            return mensaje
        }
    }
}

// MARK: - Cripto del sobre atop

/// Firma y cifrado del sobre, aislados para poder probarlos con vectores.
enum TuyaMovilCripto {
    /// Campos que entran en la firma, en el orden canónico de atop.
    static let camposFirmados = [
        "a", "v", "lat", "lon", "lang", "deviceId", "appVersion", "ttid",
        "isH5", "h5Token", "os", "clientId", "postData", "time",
        "requestId", "et", "n4h5", "sid", "chKey", "sp",
    ]

    static func md5Hex(_ texto: String) -> String {
        Insecure.MD5.hash(data: Data(texto.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    static func hmacSha256Hex(clave: Data, mensaje: Data) -> String {
        let codigo = HMAC<SHA256>.authenticationCode(
            for: mensaje, using: SymmetricKey(data: clave))
        return Data(codigo).hexTuya
    }

    /// Clave G: paquete_certificado_claveEmbebida_appSecret, como bytes
    /// porque la clave embebida puede ser binaria.
    static func claveG(_ perfil: TuyaPerfilApp) -> Data {
        var datos = Data(
            "\(perfil.paquete)_\(perfil.certConDosPuntos)_".utf8)
        datos.append(perfil.claveEmbebidaDatos ?? Data())
        datos.append(Data("_\(perfil.appSecret)".utf8))
        return datos
    }

    /// `chKey` del perfil o su derivación: recorte del HMAC de clientId
    /// sobre «paquete_certificado». Pendiente de verificar con cuenta real.
    static func chKey(_ perfil: TuyaPerfilApp) -> String {
        if !perfil.chKey.isEmpty { return perfil.chKey }
        let mensaje = Data(
            "\(perfil.paquete)_\(perfil.certConDosPuntos)".utf8)
        return String(hmacSha256Hex(
            clave: Data(perfil.clientId.utf8), mensaje: mensaje).prefix(8))
    }

    /// Sustitución del postData en la firma: MD5 en hex con los bloques de
    /// 8 caracteres reordenados [B][A][D][C].
    static func postDataFirmado(_ postData: String) -> String {
        let resumen = md5Hex(postData)
        let bloques = stride(from: 0, to: resumen.count, by: 8).map {
            indice -> String in
            let inicio = resumen.index(resumen.startIndex, offsetBy: indice)
            let fin = resumen.index(
                inicio, offsetBy: min(8, resumen.count - indice))
            return String(resumen[inicio..<fin])
        }
        guard bloques.count == 4 else { return resumen }
        return bloques[1] + bloques[0] + bloques[3] + bloques[2]
    }

    /// Cadena canónica: campos de la lista blanca no vacíos, ordenados por
    /// nombre, como «k=v» unidos con «||».
    static func cadenaCanonica(_ campos: [String: String]) -> String {
        camposFirmados
            .filter { !(campos[$0] ?? "").isEmpty }
            .sorted()
            .map { clave in
                let valor = clave == "postData"
                    ? postDataFirmado(campos[clave] ?? "")
                    : (campos[clave] ?? "")
                return "\(clave)=\(valor)"
            }
            .joined(separator: "||")
    }

    static func firma(perfil: TuyaPerfilApp,
                      campos: [String: String]) -> String {
        hmacSha256Hex(clave: claveG(perfil),
                      mensaje: Data(cadenaCanonica(campos).utf8))
    }

    /// Clave de petición et=3: primeros 16 caracteres hex del HMAC con
    /// clave requestId sobre G (o «G_ecode» ya con sesión), como ASCII.
    static func clavePeticion(perfil: TuyaPerfilApp, requestId: String,
                              ecode: String?) -> Data {
        var mensaje = claveG(perfil)
        if let ecode, !ecode.isEmpty {
            mensaje.append(Data("_\(ecode)".utf8))
        }
        let resumen = hmacSha256Hex(
            clave: Data(requestId.utf8), mensaje: mensaje)
        return Data(String(resumen.prefix(16)).utf8)
    }

    /// postData et=3: base64(nonce12 || AES-128-GCM(JSON) || etiqueta).
    static func cifrarPostData(
        _ json: Data, clavePeticion: Data, nonce: Data? = nil
    ) throws -> String {
        let nonceDatos = nonce ?? Data((0..<12).map { _ in
            UInt8.random(in: .min ... .max)
        })
        let caja = try AES.GCM.seal(
            json, using: SymmetricKey(data: clavePeticion),
            nonce: AES.GCM.Nonce(data: nonceDatos))
        var salida = nonceDatos
        salida.append(caja.ciphertext)
        salida.append(caja.tag)
        return salida.base64EncodedString()
    }

    /// Respuesta et=3 con la misma clave de petición; el claro puede venir
    /// comprimido con gzip.
    static func descifrarRespuesta(
        _ base64: String, clavePeticion: Data
    ) throws -> Data {
        guard let datos = Data(base64Encoded: base64), datos.count > 28
        else { throw ErrorTuyaMovil.fallo(
            "Respuesta cifrada de Tuya no válida.", codigo: "") }
        let nonce = datos.prefix(12)
        let etiqueta = datos.suffix(16)
        let cifrado = datos.dropFirst(12).dropLast(16)
        let caja = try AES.GCM.SealedBox(
            nonce: AES.GCM.Nonce(data: nonce),
            ciphertext: cifrado, tag: etiqueta)
        let claro = try AES.GCM.open(
            caja, using: SymmetricKey(data: clavePeticion))
        return descomprimirGzip(claro) ?? claro
    }

    /// gzip mínimo sobre el deflate crudo de Compression; nil si no es gzip.
    static func descomprimirGzip(_ datos: Data) -> Data? {
        let bytes = [UInt8](datos)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b,
              bytes[2] == 8 else { return nil }
        var indice = 10
        let banderas = bytes[3]
        if banderas & 0x04 != 0 { // FEXTRA
            guard indice + 1 < bytes.count else { return nil }
            indice += 2 + Int(bytes[indice]) + Int(bytes[indice + 1]) << 8
        }
        if banderas & 0x08 != 0 { // FNAME
            while indice < bytes.count, bytes[indice] != 0 { indice += 1 }
            indice += 1
        }
        if banderas & 0x10 != 0 { // FCOMMENT
            while indice < bytes.count, bytes[indice] != 0 { indice += 1 }
            indice += 1
        }
        if banderas & 0x02 != 0 { indice += 2 } // FHCRC
        guard indice < bytes.count - 8 else { return nil }
        let deflate = Data(bytes[indice..<(bytes.count - 8)])
        return inflar(deflate)
    }

    private static func inflar(_ datos: Data) -> Data? {
        // Deflate crudo (el cuerpo del gzip, sin cabecera ni cola) con
        // Compression; el búfer crece hasta que cabe el claro entero.
        var capacidad = max(datos.count * 4, 65_536)
        for _ in 0..<8 {
            var salida = Data(count: capacidad)
            let escritos = salida.withUnsafeMutableBytes { destino in
                datos.withUnsafeBytes { origen in
                    compression_decode_buffer(
                        destino.baseAddress!.assumingMemoryBound(
                            to: UInt8.self), capacidad,
                        origen.baseAddress!.assumingMemoryBound(
                            to: UInt8.self), datos.count,
                        nil, COMPRESSION_ZLIB)
                }
            }
            if escritos > 0, escritos < capacidad {
                return salida.prefix(escritos)
            }
            capacidad *= 4
        }
        return nil
    }

    /// Contraseña del login: hex RSA PKCS#1 v1.5 sobre el MD5 en hex de la
    /// contraseña, con la clave pública del ticket. Un solo relleno: si
    /// Tuya lo rechaza no se prueba otro ni se reintenta la contraseña.
    static func contrasenaCifrada(
        _ contrasena: String, moduloBase64: String, exponente: String
    ) throws -> String {
        guard let modulo = Data(base64Encoded: moduloBase64),
              let exponenteDatos = datosExponente(exponente),
              let clave = clavePublicaRSA(
                modulo: modulo, exponente: exponenteDatos)
        else {
            throw ErrorTuyaMovil.fallo(
                "Tuya devolvió una clave de inicio no válida.", codigo: "")
        }
        var error: Unmanaged<CFError>?
        guard let cifrado = SecKeyCreateEncryptedData(
            clave, .rsaEncryptionPKCS1,
            Data(md5Hex(contrasena).utf8) as CFData, &error) as Data?
        else {
            throw ErrorTuyaMovil.fallo(
                "No se pudo cifrar la contraseña para Tuya.", codigo: "")
        }
        return cifrado.hexTuya
    }

    private static func datosExponente(_ exponente: String) -> Data? {
        let texto = exponente.trimmingCharacters(in: .whitespaces)
        if let numero = UInt64(texto) {
            var valor = numero.bigEndian
            var datos = withUnsafeBytes(of: &valor) { Data($0) }
            while datos.count > 1, datos.first == 0 { datos.removeFirst() }
            return datos
        }
        return Data(base64Encoded: texto)
            ?? Data(hexTuya: texto)
    }

    /// RSAPublicKey DER: SEQUENCE { INTEGER módulo, INTEGER exponente }.
    private static func clavePublicaRSA(
        modulo: Data, exponente: Data
    ) -> SecKey? {
        func entero(_ datos: Data) -> Data {
            var cuerpo = datos
            while cuerpo.count > 1, cuerpo.first == 0 {
                cuerpo.removeFirst()
            }
            if let primero = cuerpo.first, primero & 0x80 != 0 {
                cuerpo.insert(0, at: 0)
            }
            return Data([0x02]) + longitudDER(cuerpo.count) + cuerpo
        }
        func longitudDER(_ longitud: Int) -> Data {
            if longitud < 128 { return Data([UInt8(longitud)]) }
            var bytes: [UInt8] = []
            var resto = longitud
            while resto > 0 {
                bytes.insert(UInt8(resto & 0xff), at: 0)
                resto >>= 8
            }
            return Data([0x80 | UInt8(bytes.count)] + bytes)
        }
        let cuerpo = entero(modulo) + entero(exponente)
        let der = Data([0x30]) + longitudDER(cuerpo.count) + cuerpo
        let atributos: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ]
        return SecKeyCreateWithData(
            der as CFData, atributos as CFDictionary, nil)
    }
}

// MARK: - Servicio móvil (tercer backend DeviceCloud)

/// Sesión atop persistida. Nunca lleva la contraseña: sid/ecode/uid, la URL
/// móvil que devolvió el login, el deviceId estable y con qué cuenta, país y
/// aplicación se entró, para rellenar la pantalla y reconectar solo.
struct SesionTuyaMovil: Codable, Equatable {
    var sid: String
    var ecode: String
    var uid: String
    var mobileApiUrl: String
    var deviceId: String
    var app: TuyaApp
    var countryCode: String
    var usuario: String
    /// Se pone cuando Tuya deja de aceptar la sesión: no hay refresco en
    /// atop, toca entrar otra vez con usuario y contraseña.
    var caducada: Bool?
}

/// Backend de dispositivos con la sesión móvil de usuario y contraseña.
/// Reutiliza aguas abajo el mismo listado/control/modelo común que el QR y
/// el proyecto cloud: conforma `DeviceCloud` y devuelve los mismos
/// diccionarios id/name/category/product/online/codes/status/home/room/
/// parentId/sub, con descriptores desde el schema de cada dispositivo.
/// Nada de control local LAN como requisito: todo va a la nube móvil.
@MainActor
final class TuyaMovilService: DeviceCloud {
    /// Lo guardado en el secreto «tuya-movil»: la sesión y el deviceId
    /// estable, que existe antes del primer login y no cambia entre ellos.
    private struct Guardado: Codable {
        var sesion: SesionTuyaMovil?
        var deviceId: String
    }

    private let vault: SecretStore
    private let perfiles: [TuyaApp: TuyaPerfilApp]
    private var guardado: Guardado
    private(set) var knownCodes: [String: Set<String>] = [:]
    private(set) var knownRanges: [String: TuyaMapper.Ranges] = [:]
    private(set) var knownEnums: [String: TuyaMapper.Enums] = [:]
    private(set) var descriptoresConocidos:
        [String: [ProviderFunctionDescriptor]] = [:]
    /// Código de punto de datos -> id numérico, por dispositivo, para
    /// publicar comandos en `dp.publish`. La localKey/secKey que trae el
    /// detalle no se guarda ni se registra nunca.
    private var mapaDP: [String: [String: String]] = [:]
    var onExpiredChange: ((Bool) -> Void)?
    /// Transporte inyectable: las pruebas ponen una pasarela falsa.
    var transporte: (URLRequest) async throws -> Data = { peticion in
        let (datos, _) = try await URLSession.shared.data(for: peticion)
        return datos
    }

    init(vault: SecretStore, perfiles: [TuyaApp: TuyaPerfilApp]) {
        self.vault = vault
        self.perfiles = perfiles
        if let datos = vault.read(),
           let leido = try? JSONDecoder().decode(Guardado.self, from: datos) {
            guardado = leido
        } else {
            guardado = Guardado(sesion: nil,
                                deviceId: UUID().uuidString.lowercased())
        }
    }

    var sesion: SesionTuyaMovil? { guardado.sesion }
    var isConfigured: Bool {
        guard let sesion else { return false }
        return sesion.caducada != true
    }
    var isExpired: Bool { guardado.sesion?.caducada == true }
    func tienePerfil(_ app: TuyaApp) -> Bool {
        perfiles[app]?.estaCompleto == true
    }

    var publicInfo: [String: Any] {
        ["connected": isConfigured, "expired": isExpired,
         "account": sesion?.usuario ?? "",
         "app": sesion?.app.rawValue ?? "",
         "countryCode": sesion?.countryCode ?? ""]
    }

    private func guardar() {
        vault.write(try? JSONEncoder().encode(guardado))
    }

    func signOut() {
        guardado.sesion = nil
        guardar()
        knownCodes = [:]
        knownRanges = [:]
        knownEnums = [:]
        descriptoresConocidos = [:]
        mapaDP = [:]
        onExpiredChange?(false)
    }

    private func marcarCaducada() {
        guard guardado.sesion != nil, !isExpired else { return }
        guardado.sesion?.caducada = true
        guardar()
        onExpiredChange?(true)
    }

    // MARK: - Regiones de arranque

    /// Host bootstrap según el prefijo de país sin «+» (España 34 -> EU).
    /// Tras el login manda `domain.mobileApiUrl` de la respuesta.
    static func hostArranque(countryCode: String) -> String {
        switch countryCode {
        case "86":
            return "https://a1.tuyacn.com"
        case "91":
            return "https://a1.tuyain.com"
        case "1", "52", "54", "55", "56", "57", "51", "58", "593",
             "502", "503", "504", "505", "506", "507", "591", "595",
             "598", "53", "809", "829", "849", "787", "939":
            return "https://a1.tuyaus.com"
        default:
            return "https://a1.tuyaeu.com"
        }
    }

    // MARK: - Login con usuario y contraseña

    /// Entra con la aplicación elegida y solo con ella. Ticket fresco en
    /// cada intento (es de un solo uso); si Tuya exige MFA lanza
    /// `necesitaCodigoMFA` y la pantalla reintenta una vez con el código,
    /// que pide ticket nuevo. Aviso para la interfaz: entrar aquí puede
    /// cerrar la sesión en la aplicación oficial por límite de sesiones.
    func login(usuario: String, contrasena: String, pais: String,
               app: TuyaApp, codigo: String? = nil) async throws {
        let usuarioLimpio = usuario.trimmingCharacters(in: .whitespaces)
        let paisLimpio = pais.filter { $0.isNumber }
        guard !usuarioLimpio.isEmpty, !contrasena.isEmpty,
              !paisLimpio.isEmpty else {
            throw ErrorTuyaMovil.fallo(
                "Introduce tu usuario, tu contraseña y el prefijo de "
                    + "tu país.", codigo: "")
        }
        guard let perfil = perfiles[app], perfil.estaCompleto else {
            throw ErrorTuyaMovil.faltaIdentidad(app)
        }
        let host = Self.hostArranque(countryCode: paisLimpio)
        // 1) Ticket RSA de un solo uso.
        let ticket = try await peticion(
            perfil: perfil, host: host,
            accion: "\(perfil.prefijoAcciones).m.user.username.token.get",
            version: "2.0",
            postData: ["countryCode": paisLimpio,
                       "username": usuarioLimpio, "isUid": false],
            sesion: nil) as? [String: Any] ?? [:]
        guard let token = ticket["token"] as? String,
              let clavePublica = ticket["publicKey"] as? String else {
            throw ErrorTuyaMovil.fallo(
                "Tuya no devolvió el ticket de inicio de sesión.",
                codigo: "")
        }
        let exponente = (ticket["exponent"] as? String)
            ?? (ticket["exponent"] as? NSNumber)?.stringValue ?? "65537"
        let passwd = try TuyaMovilCripto.contrasenaCifrada(
            contrasena, moduloBase64: clavePublica, exponente: exponente)
        // 2) Login por correo o por teléfono, según el usuario tecleado.
        var opciones: [String: Any] = ["group": 1]
        if let codigo, !codigo.isEmpty { opciones["mfaCode"] = codigo }
        let opcionesTexto = String(
            data: (try? JSONSerialization.data(withJSONObject: opciones))
                ?? Data(), encoding: .utf8) ?? "{\"group\":1}"
        let esCorreo = usuarioLimpio.contains("@")
        let accion = esCorreo
            ? "\(perfil.prefijoAcciones).m.user.email.password.login"
            : "\(perfil.prefijoAcciones).m.user.mobile.passwd.login"
        var postData: [String: Any] = [
            "countryCode": paisLimpio, "passwd": passwd, "token": token,
            "ifencrypt": 1, "options": opcionesTexto,
        ]
        if esCorreo {
            postData["email"] = usuarioLimpio
        } else {
            postData["mobile"] = Self.movilSinPrefijo(
                usuarioLimpio, pais: paisLimpio)
        }
        let resultado = try await peticion(
            perfil: perfil, host: host, accion: accion,
            version: esCorreo ? "3.0" : "4.0",
            postData: postData, sesion: nil) as? [String: Any] ?? [:]
        guard let sid = resultado["sid"] as? String, !sid.isEmpty else {
            throw ErrorTuyaMovil.fallo(
                "Tuya aceptó el inicio pero no devolvió sesión.",
                codigo: "")
        }
        let dominio = resultado["domain"] as? [String: Any] ?? [:]
        guardado.sesion = SesionTuyaMovil(
            sid: sid,
            ecode: resultado["ecode"] as? String ?? "",
            uid: resultado["uid"] as? String
                ?? (resultado["uid"] as? NSNumber)?.stringValue ?? "",
            mobileApiUrl: dominio["mobileApiUrl"] as? String ?? host,
            deviceId: guardado.deviceId,
            app: app, countryCode: paisLimpio, usuario: usuarioLimpio,
            caducada: nil)
        guardar()
        knownCodes = [:]
        knownRanges = [:]
        knownEnums = [:]
        descriptoresConocidos = [:]
        mapaDP = [:]
        onExpiredChange?(false)
    }

    /// Teléfono sin prefijo de país: se quita «+34»/«0034» si viene puesto.
    static func movilSinPrefijo(_ usuario: String, pais: String) -> String {
        var digitos = usuario.filter { $0.isNumber }
        if usuario.hasPrefix("+") || usuario.hasPrefix("00") {
            if digitos.hasPrefix("00") { digitos.removeFirst(2) }
            if digitos.hasPrefix(pais) {
                digitos.removeFirst(pais.count)
            }
        }
        return digitos
    }

    // MARK: - Petición atop

    /// Una petición POST form a `/api.json` con el sobre firmado y, si el
    /// perfil usa et=3, el postData cifrado y la respuesta descifrada con
    /// la misma clave de petición. Devuelve el `result` ya parseado.
    @discardableResult
    func peticion(perfil: TuyaPerfilApp, host: String, accion: String,
                  version: String, postData: [String: Any],
                  sesion: SesionTuyaMovil?) async throws -> Any {
        let requestId = UUID().uuidString.lowercased()
        let json = try JSONSerialization.data(withJSONObject: postData)
        let clave = TuyaMovilCripto.clavePeticion(
            perfil: perfil, requestId: requestId, ecode: sesion?.ecode)
        let postDataTexto = perfil.et == 3
            ? try TuyaMovilCripto.cifrarPostData(json, clavePeticion: clave)
            : String(data: json, encoding: .utf8) ?? "{}"
        var campos: [String: String] = [
            "a": accion, "v": version, "clientId": perfil.clientId,
            "deviceId": sesion?.deviceId ?? guardado.deviceId,
            "time": String(Int(Date().timeIntervalSince1970)),
            "requestId": requestId, "lang": perfil.lang,
            "os": perfil.os, "appVersion": perfil.appVersion,
            "sdkVersion": perfil.sdkVersion, "ttid": perfil.ttid,
            "chKey": TuyaMovilCripto.chKey(perfil),
            "et": String(perfil.et), "postData": postDataTexto,
        ]
        if let sesion { campos["sid"] = sesion.sid }
        campos["sign"] = TuyaMovilCripto.firma(perfil: perfil, campos: campos)
        let base = host.hasSuffix("/") ? String(host.dropLast()) : host
        guard let url = URL(string: "\(base)/api.json") else {
            throw ErrorTuyaMovil.fallo(
                "Dirección de Tuya no válida.", codigo: "")
        }
        var peticionHTTP = URLRequest(url: url, timeoutInterval: 20)
        peticionHTTP.httpMethod = "POST"
        peticionHTTP.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type")
        peticionHTTP.httpBody = Data(campos.keys.sorted().map { clave in
            "\(Self.formEncode(clave))=\(Self.formEncode(campos[clave] ?? ""))"
        }.joined(separator: "&").utf8)
        let datos = try await transporte(peticionHTTP)
        return try Self.resultado(
            de: datos, perfil: perfil, clavePeticion: clave)
    }

    static func formEncode(_ texto: String) -> String {
        var permitidos = CharacterSet.alphanumerics
        permitidos.insert(charactersIn: "-._~")
        return texto.addingPercentEncoding(
            withAllowedCharacters: permitidos) ?? texto
    }

    /// Sobre de respuesta: `success`/`result` o error con código. Con et=3
    /// el `result` puede venir como cadena cifrada con la clave de petición.
    static func resultado(de datos: Data, perfil: TuyaPerfilApp,
                          clavePeticion: Data) throws -> Any {
        guard let objeto = try? JSONSerialization.jsonObject(with: datos),
              let sobre = objeto as? [String: Any] else {
            throw ErrorTuyaMovil.fallo(
                "Respuesta inesperada de Tuya.", codigo: "")
        }
        if sobre["success"] as? Bool == false {
            throw errorDeSobre(sobre)
        }
        var resultado = sobre["result"] ?? [String: Any]()
        if perfil.et == 3, let cifrado = resultado as? String,
           !cifrado.isEmpty {
            let claro = try TuyaMovilCripto.descifrarRespuesta(
                cifrado, clavePeticion: clavePeticion)
            resultado = (try? JSONSerialization.jsonObject(with: claro))
                ?? [String: Any]()
            if let diccionario = resultado as? [String: Any],
               diccionario["success"] as? Bool == false {
                throw errorDeSobre(diccionario)
            }
            if let diccionario = resultado as? [String: Any],
               let interior = diccionario["result"] {
                return interior
            }
        }
        return resultado
    }

    /// Correspondencia de códigos de error atop a mensajes honestos.
    static func errorDeSobre(_ sobre: [String: Any]) -> ErrorTuyaMovil {
        let codigo = (sobre["errorCode"] as? String)
            ?? (sobre["code"] as? String)
            ?? (sobre["errorCode"] as? NSNumber)?.stringValue ?? ""
        let mensaje = (sobre["errorMsg"] as? String)
            ?? (sobre["msg"] as? String) ?? ""
        switch codigo {
        case "MFA_NEED_SEND_CODE":
            return .necesitaCodigoMFA
        case "USER_PASSWD_WRONG":
            return .credencialesInvalidas
        case "USER_NOT_EXIST":
            return .usuarioNoExiste
        case "USER_SESSION_INVALID":
            return .sesionCaducada
        case "ILLEGAL_CLIENT_ID":
            return .clienteNoValido
        default:
            let mayusculas = (codigo + " " + mensaje).uppercased()
            if mayusculas.contains("CAPTCHA") {
                return .captchaOSocial(
                    "Tuya pide resolver un captcha para entrar, y eso "
                        + "solo se puede hacer en su aplicación oficial. "
                        + "Entra una vez allí y vuelve a intentarlo aquí; "
                        + "no se reintenta en bucle.")
            }
            if mayusculas.contains("SOCIAL") || mayusculas.contains("THIRD")
                || mayusculas.contains("GOOGLE")
                || mayusculas.contains("APPLE") {
                return .captchaOSocial(
                    "Esta cuenta parece creada con un inicio social "
                        + "(Google, Apple…) y no tiene contraseña de "
                        + "Tuya. Ponle una contraseña en la aplicación "
                        + "oficial y entra aquí con ella.")
            }
            return .fallo(
                mensaje.isEmpty
                    ? "Tuya rechazó la petición (\(codigo))." : mensaje,
                codigo: codigo)
        }
    }

    /// Petición ya con sesión, contra el `mobileApiUrl` del login. Si la
    /// sesión murió se marca caducada: no hay refresco que la salve.
    private func peticionConSesion(
        accion: String, version: String = "1.0",
        postData: [String: Any] = [:]
    ) async throws -> Any {
        guard let sesion, isConfigured else {
            throw ErrorTuyaMovil.sesionCaducada
        }
        guard let perfil = perfiles[sesion.app], perfil.estaCompleto else {
            throw ErrorTuyaMovil.faltaIdentidad(sesion.app)
        }
        do {
            return try await peticion(
                perfil: perfil, host: sesion.mobileApiUrl,
                accion: "\(perfil.prefijoAcciones).\(accion)",
                version: version, postData: postData, sesion: sesion)
        } catch ErrorTuyaMovil.sesionCaducada {
            marcarCaducada()
            throw ErrorTuyaMovil.sesionCaducada
        }
    }
}

// MARK: - Listado y control con la sesión móvil

extension TuyaMovilService {
    func listDevices() async throws -> [[String: Any]] {
        let casas = try await peticionConSesion(
            accion: "m.location.list") as? [[String: Any]] ?? []
        var dispositivos: [[String: Any]] = []
        var vistos = Set<String>()
        for casa in casas {
            guard let gid = Self.texto(casa["gid"] ?? casa["groupId"]
                ?? casa["id"]) else { continue }
            let nombreCasa = casa["name"] as? String ?? ""
            let habitaciones = Self.habitaciones(de: casa)
            let lista = try await peticionConSesion(
                accion: "m.my.group.device.list",
                postData: ["gid": gid]) as? [[String: Any]] ?? []
            for entrada in lista {
                guard let id = Self.texto(
                    entrada["devId"] ?? entrada["id"]),
                      !vistos.contains(id) else { continue }
                vistos.insert(id)
                // El detalle trae schema y dps; si falla, la entrada de la
                // lista ya da nombre y estado básico.
                let detalle = (try? await detalleDispositivo(id))
                    ?? entrada
                dispositivos.append(dispositivo(
                    desde: detalle, entrada: entrada,
                    casa: nombreCasa, habitaciones: habitaciones))
            }
        }
        return dispositivos
    }

    func status(of ids: [String]) async throws -> [String: [[String: Any]]] {
        var salida: [String: [[String: Any]]] = [:]
        for id in ids {
            let detalle = try await detalleDispositivo(id)
            salida[id] = registrar(detalle, id: id)
        }
        return salida
    }

    func prepare(_ deviceId: String) async {
        guard descriptoresConocidos[deviceId] == nil else { return }
        _ = try? await detalleDispositivo(deviceId)
    }

    /// Publica puntos de datos. La forma exacta de `dp.publish` no está
    /// verificada con cuenta real: se envía `{devId, dps}` con los dps por
    /// id numérico cuando el schema lo declara y por código si no.
    func send(_ commands: [[String: Any]], to deviceId: String) async throws {
        guard !commands.isEmpty else { return }
        await prepare(deviceId)
        var dps: [String: Any] = [:]
        for comando in commands {
            guard let codigo = comando["code"] as? String,
                  let valor = comando["value"] else { continue }
            dps[mapaDP[deviceId]?[codigo] ?? codigo] = valor
        }
        guard !dps.isEmpty else { return }
        _ = try await peticionConSesion(
            accion: "m.device.dp.publish",
            postData: ["devId": deviceId, "dps": dps])
    }

    /// Sin emisión verificada por esta vía: nil, sin fingir vídeo.
    func streamURL(_ deviceId: String, type: String) async throws -> String? {
        nil
    }

    private func detalleDispositivo(_ id: String) async throws -> [String: Any] {
        let detalle = try await peticionConSesion(
            accion: "m.device.get", postData: ["devId": id])
            as? [String: Any] ?? [:]
        _ = registrar(detalle, id: id)
        return detalle
    }

    /// Diccionario con la forma común aguas abajo. `localKey` y `secKey`
    /// del detalle no se copian a ningún sitio.
    private func dispositivo(
        desde detalle: [String: Any], entrada: [String: Any],
        casa: String, habitaciones: [String: String]
    ) -> [String: Any] {
        let id = Self.texto(detalle["devId"] ?? detalle["id"]
            ?? entrada["devId"] ?? entrada["id"]) ?? ""
        let estado = registrar(detalle, id: id)
        var salida: [String: Any] = [
            "id": id,
            "name": detalle["name"] as? String
                ?? entrada["name"] as? String ?? id,
            "category": detalle["category"] as? String
                ?? detalle["categoryCode"] as? String
                ?? entrada["category"] as? String ?? "",
            "product": detalle["productName"] as? String
                ?? detalle["productId"] as? String
                ?? entrada["productName"] as? String ?? "",
            "online": detalle["isOnline"] as? Bool
                ?? detalle["online"] as? Bool
                ?? entrada["isOnline"] as? Bool ?? false,
            "codes": estado.compactMap { $0["code"] as? String },
            "home": casa,
            "status": estado,
        ]
        if let productoId = Self.texto(
            detalle["productId"] ?? entrada["productId"]) {
            salida["productId"] = productoId
        }
        let habitacion = detalle["roomName"] as? String
            ?? entrada["roomName"] as? String
            ?? Self.texto(detalle["roomId"] ?? entrada["roomId"])
                .flatMap { habitaciones[$0] }
        if let habitacion, !habitacion.isEmpty {
            salida["room"] = habitacion
        }
        // Hijos de pasarela: el padre puede venir como parentId o gwId.
        if let padre = Self.texto(detalle["parentId"] ?? detalle["gwId"]
            ?? entrada["parentId"] ?? entrada["gwId"]),
           !padre.isEmpty, padre != id {
            salida["parentId"] = padre
        }
        if let sub = detalle["sub"] ?? entrada["sub"] {
            salida["sub"] = sub
        }
        return salida
    }

    private static func habitaciones(
        de casa: [String: Any]
    ) -> [String: String] {
        var salida: [String: String] = [:]
        for habitacion in casa["rooms"] as? [[String: Any]] ?? [] {
            if let id = texto(habitacion["roomId"] ?? habitacion["id"]),
               let nombre = habitacion["name"] as? String {
                salida[id] = nombre
            }
        }
        return salida
    }

    static func texto(_ valor: Any?) -> String? {
        if let texto = valor as? String { return texto }
        if let numero = valor as? NSNumber { return numero.stringValue }
        return nil
    }

    /// Schema + dps del detalle -> estado [{code,value}], códigos, rangos,
    /// enums, descriptores y mapa código->dp. Lo desconocido queda con
    /// código genérico «dp_<id>» en solo lectura, como ya hace el modelo
    /// común; nunca se inventa escritura sin modo «rw» declarado.
    @discardableResult
    func registrar(_ detalle: [String: Any], id: String) -> [[String: Any]] {
        let schema = Self.schema(de: detalle)
        var codigos: Set<String> = []
        var rangos: TuyaMapper.Ranges = [:]
        var enums: TuyaMapper.Enums = [:]
        var descriptores: [String: ProviderFunctionDescriptor] = [:]
        var mapa: [String: String] = [:]
        var codigoPorDP: [String: String] = [:]
        for punto in schema {
            guard let dp = Self.texto(punto["id"]) else { continue }
            let codigo = (punto["code"] as? String).flatMap {
                $0.isEmpty ? nil : $0
            } ?? "dp_\(dp)"
            codigos.insert(codigo)
            mapa[codigo] = dp
            codigoPorDP[dp] = codigo
            let propiedad = Self.propiedad(de: punto)
            let tipoTexto = ((propiedad["type"] as? String)
                ?? (punto["type"] as? String) ?? "").lowercased()
            let valores = Self.valoresEnum(propiedad["range"])
            if !valores.isEmpty { enums[codigo] = valores }
            if let minimo = Self.numero(propiedad["min"]),
               let maximo = Self.numero(propiedad["max"]), maximo >= minimo {
                rangos[codigo] = (minimo, maximo)
            }
            let tipo: FunctionValueType
            switch tipoTexto {
            case "bool", "boolean": tipo = .boolean
            case "value", "integer", "int": tipo = .integer
            case "enum": tipo = .enumeration
            case "string", "text": tipo = .string
            case "bitmap", "fault": tipo = .fault
            case "raw": tipo = .raw
            default:
                if !valores.isEmpty { tipo = .enumeration }
                else if rangos[codigo] != nil { tipo = .integer }
                else { tipo = .string }
            }
            let modo = (propiedad["mode"] as? String
                ?? punto["mode"] as? String ?? "").lowercased()
            var descriptor = ProviderFunctionDescriptor(
                code: codigo, type: tipo, writable: modo.contains("w"))
            if let rango = rangos[codigo] {
                descriptor.range = rango.0...rango.1
            }
            descriptor.step = Self.numero(propiedad["step"])
            descriptor.scale = (propiedad["scale"] as? NSNumber)?
                .intValue ?? 0
            descriptor.unit = propiedad["unit"] as? String
            descriptor.values = valores
            descriptores[codigo] = descriptor
        }
        var estado: [[String: Any]] = []
        for (dp, valor) in Self.dps(de: detalle) {
            let codigo = codigoPorDP[dp] ?? "dp_\(dp)"
            codigos.insert(codigo)
            if mapa[codigo] == nil { mapa[codigo] = dp }
            estado.append(["code": codigo, "value": valor])
            if descriptores[codigo] == nil {
                // Sin schema no se sabe el tipo ni si se puede escribir:
                // genérico en solo lectura según el valor observado.
                let tipo: FunctionValueType
                if valor is Bool { tipo = .boolean }
                else if valor is NSNumber { tipo = .integer }
                else { tipo = .string }
                descriptores[codigo] = ProviderFunctionDescriptor(
                    code: codigo, type: tipo, writable: false)
            }
            descriptores[codigo]?.currentValue = Self.jsonValue(valor)
        }
        estado.sort {
            ($0["code"] as? String ?? "") < ($1["code"] as? String ?? "")
        }
        if !codigos.isEmpty { knownCodes[id] = codigos }
        knownRanges[id] = rangos
        knownEnums[id] = enums
        descriptoresConocidos[id] = descriptores.values
            .sorted { $0.code < $1.code }
        mapaDP[id] = mapa
        return estado
    }

    /// El schema puede venir como array o como cadena JSON.
    static func schema(de detalle: [String: Any]) -> [[String: Any]] {
        if let lista = detalle["schema"] as? [[String: Any]] {
            return lista
        }
        if let texto = detalle["schema"] as? String,
           let datos = texto.data(using: .utf8),
           let lista = try? JSONSerialization.jsonObject(with: datos)
            as? [[String: Any]] {
            return lista
        }
        return []
    }

    private static func propiedad(
        de punto: [String: Any]
    ) -> [String: Any] {
        if let propiedad = punto["property"] as? [String: Any] {
            return propiedad
        }
        if let texto = punto["property"] as? String,
           let datos = texto.data(using: .utf8),
           let propiedad = try? JSONSerialization.jsonObject(with: datos)
            as? [String: Any] {
            return propiedad
        }
        return [:]
    }

    /// dps como diccionario {"1": true} o como lista de {id/code, value}.
    static func dps(de detalle: [String: Any]) -> [(String, Any)] {
        if let diccionario = detalle["dps"] as? [String: Any] {
            return diccionario.sorted { $0.key < $1.key }
                .map { ($0.key, $0.value) }
        }
        if let lista = detalle["dps"] as? [[String: Any]] {
            return lista.compactMap { punto in
                guard let dp = texto(punto["id"] ?? punto["code"]),
                      let valor = punto["value"] else { return nil }
                return (dp, valor)
            }
        }
        return []
    }

    private static func valoresEnum(_ valor: Any?) -> [String] {
        if let lista = valor as? [String] { return lista }
        if let lista = valor as? [Any] {
            return lista.compactMap { texto($0) }
        }
        if let texto = valor as? String,
           let datos = texto.data(using: .utf8),
           let lista = try? JSONSerialization.jsonObject(with: datos)
            as? [Any] {
            return lista.compactMap { self.texto($0) }
        }
        return []
    }

    private static func numero(_ valor: Any?) -> Double? {
        if let numero = valor as? NSNumber { return numero.doubleValue }
        if let texto = valor as? String { return Double(texto) }
        return nil
    }

    private static func jsonValue(_ valor: Any) -> HouseProviders.JSONValue? {
        switch valor {
        case let booleano as Bool: return .bool(booleano)
        case let numero as NSNumber: return .number(numero.doubleValue)
        case let texto as String: return .string(texto)
        default: return nil
        }
    }
}

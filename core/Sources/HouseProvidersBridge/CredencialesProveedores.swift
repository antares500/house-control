import Foundation
import HouseProviders

// Credenciales de cada marca, tal como se guardan en el almacén seguro.
// Nunca van al repositorio ni a la organización de casas: solo viven en el
// llavero (iOS) o en el archivo privado de secretos (Mac). Las contraseñas
// solo se guardan donde el proveedor las necesita para volver a entrar solo
// (Tapo, 4HEAT, Ariston NET); Ring y Xiaomi no guardan contraseña, y Aqara
// y SmartThings usan claves de desarrollador propias de la persona usuaria.

/// Claves del proyecto propio en la plataforma de Aqara y cuenta que recibe
/// el código de verificación. Sin contraseña de Aqara Home.
public struct CredencialesAqara: Codable, Equatable, Sendable {
    public var appId: String
    public var keyId: String
    public var appKey: String
    public var cuenta: String
    /// Base de la Open API; Europa si se deja vacía.
    public var urlBase: String

    public init(appId: String, keyId: String, appKey: String,
                cuenta: String, urlBase: String = "") {
        self.appId = appId
        self.keyId = keyId
        self.appKey = appKey
        self.cuenta = cuenta
        self.urlBase = urlBase
    }

    public var estaCompleta: Bool {
        ![appId, keyId, appKey, cuenta]
            .contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Solo la identidad que firma: basta para entrar con la cuenta en la
    /// página oficial de Aqara, sin aportar la cuenta por adelantado.
    public var identidadCompleta: Bool {
        ![appId, keyId, appKey]
            .contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

/// Identidad de aplicación de la nube privada de Aqara, en forma
/// guardable en el almacén seguro. La aporta la persona desde la
/// pantalla de conexión (o la compilación la inyecta como respaldo):
/// nunca va en el repositorio, ni en el tablero, ni en registros.
/// Es distinta de la identidad de proyecto de la Open API
/// (`CredencialesAqara`: appId, keyId y appKey de la plataforma de
/// desarrollador); mezclarlas no funciona, porque firman puertas
/// distintas. Sin clave pública RSA no está completa: sin ella no se
/// envía la contraseña, ni siquiera su MD5 en claro.
public struct IdentidadAqaraCuentaGuardada: Codable, Equatable, Sendable,
    CustomStringConvertible {
    public var appId: String
    public var appKey: String
    /// Área que firma la petición («EU» en Europa).
    public var area: String
    /// Host RPC de la región, https.
    public var host: String
    /// Clave pública RSA (DER en base64) con la que se cifra el MD5
    /// de la contraseña. Es pública, pero se trata como secreta en la
    /// interfaz: no se enseña tras guardarla.
    public var clavePublicaRSA: String

    public init(appId: String, appKey: String, area: String = "EU",
                host: String = "https://rpc-ger.aqara.com",
                clavePublicaRSA: String) {
        self.appId = appId
        self.appKey = appKey
        self.area = area
        self.host = host
        self.clavePublicaRSA = clavePublicaRSA
    }

    public var estaCompleta: Bool { identidad() != nil }

    public func identidad() -> AqaraIdentidadCuenta? {
        let limpia = IdentidadAqaraCuentaGuardada(
            appId: appId.trimmingCharacters(in: .whitespaces),
            appKey: appKey.trimmingCharacters(in: .whitespaces),
            area: area.trimmingCharacters(in: .whitespaces),
            host: host.trimmingCharacters(in: .whitespaces),
            clavePublicaRSA: clavePublicaRSA.filter { !$0.isWhitespace })
        guard let url = URL(string: limpia.host) else { return nil }
        let identidad = AqaraIdentidadCuenta(
            appId: limpia.appId, appKey: limpia.appKey,
            area: limpia.area, host: url,
            clavePublicaRSA: limpia.clavePublicaRSA)
        return identidad.completa ? identidad : nil
    }

    /// Sin secretos: ni appId, ni appKey, ni la clave RSA salen en
    /// descripciones, diagnósticos o registros.
    public var description: String {
        "IdentidadAqaraCuentaGuardada(area: \(area), "
            + "host: \(URL(string: host)?.host ?? ""), "
            + "completa: \(estaCompleta))"
    }
}

/// Sesión de la nube privada de Aqara (usuario y contraseña como en
/// Aqara Home), tal como se guarda en el almacén seguro para reconectar
/// al reiniciar sin pedir la contraseña otra vez. La contraseña no se
/// guarda: si el token deja de renovarse, hay que volver a entrar.
/// Va en su propio nombre (`sesionCuenta`), distinto de la sesión de
/// la Open API (`sesion`), para que las dos vías no se pisen.
public struct SesionAqaraCuentaGuardada: Codable, Equatable, Sendable {
    public var cuenta: String
    public var sesion: AqaraSesionCuenta

    public init(cuenta: String, sesion: AqaraSesionCuenta) {
        self.cuenta = cuenta
        self.sesion = sesion
    }
}

/// Identidad de aplicación de TP-Link, en forma guardable. Sin una identidad
/// válida TP-Link rechaza el login: las constantes reales de la aplicación
/// oficial no viven en el repositorio, así que la aporta la persona usuaria
/// desde su configuración privada o la marca queda sin conectar, dicho claro.
public struct IdentidadTapoGuardada: Codable, Equatable, Sendable {
    public var claveAcceso: String
    public var claveSecreta: String
    public var tipoApp: String
    public var versionApp: String
    public var plataforma: String
    public var urlBase: String
    public var parametrosIdentidad: [String: String]
    public var rutaRenovacion: String
    public var urlNBU: String

    public init(claveAcceso: String, claveSecreta: String, tipoApp: String,
                versionApp: String, plataforma: String, urlBase: String,
                parametrosIdentidad: [String: String] = [:],
                rutaRenovacion: String = "api/v2/account/refreshToken",
                urlNBU: String = "") {
        self.claveAcceso = claveAcceso
        self.claveSecreta = claveSecreta
        self.tipoApp = tipoApp
        self.versionApp = versionApp
        self.plataforma = plataforma
        self.urlBase = urlBase
        self.parametrosIdentidad = parametrosIdentidad
        self.rutaRenovacion = rutaRenovacion
        self.urlNBU = urlNBU
    }

    public var estaCompleta: Bool {
        // La base NBU es opcional (casas y habitaciones de la cuenta);
        // si viene, tiene que ser una URL https con host, porque el
        // cliente solo envía el token a dominios TP-Link por https y
        // una URL inválida se perdería en silencio.
        let nbu = urlNBU.trimmingCharacters(in: .whitespaces)
        let nbuValida = nbu.isEmpty
            || (URL(string: nbu)?.scheme?.lowercased() == "https"
                && URL(string: nbu)?.host != nil)
        // La base principal recibe la contraseña y el token: como
        // la NBU, solo vale https con host. Una URL relativa o en
        // claro no es una identidad completa y no se guarda como
        // si lo fuera.
        let base = urlBase.trimmingCharacters(in: .whitespaces)
        let baseValida = URL(string: base)?.scheme?.lowercased()
                == "https"
            && URL(string: base)?.host != nil
        return ![claveAcceso, claveSecreta, tipoApp, urlBase]
            .contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            && baseValida
            && nbuValida
    }

    public func identidad() -> TapoAppIdentity? {
        guard estaCompleta, let base = URL(string: urlBase) else { return nil }
        return TapoAppIdentity(
            accessKey: claveAcceso,
            secretKey: claveSecreta,
            appType: tipoApp,
            appVersion: versionApp.isEmpty ? "1.0" : versionApp,
            platform: plataforma.isEmpty ? "iOS" : plataforma,
            baseURL: base,
            queryIdentity: parametrosIdentidad,
            refreshPath: rutaRenovacion.isEmpty
                ? "api/v2/account/refreshToken" : rutaRenovacion,
            nbuBaseURL: urlNBU.trimmingCharacters(in: .whitespaces).isEmpty
                ? nil
                : URL(string: urlNBU.trimmingCharacters(in: .whitespaces))
        )
    }
}

/// Cuenta TP-Link (Tapo/Kasa). La contraseña se guarda porque la renovación
/// de sesión puede exigir un nuevo login, que a su vez puede pedir MFA.
public struct CredencialesTapo: Codable, Equatable, Sendable {
    public var correo: String
    public var contrasena: String
    /// Identidad por nube («tapo» / «kasa»): pueden ser distintas.
    public var identidades: [String: IdentidadTapoGuardada]

    public init(correo: String, contrasena: String,
                identidades: [String: IdentidadTapoGuardada] = [:]) {
        self.correo = correo
        self.contrasena = contrasena
        self.identidades = identidades
    }

    public var tieneIdentidad: Bool {
        identidades.values.contains { $0.estaCompleta }
    }
}

/// Cuenta Xiaomi: se entra con usuario y contraseña en la propia
/// aplicación; la contraseña no se guarda, solo el usuario para rellenar
/// la pantalla y la sesión renovable aparte. La identidad de cliente va
/// vacía salvo que Xiaomi conceda una propia; la compatibilidad es no
/// oficial y la interfaz lo dice.
public struct CredencialesXiaomi: Codable, Equatable, Sendable {
    public var usuario: String
    public var idCliente: String
    public var regiones: [XiaomiRegion]
    public var buscarTodasLasRegiones: Bool

    public init(usuario: String = "",
                idCliente: String = "",
                regiones: [XiaomiRegion] = [.europa],
                buscarTodasLasRegiones: Bool = false) {
        self.usuario = usuario
        self.idCliente = idCliente
        self.regiones = regiones
        self.buscarTodasLasRegiones = buscarTodasLasRegiones
    }

    public init(from decoder: Decoder) throws {
        let contenedor = try decoder.container(keyedBy: CodingKeys.self)
        usuario = try contenedor.decodeIfPresent(
            String.self, forKey: .usuario) ?? ""
        idCliente = try contenedor.decodeIfPresent(
            String.self, forKey: .idCliente) ?? ""
        regiones = try contenedor.decodeIfPresent(
            [XiaomiRegion].self, forKey: .regiones) ?? [.europa]
        buscarTodasLasRegiones = try contenedor.decodeIfPresent(
            Bool.self, forKey: .buscarTodasLasRegiones) ?? false
    }
}

/// Cuenta Ring: solo el identificador de hardware estable. La contraseña
/// existe únicamente mientras se teclea en la pantalla de conexión; lo que
/// se guarda es el refresh token de la sesión, aparte.
public struct CredencialesRing: Codable, Equatable, Sendable {
    public var correo: String
    public var idHardware: String

    public init(correo: String = "", idHardware: String) {
        self.correo = correo
        self.idHardware = idHardware
    }
}

/// Aplicación de acceso propia en SmartThings: clientId, clientSecret y la
/// URI de redirección registrada en ella. Sin esas claves no hay OAuth, y
/// desde diciembre de 2026 el plan de API puede ser de pago según el país.
public struct CredencialesSmartThings: Codable, Equatable, Sendable {
    public var idCliente: String
    public var secretoCliente: String
    public var urlRedireccion: String

    public init(idCliente: String, secretoCliente: String,
                urlRedireccion: String = "housecontrol://smartthings") {
        self.idCliente = idCliente
        self.secretoCliente = secretoCliente
        self.urlRedireccion = urlRedireccion
    }

    public var estaCompleta: Bool {
        ![idCliente, secretoCliente, urlRedireccion]
            .contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

/// Cuenta 4HEAT/TiEmme, con los identificadores de estufa y el PIN de
/// emparejamiento de cada una (solo para descargar su mapa de parámetros).
public struct CredencialesCuatroHeat: Codable, Equatable, Sendable {
    public var usuario: String
    public var contrasena: String
    public var idsDispositivos: [String]
    public var pines: [String: String]

    public init(usuario: String, contrasena: String,
                idsDispositivos: [String] = [], pines: [String: String] = [:]) {
        self.usuario = usuario
        self.contrasena = contrasena
        self.idsDispositivos = idsDispositivos
        self.pines = pines
    }
}

/// Cuenta Ariston NET. La contraseña se guarda porque el token caduca y la
/// nube responde 405: toca iniciar sesión de nuevo sin molestar a nadie.
public struct CredencialesAriston: Codable, Equatable, Sendable {
    public var usuario: String
    public var contrasena: String

    public init(usuario: String, contrasena: String) {
        self.usuario = usuario
        self.contrasena = contrasena
    }
}

/// Cuenta Tuya / Smart Life: solo usuario, prefijo de país y aplicación
/// elegida, para rellenar la pantalla. La contraseña no se guarda en
/// ningún sitio; la sesión móvil vive en HouseSmartLife (llavero en iOS,
/// archivo privado 0600 en Mac) y la identidad de aplicación la inyecta
/// la compilación, nunca la persona en pantalla.
public struct CredencialesTuya: Codable, Equatable, Sendable {
    public var usuario: String
    /// Prefijo de país sin «+» (España: «34»).
    public var pais: String
    /// «smartLife» o «tuyaSmart», como texto para no acoplar el puente a
    /// HouseSmartLife.
    public var app: String

    public init(usuario: String = "", pais: String = "",
                app: String = "smartLife") {
        self.usuario = usuario
        self.pais = pais
        self.app = app
    }

    public init(from decoder: Decoder) throws {
        let contenedor = try decoder.container(keyedBy: CodingKeys.self)
        usuario = try contenedor.decodeIfPresent(
            String.self, forKey: .usuario) ?? ""
        pais = try contenedor.decodeIfPresent(
            String.self, forKey: .pais) ?? ""
        app = try contenedor.decodeIfPresent(
            String.self, forKey: .app) ?? "smartLife"
    }
}

/// País de la cuenta Tuya sin pedirlo en pantalla, como en la oficial:
/// se detecta del teléfono (+34…, 0034…, móvil español de 9 cifras) o
/// del locale. Solo se enseña editable si la conexión falla.
public enum PaisTuya {
    public static func detectado(usuario: String, pais: String = "") -> String {
        let limpio = usuario.filter { $0.isNumber || $0 == "+" }
        let digitos = limpio.filter { $0.isNumber }
        let internacional = limpio.hasPrefix("+") ? digitos
            : (digitos.hasPrefix("00") ? String(digitos.dropFirst(2)) : nil)
        if let internacional {
            let conocidos = Set(codigos.values).sorted { $0.count > $1.count }
            if let codigo = conocidos.first(where: { internacional.hasPrefix($0) }) {
                return codigo
            }
        }
        if digitos.count == 9, let primera = digitos.first,
           "6789".contains(primera), !usuario.contains("@") {
            return "34"
        }
        let dado = pais.filter { $0.isNumber }
        return dado.isEmpty ? codigoLocale() : dado
    }

    public static func codigoLocale() -> String {
        let region = Locale.current.region?.identifier ?? "ES"
        return codigos[region] ?? "34"
    }

    private static let codigos: [String: String] = [
        "ES": "34", "PT": "351", "FR": "33", "IT": "39", "DE": "49",
        "GB": "44", "IE": "353", "NL": "31", "BE": "32", "CH": "41",
        "AT": "43", "PL": "48", "SE": "46", "NO": "47", "DK": "45",
        "FI": "358", "GR": "30", "CZ": "420", "HU": "36", "RO": "40",
        "US": "1", "CA": "1", "MX": "52", "AR": "54", "BR": "55",
        "CL": "56", "CO": "57", "PE": "51", "VE": "58", "CN": "86",
        "IN": "91", "JP": "81", "KR": "82", "AU": "61", "NZ": "64",
        "TR": "90", "RU": "7", "UA": "380", "MA": "212", "DZ": "213",
    ]
}

/// Nombres de lo guardado por marca en el almacén seguro. Centralizados para
/// que fábrica, gestor y pantallas lean y escriban lo mismo.
public enum GuardadoProveedor {
    public static let credenciales = "credenciales"
    public static let sesion = "sesion"
    /// Sesión de la nube privada de Aqara, separada de la de la Open API.
    public static let sesionCuenta = "sesionCuenta"
    /// Identidad de aplicación de la nube privada de Aqara guardada
    /// por la persona; distinta de `credenciales` (Open API).
    public static let identidadCuenta = "identidadCuenta"
    public static let sesiones = "sesiones"
    public static let idTerminal = "terminalUUID"
}

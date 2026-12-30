import XCTest
import HouseCore
import HouseProviders
@testable import HouseSmartLife

/// Login móvil de Tuya contra una pasarela falsa: firma con vector,
/// cifrado et=3 de ida y vuelta, login por correo, MFA con ticket nuevo,
/// errores mapeados, schema -> códigos y forma de `dp.publish`. Sin
/// cuenta real: esto prueba el sobre y el mapeo, no que Tuya acepte.
@MainActor
final class TuyaMovilTests: XCTestCase {
    private let moduloBase64 =
        "zJIYPQfAMzORm6flnfCgouheupM55Dnojdq5QoD9E7rpSqX+GXWucsEsyM5dAtXhj3l"
        + "N9jCx8bpbzc2BT+zBZLDKA3LBYpF/6Uetm7BBuNWTpGdg/P1F+RHoCnvbNZSgX0"
        + "V/kwRaKwgtVIxZFcyragQBZm4HiddYku2j+VgfBZ8="

    private func perfil(et: Int = 3) -> TuyaPerfilApp {
        TuyaPerfilApp(
            app: .smartLife, clientId: "cliente123",
            appSecret: "secreto-app", certSha256: "aabbcc",
            claveEmbebida: "Y2xhdmUtZW1iZWJpZGE=",
            paquete: "com.example.smart", appVersion: "1.0",
            sdkVersion: "1.0", ttid: "ttid-prueba", chKey: "chkey123",
            et: et, prefijoAcciones: "smartlife")
    }

    /// Pasarela falsa: descifra el postData et=3 como haría atop y
    /// responde según la acción; registra lo pedido para afirmarlo.
    @MainActor
    private final class Pasarela {
        var acciones: [String] = []
        var postDatas: [[String: Any]] = []
        var tickets = 0
        var exigeMFA = false
        var errorLogin: [String: Any]?
        let modulo: String
        let perfil: TuyaPerfilApp

        init(modulo: String, perfil: TuyaPerfilApp) {
            self.modulo = modulo
            self.perfil = perfil
        }

        func responder(_ peticion: URLRequest) async throws -> Data {
            let cuerpo = String(
                data: peticion.httpBody ?? Data(), encoding: .utf8) ?? ""
            var campos: [String: String] = [:]
            for par in cuerpo.split(separator: "&") {
                let partes = par.split(separator: "=", maxSplits: 1)
                guard partes.count == 2 else { continue }
                campos[String(partes[0])] = String(partes[1])
                    .removingPercentEncoding
            }
            let accion = campos["a"] ?? ""
            acciones.append(accion)
            // La firma debe cuadrar con el perfil, como en atop.
            let firma = TuyaMovilCripto.firma(
                perfil: perfil, campos: campos)
            guard firma == campos["sign"] else {
                return try JSONSerialization.data(withJSONObject: [
                    "success": false, "errorCode": "SIGN_INVALID",
                    "errorMsg": "sign invalid"])
            }
            var postData: [String: Any] = [:]
            if let texto = campos["postData"] {
                let clave = TuyaMovilCripto.clavePeticion(
                    perfil: perfil,
                    requestId: campos["requestId"] ?? "",
                    ecode: campos["sid"] == nil ? nil : "ecode-1")
                let claro = try TuyaMovilCripto.descifrarRespuesta(
                    texto, clavePeticion: clave)
                postData = (try? JSONSerialization.jsonObject(
                    with: claro) as? [String: Any]) ?? [:]
            }
            postDatas.append(postData)
            func sobre(_ resultado: Any) throws -> Data {
                try JSONSerialization.data(withJSONObject: [
                    "success": true, "result": resultado])
            }
            switch accion {
            case "smartlife.m.user.username.token.get":
                tickets += 1
                return try sobre([
                    "token": "ticket-\(tickets)",
                    "publicKey": modulo, "exponent": "65537"])
            case "smartlife.m.user.email.password.login",
                 "smartlife.m.user.mobile.passwd.login":
                if let errorLogin {
                    return try JSONSerialization.data(
                        withJSONObject: errorLogin)
                }
                let opciones = postData["options"] as? String ?? ""
                if exigeMFA, !opciones.contains("mfaCode") {
                    return try JSONSerialization.data(withJSONObject: [
                        "success": false,
                        "errorCode": "MFA_NEED_SEND_CODE",
                        "errorMsg": "need mfa"])
                }
                return try sobre([
                    "sid": "sid-1", "ecode": "ecode-1", "uid": "u-1",
                    "domain": ["mobileApiUrl": "https://movil.test"]])
            case "smartlife.m.location.list":
                return try sobre([[
                    "gid": "casa-1", "name": "Casa",
                    "rooms": [["roomId": "salon", "name": "Salón"]]]])
            case "smartlife.m.my.group.device.list":
                return try sobre([[
                    "devId": "lampara-1", "name": "Lámpara",
                    "roomId": "salon"]])
            case "smartlife.m.device.get":
                return try sobre([
                    "devId": "lampara-1", "name": "Lámpara",
                    "productId": "prod-1", "category": "dj",
                    "isOnline": true, "localKey": "no-guardar",
                    "secKey": "tampoco",
                    "schema": "[{\"id\":1,\"code\":\"switch_led\","
                        + "\"type\":\"bool\",\"property\":"
                        + "{\"type\":\"bool\",\"mode\":\"rw\"}},"
                        + "{\"id\":2,\"code\":\"bright_value\","
                        + "\"type\":\"value\",\"property\":"
                        + "{\"type\":\"value\",\"min\":10,\"max\":1000,"
                        + "\"step\":1,\"scale\":0,\"mode\":\"rw\"}}]",
                    "dps": ["1": true, "2": 500, "9": "raro"]])
            case "smartlife.m.device.dp.publish":
                return try sobre(true)
            default:
                return try JSONSerialization.data(withJSONObject: [
                    "success": false, "errorCode": "UNKNOWN",
                    "errorMsg": accion])
            }
        }
    }

    private func servicio(
        _ pasarela: Pasarela, vault: MemorySecretStore = MemorySecretStore()
    ) -> TuyaMovilService {
        let servicio = TuyaMovilService(
            vault: vault, perfiles: [.smartLife: perfil()])
        servicio.transporte = { try await pasarela.responder($0) }
        return servicio
    }

    func testFirmaVector() {
        let campos = [
            "a": "smartlife.m.user.username.token.get", "v": "2.0",
            "clientId": "cliente123", "deviceId": "dispositivo-1",
            "time": "1700000000", "requestId": "peticion-1",
            "lang": "es", "os": "iOS", "appVersion": "1.0",
            "sdkVersion": "1.0", "ttid": "ttid-prueba",
            "chKey": "chkey123", "et": "3",
            "postData": "datos-cifrados",
        ]
        XCTAssertEqual(
            TuyaMovilCripto.firma(perfil: perfil(), campos: campos),
            "691b3be2c49366e693db49d7c974d36b2da27e054dffccbc4f52a72aca3e81f0")
    }

    func testCifradoEt3IdaYVuelta() throws {
        let clave = TuyaMovilCripto.clavePeticion(
            perfil: perfil(), requestId: "peticion-1", ecode: nil)
        XCTAssertEqual(clave.count, 16)
        let json = Data("{\"countryCode\":\"34\"}".utf8)
        let cifrado = try TuyaMovilCripto.cifrarPostData(
            json, clavePeticion: clave,
            nonce: Data(repeating: 7, count: 12))
        XCTAssertEqual(
            try TuyaMovilCripto.descifrarRespuesta(
                cifrado, clavePeticion: clave), json)
    }

    func testLoginCorreoPersisteSesionSinContrasena() async throws {
        let pasarela = Pasarela(modulo: moduloBase64, perfil: perfil())
        let vault = MemorySecretStore()
        let servicio = servicio(pasarela, vault: vault)
        try await servicio.login(
            usuario: "persona@ejemplo.es", contrasena: "secreta",
            pais: "34", app: .smartLife)
        XCTAssertTrue(servicio.isConfigured)
        XCTAssertEqual(pasarela.acciones, [
            "smartlife.m.user.username.token.get",
            "smartlife.m.user.email.password.login"])
        let login = pasarela.postDatas[1]
        XCTAssertEqual(login["email"] as? String, "persona@ejemplo.es")
        XCTAssertEqual(login["token"] as? String, "ticket-1")
        // RSA de 1024 bits: 128 bytes en hex.
        XCTAssertEqual((login["passwd"] as? String)?.count, 256)
        let guardado = String(
            data: vault.read() ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(guardado.contains("sid-1"))
        XCTAssertFalse(guardado.contains("secreta"))
        // Otro arranque con el mismo secreto reconecta solo.
        let otro = TuyaMovilService(
            vault: vault, perfiles: [.smartLife: perfil()])
        XCTAssertTrue(otro.isConfigured)
        XCTAssertEqual(otro.sesion?.usuario, "persona@ejemplo.es")
    }

    func testMFAPideCodigoYReintentaConTicketNuevo() async throws {
        let pasarela = Pasarela(modulo: moduloBase64, perfil: perfil())
        pasarela.exigeMFA = true
        let servicio = servicio(pasarela)
        do {
            try await servicio.login(
                usuario: "persona@ejemplo.es", contrasena: "secreta",
                pais: "34", app: .smartLife)
            XCTFail("debía pedir código MFA")
        } catch ErrorTuyaMovil.necesitaCodigoMFA {
        }
        try await servicio.login(
            usuario: "persona@ejemplo.es", contrasena: "secreta",
            pais: "34", app: .smartLife, codigo: "123456")
        XCTAssertTrue(servicio.isConfigured)
        XCTAssertEqual(pasarela.tickets, 2)
        let opciones = pasarela.postDatas.last?["options"] as? String ?? ""
        XCTAssertTrue(opciones.contains("123456"))
    }

    func testErroresMapeados() async {
        let casos: [(String, ErrorTuyaMovil)] = [
            ("USER_PASSWD_WRONG", .credencialesInvalidas),
            ("USER_NOT_EXIST", .usuarioNoExiste),
            ("ILLEGAL_CLIENT_ID", .clienteNoValido),
        ]
        for (codigo, esperado) in casos {
            let pasarela = Pasarela(modulo: moduloBase64, perfil: perfil())
            pasarela.errorLogin = [
                "success": false, "errorCode": codigo,
                "errorMsg": codigo]
            do {
                try await servicio(pasarela).login(
                    usuario: "persona@ejemplo.es", contrasena: "x",
                    pais: "34", app: .smartLife)
                XCTFail("debía fallar con \(codigo)")
            } catch let error as ErrorTuyaMovil {
                XCTAssertEqual(error, esperado)
            } catch {
                XCTFail("error inesperado: \(error)")
            }
        }
        // Sin perfil no se pide nada a la persona: falta identidad.
        let sinPerfil = TuyaMovilService(
            vault: MemorySecretStore(), perfiles: [:])
        do {
            try await sinPerfil.login(
                usuario: "persona@ejemplo.es", contrasena: "x",
                pais: "34", app: .tuyaSmart)
            XCTFail("debía faltar la identidad")
        } catch ErrorTuyaMovil.faltaIdentidad(.tuyaSmart) {
        } catch {
            XCTFail("error inesperado: \(error)")
        }
    }

    func testListadoSchemaYComando() async throws {
        let pasarela = Pasarela(modulo: moduloBase64, perfil: perfil())
        let servicio = servicio(pasarela)
        try await servicio.login(
            usuario: "persona@ejemplo.es", contrasena: "secreta",
            pais: "34", app: .smartLife)
        let dispositivos = try await servicio.listDevices()
        XCTAssertEqual(dispositivos.count, 1)
        let lampara = dispositivos[0]
        XCTAssertEqual(lampara["home"] as? String, "Casa")
        XCTAssertEqual(lampara["room"] as? String, "Salón")
        XCTAssertEqual(
            Set(lampara["codes"] as? [String] ?? []),
            ["switch_led", "bright_value", "dp_9"])
        let estado = lampara["status"] as? [[String: Any]] ?? []
        XCTAssertEqual(
            estado.first { $0["code"] as? String == "switch_led" }?["value"]
                as? Bool, true)
        // La localKey nunca sale en el diccionario común.
        XCTAssertNil(lampara["localKey"])
        let descriptores = servicio.descriptoresConocidos["lampara-1"] ?? []
        XCTAssertEqual(
            descriptores.first { $0.code == "bright_value" }?.range,
            10...1000)
        XCTAssertEqual(
            descriptores.first { $0.code == "dp_9" }?.writable, false)
        try await servicio.send(
            [["code": "switch_led", "value": false]], to: "lampara-1")
        XCTAssertEqual(pasarela.acciones.last,
                       "smartlife.m.device.dp.publish")
        let publicado = pasarela.postDatas.last ?? [:]
        XCTAssertEqual(publicado["devId"] as? String, "lampara-1")
        XCTAssertEqual(
            (publicado["dps"] as? [String: Any])?["1"] as? Bool, false)
    }

    func testHostArranquePorPais() {
        XCTAssertEqual(TuyaMovilService.hostArranque(countryCode: "34"),
                       "https://a1.tuyaeu.com")
        XCTAssertEqual(TuyaMovilService.hostArranque(countryCode: "1"),
                       "https://a1.tuyaus.com")
        XCTAssertEqual(TuyaMovilService.hostArranque(countryCode: "86"),
                       "https://a1.tuyacn.com")
        XCTAssertEqual(TuyaMovilService.hostArranque(countryCode: "91"),
                       "https://a1.tuyain.com")
        XCTAssertEqual(
            TuyaMovilService.movilSinPrefijo("+34 612 34 56 78", pais: "34"),
            "612345678")
    }
}

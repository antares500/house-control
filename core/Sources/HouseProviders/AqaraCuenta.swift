import Foundation
import CryptoKit
import Security

// Aqara nube privada: usuario y contraseña como en Aqara Home (notas de
// Andres, aqara.md). Identidad de app y clave pública RSA inyectadas fuera
// del repo: guardadas por la persona en el almacén seguro desde la
// pantalla de conexión, o en compilación (Info.plist/xcconfig) como
// respaldo. Ningún secreto ni identidad de ejemplo entra en git. Sin
// identidad completa, error claro y no se envía la contraseña.
// Contraseña: MD5 en hex minúscula cifrado con RSA PKCS#1 v1.5 sobre ese
// MD5 en base64 (encryptType 2). Sin clave pública RSA inyectada, o si el
// cifrado falla, no se hace login: nunca se envía el MD5 en claro, que es
// reutilizable como credencial, ni en silencio ni como degradación.
public struct AqaraIdentidadCuenta: Equatable, Sendable, CustomStringConvertible {
    public var appId: String; public var appKey: String
    public var area: String; public var host: URL
    /// Clave pública RSA (DER en base64) inyectada; vacía si no hay.
    public var clavePublicaRSA: String
    public init(appId: String, appKey: String, area: String = "EU",
                host: URL = URL(string: "https://rpc-ger.aqara.com")!,
                clavePublicaRSA: String = "") {
        self.appId = appId; self.appKey = appKey; self.area = area
        self.host = host; self.clavePublicaRSA = clavePublicaRSA
    }
    /// Completa solo con RSA y host https: sin RSA no hay login
    /// posible sin enviar el MD5 en claro, y eso no se hace nunca.
    public var completa: Bool {
        ![appId, appKey, area, clavePublicaRSA]
            .contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            && host.scheme?.lowercased() == "https" && host.host != nil
    }
    /// Descripción sin secretos, para diagnóstico: nunca appKey ni RSA.
    public var description: String {
        "AqaraIdentidadCuenta(area: \(area), host: \(host.host ?? ""), "
            + "completa: \(completa))"
    }
    public static func desdeInfoPlist(bundle: Bundle = .main) -> AqaraIdentidadCuenta? {
        func v(_ k: String) -> String { (bundle.object(forInfoDictionaryKey: k) as? String) ?? "" }
        let id = AqaraIdentidadCuenta(appId: v("AqaraAppId"), appKey: v("AqaraAppKey"),
            area: v("AqaraArea").isEmpty ? "EU" : v("AqaraArea"),
            host: URL(string: v("AqaraHost")) ?? URL(string: "https://rpc-ger.aqara.com")!,
            clavePublicaRSA: v("AqaraClavePublicaRSA"))
        return id.completa ? id : nil
    }
}
public struct AqaraSesionCuenta: Codable, Equatable, Sendable {
    public var token: String; public var userId: String; public var phoneId: String
    public init(token: String, userId: String, phoneId: String) {
        self.token = token; self.userId = userId; self.phoneId = phoneId
    }
}
public actor AqaraCuentaProvider: DeviceProvider {
    public let providerID: ProviderID = .aqara
    private let cuenta: String; private let contrasena: String
    private let identidad: AqaraIdentidadCuenta?
    private let transport: AqaraHTTPTransport
    private var sesion: AqaraSesionCuenta?
    private let phoneId: String
    private let onSesion: @Sendable (AqaraSesionCuenta?) -> Void
    private var dispositivos: [ProviderDevice] = []
    public init(cuenta: String, contrasena: String, identidad: AqaraIdentidadCuenta?,
                sesion: AqaraSesionCuenta? = nil,
                transport: AqaraHTTPTransport = AqaraURLSessionTransport(),
                onSesion: @escaping @Sendable (AqaraSesionCuenta?) -> Void = { _ in }) {
        self.cuenta = cuenta; self.contrasena = contrasena; self.identidad = identidad
        self.sesion = sesion; self.transport = transport; self.onSesion = onSesion
        self.phoneId = sesion?.phoneId ?? UUID().uuidString.uppercased()
    }
    static func md5(_ s: String) -> String {
        Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    /// encryptType 2: RSA PKCS#1 v1.5 sobre el MD5 hex, en base64.
    /// Falla cerrado: sin clave inyectada, con clave no válida o si el
    /// cifrado no sale, lanza antes de cualquier petición y el MD5 en
    /// claro no sale de la app. No hay modo degradado ni opt-in: en el
    /// código no consta ningún uso legítimo de encryptType 2 sin RSA.
    static func cifrar(_ p: String, clavePublicaRSA: String) throws -> String {
        let limpia = clavePublicaRSA.filter { !$0.isWhitespace }
        guard !limpia.isEmpty else {
            throw AqaraError.respuestaInvalida(
                "falta la clave pública RSA de la identidad de aplicación "
                + "inyectada; no se envió la contraseña a Aqara y no tienes "
                + "que conseguir nada")
        }
        let resumen = md5(p)
        guard let der = Data(base64Encoded: limpia),
              let clave = SecKeyCreateWithData(der as CFData, [
                  kSecAttrKeyType: kSecAttrKeyTypeRSA,
                  kSecAttrKeyClass: kSecAttrKeyClassPublic,
              ] as CFDictionary, nil),
              SecKeyIsAlgorithmSupported(clave, .encrypt, .rsaEncryptionPKCS1),
              let cifrado = SecKeyCreateEncryptedData(
                  clave, .rsaEncryptionPKCS1, Data(resumen.utf8) as CFData, nil)
        else {
            throw AqaraError.respuestaInvalida(
                "la clave pública RSA inyectada no es válida o no se pudo "
                + "cifrar la contraseña; no se envió la contraseña a Aqara "
                + "y no tienes que conseguir nada")
        }
        return (cifrado as Data).base64EncodedString()
    }
    private func peticion(_ ruta: String, payload: String, metodo: String,
                          firmada: Bool) async throws -> [String: Any] {
        guard let id = identidad, id.completa else {
            throw AqaraError.respuestaInvalida("falta la identidad de aplicación inyectada; no tienes que conseguir nada")
        }
        let nonce = Self.md5(UUID().uuidString)
        let time = String(Int(Date().timeIntervalSince1970 * 1000))
        var firma = "Appid=\(id.appId)&Nonce=\(nonce)&Time=\(time)"
        if firmada, let s = sesion { firma += "&Token=\(s.token)" }
        firma += "&\(payload)&\(id.appKey)"
        var componentes = URLComponents(
            url: id.host.appendingPathComponent(ruta), resolvingAgainstBaseURL: false)
        if metodo == "GET" { componentes?.percentEncodedQuery = payload }
        guard let url = componentes?.url else {
            throw AqaraError.respuestaInvalida("ruta Aqara no válida")
        }
        var req = URLRequest(url: url)
        req.httpMethod = metodo
        if metodo != "GET" { req.httpBody = Data(payload.utf8) }
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("okhttp/4.12.0", forHTTPHeaderField: "User-Agent")
        req.setValue("6.4.6", forHTTPHeaderField: "App-Version")
        req.setValue("1", forHTTPHeaderField: "Sys-Type")
        req.setValue("es", forHTTPHeaderField: "Lang")
        req.setValue("iPhone##Mobile", forHTTPHeaderField: "Phone-Model")
        req.setValue(phoneId, forHTTPHeaderField: "PhoneId")
        req.setValue(id.area, forHTTPHeaderField: "Area")
        req.setValue(id.appId, forHTTPHeaderField: "Appid")
        req.setValue(nonce, forHTTPHeaderField: "Nonce")
        req.setValue(time, forHTTPHeaderField: "Time")
        req.setValue(Self.md5(firma), forHTTPHeaderField: "Sign")
        if firmada, let s = sesion {
            req.setValue(s.token, forHTTPHeaderField: "Token")
            req.setValue(s.userId, forHTTPHeaderField: "UserId")
        }
        let (data, _) = try await transport.send(req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AqaraError.respuestaInvalida("sin JSON")
        }
        guard let codigo = (obj["code"] as? NSNumber)?.intValue else {
            throw AqaraError.respuestaInvalida("respuesta sin código")
        }
        if [108, 109, 802, 804].contains(codigo) { throw AqaraError.sinSesion }
        if codigo == 106 {
            throw AqaraError.respuestaInvalida("Aqara rechaza la firma de la aplicación; no tienes que conseguir nada")
        }
        if codigo != 0 { throw AqaraError.api(codigo: codigo, mensaje: obj["message"] as? String ?? "") }
        return obj
    }
    private func resultado(_ obj: [String: Any]) -> [String: Any] {
        (obj["result"] as? [String: Any]) ?? obj
    }
    public func connect() async throws {
        if sesion != nil { return }
        // Bytes exactos firmados, con los espacios de la app oficial.
        func esc(_ s: String) -> String {
            (try? JSONSerialization.data(withJSONObject: [s]))
                .flatMap { String(data: $0, encoding: .utf8) }
                .map { String($0.dropFirst().dropLast()) } ?? "\"\""
        }
        guard let identidad, identidad.completa else {
            throw AqaraError.respuestaInvalida(
                "falta la identidad de aplicación inyectada; no se envió "
                + "la contraseña a Aqara y no tienes que conseguir nada")
        }
        // Cifrar antes de construir la petición: si falta la RSA o el
        // cifrado falla, connect() lanza sin tocar la red.
        let cifrada = try Self.cifrar(
            contrasena, clavePublicaRSA: identidad.clavePublicaRSA)
        let payload = "{\"account\": \(esc(cuenta)), \"encryptType\": 2, "
            + "\"password\": \(esc(cifrada))}"
        let r = resultado(try await peticion(
            "app/v1.0/lumi/user/login", payload: payload, metodo: "POST", firmada: false))
        guard let token = r["token"] as? String, !token.isEmpty,
              let userId = r["userId"].map({ "\($0)" }), !userId.isEmpty
        else {
            throw AqaraError.respuestaInvalida("login sin token o sin usuario")
        }
        let s = AqaraSesionCuenta(token: token, userId: userId, phoneId: phoneId)
        sesion = s; onSesion(s)
    }
    /// Renueva el token; si Aqara no lo acepta, re-login con la cuenta.
    private func renovar() async throws {
        if let actual = sesion,
           let obj = try? await peticion(
               "app/v1.0/lumi/user/refresh-token", payload: "{}", metodo: "POST", firmada: true),
           let token = resultado(obj)["token"] as? String {
            let s = AqaraSesionCuenta(token: token, userId: actual.userId, phoneId: phoneId)
            sesion = s; onSesion(s); return
        }
        sesion = nil; onSesion(nil)
        // Sin contraseña (sesión restaurada al reiniciar) no hay
        // re-login posible: se dice que falta sesión en vez de
        // intentar entrar con la contraseña vacía.
        guard !contrasena.isEmpty else { throw AqaraError.sinSesion }
        try await connect()
    }
    private func conReintento<T>(_ f: () async throws -> T) async throws -> T {
        do { return try await f() } catch AqaraError.sinSesion {
            try await renovar(); return try await f()
        }
    }
    static func capacidades(modelo: String) -> [Capability] {
        let m = modelo.lowercased()
        if m.contains("camera") || m.contains(".cam") {
            return [.camera(privacy: nil, nightVision: nil, motionDetection: nil,
                            recording: nil, panTilt: false)]
        }
        if ["sensor_ht", "weather", "sensor_th", "airmonitor", ".th.", "temp"]
            .contains(where: m.contains) {
            // Sin unidad: la vía privada no la declara en el código y
            // no se inventa «°C»; el valor se enseña a secas.
            return [.temperature(code: "0.1.85", value: nil, unit: nil),
                    .humidity(code: "0.2.85", value: nil),
                    .battery(code: "battery_percentage", percentage: nil)]
        }
        if ["magnet", "motion", "vibration", "sensor_wleak"]
            .contains(where: m.contains) {
            // Contacto, movimiento, vibración y fuga no miden
            // temperatura ni humedad: no se les emite el termómetro.
            // Su estado (puerta abierta/cerrada…) tampoco se emite:
            // en el código no consta el recurso privado que lo da y
            // no se inventa un código; queda solo la batería, que la
            // vista enseña «sin dato» si la cuenta no la devuelve.
            return [.battery(code: "battery_percentage", percentage: nil)]
        }
        if m.contains("plug") {
            return [.power(code: "4.1.85", channel: nil, isOn: nil),
                    .energy(code: "0.12.85", kind: .power, value: nil, unit: nil)]
        }
        if ["switch", "ctrl_", "relay", "light", "bulb", "dimmer"]
            .contains(where: m.contains) {
            // Interruptor o luz: no se les supone medidor de energía
            // ni un «Potencia: sin dato» permanente.
            return [.power(code: "4.1.85", channel: nil, isOn: nil)]
        }
        return [.unknown(code: modelo, type: "sin clasificar", value: nil)]
    }
    public func discoverDevices() async throws -> [ProviderDevice] {
        try await connect()
        return try await conReintento {
            var todos: [ProviderDevice] = []; var inicio = 0
            for _ in 0..<20 {
                let obj = try await peticion(
                    "app/v1.0/lumi/app/position/device/query",
                    payload: "size=300&startIndex=\(inicio)", metodo: "GET", firmada: true)
                let lista = (resultado(obj)["devices"] as? [[String: Any]]) ?? []
                if lista.isEmpty { break }
                for d in lista {
                    let did = d["did"] as? String ?? ""; if did.isEmpty { continue }
                    let modelo = d["model"] as? String ?? ""
                    todos.append(ProviderDevice(provider: .aqara, id: did,
                        name: (d["deviceName"] as? String) ?? (d["originalName"] as? String) ?? modelo,
                        homeName: d["homeName"] as? String, roomName: d["positionName"] as? String,
                        category: modelo, productName: modelo,
                        isOnline: (d["state"] as? NSNumber).map { $0.intValue != 0 },
                        capabilities: Self.capacidades(modelo: modelo)))
                }
                inicio += lista.count
                if lista.count < 300 { break }
            }
            dispositivos = todos; return todos
        }
    }
    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        try await connect()
        var lista = dispositivos.isEmpty ? try await discoverDevices() : dispositivos
        let ids = deviceIDs.isEmpty ? lista.map(\.id) : deviceIDs
        let opciones = ["temperature_value", "0.1.85", "humidity_value", "0.2.85",
                        "plug_status", "ctrl_ch0_status", "ctrl_ch1_status", "4.1.85",
                        "load_power", "0.12.85", "battery_percentage", "battery_level",
                        "device_offline_status"]
        let cuerpo: [String: Any] = ["data": ids.map {
            ["options": opciones, "subjectId": $0] as [String: Any] }]
        let datos = try JSONSerialization.data(withJSONObject: cuerpo)
        let payload = String(data: datos, encoding: .utf8) ?? "{}"
        let obj = try await conReintento {
            try await peticion("app/v1.0/lumi/res/query",
                               payload: payload, metodo: "POST", firmada: true)
        }
        // Formas vistas: result como lista de {subjectId, options:{...}} o
        // como diccionario por did. Se aceptan ambas sin inventar valores.
        var valores: [String: [String: Double]] = [:]
        func recoger(_ did: String, _ dict: [String: Any]) {
            var v: [String: Double] = [:]
            for (k, valor) in dict {
                if let n = valor as? NSNumber { v[k] = n.doubleValue }
                else if let s = valor as? String, let n = Double(s) { v[k] = n }
                else if let sub = valor as? [String: Any],
                        let n = (sub["value"] as? NSNumber)?.doubleValue { v[k] = n }
            }
            if !v.isEmpty { valores[did] = v }
        }
        if let filas = obj["result"] as? [[String: Any]] {
            for fila in filas {
                guard let did = fila["subjectId"] as? String else { continue }
                recoger(did, (fila["options"] as? [String: Any]) ?? fila)
            }
        } else if let dict = obj["result"] as? [String: Any] {
            for (did, valor) in dict {
                if let sub = valor as? [String: Any] { recoger(did, sub) }
            }
        }
        for i in lista.indices {
            // Sin respuesta para este dispositivo, sus valores
            // anteriores dejan de ser «actuales»: quedan «sin dato»
            // en vez de enseñarse como si acabaran de leerse. No
            // consta fecha de lectura en esta vía, así que tampoco
            // se enseña ninguna.
            guard let v = valores[lista[i].id] else {
                if ids.contains(lista[i].id) {
                    lista[i].isOnline = nil
                    lista[i].capabilities = lista[i].capabilities.map { cap in
                        switch cap {
                        case .temperature(let code, _, let unit):
                            return .temperature(code: code, value: nil, unit: unit)
                        case .humidity(let code, _):
                            return .humidity(code: code, value: nil)
                        case .battery(let code, _):
                            return .battery(code: code, percentage: nil)
                        case .power(let code, let channel, _):
                            return .power(code: code, channel: channel, isOn: nil)
                        case .energy(let code, let kind, _, let unit):
                            return .energy(code: code, kind: kind, value: nil, unit: unit)
                        default: return cap
                        }
                    }
                }
                continue
            }
            if let off = v["device_offline_status"] { lista[i].isOnline = off != 1 }
            lista[i].capabilities = lista[i].capabilities.map { cap in
                switch cap {
                case .temperature(let code, _, let unit):
                    let bruto = v["0.1.85"] ?? v["temperature_value"]
                    return .temperature(code: code,
                        value: bruto.map { abs($0) > 100 ? $0 / 100 : $0 }, unit: unit)
                case .humidity(let code, _):
                    let bruto = v["0.2.85"] ?? v["humidity_value"]
                    let valor = bruto.map { $0 > 100 ? $0 / 100 : $0 }
                    return .humidity(code: code,
                        value: valor.flatMap {
                            (0...100).contains($0) ? $0 : nil
                        })
                case .battery(let code, _):
                    let bruto = v["battery_percentage"] ?? v["battery_level"]
                    return .battery(code: code,
                        percentage: bruto.flatMap {
                            (0...100).contains($0) ? $0 : nil
                        })
                case .power(let code, let channel, _):
                    let bruto = v["plug_status"] ?? v["ctrl_ch0_status"]
                        ?? v["ctrl_ch1_status"] ?? v["4.1.85"]
                    // Solo 1/0 constan como encendido/apagado; otro
                    // valor es «sin dato», no un apagado falso.
                    return .power(code: code, channel: channel,
                                  isOn: bruto.flatMap {
                                      $0 == 1 ? true : ($0 == 0 ? false : nil)
                                  })
                case .energy(let code, let kind, _, let unit):
                    return .energy(code: code, kind: kind,
                                   value: v["load_power"] ?? v["0.12.85"], unit: unit)
                default: return cap
                }
            }
        }
        dispositivos = lista
        return lista.filter { ids.contains($0.id) }
    }
    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        guard case .setPower(_, let on) = action else {
            throw AqaraError.accionNoDisponible("solo encendido/apagado")
        }
        try await connect()
        let payload = "{\"subjectId\":\"\(deviceID)\",\"data\":{\"4.1.85\":\"\(on ? 1 : 0)\"}}"
        _ = try await conReintento {
            try await peticion("app/v1.0/lumi/res/write",
                               payload: payload, metodo: "POST", firmada: true)
        }
    }
    public func videoURL(for deviceID: String) async throws -> URL? {
        throw AqaraError.videoNoDisponible
    }
    public func disconnect() async { sesion = nil; onSesion(nil) }
}

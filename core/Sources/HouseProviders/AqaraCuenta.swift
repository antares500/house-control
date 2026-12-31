import Foundation
import CryptoKit

// Aqara nube privada: usuario y contraseña como en Aqara Home.
// Identidad app inyectada fuera del repo (Info.plist/xcconfig), nunca secretos
// de ejemplo. Sin identidad, error claro sin pedir claves al usuario.
public struct AqaraIdentidadCuenta: Equatable, Sendable {
    public var appId: String; public var appKey: String
    public var area: String; public var host: URL
    public init(appId: String, appKey: String, area: String = "GER",
                host: URL = URL(string: "https://rpc-ger.aqara.com")!) {
        self.appId = appId; self.appKey = appKey; self.area = area; self.host = host
    }
    public var completa: Bool { !appId.isEmpty && !appKey.isEmpty }
    public static func desdeInfoPlist(bundle: Bundle = .main) -> AqaraIdentidadCuenta? {
        func v(_ k: String) -> String { (bundle.object(forInfoDictionaryKey: k) as? String) ?? "" }
        let id = AqaraIdentidadCuenta(appId: v("AqaraAppId"), appKey: v("AqaraAppKey"),
            area: v("AqaraArea").isEmpty ? "GER" : v("AqaraArea"),
            host: URL(string: v("AqaraHost")) ?? URL(string: "https://rpc-ger.aqara.com")!)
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
    private let onSesion: @Sendable (AqaraSesionCuenta?) -> Void
    private var dispositivos: [ProviderDevice] = []
    public init(cuenta: String, contrasena: String, identidad: AqaraIdentidadCuenta?,
                sesion: AqaraSesionCuenta? = nil,
                transport: AqaraHTTPTransport = AqaraURLSessionTransport(),
                onSesion: @escaping @Sendable (AqaraSesionCuenta?) -> Void = { _ in }) {
        self.cuenta = cuenta; self.contrasena = contrasena; self.identidad = identidad
        self.sesion = sesion; self.transport = transport; self.onSesion = onSesion
    }
    static func md5(_ s: String) -> String {
        Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    // encryptType 2: MD5 de la contraseña (notas de Andres).
    static func cifrar(_ p: String) -> String { md5(p) }
    private func peticion(_ ruta: String, _ cuerpo: [String: Any], firmada: Bool) async throws -> [String: Any] {
        guard let id = identidad, id.completa else {
            throw AqaraError.respuestaInvalida("falta la identidad de aplicación inyectada; no tienes que conseguir nada")
        }
        let datos = try JSONSerialization.data(withJSONObject: cuerpo)
        let payload = String(data: datos, encoding: .utf8) ?? "{}"
        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let time = String(Int(Date().timeIntervalSince1970 * 1000))
        var firma = "Appid=\(id.appId)&Nonce=\(nonce)&Time=\(time)"
        if firmada, let s = sesion { firma += "&Token=\(s.token)" }
        firma += "&\(payload)&\(id.appKey)"
        var req = URLRequest(url: id.host.appendingPathComponent(ruta))
        req.httpMethod = "POST"; req.httpBody = datos
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(sesion?.phoneId ?? UUID().uuidString, forHTTPHeaderField: "PhoneId")
        req.setValue(id.area, forHTTPHeaderField: "Area")
        req.setValue(id.appId, forHTTPHeaderField: "Appid")
        req.setValue(nonce, forHTTPHeaderField: "Nonce")
        req.setValue(time, forHTTPHeaderField: "Time")
        req.setValue(Self.md5(firma), forHTTPHeaderField: "Sign")
        req.setValue("6.4.6", forHTTPHeaderField: "App-Version")
        if let s = sesion { req.setValue(s.token, forHTTPHeaderField: "Token"); req.setValue(s.userId, forHTTPHeaderField: "UserId") }
        let (data, _) = try await transport.send(req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AqaraError.respuestaInvalida("sin JSON")
        }
        let codigo = (obj["code"] as? NSNumber)?.intValue ?? 0
        if [108, 109, 802, 804].contains(codigo) { sesion = nil; throw AqaraError.sinSesion }
        if codigo != 0 { throw AqaraError.api(codigo: codigo, mensaje: obj["message"] as? String ?? "") }
        return (obj["result"] as? [String: Any]) ?? obj
    }
    public func connect() async throws {
        if sesion != nil { return }
        let r = try await peticion("app/v1.0/lumi/app/user/login",
            ["account": cuenta, "encryptType": 2, "password": Self.cifrar(contrasena)], firmada: false)
        guard let token = r["token"] as? String else { throw AqaraError.respuestaInvalida("login sin token") }
        let s = AqaraSesionCuenta(token: token, userId: "\(r["userId"] ?? "")", phoneId: UUID().uuidString)
        sesion = s; onSesion(s)
    }
    private func conReintento<T>(_ f: () async throws -> T) async throws -> T {
        do { return try await f() } catch AqaraError.sinSesion {
            try await connect(); return try await f()
        }
    }
    public func discoverDevices() async throws -> [ProviderDevice] {
        try await connect()
        return try await conReintento {
            var todos: [ProviderDevice] = []; var pagina = 1
            while pagina <= 20 {
                let r = try await peticion("app/v1.0/lumi/app/device/query",
                    ["pageNum": pagina, "pageSize": 50], firmada: true)
                let lista = (r["data"] as? [[String: Any]]) ?? (r["devices"] as? [[String: Any]]) ?? []
                if lista.isEmpty { break }
                for d in lista {
                    let did = d["did"] as? String ?? ""; if did.isEmpty { continue }
                    let modelo = d["model"] as? String ?? ""
                    var caps: [Capability] = []
                    if modelo.contains("camera") || modelo.contains(".cam") {
                        caps.append(.camera(privacy: nil, nightVision: nil, motionDetection: nil, recording: nil, panTilt: false))
                    } else if modelo.contains("plug") || modelo.contains("switch") || modelo.contains("light") || modelo.contains("bulb") {
                        caps.append(.power(code: "4.1.85", channel: nil, isOn: nil))
                    }
                    todos.append(ProviderDevice(provider: .aqara, id: did,
                        name: (d["deviceName"] as? String) ?? (d["originalName"] as? String) ?? modelo,
                        homeName: d["homeName"] as? String, roomName: d["positionName"] as? String,
                        category: modelo, productName: modelo,
                        isOnline: ((d["state"] as? NSNumber)?.intValue ?? 0) != 0, capabilities: caps))
                }
                pagina += 1
            }
            dispositivos = todos; return todos
        }
    }
    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        let lista = dispositivos.isEmpty ? try await discoverDevices() : dispositivos
        let ids = deviceIDs.isEmpty ? lista.map(\.id) : deviceIDs
        let opciones = ["temperature_value","0.1.85","humidity_value","0.2.85","plug_status","ctrl_ch0_status","ctrl_ch1_status","4.1.85","load_power","0.12.85","battery_percentage","battery_level","device_offline_status"]
        let r = try await conReintento {
            try await peticion("app/v1.0/lumi/app/device/query/attributes",
                ["data": ids.map { ["options": opciones, "subjectId": $0] }], firmada: true)
        }
        _ = r; return lista.filter { ids.contains($0.id) }
    }
    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        guard case .setPower(_, let on) = action else { throw AqaraError.accionNoDisponible("solo encendido/apagado") }
        _ = try await conReintento {
            try await peticion("app/v1.0/lumi/app/device/write",
                ["data": [["options": [["4.1.85": on ? 1 : 0]], "subjectId": deviceID]]], firmada: true)
        }
    }
    public func videoURL(for deviceID: String) async throws -> URL? { throw AqaraError.videoNoDisponible }
    public func disconnect() async { sesion = nil }
}

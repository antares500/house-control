import XCTest
import HouseCore
@testable import HouseSmartLife

/// La sesión Smart Life contra una pasarela falsa que comprueba firmas como la de Tuya:
/// cada petición se firma con una clave derivada del token de refresco, así que un cliente
/// con un token que la pasarela ya rotó recibe "sign invalid" (-9999999).
@MainActor
final class SmartLifeSessionTests: XCTestCase {
    private typealias T = SmartLifeService.Transport

    /// El lado de la pasarela: el único token de refresco que acepta, y lo que se le pidió.
    @MainActor
    private final class Gateway {
        var refreshToken: String
        var accessToken = "access-0"
        var generation = 0
        var refreshes = 0
        var commands = 0

        init(refreshToken: String) { self.refreshToken = refreshToken }

        func answer(_ request: URLRequest) async throws -> [String: Any] {
            // Dejar que otras peticiones en curso se entrelacen, como hacen las llamadas de red reales.
            await Task.yield()
            let header = { (name: String) in request.value(forHTTPHeaderField: name) ?? "" }
            let rid = header("X-requestId")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "encdata" }?.value ?? ""
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["encdata"] as? String ?? ""
            let hashKey = T.md5Hex(rid + refreshToken)
            let headers = ["X-appKey", "X-requestId", "X-sid", "X-time", "X-token"].map { ($0, header($0)) }
            guard T.sign(hashKey: hashKey, headers: headers, query: query, body: body) == header("X-sign") else {
                return ["success": false, "code": -9999999, "msg": "sign invalid"]
            }
            let secret = T.secret(requestId: rid, hashKey: hashKey)
            let path = request.url!.path
            let result: Any
            if path.hasPrefix("/v1.0/m/token/") {
                refreshes += 1
                generation += 1
                refreshToken = "refresh-\(generation)"
                accessToken = "access-\(generation)"
                result = ["accessToken": accessToken, "refreshToken": refreshToken, "expireTime": 7200, "uid": "u"]
            } else {
                guard header("X-token") == accessToken else { return ["success": false, "code": 1010, "msg": "token invalid"] }
                commands += 1
                result = true
            }
            let plain = String(data: try JSONSerialization.data(withJSONObject: result, options: [.fragmentsAllowed]), encoding: .utf8)!
            return ["success": true, "result": try T.encrypt(plain, secret: secret)]
        }
    }

    private func session(refresh: String, access: String = "access-0", expiresIn seconds: Double = 3600) -> SmartLifeService.Session {
        .init(userCode: "abc1234", accessToken: access, refreshToken: refresh,
              expiresAt: (Date().timeIntervalSince1970 + seconds) * 1000, uid: "u",
              endpoint: "https://gateway.test", username: "me@example.com")
    }

    private func vault(_ s: SmartLifeService.Session) -> MemorySecretStore {
        MemorySecretStore(try! JSONEncoder().encode(s))
    }

    private func service(_ vault: SecretStore, _ gateway: Gateway) -> SmartLifeService {
        let service = SmartLifeService(vault: vault)
        service.fetch = { try await gateway.answer($0) }
        return service
    }

    private let on: [[String: Any]] = [["code": "switch_1", "value": true]]

    /// Un widget refrescó el token después de que este proceso lo leyera: el comando se reintenta
    /// con lo que guarda ahora el llavero y pasa.
    func testPicksUpATokenAnotherProcessRotated() async throws {
        let gateway = Gateway(refreshToken: "refresh-0")
        let store = vault(session(refresh: "refresh-0"))
        let app = service(store, gateway)
        XCTAssertTrue(app.isConfigured)

        gateway.refreshToken = "refresh-widget"
        gateway.accessToken = "access-widget"
        store.write(try JSONEncoder().encode(session(refresh: "refresh-widget", access: "access-widget")))

        try await app.send(on, to: "lamp")
        XCTAssertEqual(gateway.commands, 1)
        XCTAssertFalse(app.isExpired)
    }

    /// El token de acceso se rechazó pero el de refresco aún funciona: un refresco, después el comando.
    func testRefreshesWhenTheAccessTokenIsRefused() async throws {
        let gateway = Gateway(refreshToken: "refresh-0")
        gateway.accessToken = "access-new"
        let app = service(vault(session(refresh: "refresh-0")), gateway)
        try await app.send(on, to: "lamp")
        XCTAssertEqual(gateway.refreshes, 1)
        XCTAssertEqual(gateway.commands, 1)
    }

    /// La pasarela ya no conoce el token de refresco en absoluto: el error dice iniciar sesión otra vez
    /// (no "sign invalid"), la sesión se marca caducada, y una petición que funciona lo limpia.
    func testADeadSessionAsksForANewLogin() async throws {
        let gateway = Gateway(refreshToken: "refresh-elsewhere")
        let store = vault(session(refresh: "refresh-0"))
        let app = service(store, gateway)
        var changes: [Bool] = []
        app.onExpiredChange = { changes.append($0) }

        do {
            try await app.send(on, to: "lamp")
            XCTFail("una sesión muerta no debe tener éxito")
        } catch {
            XCTAssertEqual(error.localizedDescription, SmartLifeService.expiredMessage)
            XCTAssertEqual(tuyaCode(of: error), "-9999999")
        }
        XCTAssertTrue(app.isExpired)
        XCTAssertEqual(app.publicInfo["expired"] as? Bool, true)
        XCTAssertEqual(changes, [true])
        XCTAssertEqual(gateway.commands, 0)
        // Persistido: un widget o el siguiente arranque también lo ve.
        XCTAssertTrue(service(store, gateway).isExpired)

        // Si el token volviera a la vida (el inicio de otro proceso), la bandera desaparece.
        gateway.refreshToken = "refresh-0"
        try await app.send(on, to: "lamp")
        XCTAssertFalse(app.isExpired)
        XCTAssertEqual(changes, [true, false])
    }

    /// Varios comandos a la vez con un token de acceso caducado: un refresco para todos, y
    /// ninguno sale firmado con el token que ese refresco acaba de rotar.
    func testConcurrentRequestsShareOneRefresh() async throws {
        let gateway = Gateway(refreshToken: "refresh-0")
        let app = service(vault(session(refresh: "refresh-0", expiresIn: -10)), gateway)
        async let a: Void = app.send(on, to: "lamp-a")
        async let b: Void = app.send(on, to: "lamp-b")
        async let c: Void = app.send(on, to: "lamp-c")
        _ = try await (a, b, c)
        XCTAssertEqual(gateway.refreshes, 1)
        XCTAssertEqual(gateway.commands, 3)
        XCTAssertFalse(app.isExpired)
    }

    /// La app y un widget (dos clientes sobre una sesión guardada, protegida por un archivo de
    /// bloqueo) encuentran ambos el token caducado: solo uno refresca, el otro toma el resultado.
    func testTwoProcessesRefreshOnce() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = FileSecretStore(url: dir.appendingPathComponent("smartlife.json"))
        file.write(try JSONEncoder().encode(session(refresh: "refresh-0", expiresIn: -10)))
        XCTAssertEqual(file.lockURL?.lastPathComponent, "smartlife.json.lock")

        let gateway = Gateway(refreshToken: "refresh-0")
        let app = service(file, gateway)
        let widget = service(FileSecretStore(url: dir.appendingPathComponent("smartlife.json")), gateway)
        async let a: Void = app.send(on, to: "lamp")
        async let b: Void = widget.send(on, to: "lamp")
        _ = try await (a, b)
        XCTAssertEqual(gateway.refreshes, 1)
        XCTAssertEqual(gateway.commands, 2)
    }

    func testFileLockIsExclusiveUntilReleased() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).lock")
        defer { try? FileManager.default.removeItem(at: url) }
        let acquired = await FileLock.acquire(url)
        let first = try XCTUnwrap(acquired)
        let blocked = await FileLock.acquire(url, timeout: 0.3)
        XCTAssertNil(blocked)
        first.release()
        let second = await FileLock.acquire(url, timeout: 0.3)
        XCTAssertNotNil(second)
        XCTAssertEqual(KeychainSecretStore(service: "s", account: "smartlife", lockDirectory: URL(fileURLWithPath: "/tmp/g")).lockURL?.path,
                       "/tmp/g/.smartlife.lock")
        XCTAssertNil(KeychainSecretStore(service: "s", account: "smartlife").lockURL)
    }
}

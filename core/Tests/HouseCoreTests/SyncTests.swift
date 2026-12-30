import XCTest
import Network
@testable import HouseCore

private final class Flag { var isSet = false }

@MainActor
final class SyncTests: XCTestCase {
    func testPairingLinkRoundTrip() throws {
        let pairing = SyncPairing.generate(name: "Studio Mac")
        XCTAssertEqual(pairing.key.count, 32)
        let link = pairing.link
        XCTAssertTrue(link.hasPrefix("housecontrol://pair?"))
        XCTAssertEqual(SyncPairing(link: "  \(link)\n"), pairing)
    }

    func testPairingLinkRejectsGarbage() {
        XCTAssertNil(SyncPairing(link: "https://example.com/pair?v=1&id=a&key=b"))
        XCTAssertNil(SyncPairing(link: "housecontrol://pair?v=1&id=abc&key=c2hvcnQ"))
        XCTAssertNil(SyncPairing(link: "housecontrol://pair?v=2&id=abc&key=\(SyncPairing.base64URL(Data(count: 32)))"))
        XCTAssertNil(SyncPairing(link: "tuyaSmart--qrLogin?token=abc"))
    }

    func testStateMessageRoundTrip() {
        let plan = Data("{\"rooms\":[]}".utf8)
        let state = SyncState(macName: "Mac", revision: "abc", plan: plan, userCode: "u1", smartLifeConnected: true)
        let full = SyncState(message: state.message(includingPlan: true))
        XCTAssertEqual(full?.plan, plan)
        XCTAssertEqual(full?.revision, "abc")
        XCTAssertEqual(full?.userCode, "u1")
        XCTAssertEqual(full?.smartLifeConnected, true)
        XCTAssertNil(SyncState(message: state.message(includingPlan: false))?.plan)
        XCTAssertNil(SyncState(message: ["type": "hello"]))
    }

    /// Un servidor y un cliente en un proceso, sobre el transporte TLS-PSK real.
    private func makePair(clientKey: Data? = nil) -> (SyncServer, SyncClient) {
        let server = SyncServer(store: MemorySecretStore())
        let pairing = server.reset(name: "Test Mac")
        server.stop()
        server.start(advertise: false)
        var forPhone = pairing
        if let clientKey { forPhone.key = clientKey }
        let client = SyncClient(store: MemorySecretStore())
        client.deviceName = "Test iPhone"
        client.pair(forPhone)
        return (server, client)
    }

    private func waitForPort(_ server: SyncServer) async throws -> NWEndpoint {
        for _ in 0..<100 {
            if let port = server.port, port != 0 { return .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!) }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        throw XCTSkip("El listener no arrancó (¿sin acceso a red en este entorno?)")
    }

    func testPlanTravelsFromMacToPhoneAndUpdatesArePushed() async throws {
        let (server, client) = makePair()
        defer { client.stop(); server.stop() }
        var plan = Data("{\"name\":\"One\",\"rooms\":[]}".utf8)
        server.snapshot = {
            SyncState(macName: "Test Mac", revision: PlanStore.revision(of: plan), plan: plan, userCode: "code-1", smartLifeConnected: true)
        }
        var held: Data?
        client.planRevision = { held.map(PlanStore.revision(of:)) }

        let first = expectation(description: "primer estado")
        var received: [SyncState] = []
        client.onState = { state in
            received.append(state)
            if let data = state.plan { held = data }
            if received.count == 1 { first.fulfill() }
        }
        let peerSeen = expectation(description: "el servidor vio el móvil")
        server.onPeersChanged = { if server.connectedDevices == ["Test iPhone"] { peerSeen.fulfill() } }

        client.fixedEndpoint = try await waitForPort(server)
        client.start()
        await fulfillment(of: [first, peerSeen], timeout: 10)
        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(received[0].plan, plan)
        XCTAssertEqual(received[0].userCode, "code-1")

        // Preguntar otra vez con la misma revisión no debe reenviar el plano.
        let second = expectation(description: "refresco")
        client.onState = { state in received.append(state); second.fulfill() }
        client.refresh()
        await fulfillment(of: [second], timeout: 10)
        XCTAssertNil(received[1].plan)
        XCTAssertEqual(received[1].revision, PlanStore.revision(of: plan))

        // Guardar un plano nuevo en el Mac llega al móvil sin que pregunte.
        let third = expectation(description: "empuje")
        client.onState = { state in received.append(state); third.fulfill() }
        plan = Data("{\"name\":\"Two\",\"rooms\":[]}".utf8)
        server.broadcast()
        await fulfillment(of: [third], timeout: 10)
        XCTAssertEqual(received[2].plan, plan)
    }

    func testPhoneCanPutAQRCodeOnTheMac() async throws {
        let (server, client) = makePair()
        defer { client.stop(); server.stop() }
        server.snapshot = { SyncState(macName: "Test Mac", revision: "", plan: nil, userCode: "", smartLifeConnected: false) }
        let connected = expectation(description: "conectado")
        client.onState = { _ in connected.fulfill() }
        client.fixedEndpoint = try await waitForPort(server)
        client.start()
        await fulfillment(of: [connected], timeout: 10)

        let shown = expectation(description: "mostrado")
        let hiddenWhileAway = expectation(description: "oculto mientras el móvil estaba fuera")
        hiddenWhileAway.isInverted = true
        let hidden = expectation(description: "oculto")
        let away = Flag()
        server.onShowQR = { content, device in
            XCTAssertEqual(device, "Test iPhone")
            if content == "tuyaSmart--qrLogin?token=t1" { shown.fulfill() }
            else if content == nil { (away.isSet ? hiddenWhileAway : hidden).fulfill() }
        }
        XCTAssertTrue(client.showQR("tuyaSmart--qrLogin?token=t1"))
        await fulfillment(of: [shown], timeout: 10)

        // El código se escanea desde otra app: la nuestra pasa a segundo plano e iOS corta
        // la conexión. El código debe quedarse en el Mac.
        let gone = expectation(description: "móvil desconectado")
        server.onPeersChanged = { if server.connectedDevices.isEmpty { gone.fulfill() } }
        away.isSet = true
        client.stop()
        await fulfillment(of: [gone], timeout: 10)
        server.onPeersChanged = nil
        await fulfillment(of: [hiddenWhileAway], timeout: 0.4)

        // Sesión iniciada mientras estaba fuera: al Mac se le dice retirar el código cuando el móvil vuelve.
        XCTAssertFalse(client.showQR(nil))
        away.isSet = false
        let back = expectation(description: "reconectado")
        client.onState = { _ in back.fulfill() }
        client.start()
        await fulfillment(of: [back, hidden], timeout: 10)
    }

    func testConnectionsGoToThePhoneAndAppleHomeComesBack() async throws {
        let (server, client) = makePair()
        defer { client.stop(); server.stop() }
        let shared: [String: Any] = ["homeassistant": ["url": "http://ha.local:8123", "token": "t"],
                                     "hue": ["host": "10.0.0.2", "key": "k"]]
        server.snapshot = { SyncState(macName: "Test Mac", revision: "", plan: nil, userCode: "", smartLifeConnected: false,
                                      connections: shared) }
        // Los catálogos enviados antes de que el Mac sea alcanzable se entregan cuando lo es.
        client.sendCatalog([["id": "A1", "name": "Hall lamp", "kind": "light"]])
        let state = expectation(description: "estado")
        var connections: [String: Any]?
        client.onState = { connections = $0.connections; state.fulfill() }
        let catalog = expectation(description: "catálogo")
        server.onCatalog = { devices, phone in
            XCTAssertEqual(phone, "Test iPhone")
            XCTAssertEqual(devices.first?["name"] as? String, "Hall lamp")
            catalog.fulfill()
        }
        client.fixedEndpoint = try await waitForPort(server)
        client.start()
        await fulfillment(of: [state, catalog], timeout: 10)
        XCTAssertEqual((connections?["homeassistant"] as? [String: Any])?["token"] as? String, "t")
        XCTAssertEqual((connections?["hue"] as? [String: Any])?["key"] as? String, "k")
        // Un Mac anterior a las conexiones no envía ninguna: el móvil debe conservar las suyas.
        XCTAssertNil(SyncState(message: ["type": "state", "mac": "Old Mac"])?.connections)
    }

    func testPhoneSendsItsPlanAndConnectionsToTheMac() async throws {
        let (server, client) = makePair()
        defer { client.stop(); server.stop() }
        var macPlan: Data?
        server.snapshot = {
            SyncState(macName: "Test Mac", revision: macPlan.map(PlanStore.revision(of:)) ?? "", plan: macPlan,
                      userCode: "", smartLifeConnected: false)
        }
        let phonePlan = Data("{\"name\":\"Phone home\",\"rooms\":[{\"id\":\"a\",\"rect\":[0,0,3,3]}]}".utf8)
        client.planRevision = { PlanStore.revision(of: phonePlan) }
        let connected = expectation(description: "conectado")
        client.onState = { _ in connected.fulfill() }
        client.fixedEndpoint = try await waitForPort(server)
        client.start()
        await fulfillment(of: [connected], timeout: 10)

        // El plano llega byte a byte; la difusión del Mac no lo devuelve.
        let arrived = expectation(description: "plano en el Mac")
        server.onPlan = { data, phone in
            XCTAssertEqual(phone, "Test iPhone")
            macPlan = data
            arrived.fulfill()
            server.broadcast()
        }
        let echoed = expectation(description: "estado tras el empuje")
        var after: SyncState?
        client.onState = { after = $0; echoed.fulfill() }
        XCTAssertTrue(client.sendPlan(phonePlan))
        await fulfillment(of: [arrived, echoed], timeout: 10)
        XCTAssertEqual(macPlan, phonePlan)
        XCTAssertEqual(after?.revision, PlanStore.revision(of: phonePlan))
        XCTAssertNil(after?.plan)

        // Algo que no es un plano se descarta.
        server.onPlan = { _, _ in XCTFail("no es un plano") }
        let shared = expectation(description: "conexiones en el Mac")
        server.onConnections = { connections, userCode, _ in
            XCTAssertEqual((connections["hue"] as? [String: Any])?["key"] as? String, "k")
            XCTAssertEqual(userCode, "u9")
            shared.fulfill()
        }
        client.sendPlan(Data("{\"name\":\"x\"}".utf8))
        client.sendConnections(["hue": ["host": "10.0.0.2", "key": "k", "updated": 5]], userCode: "u9")
        await fulfillment(of: [shared], timeout: 10)
    }

    func testConnectionsMergeByWhoChangedLast() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hc-merge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let hub = DeviceHub(directory: folder)
        defer { hub.disconnect(service: "hue"); hub.disconnect(service: "homeassistant") }

        // Nada puesto aquí aún: la conexión de un par se toma, marcas y todo.
        XCTAssertTrue(hub.adoptConnections(["hue": ["host": "10.0.0.2", "key": "k1", "updated": 100.0]]))
        XCTAssertEqual(hub.hue.info["host"] as? String, "10.0.0.2")
        XCTAssertEqual((hub.shareableConnections["hue"] as? [String: Any])?["updated"] as? Double, 100)
        // Una más vieja se ignora, una más nueva la sustituye.
        XCTAssertFalse(hub.adoptConnections(["hue": ["host": "10.0.0.3", "key": "k0", "updated": 50.0]]))
        XCTAssertTrue(hub.adoptConnections(["hue": ["host": "10.0.0.4", "key": "k2", "updated": 200.0]]))
        XCTAssertEqual(hub.hue.info["host"] as? String, "10.0.0.4")
        // Una plataforma que el par no menciona se deja en paz.
        XCTAssertFalse(hub.adoptConnections([:]))
        XCTAssertTrue(hub.hue.isConnected)
        // Una desconexión más nueva viaja como "removed".
        XCTAssertTrue(hub.adoptConnections(["hue": ["removed": true, "updated": 300.0]]))
        XCTAssertFalse(hub.hue.isConnected)
        // Desconectar aquí es más nuevo que cualquier cosa que tuviera el par, y se comparte.
        XCTAssertTrue(hub.adoptConnections(["homeassistant": ["url": "http://ha.local:8123", "token": "t", "updated": 10.0]]))
        hub.disconnect(service: "homeassistant")
        XCTAssertEqual((hub.shareableConnections["homeassistant"] as? [String: Any])?["removed"] as? Bool, true)
        XCTAssertFalse(hub.adoptConnections(["homeassistant": ["url": "http://ha.local:8123", "token": "t", "updated": 10.0]]))
        XCTAssertFalse(hub.homeAssistant.isConnected)
    }

    func testAWrongKeyIsRefused() async throws {
        let (server, client) = makePair(clientKey: Data(repeating: 7, count: 32))
        defer { client.stop(); server.stop() }
        var served = false
        server.snapshot = { served = true; return SyncState(macName: "Test Mac", revision: "", plan: nil, userCode: "", smartLifeConnected: false) }
        let refused = expectation(description: "rechazado")
        refused.assertForOverFulfill = false
        client.onStatus = { if case .failed = client.status { refused.fulfill() } }
        client.onState = { _ in XCTFail("un móvil con la clave incorrecta no debe recibir nada") }
        client.fixedEndpoint = try await waitForPort(server)
        client.start()
        await fulfillment(of: [refused], timeout: 10)
        XCTAssertFalse(served)
        XCTAssertTrue(server.connectedDevices.isEmpty)
    }

    func testRenamingTheMacKeepsTheKey() {
        let server = SyncServer(store: MemorySecretStore())
        let first = server.reset(name: "Old name")
        server.stop()
        let renamed = server.enable(name: "New name")
        server.stop()
        XCTAssertEqual(renamed.name, "New name")
        XCTAssertEqual(renamed.key, first.key)
        XCTAssertEqual(renamed.id, first.id)
    }

    func testPairingSurvivesARestart() {
        let store = MemorySecretStore()
        let pairing = SyncServer(store: store).reset(name: "Mac")
        let again = SyncServer(store: store)
        XCTAssertEqual(again.pairing, pairing)
        again.disable()
        XCTAssertNil(SyncServer(store: store).pairing)
    }
}

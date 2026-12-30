import XCTest
@testable import HouseCore

final class WidgetTests: XCTestCase {
    private func home() -> HomeSnapshot {
        let room = HomeSnapshot.Room(id: "living", name: "Living", x: 0, z: 0, w: 4, d: 3, floor: "oak")
        func lamp(_ id: String, caps: [String], on: Bool, color: String? = nil) -> HomeSnapshot.Light {
            .init(id: id, name: id, room: "living", type: "ceiling", x: 1, z: 1, capabilities: caps,
                  on: on, brightness: 0.8, temp: 3000, color: color, service: nil, links: nil)
        }
        let ac = HomeSnapshot.AC(id: "ac", name: "AC", room: "living", wall: "west", x: 0, z: 1, min: 16, max: 30,
                                 on: false, target: 24, mode: "cool", fan: "auto", roomTemp: 26.5,
                                 swing: "swing", sleep: false, eco: false, service: nil, links: nil)
        let cozy = HomeSnapshot.Scene(id: "cozy", name: "Cozy", icon: "sofa",
                                      lights: ["*": ["on": .bool(false)], "tv": ["on": .bool(true), "color": .string("#ff7a3c")],
                                               "main": ["on": .bool(true), "brightness": .number(0.3), "temp": .number(2400)]],
                                      acs: ["*": ["on": .bool(true), "target": .number(22)]])
        return HomeSnapshot(name: "Home", plan: "home", rooms: [room],
                            lights: [lamp("main", caps: ["brightness", "temp"], on: false),
                                     lamp("tv", caps: ["brightness", "color"], on: false),
                                     lamp("plug", caps: [], on: true, color: "#ffffff")],
                            acs: [ac], scenes: [cozy])
    }

    func testWidgetsDrawTheShownFloorOfAHomeOnSeveral() {
        var h = home()
        XCTAssertEqual(h.shownFloor, h, "una casa de una planta se dibuja entera")
        h.levels = [.init(id: "ground", name: "Planta baja"), .init(id: "up", name: "Primera planta")]
        h.rooms[0].level = "ground"
        h.rooms.append(.init(id: "bed", name: "Bedroom", x: 0, z: 0, w: 4, d: 3, floor: "walnut", level: "up"))
        h.lights.append(.init(id: "bedside", name: "Bedside", room: "bed", type: "table", x: 1, z: 1, capabilities: [],
                              on: true, brightness: 1, temp: 2700, color: nil, service: nil, links: nil))
        h.furniture = [.init(type: "bed", x: 2, z: 1.5, w: 1.7, d: 2.1, rot: 0, color: nil, level: "up"),
                       .init(type: "sofa", x: 2, z: 1.5, w: 2.2, d: 0.9, rot: 0, color: nil, level: "ground")]
        h.shownLevel = "up"
        let up = h.shownFloor
        XCTAssertEqual(up.rooms.map(\.id), ["bed"])
        XCTAssertEqual(up.lights.map(\.id), ["bedside"])
        XCTAssertTrue(up.acs.isEmpty)
        XCTAssertEqual(up.furniture?.map(\.type), ["bed"])
        h.shownLevel = "ground"
        XCTAssertEqual(h.shownFloor.rooms.map(\.id), ["living"])
        XCTAssertEqual(h.shownFloor.lights.count, 3)
    }

    func testToggleIsResolved() {
        var h = home()
        let (resolved, changes) = h.apply(.light("main"))
        XCTAssertEqual(resolved.on, true)
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes[0].patch["on"] as? Bool, true)
        XCTAssertTrue(h.light("main")!.on)
    }

    func testRoomTurnsOffWhenAnyIsOn() {
        var h = home()
        let (resolved, changes) = h.apply(.room("living"))
        XCTAssertEqual(resolved.on, false)
        XCTAssertEqual(changes.map(\.id), ["plug"])
        XCTAssertEqual(h.lightsOn, 0)
    }

    func testSceneFollowsTheStoreRules() {
        var h = home()
        let (_, changes) = h.apply(.scene("cozy"))
        XCTAssertEqual(h.scene, "cozy")
        let main = h.light("main")!
        XCTAssertTrue(main.on)
        XCTAssertEqual(main.brightness, 0.3)
        XCTAssertEqual(main.temp, 2400)
        XCTAssertEqual(h.light("tv")!.color, "#ff7a3c")
        XCTAssertFalse(h.light("plug")!.on)
        // Un enchufe no puede tomar un color: la regla de temperatura de la escena lo deja en paz.
        XCTAssertEqual(h.light("plug")!.color, "#ffffff")
        let ac = h.ac("ac")!
        XCTAssertTrue(ac.on)
        XCTAssertEqual(ac.target, 22)
        XCTAssertEqual(Set(changes.map(\.id)), ["main", "tv", "plug", "ac"])
        // Cambiar una lámpara a mano sale de la escena.
        _ = h.apply(.light("tv", on: false))
        XCTAssertNil(h.scene)
    }

    func testOnOffSceneTurnsItsLampsOffTheSecondTime() {
        var h = home()
        h.scenes.append(.init(id: "room", name: "Room", icon: "sofa",
                              lights: ["main": ["on": .bool(true)], "tv": ["on": .bool(true)]], acs: [:], toggle: true))
        let room = h.scenes.last!
        XCTAssertFalse(h.isActive(room))
        _ = h.apply(.scene("room"))
        XCTAssertTrue(h.light("main")!.on && h.light("tv")!.on)
        // Una lámpara que no nombra se deja en paz.
        XCTAssertTrue(h.light("plug")!.on)
        XCTAssertTrue(h.isActive(room))
        // Alguna de sus lámparas aún encendida: el siguiente toque las apaga.
        _ = h.apply(.light("main", on: false))
        let (_, changes) = h.apply(.scene("room"))
        XCTAssertEqual(changes.map(\.id), ["tv"])
        XCTAssertFalse(h.isActive(room))
        XCTAssertTrue(h.light("plug")!.on)
        XCTAssertNil(h.scene)
    }

    func testEarlierHomeIsKeptWhenAnotherReplacesIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        setenv("HOUSE_DATA_DIR", dir.path, 1)
        defer { unsetenv("HOUSE_DATA_DIR"); try? FileManager.default.removeItem(at: dir) }
        let store = PlanStore()
        let home: [String: Any] = ["name": "Flat", "rooms": [["id": "living"], ["id": "bed"]], "lights": [["id": "a"]]]
        try store.saveCustom(home)
        XCTAssertTrue(store.earlierHomes().isEmpty)
        // Una edición de la misma casa poco después de la última copia no se guarda otra vez.
        try store.saveCustom(["name": "Flat", "rooms": [["id": "living"], ["id": "bed"]], "lights": [] as [Any]])
        XCTAssertEqual(store.earlierHomes().count, 1)
        try store.saveCustom(["name": "Flat", "rooms": [["id": "living"], ["id": "bed"]], "lights": [["id": "b"]]])
        XCTAssertEqual(store.earlierHomes().count, 1)
        // Un escaneo en su lugar es otra casa: la de antes se guarda.
        try store.saveCustom(["name": "Scan", "rooms": [["id": "r1"]]])
        let kept = store.earlierHomes()
        XCTAssertEqual(kept.count, 2)
        XCTAssertEqual(kept.first?.name, "Flat")
        XCTAssertEqual(kept.first?.rooms, 2)
        try store.restore(kept.first!)
        XCTAssertEqual(store.customPlanName, "Flat")
        XCTAssertEqual(store.earlierHomes().first?.name, "Scan")
    }

    func testTargetIsClampedAndRounded() {
        var h = home()
        XCTAssertEqual(h.apply(.acTarget("ac", 40)).resolved.target, 30)
        XCTAssertEqual(h.apply(.acTarget("ac", 21.6)).resolved.target, 22)
        XCTAssertEqual(h.ac("ac")!.target, 22)
        XCTAssertTrue(h.apply(.acTarget("ac", 22)).changes.isEmpty)
    }

    func testSnapshotDecodesThePagesJSON() throws {
        let json = """
        {"version":1,"name":"Home","plan":"home","outdoorTemp":27,"updated":1,"scene":null,
         "rooms":[{"id":"r","name":"R","x":0,"z":0,"w":1,"d":1}],
         "lights":[{"id":"l","name":"L","room":"r","type":"floor","x":0.5,"z":0.5,"capabilities":[],"on":true,
                    "brightness":0.8,"temp":3000,"color":null,"service":"smartlife","links":{"tuya":{"deviceId":"abc"}}}],
         "acs":[],"scenes":[{"id":"s","name":"S","icon":"sun","lights":{"*":{"on":true}},"acs":{}}]}
        """
        let h = try JSONDecoder().decode(HomeSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(h.lights[0].service, "smartlife")
        XCTAssertFalse(h.isSimulated)
        let plan = h.linksPlan
        let lamp = (plan["lights"] as? [[String: Any]])?.first
        XCTAssertEqual((lamp?["tuya"] as? [String: Any])?["deviceId"] as? String, "abc")
    }

    func testQueueAndPublish() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let shared = SharedHome(directory: dir)
        XCTAssertNil(shared.perform(.light("main")), "aún sin instantánea")
        XCTAssertTrue(shared.publish(home()))
        XCTAssertFalse(shared.publish(home()), "unchanged")
        let done = try XCTUnwrap(shared.perform(.light("main")))
        XCTAssertEqual(done.entry.action.on, true)
        XCTAssertTrue(shared.snapshot()!.light("main")!.on)
        // La vista antigua de la app no debe sobrescribir lo que hizo el widget.
        XCTAssertFalse(shared.publish(home()))
        XCTAssertFalse(shared.isTaken(done.entry.id))
        let taken = shared.takeActions()
        XCTAssertEqual(taken.actions.map(\.id), [done.entry.id])
        XCTAssertTrue(shared.isTaken(done.entry.id))
        XCTAssertTrue(shared.publish(home()))
    }

    /// La app al arrancar debe mostrar lo que hizo un widget, no sobrescribirlo con su vista antigua.
    @MainActor
    func testBridgeAdoptsBeforePublishing() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let shared = SharedHome(directory: dir)
        shared.publish(home())
        let done = try XCTUnwrap(shared.perform(.light("main")))
        shared.markDelivered([done.entry.id])

        let bridge = WidgetBridge(shared: shared)
        var adopted: [String: Any]?
        var ran: [[String: Any]] = []
        bridge.onActions = { run, adopt in ran = run; adopted = adopt }
        bridge.isReady = true
        let stale = try JSONSerialization.jsonObject(with: JSONEncoder().encode(home()))
        bridge.publish(["snapshot": stale])
        XCTAssertTrue(ran.isEmpty, "entregado por el widget: no se envía otra vez")
        let lights = try XCTUnwrap(adopted?["lights"] as? [String: Any])
        XCTAssertEqual((lights["main"] as? [String: Any])?["on"] as? Bool, true)
        XCTAssertTrue(shared.snapshot()!.light("main")!.on, "la instantánea vieja no se guardó")
    }
}

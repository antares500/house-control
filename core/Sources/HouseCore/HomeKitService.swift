#if os(iOS) && canImport(HomeKit)
import HomeKit

/// Apple Home a través de HomeKit: cada lámpara, enchufe, aire acondicionado (heater cooler o
/// termostato), sensor de temperatura y televisor (un servicio Television con su altavoz y sus
/// entradas) de las casas del usuario, incluidos los dispositivos Matter.
/// HomeKit solo se ofrece a apps de iPhone y iPad (y a apps Mac Catalyst de la App Store),
/// así que el Mac llega a él por el catálogo del iPhone: ver `RemoteCatalogService`.
///
/// No se le pide nada al usuario hasta `enable()`: crear el gestor de casas es lo que muestra
/// el aviso del sistema «quiere acceder a tus datos de Casa». Tampoco se crea al arrancar
/// aunque quedara activado de una sesión anterior: sin el entitlement de HomeKit en la firma
/// (equipo personal gratuito), cada arranque fallaba contra `com.apple.homed.xpc`. Apple Home
/// solo se toca cuando el usuario pulsa conectar.
@MainActor
public final class HomeKitService: NSObject, DeviceService {
    public let id = "homekit"
    public let title = "Apple Home"
    public var onChange: (() -> Void)?
    /// Se llama cada vez que cambia la lista de casas, accesorios o habitaciones.
    public var onCatalogChange: (() -> Void)?

    private var manager: HMHomeManager?
    private var ready = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var watched: Set<String> = []
    /// Lámparas puestas por última vez en una temperatura de blanco (true) o en un color (false) desde esta app.
    private var whiteMode: [String: Bool] = [:]
    private static let enabledKey = "homekit.enabled"

    public override init() {
        // Perezoso a propósito: ni HMHomeManager ni homed hasta enable().
        super.init()
    }

    public var isEnabled: Bool { manager != nil }
    public var isConnected: Bool { manager != nil && authorized }
    private var authorized: Bool { manager?.authorizationStatus.contains(.authorized) == true }
    /// Verdadero cuando el usuario dijo no al aviso del sistema (Ajustes → Privacidad → HomeKit lo deshace).
    public var isDenied: Bool {
        guard let status = manager?.authorizationStatus else { return false }
        return status.contains(.determined) && !status.contains(.authorized)
    }

    public var info: [String: Any] {
        guard let manager else { return ["connected": false] }
        let homes = manager.homes.map(\.name)
        return ["connected": isConnected, "denied": isDenied, "homes": homes,
                "accessories": manager.homes.reduce(0) { $0 + $1.accessories.count }]
    }

    /// Arranca HomeKit (y con él el aviso de permiso la primera vez).
    public func enable() async {
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        start()
        await untilReady()
    }

    public func disconnect() {
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        manager?.delegate = nil
        manager = nil
        ready = false
    }

    public func watch(_ ids: Set<String>) {
        watched = ids
        subscribe()
    }

    private func start() {
        guard manager == nil else { return }
        let manager = HMHomeManager()
        manager.delegate = self
        self.manager = manager
    }

    private func untilReady(timeout: Double = 20) async {
        guard !ready, manager != nil else { return }
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.release()
            }
        }
    }

    private func release() {
        let all = waiting
        waiting = []
        all.forEach { $0.resume() }
    }

    // MARK: - Catálogo

    private struct Entry {
        let service: HMService
        let accessory: HMAccessory
        let kind: HomeKitMapper.Kind
        let home: HMHome
    }

    private func entries() -> [Entry] {
        var out: [Entry] = []
        for home in manager?.homes ?? [] {
            for accessory in home.accessories {
                for service in accessory.services {
                    guard let kind = HomeKitMapper.kind(ofService: service.serviceType) else { continue }
                    out.append(Entry(service: service, accessory: accessory, kind: kind, home: home))
                }
            }
        }
        return out
    }

    /// El Television Speaker y los Input Sources de un televisor: los servicios que enlaza o,
    /// (cuando no enlaza ninguno de un tipo) los del propio accesorio.
    private func parts(of entry: Entry) -> (speaker: HMService?, inputs: [HMService]) {
        func pick(_ type: String) -> [HMService] {
            let linked = (entry.service.linkedServices ?? []).filter { $0.serviceType.uppercased() == type }
            return linked.isEmpty ? entry.accessory.services.filter { $0.serviceType.uppercased() == type } : linked
        }
        return (pick(HomeKitMapper.televisionSpeaker).first, pick(HomeKitMapper.inputSource))
    }

    private func values(_ service: HMService) async -> [String: Any] {
        var values: [String: Any] = [:]
        for (name, characteristic) in names(service) where characteristic.properties.contains(HMCharacteristicPropertyReadable) {
            try? await characteristic.readValue()
            if let value = characteristic.value { values[name] = value }
        }
        return values
    }

    private func names(_ service: HMService) -> [String: HMCharacteristic] {
        var out: [String: HMCharacteristic] = [:]
        for c in service.characteristics {
            if let name = HomeKitMapper.name(ofCharacteristic: c.characteristicType) { out[name] = c }
        }
        return out
    }

    public func devices() async throws -> [ServiceDevice] {
        guard manager != nil else { throw ServiceFailure("Activa Apple Home primero") }
        await untilReady()
        guard authorized else { throw ServiceFailure("House Control no puede usar tus datos de Casa. Permítelo en Ajustes → Privacidad y seguridad → HomeKit.") }
        let several = (manager?.homes.count ?? 0) > 1
        return entries().map { entry in
            let characteristics = Set(names(entry.service).keys)
            let label = entry.service.name.isEmpty ? entry.accessory.name : entry.service.name
            let room = entry.accessory.room.map { several ? "\(entry.home.name) · \($0.name)" : $0.name }
            var device = ServiceDevice(id: entry.service.uniqueIdentifier.uuidString, name: label, kind: entry.kind.device, room: room)
            // La casa de origen viaja aparte: la propuesta de habitaciones quita con ella el
            // prefijo «casa · » y la ofrece como nombre de la casa nueva.
            device.homeName = entry.home.name
            device.online = entry.accessory.isReachable
            if entry.kind == .light { device.capabilities = HomeKitMapper.capabilities(characteristics) }
            if entry.kind.device == .ac {
                let key = entry.kind == .thermostat ? "targetTemperature" : "coolingThreshold"
                if let c = names(entry.service)[key], let lo = c.metadata?.minimumValue?.doubleValue,
                   let hi = c.metadata?.maximumValue?.doubleValue { device.range = (lo, hi) }
            }
            let maker = entry.accessory.manufacturer.map { "\($0) · " } ?? ""
            device.detail = maker + entry.kind.rawValue
            return device
        }.sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) }
    }

    public func read(_ ids: Set<String>) async throws -> [String: DeviceReading] {
        guard isConnected else { return [:] }
        await untilReady()
        var out: [String: DeviceReading] = [:]
        for entry in entries() where ids.contains(entry.service.uniqueIdentifier.uuidString) {
            let id = entry.service.uniqueIdentifier.uuidString
            guard entry.accessory.isReachable else { out[id] = DeviceReading(online: false); continue }
            var values: [String: Any] = [:]
            for (name, characteristic) in names(entry.service) {
                try? await characteristic.readValue()
                if let value = characteristic.value { values[name] = value }
            }
            switch entry.kind {
            case .light, .outlet:
                out[id] = DeviceReading(light: HomeKitMapper.lightState(values, whiteMode: whiteMode[id]))
            case .heaterCooler, .thermostat:
                let has = Set(names(entry.service).keys)
                let valid = names(entry.service)[entry.kind == .thermostat ? "targetHeatingCooling" : "targetState"]?
                    .metadata?.validValues?.map(\.intValue)
                out[id] = DeviceReading(ac: HomeKitMapper.acState(values, kind: entry.kind),
                                        features: HomeKitMapper.acFeatures(kind: entry.kind, has: has, validModes: valid))
            case .sensor:
                out[id] = DeviceReading(temperature: values.double("currentTemperature"))
            case .television:
                let (speaker, inputServices) = parts(of: entry)
                let speakerValues = speaker == nil ? nil : await self.values(speaker!)
                var inputs: [[String: String]] = []
                for input in inputServices {
                    if let listed = HomeKitMapper.tvInput(await self.values(input), name: input.name) { inputs.append(listed) }
                }
                out[id] = DeviceReading(tv: HomeKitMapper.tvState(values, speaker: speakerValues),
                                        tvFeatures: HomeKitMapper.tvFeatures(has: Set(names(entry.service).keys),
                                                                             speakerHas: speaker.map { Set(names($0).keys) },
                                                                             speaker: speakerValues ?? [:], inputs: inputs))
            }
        }
        return out
    }

    public func send(kind: DeviceKind, id: String, patch: [String: Any], state: [String: Any]) async throws {
        guard let entry = entries().first(where: { $0.service.uniqueIdentifier.uuidString == id }) else {
            throw ServiceFailure("Este dispositivo ya no está en Apple Home")
        }
        guard entry.accessory.isReachable else { throw ServiceFailure("\(entry.accessory.name) no responde") }
        let characteristics = names(entry.service)
        if entry.kind == .television { return try await sendTV(entry, patch: patch, state: state) }
        var limits: [String: (Double, Double)] = [:]
        for (name, c) in characteristics {
            if let lo = c.metadata?.minimumValue?.doubleValue, let hi = c.metadata?.maximumValue?.doubleValue { limits[name] = (lo, hi) }
        }
        let has = Set(characteristics.keys)
        let writes = kind == .light
            ? HomeKitMapper.lightWrites(DeviceKind.withPower(patch, state: state), kind: entry.kind, has: has, limits: limits)
            : HomeKitMapper.acWrites(patch, state: state, kind: entry.kind, has: has, limits: limits)
        if patch["temp"] != nil { whiteMode[id] = true }
        if patch["color"] is String { whiteMode[id] = false }
        for (name, value) in writes {
            guard let characteristic = characteristics[name] else { continue }
            do {
                try await characteristic.writeValue(value)
            } catch {
                throw ServiceFailure("\(entry.accessory.name): \(error.localizedDescription)")
            }
        }
    }

    private func sendTV(_ entry: Entry, patch: [String: Any], state: [String: Any]) async throws {
        let (speaker, inputServices) = parts(of: entry)
        var inputs: [[String: String]] = []
        for input in inputServices {
            if let listed = HomeKitMapper.tvInput(await values(input), name: input.name) { inputs.append(listed) }
        }
        let tv = names(entry.service), sound = speaker.map(names)
        let writes = HomeKitMapper.tvWrites(patch, state: state, has: Set(tv.keys), speakerHas: sound.map { Set($0.keys) }, inputs: inputs)
        for (part, name, value) in writes {
            guard let characteristic = (part == .speaker ? sound : tv)?[name] else { continue }
            do {
                try await characteristic.writeValue(value)
            } catch {
                throw ServiceFailure("\(entry.accessory.name): \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Actualizaciones en directo

    private func subscribe() {
        for entry in entries() where watched.contains(entry.service.uniqueIdentifier.uuidString) {
            entry.accessory.delegate = self
            var services = [entry.service]
            if entry.kind == .television {
                let (speaker, inputs) = parts(of: entry)
                services += [speaker].compactMap { $0 } + inputs
            }
            for service in services {
                for (_, characteristic) in names(service)
                where characteristic.properties.contains(HMCharacteristicPropertySupportsEventNotification) && !characteristic.isNotificationEnabled {
                    characteristic.enableNotification(true) { _ in }
                }
            }
        }
    }
}

extension HomeKitService: HMHomeManagerDelegate, HMAccessoryDelegate, HMHomeDelegate {
    nonisolated public func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        MainActor.assumeIsolated {
            ready = true
            for home in manager.homes { home.delegate = self }
            release()
            subscribe()
            onCatalogChange?()
        }
    }

    nonisolated public func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        MainActor.assumeIsolated { onCatalogChange?() }
    }

    nonisolated public func home(_ home: HMHome, didAdd accessory: HMAccessory) {
        MainActor.assumeIsolated { subscribe(); onCatalogChange?() }
    }

    nonisolated public func home(_ home: HMHome, didRemove accessory: HMAccessory) {
        MainActor.assumeIsolated { onCatalogChange?() }
    }

    nonisolated public func accessory(_ accessory: HMAccessory, service: HMService, didUpdateValueFor characteristic: HMCharacteristic) {
        MainActor.assumeIsolated { onChange?() }
    }

    nonisolated public func accessoryDidUpdateReachability(_ accessory: HMAccessory) {
        MainActor.assumeIsolated { onChange?() }
    }
}
#endif

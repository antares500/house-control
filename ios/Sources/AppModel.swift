import SwiftUI
import WebKit
import HouseCore
import HouseProviders
import HouseProvidersBridge
#if SMART_LIFE
import HouseSmartLife
#endif

/// Un mensaje corto que se desliza bajo la barra de estado.
struct Banner: Equatable, Identifiable {
    let id = UUID()
    var symbol: String
    var text: String
    var tint: Color = Theme.accent
}

enum HomeKitStatus: Equatable {
    case off
    /// Preguntando a iOS, o esperando a que HomeKit cargue las casas.
    case waiting
    case denied
    case ready(homes: [String], accessories: Int)
}

/// Dónde se abre la hoja de ajustes.
enum SettingsRoute: Hashable, Identifiable {
    case pairing
    case smartLife
    case quickActions
    case homeAssistant
    case hue
    case homebridge
    case roborock
    case devices
    case language
    /// Pantalla de conexión de un proveedor directo (Aqara, Tapo…).
    case proveedor(ProviderID)
    /// Listado unificado y casas multifabricante de los proveedores.
    case casasProveedores
    /// Panel de salud de conexiones y diagnóstico saneado para soporte.
    case saludConexiones
    /// Las habitaciones propuestas tras conectar las cuentas, dentro de «conectar primero».
    case propuestaHabitaciones
    /// La casa a mano de siempre (`NewHomeView`), también dentro de «conectar primero».
    case nuevaCasaManual
    /// Acceso IA: el anfitrión local para el asistente de la persona (AgentAccess.swift).
    case accesoIA
    /// La casa completa desde cartografía pública (Catastro y entorno).
    case casaCompleta

    var id: Self { self }

    /// La pantalla que representa un id de conexión del editor web («smartlife», «hue»…).
    init?(service: String) {
        switch service {
        case "smartlife" where AppModel.includesSmartLife: self = .smartLife
        case "homeassistant": self = .homeAssistant
        case "hue": self = .hue
        case "homebridge": self = .homebridge
        case "roborock": self = .roborock
        case "smartlife" where !AppModel.includesSmartLife: return nil
        default:
            // Los proveedores directos se nombran por su ProviderID.
            guard let marca = ProviderID(rawValue: service), marca != .tuya
            else { return nil }
            self = .proveedor(marca)
        }
    }
}

/// Tanto este iPhone como el Mac enlazado cambiaron el plano desde la última vez que coincidieron:
/// el usuario elige cuál se queda.
struct PlanChoice: Identifiable {
    let id = UUID()
    let macName: String
    let macPlanName: String
    let phonePlanName: String
    /// El plano del Mac, byte a byte.
    let macPlan: Data
}

/// Todo lo que comparten las pantallas: el plano, los dispositivos, el enlace con el Mac.
@MainActor
@Observable
final class AppModel {
    @ObservationIgnored let plans = PlanStore()
    /// Proveedores directos (Aqara, Tapo, Xiaomi, Ring, SmartThings,
    /// 4HEAT, Ariston NET y Tuya): autoconexión, listado unificado y casas.
    @ObservationIgnored let gestorProveedores: GestorProveedoresDirectos
    @ObservationIgnored let hub: DeviceHub
    @ObservationIgnored let sync: SyncClient
    @ObservationIgnored let web: HomeWeb
    /// Acceso IA en este iPhone (apagado hasta que la persona lo enciende en su pantalla).
    let accesoIA = AnfitrionIA()
    /// Los widgets de la pantalla de inicio y de bloqueo, y los controles del Centro de control.
    @ObservationIgnored let widgets = WidgetBridge()
    /// El menú del icono de la app en la pantalla de inicio.
    let quickActions = QuickActions()
    /// Una acción rápida elegida antes de que la página estuviera lista.
    @ObservationIgnored private var pendingQuick: [(HomeAction, String)] = []
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var proveedoresTimer: Timer?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    @ObservationIgnored private var pageReady = false
    @ObservationIgnored private var active = false
    /// Un dispositivo que un widget pidió mostrar antes de que la página estuviera lista.
    @ObservationIgnored private var pendingDevice: String?
    /// Firma de las casas que el panel ya tiene en su desplegable;
    /// si al conectar una cuenta cambia, el panel se recarga con el
    /// boot nuevo (antes el desplegable quedaba con la foto del
    /// arranque y las casas recién conectadas no se veían).
    @ObservationIgnored private var firmaCasasPanel: String?
    @ObservationIgnored private var cerrandoSmartLife = false

    // Plano
    private(set) var activePlan: String
    private(set) var hasCustomPlan: Bool
    private(set) var customPlanName: String?
    private(set) var linkedDevices = 0
    /// Sube cada vez que cambió el plano en disco, para que las vistas que leen `currentPlan` se redibujen.
    private(set) var planVersion = 0

    // Sincronización con el Mac
    private(set) var syncStatus: SyncClient.Status
    private(set) var macName: String?
    private(set) var lastSync: Date?

    // Home Assistant y Hue (compartidos por el Mac), Apple Home (propio de este teléfono)
    private(set) var homeAssistantName: String?
    private(set) var hueName: String?
    private(set) var homebridgeName: String?
    /// La sesión de Homebridge se acabó y necesita que el dueño inicie sesión otra vez (cuentas con dos factores).
    private(set) var homebridgeExpired = false
    /// El nombre de la cuenta Roborock (su apodo, si no su correo) mientras hay sesión iniciada.
    private(set) var roborockName: String?
    /// Roborock terminó la sesión: solo un inicio nuevo con un código por correo la trae de vuelta.
    private(set) var roborockNeedsSignIn = false
    private(set) var homeKit: HomeKitStatus = .off
    @ObservationIgnored let homeKitService = HomeKitService()

    // Smart Life: solo en las compilaciones que lo incluyen (TestFlight). La edición de la App Store se
    // compila sin el módulo HouseSmartLife, así que nada de su código está en esa app.
    #if SMART_LIFE
    nonisolated static let includesSmartLife = true
    #else
    nonisolated static let includesSmartLife = false
    #endif
    private(set) var smartLifeConnected = false
    private(set) var smartLifeAccount = ""
    /// Smart Life dejó de aceptar la sesión de este iPhone: toca entrar
    /// otra vez con usuario y contraseña.
    private(set) var smartLifeExpired = false
    /// El User Code escrito en el Mac, ofrecido aquí para no tener que escribirlo otra vez.
    private(set) var suggestedUserCode = ""

    // Editar la casa en este teléfono
    /// El editor web, mientras está abierto.
    private(set) var editorWeb: HomeWeb?
    var showEditor = false
    /// Una pantalla de conexión abierta desde dentro del editor.
    var editorSheet: SettingsRoute?
    /// El editor pidió un archivo de plano para importar (`importPlan`), o para guardar uno (`exportPlan`).
    var editorImporting = false
    var editorExport: PlanFile?
    @ObservationIgnored private var editorPending: [String: Any]?
    var planChoice: PlanChoice?

    // Presentación
    var showSettings = false
    var settingsPath: [SettingsRoute] = []
    var showWelcome = false
    var showNewHome = false
    private(set) var banner: Banner?

    #if ROOM_SCAN
    // Escanear la casa con LiDAR (Scan/): la pantalla, el nombre que recibe la casa nueva, y un
    // escaneo leído de un archivo para revisarlo otra vez (HOUSE_SCAN_FIXTURE).
    var showScan = false
    var scanName = String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno")
    @ObservationIgnored var scanReplay: RoomScan?
    #endif

    init() {
        let environment = ProcessInfo.processInfo.environment
        // Los idiomas del dispositivo, para «Igual que el iPhone» una vez que la app tiene un idioma propio.
        AppLanguage.noteDevice()
        // HOUSE_DATA_DIR (SIMCTL_CHILD_HOUSE_DATA_DIR en el simulador) ejecuta la app en una
        // carpeta desechable: nada va al llavero ni al estado guardado del panel.
        let sandboxed = !(environment["HOUSE_DATA_DIR"] ?? "").isEmpty
        let directory = plans.directory
        // El archivo de bloqueo está en el grupo de app, donde también lo encuentran los widgets.
        let group = SharedHome.groupContainer()
        func secret(_ name: String) -> SecretStore {
            sandboxed ? FileSecretStore(url: directory.appendingPathComponent("\(name).json"))
                      : KeychainSecretStore(service: Bundle.main.bundleIdentifier ?? "HouseControl", account: name,
                                            lockDirectory: group)
        }
        // Los proveedores directos guardan credenciales y sesiones en el
        // llavero (secreto «proveedores») y su organización de casas, sin
        // secretos, junto al plano. Sus servicios entran en el hub para
        // enlazarlos en el plano como cualquier otra plataforma.
        gestorProveedores = GestorProveedoresDirectos(
            almacen: AlmacenSeguroEnSecretStore(secreto: secret("proveedores")),
            organizacionURL: directory.appendingPathComponent("casas-proveedores.json"))
        #if SMART_LIFE
        hub = DeviceHub(directory: directory, secret: secret, homeKit: homeKitService,
                        cloud: SmartLifePlatform.init,
                        serviciosExtra: gestorProveedores.serviciosParaHub())
        // Tuya ya vive en Smart Life: su proveedor generalizado entra en
        // el gestor para el listado unificado y las casas, reutilizando
        // la misma sesión sin duplicarla en el hub. El login con usuario
        // y contraseña va inyectado como cierre: el puente no conoce
        // HouseSmartLife y la edición App Store no enlaza este módulo.
        if let plataforma = hub.smartLife {
            gestorProveedores.anadirProveedorTuya(
                plataforma.proveedorDirecto(),
                desconectar: { [weak self] in self?.signOut() },
                conectar: { usuario, contrasena, pais, app, codigo in
                    do {
                        try await plataforma.conectarConContrasena(
                            usuario: usuario, contrasena: contrasena,
                            pais: pais,
                            app: TuyaApp(rawValue: app) ?? .smartLife,
                            codigo: codigo)
                        return .conectado
                    } catch ErrorTuyaMovil.necesitaCodigoMFA {
                        return .necesitaCodigo(detalle:
                            "Tuya pide un código de verificación para "
                            + "esta cuenta. Introdúcelo y confirma; no "
                            + "se pide en bucle.")
                    } catch let error as ErrorTuyaMovil {
                        if case .faltaIdentidad = error {
                            return .necesitaClaves(
                                detalle: error.localizedDescription)
                        }
                        throw error
                    }
                })
        }
        #else
        hub = DeviceHub(directory: directory, secret: secret, homeKit: homeKitService,
                        serviciosExtra: gestorProveedores.serviciosParaHub())
        #endif
        sync = SyncClient(store: secret("sync"))
        web = HomeWeb(persistent: !sandboxed)

        activePlan = plans.activePlan
        hasCustomPlan = plans.hasCustomPlan
        customPlanName = plans.customPlanName
        syncStatus = sync.status
        macName = sync.pairing?.name
        #if SMART_LIFE
        smartLifeConnected = hub.smartLife?.isSmartLifeConnected ?? false
        smartLifeAccount = hub.smartLife?.account ?? ""
        smartLifeExpired = hub.smartLife?.isSmartLifeExpired ?? false
        #endif
        lastSync = UserDefaults.standard.object(forKey: "lastSync") as? Date

        hub.onStale = { [weak self] in self?.poll() }
        ACTimerReminders.shared.onSwitchOff = { [weak self] id, state in await self?.switchOffAC(id, state: state) }
        #if SMART_LIFE
        hub.smartLife?.onSmartLifeExpiredChange = { [weak self] expired in
            guard let self, smartLifeExpired != expired else { return }
            smartLifeExpired = expired
            editorWeb?.call("servicesChanged", hub.servicesInfo)
        }
        #endif
        homeKitService.onCatalogChange = { [weak self] in
            guard let self else { return }
            self.refreshConnections()
            self.sendCatalog()
            self.startPolling()
        }
        reloadLinks()
        refreshConnections()
        // Autoconexión de proveedores directos: cada marca configurada
        // conecta sola en paralelo; las que necesiten código, QR o claves
        // quedan en su estado en Ajustes, sin bloquear a las demás.
        Task { @MainActor [weak self] in
            guard let self else { return }
            await gestorProveedores.arrancar()
            refreshConnections()
            editorWeb?.call("servicesChanged", hub.servicesInfo)
            startPolling()
        }
        // A phone paired before plans travelled both ways holds the Mac's plan as it was sent.
        if sync.isPaired, syncedRevision == nil { syncedRevision = plans.customPlanRevision }

        sync.deviceName = UIDevice.current.name
        sync.planRevision = { [plans] in plans.customPlanRevision }
        sync.onStatus = { [weak self] in
            guard let self else { return }
            self.syncStatus = self.sync.status
        }
        sync.onState = { [weak self] in self?.received($0) }

        widgets.onActions = { [weak self] run, adopt in
            guard let self else { return }
            if !run.isEmpty { self.web.call("widget", run) }
            if let adopt { self.web.call("adopt", adopt) }
        }
        widgets.onSnapshot = { [weak self] in self?.quickActions.update(home: $0) }
        QuickActionCenter.handler = { [weak self] id, title in self?.runQuickAction(id, title: title) }
        OpenAppRouter.handler = { [weak self] in self?.open($0) }
        accesoIA.model = self
        web.onMessage = { [weak self] in self?.handle($0) }
        web.load { [weak self] in self?.bootPayload() ?? [:] }
        // Tras conectar cualquier marca (también desde su pantalla,
        // fuera de este modelo) el desplegable de casas del panel
        // se pone al día; enlazar una casa sigue siendo opcional.
        gestorProveedores.alCambiarCasas = { [weak self] in
            self?.publicarCasasEnPanel()
        }

        // HOUSE_SCREEN=settings|pairing|smartlife|welcome abre la app ahí (capturas, comprobaciones de interfaz).
        switch environment["HOUSE_SCREEN"] {
        case "settings": showSettings = true
        case "pairing": showSettings = true; settingsPath = [.pairing]
        case "smartlife": showSettings = true; settingsPath = [.smartLife]
        case "quickactions": showSettings = true; settingsPath = [.quickActions]
        case "homeassistant": showSettings = true; settingsPath = [.homeAssistant]
        case "hue": showSettings = true; settingsPath = [.hue]
        case "homebridge": showSettings = true; settingsPath = [.homebridge]
        case "roborock": showSettings = true; settingsPath = [.roborock]
        case "devices": showSettings = true; settingsPath = [.devices]
        case "agent": showSettings = true; settingsPath = [.accesoIA]
        case "language": showSettings = true; settingsPath = [.language]
        case "editor": showEditor = true; openEditor()
        case "connections": showSettings = true
        case "welcome": showWelcome = true
        case "newhome", "connectfirst": showNewHome = true
        #if ROOM_SCAN
        case "scan": showScan = true
        #endif
        case "home": break
        default: showWelcome = !sandboxed && !UserDefaults.standard.bool(forKey: "welcomed")
        }
        #if ROOM_SCAN
        // HOUSE_SCAN_FIXTURE=<un escaneo guardado, como JSON> abre la revisión de ese escaneo.
        if let path = environment["HOUSE_SCAN_FIXTURE"], let data = FileManager.default.contents(atPath: path),
           let scan = try? JSONDecoder().decode(RoomScan.self, from: data) {
            scanReplay = scan
            showWelcome = false
            showScan = true
        }
        #endif
    }

    // MARK: - Ciclo de vida

    /// La app vino a primer plano (true) o lo dejó (false).
    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        if on {
            sync.start()
            startPolling()
            widgets.takeActions()
        } else {
            sync.stop()
            pollTimer?.invalidate()
            pollTimer = nil
            proveedoresTimer?.invalidate()
            proveedoresTimer = nil
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        proveedoresTimer?.invalidate()
        proveedoresTimer = nil
        if active {
            // Una vez por minuto se pregunta al coordinador; cada marca
            // sondea a su ritmo prudente (cuotas y bloqueos incluidos).
            proveedoresTimer = Timer.scheduledTimer(
                withTimeInterval: 60, repeats: true
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    Task { @MainActor in
                        await self.gestorProveedores.sondearSiToca()
                        self.refreshConnections()
                    }
                }
            }
        }
        guard active, pageReady, hub.canPoll else { return }
        poll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        Task { @MainActor in
            guard let update = await hub.poll() else { return }
            web.call("applyRemote", update)
        }
    }

    // MARK: - Interfaz web

    /// Casas de las cuentas conectadas para el desplegable: se
    /// enseñan tras conectar, con el enlace a un plano como paso
    /// opcional en «Casas y dispositivos» (conectar no crea plano
    /// ni enlaza nada). Una cuenta conectada sin dispositivos sale
    /// igual, con su marca, para que no parezca que no conectó.
    private func casasProveedoresParaPanel() -> [[String: Any]] {
        gestorProveedores.casasDeCuentasConectadas().flatMap { entrada in
            if entrada.casas.isEmpty {
                return [[
                    "id": "proveedor:\(entrada.marca.rawValue)",
                    "marca": entrada.marca.rawValue,
                    "marcaNombre": entrada.marca.displayName,
                    "nombre": "Casa de \(entrada.marca.displayName)",
                    "habitaciones": [String](),
                    "dispositivos": 0,
                    "enlazada": false,
                ] as [String: Any]]
            }
            return entrada.casas.map { casa in
                [
                    "id": "proveedor:\(casa.id)",
                    "marca": entrada.marca.rawValue,
                    "marcaNombre": entrada.marca.displayName,
                    "nombre": Catastro.nombrePropio(casa.nombre),
                    "habitaciones": casa.habitaciones,
                    "dispositivos": casa.dispositivos.count,
                    "enlazada": gestorProveedores.casaEnlazada(casa)?
                        .planoID != nil,
                ] as [String: Any]
            }
        }
    }

    /// Si las casas de las cuentas cambiaron desde la última carga
    /// del panel, se recarga con el boot nuevo para que el
    /// desplegable las enseñe sin reiniciar la app.
    private func publicarCasasEnPanel() {
        let firma = gestorProveedores.firmaCasasDeCuentas()
            + "|" + (customPlanName ?? "") + "|\(hasCustomPlan)"
        guard firma != firmaCasasPanel else { return }
        firmaCasasPanel = firma
        guard pageReady else { return }
        pageReady = false
        widgets.isReady = false
        web.reload()
    }

    /// Ajustes › Apariencia cambió tema, estilo de casa o acento:
    /// la web lo guarda y se recarga con los materiales nuevos.
    func aplicarApariencia() {
        web.call("setApariencia", Theme.aparienciaWeb)
        editorWeb?.call("setApariencia", Theme.aparienciaWeb)
    }

    /// Una sola lista de casas para Ajustes y para el desplegable:
    /// propia, de cuentas conectadas, anteriores y ejemplos, en
    /// este orden y con los mismos nombres en los dos sitios.
    struct CasaUnica: Identifiable {
        let id: String
        let nombre: String
        let detalle: String
    }

    func listaCasasUnica() -> [CasaUnica] {
        var lista: [CasaUnica] = []
        if hasCustomPlan {
            lista.append(CasaUnica(
                id: "custom",
                nombre: customPlanName ?? String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno"),
                detalle: customPlanDireccion ?? ""))
        }
        for casa in casasProveedoresParaPanel() {
            guard let id = casa["id"] as? String,
                  let nombre = casa["nombre"] as? String else { continue }
            let marca = casa["marcaNombre"] as? String ?? ""
            lista.append(CasaUnica(
                id: id,
                nombre: marca.isEmpty || nombre.contains(marca)
                    ? nombre : "\(nombre) · \(marca)",
                detalle: marca))
        }
        for anterior in earlierHomes.prefix(12) {
            lista.append(CasaUnica(
                id: "anterior:\(anterior.id)", nombre: anterior.name,
                detalle: "Casa anterior"))
        }
        lista += [
            CasaUnica(id: "home", nombre: "Demo · " + String(localized: "Apartment", comment: "Ajustes: nombre de una casa de demostración"),
                      detalle: String(localized: "Demo · 5 rooms, simulated devices", comment: "Ajustes: bajo el nombre de una casa de demostración")),
            CasaUnica(id: "studio", nombre: "Demo · " + String(localized: "Studio", comment: "Ajustes: nombre de una casa de demostración, un estudio"),
                      detalle: String(localized: "Demo · 3 rooms, simulated devices", comment: "Ajustes: bajo el nombre de una casa de demostración")),
            CasaUnica(id: "house", nombre: "Demo · " + String(localized: "House", comment: "Ajustes: nombre de una casa de demostración, una casa de dos plantas"),
                      detalle: String(localized: "Demo · 2 floors, 10 rooms, simulated devices", comment: "Ajustes: bajo el nombre de una casa de demostración")),
        ]
        return lista
    }

    private func bootPayload() -> [String: Any] {
        var boot = plans.bootPayload()
        boot["casasProveedores"] = casasProveedoresParaPanel()
        // El desplegable enseña la misma lista que Ajustes.
        boot["casas"] = listaCasasUnica().map {
            ["id": $0.id, "nombre": $0.nombre,
             "activa": $0.id == activePlan] as [String: Any]
        }
        // La insignia «IA» del panel sobrevive a la recarga tras editar el plano.
        boot["agentLive"] = accesoIA.isLive
        #if SMART_LIFE
        boot["smartLife"] = hub.smartLife?.smartLifeInfo
        #endif
        if let device = ProcessInfo.processInfo.environment["HOUSE_OPEN_DEVICE"] { boot["openDevice"] = device }
        return boot
    }

    private func handle(_ message: [String: Any]) {
        switch message["type"] as? String {
        case "ready":
            pageReady = true
            widgets.isReady = true
            if let device = pendingDevice {
                pendingDevice = nil
                web.call("openDevice", device)
            }
            let quick = pendingQuick
            pendingQuick = []
            for (action, title) in quick { run(action, title: title) }
            web.call("shown") // el barrido de cámara y las luces encendiéndose, una vez por carga
            startPolling()
        case "command":
            hub.command(message) { [weak self] in self?.web.reply(to: message, $0) }
        case "widgets":
            widgets.publish(message)
        case "timers":
            ACTimerReminders.shared.update(message["timers"] as? [[String: Any]] ?? [])
        case "haptic":
            Haptics.shared.play(message["kind"] as? String ?? "light")
        case "openSettings":
            settingsPath = []
            showSettings = true
        case "selectPlan":
            // El desplegable de casas de la cabecera del panel. Una
            // casa de una cuenta no es un plano: tocarla abre «Casas
            // y dispositivos», donde enlazarla es opcional.
            if let plan = message["plan"] as? String {
                if plan.hasPrefix("proveedor:") {
                    settingsPath = [.casasProveedores]
                    showSettings = true
                } else if plan.hasPrefix("anterior:"),
                          let home = earlierHomes.first(where: {
                              $0.id == String(plan.dropFirst(9))
                          }) {
                    restoreEarlier(home)
                } else {
                    selectPlan(plan)
                }
            }
        case "restoreEarlier":
            if let id = message["id"] as? String,
               let home = earlierHomes.first(where: { $0.id == id }) { restoreEarlier(home) }
        case "newHome":
            showNewHome = true
        case "openEditor":
            openEditor(section: message["section"] as? String)
        case "camera.snapshot":
            let id = message["id"] as? String ?? ""
            Task { @MainActor in
                do {
                    let jpeg = try await hub.cameraSnapshot(appId: id)
                    web.reply(to: message, ["image": CameraSupport.dataURL(jpeg)])
                } catch {
                    web.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "camera.stream":
            let id = message["id"] as? String ?? ""
            Task { @MainActor in
                do {
                    web.reply(to: message, try await hub.cameraStream(appId: id)?.dictionary ?? [:])
                } catch {
                    web.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "saveImage":
            if let text = message["image"] as? String, let image = CameraSupport.image(fromDataURL: text) {
                Haptics.shared.play("success")
                CameraSupport.share(image, from: web.webView)
            }
        default:
            break
        }
    }

    private func reloadLinks() {
        hub.setLinks(from: plans.activePlan == "custom" ? plans.customPlan() : nil)
        linkedDevices = hub.linkedDeviceCount
    }

    /// Vuelve a leer todo lo que depende del plano y lo muestra.
    private func reloadHome() {
        planVersion += 1
        activePlan = plans.activePlan
        hasCustomPlan = plans.hasCustomPlan
        customPlanName = plans.customPlanName
        reloadLinks()
        pageReady = false
        widgets.isReady = false
        web.reload()
    }

    // MARK: - Planos

    func selectPlan(_ plan: String) {
        guard plan != activePlan else { return }
        plans.select(plan)
        reloadHome()
    }

    /// Toma un archivo de plano elegido en Archivos como casa de este teléfono.
    func importPlan(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try plans.importPlan(from: url)
        reloadHome()
        show(Banner(symbol: "checkmark.circle.fill", text: String(localized: "Floor plan imported", comment: "Aviso tras importar un archivo de plano"), tint: Theme.green))
    }

    /// La dirección de la casa propia, como dato secundario bajo su
    /// nombre en Ajustes (nunca como nombre).
    /// La casa completa guardada en el entorno del plano
    /// (Catastro + CartoCiudad), para cruzarla con el mapa de
    /// Roborock al importarlo. Nil si no hay dirección puesta.
    var casaCompletaGuardada: Catastro.CasaCompleta? {
        _ = planVersion
        guard let plan = plans.customPlan() else { return nil }
        let entorno = plan["entorno"] as? [String: Any]
        if let modelo = Catastro.modeloGuardado(en: plan) {
            var casa = modelo.aCasaCompleta()
            // Modelos descargados antes de guardar los alrededores:
            // se completan desde el entorno del plano, sin red.
            if let entorno { completar(&casa, con: entorno) }
            return casa
        }
        guard let entorno,
              let referencia = entorno["referencia"] as? String
        else { return nil }
        var casa = Catastro.CasaCompleta(referencia: referencia)
        casa.direccion = entorno["direccion"] as? String
        if let centro = entorno["centro"] as? [NSNumber],
           centro.count == 2 {
            casa.centro = Catastro.Punto(
                lat: centro[0].doubleValue, lon: centro[1].doubleValue)
        }
        casa.locales = (entorno["locales"] as? [[String: Any]] ?? [])
            .compactMap { (local: [String: Any]) -> Catastro.Vivienda? in
                guard let ref = local["referencia"] as? String
                else { return nil }
                return Catastro.Vivienda(
                    referencia: ref,
                    escalera: local["escalera"] as? String,
                    planta: local["planta"] as? String,
                    puerta: local["puerta"] as? String,
                    uso: local["uso"] as? String,
                    superficie: (local["superficie"] as? NSNumber)?
                        .doubleValue)
            }
        casa.viviendas = casa.locales.filter(\Catastro.Vivienda.esHabitable)
        completar(&casa, con: entorno)
        return casa
    }

    /// Completa la casa guardada con lo que el entorno del plano
    /// ya trae y el modelo descargado pudiera no traer: fuente de
    /// la dirección (CartoCiudad/Catastro), parcela y edificios,
    /// y los alrededores reales (calles, vecinos, árboles). Solo
    /// rellena huecos; nunca pisa un dato ya presente ni inventa.
    private func completar(_ casa: inout Catastro.CasaCompleta,
                           con entorno: [String: Any]) {
        func puntos(_ valor: Any?) -> [Catastro.Punto] {
            (valor as? [[Any]] ?? []).compactMap { par in
                guard par.count == 2,
                      let lat = (par[0] as? NSNumber)?.doubleValue,
                      let lon = (par[1] as? NSNumber)?.doubleValue
                else { return nil }
                return Catastro.Punto(lat: lat, lon: lon)
            }
        }
        if casa.direccion == nil {
            casa.direccion = entorno["direccion"] as? String
        }
        if casa.direccionFuente == nil {
            casa.direccionFuente = entorno["direccionFuente"] as? String
        }
        if casa.parcela.isEmpty {
            casa.parcela = puntos(entorno["parcela"])
        }
        if casa.edificios.isEmpty {
            casa.edificios = (entorno["edificios"] as? [[String: Any]] ?? [])
                .map { edificio in
                    Catastro.Edificio(
                        contorno: puntos(edificio["contorno"]),
                        plantas: (edificio["plantas"] as? NSNumber)?.intValue,
                        superficie: (edificio["superficie"] as? NSNumber)?
                            .doubleValue,
                        uso: edificio["uso"] as? String,
                        ano: (edificio["ano"] as? NSNumber)?.intValue)
                }
        }
        if casa.calles.isEmpty {
            casa.calles = (entorno["calles"] as? [[String: Any]] ?? [])
                .map { calle in
                    Catastro.Calle(nombre: calle["nombre"] as? String,
                                   linea: puntos(calle["linea"]))
                }
        }
        if casa.vecinos.isEmpty {
            casa.vecinos = (entorno["vecinos"] as? [[String: Any]] ?? [])
                .map { vecino in
                    Catastro.Vecino(
                        contorno: puntos(vecino["contorno"]),
                        altura: (vecino["altura"] as? NSNumber)?.doubleValue,
                        plantas: (vecino["plantas"] as? NSNumber)?.intValue)
                }
        }
        if casa.arboles.isEmpty {
            casa.arboles = puntos(entorno["arboles"])
        }
        if casa.uso == nil { casa.uso = entorno["uso"] as? String }
        if casa.superficie == nil {
            casa.superficie = (entorno["superficie"] as? NSNumber)?
                .doubleValue
        }
        if casa.ano == nil {
            casa.ano = (entorno["ano"] as? NSNumber)?.intValue
        }
    }

    var customPlanDireccion: String? {
        _ = planVersion
        return plans.customPlanDireccion
    }

    /// Cómo se ve la casa propia con su dirección: en su edificio
    /// sobre la calle real, o a ras de tierra. Sin elección, una
    /// planta alta se ve en su edificio y una baja a ras de tierra.
    var customPlanModoEntorno: Catastro.ModoEntorno {
        _ = planVersion
        guard let plan = plans.customPlan() else { return .suelo }
        let modo = (plan["building"] as? [String: Any])?["modo"]
            as? String
            ?? (plan["entorno"] as? [String: Any])?["modo"] as? String
        if let modo, let elegido = Catastro.ModoEntorno(rawValue: modo) {
            return elegido
        }
        let planta = (plan["building"] as? [String: Any])?["floor"]
            as? NSNumber
        return (planta?.intValue ?? 0) > 0 ? .realista : .suelo
    }

    /// Descarga el modelo del Catastro (parcela, edificios,
    /// locales, portal CartoCiudad, foto) dentro del plano para
    /// reutilizarlo sin red y situar la propiedad en su edificio.
    func descargarModeloCatastro(_ casa: Catastro.CasaCompleta) -> Bool {
        guard plans.activePlan == "custom",
              let actual = plans.customPlan() else { return false }
        var plan = Catastro.guardarModelo(
            Catastro.ModeloDescargado(casa: casa), en: actual)
        // Descargar el modelo también deja la ubicación en el
        // plano (dirección secundaria y entorno con alrededores),
        // para que se vea al volver al mapa de Roborock. Si el
        // entorno ya era de este inmueble no se toca: puede traer
        // la vivienda elegida.
        let entornoPrevio = actual["entorno"] as? [String: Any]
        if entornoPrevio?["referencia"] as? String != casa.referencia {
            plan["entorno"] = Catastro.entornoParaPlan(
                casa, modo: customPlanModoEntorno)
            if let direccion = casa.direccion {
                plan["direccion"] = direccion
                plan["location"] = direccion
            }
        }
        do { try savePlan(plan); return true } catch { return false }
    }

    var modeloCatastroDescargado: Catastro.ModeloDescargado? {
        _ = planVersion
        guard let plan = plans.customPlan() else { return nil }
        return Catastro.modeloGuardado(en: plan)
    }

    /// Guarda nombre, dirección secundaria y modo de la casa
    /// propia. Con `casa` resuelta (CartoCiudad + Catastro) el
    /// plano guarda además referencia, modelo bruto exterior con
    /// sus locales y la calle real; lo dibujado no se toca.
    func guardarCasaDireccion(
        nombre: String, direccion: String,
        casa: Catastro.CasaCompleta?,
        vivienda: Catastro.Vivienda?,
        modo: Catastro.ModoEntorno
    ) throws {
        guard plans.activePlan == "custom",
              let actual = plans.customPlan() else { return }
        let plan = Catastro.aplicarDireccionAPlan(
            actual, nombre: nombre, direccion: direccion,
            casa: casa, vivienda: vivienda, modo: modo)
        try savePlan(plan)
    }

    /// Las casas guardadas antes de que algo sustituyera la de este teléfono (un escaneo, el Mac, un archivo).
    var earlierHomes: [PlanStore.Earlier] {
        _ = planVersion
        return plans.earlierHomes()
    }

    /// Hace que una casa guardada vuelva a ser la casa de este teléfono, y la del ordenador enlazado.
    func restoreEarlier(_ home: PlanStore.Earlier) {
        do {
            let data = try plans.restore(home)
            reloadHome()
            sync.sendPlan(data)
            Haptics.shared.play("success")
            show(Banner(symbol: "clock.arrow.circlepath", text: String(localized: "\(home.name) is back", comment: "Aviso tras traer de vuelta una casa anterior; el marcador es su nombre"), tint: Theme.green))
        } catch {
            show(Banner(symbol: "exclamationmark.triangle.fill", text: String(localized: "Could not bring this home back", comment: "Aviso"), tint: Theme.red))
        }
    }

    func removeCustomPlan() {
        plans.removeCustom()
        reloadHome()
    }

    /// «Eliminar todo»: devuelve la app a como recién instalada. Borra
    /// casas y planos, dispositivos enlazados, sesiones y credenciales de
    /// todas las marcas en el llavero, el enlace con el Mac, ajustes y
    /// datos web. No toca las cuentas de las marcas ni sus aplicaciones
    /// oficiales: solo lo que esta app guardaba en este iPhone.
    func eliminarTodo() async {
        accesoIA.stop()
        await gestorProveedores.eliminarTodo()
        for servicio in hub.services { hub.disconnect(service: servicio.id) }
        #if SMART_LIFE
        signOut()
        #endif
        disconnectHomeKit()
        unpair()
        // Secretos del llavero, cuenta a cuenta (proveedores y enlace ya
        // salieron arriba; esto cubre también sesiones a medias).
        let servicio = Bundle.main.bundleIdentifier ?? "HouseControl"
        for cuenta in ["proveedores", "sync", "smartlife", "tuya-movil",
                       "homeassistant", "hue", "homebridge", "roborock", "tvs"] {
            KeychainSecretStore(service: servicio, account: cuenta).write(nil)
        }
        plans.borrarTodo()
        // Instantánea y cola de los widgets, en el contenedor compartido.
        if let grupo = SharedHome.groupContainer() {
            let fm = FileManager.default
            for url in (try? fm.contentsOfDirectory(at: grupo, includingPropertiesForKeys: nil)) ?? [] {
                try? fm.removeItem(at: url)
            }
        }
        // Ajustes propios fuera; el idioma del dispositivo se vuelve a
        // anotar para que «igual que el iPhone» siga funcionando.
        if let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        AppLanguage.noteDevice()
        // Estado guardado del panel web (localStorage y demás).
        await WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast)
        smartLifeConnected = false
        smartLifeAccount = ""
        smartLifeExpired = false
        settingsPath = []
        showSettings = false
        showEditor = false
        refreshConnections()
        reloadHome()
        showWelcome = true
    }

    /// El plano que muestra el teléfono ahora mismo, tal como está guardado: el propio del usuario, o una demostración de la app.
    var currentPlan: [String: Any]? {
        _ = planVersion
        if plans.activePlan == "custom", let plan = plans.customPlan() { return plan }
        let url = HomeWeb.assetRoot.appendingPathComponent("plans/\(plans.activePlan).json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// Guarda un plano editado como casa de este teléfono (una demostración se vuelve propia del usuario), lo muestra
    /// y se lo pasa al Mac.
    func savePlan(_ plan: [String: Any]) throws {
        let data = try PlanStore.encode(plan)
        _ = try PlanStore.validate(data)
        try plans.saveCustom(data: data)
        reloadHome()
        sync.sendPlan(data) // cuando el Mac no está, la siguiente sincronización lo envía
    }

    /// Empieza una casa nueva en este teléfono: una vacía con una habitación, o una copia de una distribución
    /// de demostración. El editor se abre sobre ella.
    func createHome(name: String, template: String?) {
        var plan = template.flatMap { id -> [String: Any]? in
            let url = HomeWeb.assetRoot.appendingPathComponent("plans/\(id).json")
            return (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        } ?? PlanEditor.blank(name: name)
        plan["name"] = name
        do {
            try savePlan(plan)
        } catch {
            show(Banner(symbol: "exclamationmark.triangle.fill", text: String(localized: "Could not create the home", comment: "Aviso"), tint: Theme.red))
            return
        }
        showSettings = false
        showNewHome = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            openEditor()
        }
    }

    /// Crea la casa desde la propuesta de habitaciones: el plano nace con las habitaciones
    /// aceptadas y sus luces y aires ya enlazados, se guarda como la casa de este teléfono
    /// (y viaja al ordenador emparejado) y el editor se abre encima para ajustarlo.
    /// Devuelve `false` si no se pudo guardar, para que la pantalla no se cierre.
    @discardableResult
    func crearCasaDesdePropuesta(nombre: String,
                                 habitaciones: [(nombre: String, dispositivos: [[String: Any]])]) -> Bool {
        let plan = PropuestaHabitaciones.crearPlano(
            nombre: Catastro.nombrePropio(nombre),
            habitaciones: habitaciones)
        do {
            try savePlan(plan)
        } catch {
            show(Banner(symbol: "exclamationmark.triangle.fill", text: String(localized: "Could not create the home", comment: "Aviso"), tint: Theme.red))
            return false
        }
        showSettings = false
        showNewHome = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            openEditor()
        }
        return true
    }

    /// Pide el plano actual a Roborock (solo cuando la persona lo pulsa, nunca en el
    /// sondeo): el mapa segmentado y los nombres de sus estancias, para enseñarlo y
    /// crear la casa con esa disposición.
    func importarPlanoRoborock() async throws -> RoborockService.MapaImportado {
        try await hub.roborock.importarMapa()
    }

    /// Crea la casa desde el plano importado de Roborock: las estancias aceptadas
    /// nacen en su sitio del mapa, con su contorno y su origen guardados, y el editor
    /// se abre encima para ajustarlo. Devuelve `false` si no se pudo guardar.
    @discardableResult
    func crearCasaDesdePlanoRoborock(nombre: String,
                                     habitaciones: [PropuestaHabitaciones.HabitacionConPlano]) -> Bool {
        var plan = PropuestaHabitaciones.crearPlano(nombre: nombre, habitacionesConPlano: habitaciones)
        // La ubicación indicada (dirección, entorno Catastro/
        // CartoCiudad con alrededores y modelo descargado) es de
        // este inmueble y sobrevive a crear la casa desde el
        // mapa del robot; sin esto desaparecía al confirmar.
        if let anterior = plans.customPlan() {
            for clave in ["direccion", "location", "entorno",
                          "modeloCatastro", "building"] {
                if let valor = anterior[clave] { plan[clave] = valor }
            }
        }
        do {
            try savePlan(plan)
        } catch {
            show(Banner(symbol: "exclamationmark.triangle.fill", text: String(localized: "Could not create the home", comment: "Aviso"), tint: Theme.red))
            return false
        }
        showSettings = false
        showNewHome = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            openEditor()
        }
        return true
    }

    /// Añade el contorno catastral como base del plano sin pisar lo
    /// dibujado: con casa propia entra como estancia al este; sin ella,
    /// nace la casa con ese contorno. Devuelve si se guardó.
    @discardableResult
    func aplicarContornoCatastral(
        _ casa: Catastro.CasaCompleta, nombre: String? = nil,
        vivienda: Catastro.Vivienda? = nil
    ) -> Bool {
        let actual = plans.hasCustomPlan ? plans.customPlan() : nil
        // Nombre propio editable, nunca la dirección ni la
        // referencia: esas quedan como dato secundario en el plano.
        guard let plan = Catastro.planoConContorno(
            actual: actual,
            nombre: Catastro.nombrePropio(
                nombre ?? customPlanName,
                direccion: casa.direccion,
                referencia: casa.referencia),
            casa: casa, vivienda: vivienda) else { return false }
        do {
            try savePlan(plan)
            return true
        } catch {
            return false
        }
    }

    /// Crea el plano desde la propuesta de Casa completa: habitaciones
    /// repartidas dentro del contorno público y el editor abierto
    /// encima para corregir detalles, no dibujar desde cero.
    @discardableResult
    func aplicarPropuestaCatastral(_ casa: Catastro.CasaCompleta,
                                   habitaciones: [String],
                                   superficieVivienda: Double?,
                                   nombre: String? = nil,
                                   vivienda: Catastro.Vivienda? = nil,
                                   forma: Catastro.FormaPasillo = .automatica) -> Bool {
        let actual = plans.hasCustomPlan ? plans.customPlan() : nil
        guard let plan = Catastro.planoConPropuesta(
            actual: actual,
            nombre: Catastro.nombrePropio(
                nombre ?? customPlanName,
                direccion: casa.direccion,
                referencia: casa.referencia),
            casa: casa, habitaciones: habitaciones,
            superficieVivienda: superficieVivienda,
            vivienda: vivienda, forma: forma) else { return false }
        do {
            try savePlan(plan)
        } catch {
            return false
        }
        showSettings = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            openEditor()
        }
        return true
    }

    // MARK: - Editor

    /// `section` («light:<id>», «connections»…) abre el editor en ese dispositivo o pantalla.
    func openEditor(section: String? = nil) {
        editorSection = section
        if let section, let editorWeb { editorWeb.call("openSection", section) }
        if editorWeb == nil {
            let web = HomeWeb(persistent: (ProcessInfo.processInfo.environment["HOUSE_DATA_DIR"] ?? "").isEmpty, mode: "editor")
            web.onMessage = { [weak self, weak web] message in
                guard let self, let web else { return }
                self.handleEditor(message, web)
            }
            web.load { [weak self] in self?.editorBoot() ?? [:] }
            editorWeb = web
        }
        showSettings = false
        showEditor = true
    }

    /// Se llama una vez que la pantalla del editor se ha ido.
    func editorClosed() {
        editorWeb?.detach()
        editorWeb = nil
        editorSheet = nil
    }

    private func editorBoot() -> [String: Any] {
        var boot = plans.bootPayload()
        if boot["config"] == nil, let plan = currentPlan { boot["config"] = plan }
        #if SMART_LIFE
        boot["smartLife"] = hub.smartLife?.smartLifeInfo
        boot["tuya"] = hub.smartLife?.tuyaInfo
        #endif
        boot["services"] = hub.servicesInfo
        if let section = editorSection ?? ProcessInfo.processInfo.environment["HOUSE_OPEN_EDITOR"] { boot["section"] = section }
        return boot
    }
    /// Dónde se abre el editor la próxima vez que carga (ver openEditor(section:)).
    private var editorSection: String?

    private func handleEditor(_ message: [String: Any], _ web: HomeWeb) {
        switch message["type"] as? String {
        case "close":
            showEditor = false
        case "haptic":
            Haptics.shared.play(message["kind"] as? String ?? "light")
        case "openConnection":
            let service = message["service"] as? String ?? ""
            if service == "homekit" {
                // Apple Home no tiene pantalla propia: iOS pide acceso, Ajustes lo concede.
                switch homeKit {
                case .off: connectHomeKit()
                case .denied: if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                default: show(Banner(symbol: "homekit", text: String(localized: "Apple Home is connected", comment: "Aviso")))
                }
            } else {
                editorSheet = SettingsRoute(service: service)
            }
        case "savePlan":
            guard let config = message["config"] as? [String: Any] else { return }
            do {
                try savePlan(config)
                Haptics.shared.play("success")
                web.reply(to: message, ["ok": true])
            } catch {
                web.reply(to: message, ["error": error.localizedDescription])
            }
        case "importPlan":
            editorPending = message
            editorImporting = true
        case "exportPlan":
            guard let config = message["config"] as? [String: Any], let data = try? PlanStore.encode(config) else { return }
            editorPending = message
            editorExport = PlanFile(data: data, name: config["name"] as? String ?? "Home")
        default:
            handleService(message) { web.reply(to: message, $0) }
        }
    }

    /// El archivo elegido para el «Importar…» del editor (nil: cancelado).
    func editorImported(_ result: Result<URL, Error>?) {
        guard let message = editorPending, let web = editorWeb else { return }
        editorPending = nil
        guard case .success(let url) = result else {
            web.reply(to: message, ["cancelled": true])
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            web.reply(to: message, ["error": String(localized: "This file is not a floor plan.", comment: "Error mostrado en el editor tras importar un archivo")])
            return
        }
        web.reply(to: message, ["config": json])
    }

    func editorExported(_ ok: Bool) {
        guard let message = editorPending else { return }
        editorPending = nil
        editorExport = nil
        editorWeb?.reply(to: message, ok ? ["ok": true] : ["cancelled": true])
    }

    /// Se cerró una pantalla de conexión abierta desde el editor: las listas del editor siguen.
    func editorSheetClosed() {
        editorWeb?.call("servicesChanged", hub.servicesInfo)
    }

    /// Qué pide el editor web a las plataformas; las mismas llamadas que responde el Mac.
    private func handleService(_ message: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        switch message["type"] as? String {
        case "services.info":
            reply(hub.servicesInfo)
        case "devices.all":
            Task { @MainActor in
                let (devices, errors) = await hub.allDevices()
                reply(["devices": devices, "errors": errors])
            }
        case "services.discover":
            let service = message["service"] as? String ?? ""
            Task { @MainActor in
                let found = switch service {
                case "hue": await ServiceDiscovery.hueBridges()
                case "homebridge": await ServiceDiscovery.homebridges()
                case "tv": await hub.tvs.discover()
                default: await ServiceDiscovery.homeAssistants()
                }
                reply(["found": found])
            }
        case "homeassistant.connect":
            Task { @MainActor in
                do {
                    try await connectHomeAssistant(url: message["url"] as? String ?? "", token: message["token"] as? String ?? "")
                    reply(hub.servicesInfo)
                } catch {
                    reply(["error": error.localizedDescription])
                }
            }
        case "hue.pair":
            Task { @MainActor in
                do {
                    if try await pairHue(host: message["host"] as? String ?? "", bridgeId: message["bridgeId"] as? String,
                                         name: message["name"] as? String) {
                        reply(hub.servicesInfo)
                    } else {
                        reply(["waiting": true])
                    }
                } catch {
                    reply(["error": error.localizedDescription])
                }
            }
        case "homebridge.connect":
            Task { @MainActor in
                do {
                    try await connectHomebridge(url: message["url"] as? String ?? "", username: message["username"] as? String ?? "",
                                                password: message["password"] as? String ?? "", code: message["code"] as? String)
                    reply(hub.servicesInfo)
                } catch is HomebridgeService.CodeRequired {
                    reply(["needsCode": true])
                } catch {
                    reply(["error": error.localizedDescription])
                }
            }
        case "roborock.requestCode":
            Task { @MainActor in
                do {
                    try await requestRoborockCode(email: message["email"] as? String ?? "")
                    reply(["sent": true])
                } catch {
                    reply(["error": error.localizedDescription])
                }
            }
        case "roborock.connect":
            Task { @MainActor in
                do {
                    try await connectRoborock(email: message["email"] as? String ?? "", code: message["code"] as? String ?? "")
                    reply(hub.servicesInfo)
                } catch {
                    reply(["error": error.localizedDescription])
                }
            }
        case "service.disconnect":
            disconnect(service: message["service"] as? String ?? "")
            reply(hub.servicesInfo)
        case let name? where name.hasPrefix("tv."):
            Task { @MainActor in
                do {
                    guard let answer = try await hub.handleTV(name, message) else { return }
                    if name == "tv.code" || (name == "tv.pair" && !hub.tvs.isPairing) { Haptics.shared.play("success") }
                    if name != "tv.discover" { connectionsChanged() }
                    reply(answer)
                } catch {
                    reply(["error": error.localizedDescription])
                }
            }
        #if SMART_LIFE
        case "smartlife.begin":
            Task { @MainActor in
                do {
                    let login = try await beginLogin(userCode: message["userCode"] as? String ?? "")
                    let png = QRCode.png(for: login.qrContent).map { "data:image/png;base64,\($0.base64EncodedString())" }
                    reply(["token": login.token, "qr": png ?? ""])
                } catch {
                    reply(["error": error.localizedDescription])
                }
            }
        case "smartlife.poll":
            Task { @MainActor in
                let done = await finishLogin(token: message["token"] as? String ?? "", userCode: message["userCode"] as? String ?? "")
                reply(["connected": done, "info": smartLife.smartLifeInfo])
            }
        case "smartlife.signOut":
            signOut()
            reply(smartLife.smartLifeInfo)
        case "smartlife.scenes":
            Task { @MainActor in
                do { reply(["scenes": try await smartLife.smartLifeScenes()]) } catch { reply(["error": error.localizedDescription]) }
            }
        case "tuya.devices":
            Task { @MainActor in
                do { reply(["devices": try await smartLife.listDevices()]) } catch { reply(["error": error.localizedDescription]) }
            }
        case "tuya.save":
            do {
                try smartLife.saveTuya(accessId: message["accessId"] as? String ?? "", accessSecret: message["accessSecret"] as? String ?? "",
                                 region: message["region"] as? String ?? "eu")
                reply(smartLife.tuyaInfo)
            } catch {
                reply(["error": error.localizedDescription])
            }
        #endif
        default:
            break
        }
    }

    // MARK: - Dispositivos (enlazar sin el editor)

    /// Cada dispositivo de cada plataforma conectada, más qué salió mal con las que
    /// no se pudieron preguntar.
    func allDevices() async -> (devices: [[String: Any]], errors: [String: String]) {
        await hub.allDevices()
    }

    /// Aplica una edición al plano actual y lo guarda.
    func editPlan(_ change: (inout PlanEditor) -> Void) {
        guard let plan = currentPlan else { return }
        var editor = PlanEditor(plan: plan)
        change(&editor)
        do {
            try savePlan(editor.plan)
        } catch {
            show(Banner(symbol: "exclamationmark.triangle.fill", text: String(localized: "Could not save the floor plan", comment: "Aviso"), tint: Theme.red))
        }
    }

    // MARK: - Acciones rápidas

    private func runQuickAction(_ id: String, title: String) {
        guard let action = QuickAction.action(for: id) else { return }
        showSettings = false
        if pageReady { run(action, title: title) } else { pendingQuick.append((action, title)) }
    }

    /// Ejecuta una acción del menú del icono a través del panel, que la envía a los dispositivos.
    private func run(_ action: HomeAction, title: String) {
        guard let data = try? JSONEncoder().encode(action),
              let dict = try? JSONSerialization.jsonObject(with: data) else { return }
        web.call("widget", [dict])
        Haptics.shared.play("medium")
        show(Banner(symbol: action.kind == .scene ? "sparkles" : "checkmark.circle.fill", text: title))
    }

    /// Un aire acondicionado cuyo temporizador se agotó mientras la app no estaba, apagado desde su notificación.
    /// Al dispositivo se le dice al momento; el panel se entera como un estado informado.
    private func switchOffAC(_ id: String, state: [String: Any]) async {
        var full = state
        full["on"] = false
        let message: [String: Any] = ["kind": "ac", "id": id, "patch": ["on": false], "state": full]
        let reply: [String: Any] = await withCheckedContinuation { done in
            hub.command(message) { done.resume(returning: $0) }
        }
        guard reply["error"] == nil else { return }
        web.call("applyRemote", ["acs": [id: ["on": false]]])
    }

    // MARK: - Sincronización con el Mac

    /// Un enlace `housecontrol://pair?…`, desde la cámara, el portapapeles u otra app, o
    /// `housecontrol://open?device=…` desde un widget, `housecontrol://open?screen=editor|settings`
    /// desde un enlace (el propio control House Control ejecuta `OpenHouseControlIntent`).
    @discardableResult
    func open(_ url: URL) -> Bool {
        // Vuelta de la autorización de Aqara o SmartThings en el
        // navegador: se completa sola, sin copiar el código.
        if url.scheme == SyncPairing.scheme,
           url.host == "aqara" || url.host == "smartthings" {
            Task { await gestorProveedores.procesarRetornoOAuth(url) }
            return true
        }
        if url.scheme == SyncPairing.scheme, url.host == "open" {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let screen = query.first(where: { $0.name == "screen" })?.value.flatMap(AppScreen.init(rawValue:)),
               screen != .home {
                open(screen)
                return true
            }
            showSettings = false
            let device = query.first { $0.name == "device" }?.value
            if let device {
                if pageReady { web.call("openDevice", device) } else { pendingDevice = device }
            }
            return true
        }
        guard let pairing = SyncPairing(link: url.absoluteString) else { return false }
        pair(pairing)
        return true
    }

    /// La pantalla que pidió el control House Control (o Atajos). Las hojas de bienvenida y casa nueva
    /// van primero: entonces la app simplemente se abre.
    func open(_ screen: AppScreen) {
        guard !showWelcome, !showNewHome else { return }
        switch screen {
        case .home:
            showSettings = false
        case .editor:
            openEditor()
        case .settings:
            guard !showEditor else { return }
            settingsPath = []
            showSettings = true
        }
    }

    func pair(_ pairing: SyncPairing) {
        sync.pair(pairing)
        macName = pairing.name
        UserDefaults.standard.set(true, forKey: "welcomed")
        Haptics.shared.play("success")
        if active { sync.start() }
    }

    func unpair() {
        sync.unpair()
        syncedRevision = nil
        planChoice = nil
        macName = nil
        lastSync = nil
        suggestedUserCode = ""
        UserDefaults.standard.removeObject(forKey: "lastSync")
    }

    func syncNow() { sync.refresh() }

    /// La revisión del plano en la que este teléfono y el Mac coincidieron por última vez: dice qué lado lo cambió.
    private var syncedRevision: String? {
        get { UserDefaults.standard.string(forKey: "syncedPlanRevision") }
        set { UserDefaults.standard.set(newValue, forKey: "syncedPlanRevision") }
    }

    private func received(_ state: SyncState) {
        macName = state.macName
        lastSync = Date()
        UserDefaults.standard.set(lastSync, forKey: "lastSync")
        suggestedUserCode = state.userCode
        if let shared = state.connections, hub.adoptConnections(shared) {
            refreshConnections()
            reloadLinks()
            startPolling()
        }
        // Lo que este teléfono conectó (o desconectó) desde entonces va en el otro sentido.
        sync.sendConnections(hub.shareableConnections, userCode: smartLifeUserCode)
        sendCatalog()
        reconcilePlan(with: state)
    }

    /// Decide en qué sentido va el plano: hacia el lado que no lo cambió desde que los
    /// dos coincidieron por última vez. Cuando ambos lo hicieron, elige el usuario.
    private func reconcilePlan(with state: SyncState) {
        let local = plans.customPlanRevision
        let remote = state.revision
        if let local, local == remote {
            syncedRevision = local
            planChoice = nil
            return
        }
        guard let local, let localData = try? Data(contentsOf: plans.customPlanURL) else {
            // Nada propio: el plano del Mac, si tiene uno, es la casa.
            if !remote.isEmpty { adopt(state) }
            return
        }
        if remote.isEmpty || remote == syncedRevision {
            // Solo este teléfono lo cambió (o el Mac aún no tiene ninguno): el Mac toma el nuestro.
            sync.sendPlan(localData)
        } else if local == syncedRevision {
            adopt(state)
        } else if let macPlan = state.plan {
            let unnamed = String(localized: "Home", comment: "Nombre de un plano que no tiene ninguno (mostrado entre comillas)")
            let theirs = (try? PlanStore.validate(macPlan))?["name"] as? String ?? unnamed
            planChoice = PlanChoice(macName: state.macName, macPlanName: theirs,
                                    phonePlanName: plans.customPlanName ?? unnamed, macPlan: macPlan)
        }
    }

    /// Toma el plano del Mac como casa de este teléfono.
    private func adopt(_ state: SyncState) {
        guard let data = state.plan, (try? PlanStore.validate(data)) != nil else { return }
        // El primer plano del Mac se vuelve la casa de este teléfono; los siguientes solo la sustituyen
        // (quien cambió a un plano de demostración se queda ahí).
        let first = !plans.hasCustomPlan
        do {
            try plans.saveCustom(data: data, select: first || plans.activePlan == "custom")
        } catch {
            show(Banner(symbol: "exclamationmark.triangle.fill", text: String(localized: "Could not save the floor plan", comment: "Aviso"), tint: Theme.red))
            return
        }
        syncedRevision = PlanStore.revision(of: data)
        reloadHome()
        editorWeb?.call("planArrived", plans.customPlan() ?? [:], state.macName)
        Haptics.shared.play("success")
        show(Banner(symbol: "arrow.triangle.2.circlepath",
                    text: first ? plans.customPlanName.map { String(localized: "\($0) arrived from \(state.macName)", comment: "Aviso: el primer plano vino del ordenador enlazado; los marcadores son los nombres de la casa y del ordenador") }
                                    ?? String(localized: "Your home arrived from \(state.macName)", comment: "Aviso: el primer plano vino del ordenador enlazado; el marcador es el nombre del ordenador")
                                : String(localized: "Updated from \(state.macName)", comment: "Aviso: el plano cambió en el ordenador enlazado; el marcador es su nombre")))
    }

    /// La respuesta a un `PlanChoice`.
    func resolvePlanChoice(keepPhone: Bool) {
        guard let choice = planChoice else { return }
        planChoice = nil
        if keepPhone {
            if let data = try? Data(contentsOf: plans.customPlanURL), sync.sendPlan(data) {
                show(Banner(symbol: "arrow.up.circle.fill", text: String(localized: "Sent to \(choice.macName)", comment: "Aviso: el plano de este dispositivo fue al ordenador enlazado; el marcador es su nombre")))
            } else {
                // La próxima vez que el Mac muestre este plano sin cambios, el nuestro pasa.
                syncedRevision = PlanStore.revision(of: choice.macPlan)
                show(Banner(symbol: "exclamationmark.triangle.fill", text: String(localized: "\(choice.macName) is not connected; it gets your plan next time", comment: "Aviso; el marcador es el nombre del ordenador enlazado"),
                            tint: Theme.warm))
            }
        } else {
            adopt(SyncState(macName: choice.macName, revision: PlanStore.revision(of: choice.macPlan), plan: choice.macPlan,
                            userCode: suggestedUserCode, smartLifeConnected: false))
        }
    }

    // MARK: - Smart Life

    /// El User Code de la cuenta Smart Life, para el Mac (vacío sin Smart Life).
    var smartLifeUserCode: String {
        #if SMART_LIFE
        hub.smartLife?.userCode ?? ""
        #else
        ""
        #endif
    }

    #if SMART_LIFE
    /// Siempre ahí en las compilaciones que incluyen Smart Life.
    private var smartLife: SmartLifePlatform { hub.smartLife! }

    /// Login principal en este iPhone: usuario y contraseña, código solo
    /// si Tuya exige MFA. Pasa por el gestor para adoptar el proveedor
    /// en el listado unificado al momento.
    func conectarSmartLife(
        usuario: String, contrasena: String, pais: String,
        app: String, codigo: String? = nil
    ) async throws -> PasoConexion {
        let paso = try await gestorProveedores.conectarTuya(
            usuario: usuario, contrasena: contrasena, pais: pais,
            app: app, codigo: codigo)
        if paso == .conectado {
            smartLifeConnected = smartLife.isSmartLifeConnected
            smartLifeAccount = smartLife.account
            smartLifeExpired = false
            sync.sendConnections(hub.shareableConnections,
                                 userCode: smartLifeUserCode)
            editorWeb?.call("servicesChanged", hub.servicesInfo)
            Haptics.shared.play("success")
            startPolling()
        }
        return paso
    }

    /// Usuario, país y aplicación guardados del último login, o el
    /// prefijo del locale para prerrellenar el formulario.
    var smartLifeLoginGuardado: [String: String] {
        gestorProveedores.resumenConfiguracion(.tuya)
    }

    /// QR secundario (solo tiene sentido mostrando el código en otra
    /// pantalla); en el iPhone la vía principal es usuario y contraseña.
    func beginLogin(userCode: String) async throws -> (token: String, qrContent: String) {
        try await smartLife.beginLogin(userCode: userCode)
    }

    /// True una vez que el inicio se confirmó en la app Smart Life.
    func finishLogin(token: String, userCode: String) async -> Bool {
        guard await smartLife.finishLogin(token: token, userCode: userCode) else { return false }
        // El QR no pasa por conectarTuya: sin adoptar el proveedor
        // en el gestor, la cuenta constaba conectada pero sus casas
        // no aparecían ni en el desplegable ni en «Casas y
        // dispositivos».
        _ = await gestorProveedores.adoptarTuyaTrasLogin()
        smartLifeConnected = smartLife.isSmartLifeConnected
        smartLifeAccount = smartLife.account
        sync.showQR(nil)
        sync.sendConnections(hub.shareableConnections, userCode: smartLifeUserCode)
        editorWeb?.call("servicesChanged", hub.servicesInfo)
        Haptics.shared.play("success")
        startPolling()
        return true
    }

    /// Pide al Mac enlazado que muestre el código de inicio; false cuando no está conectado.
    func showOnMac(_ qrContent: String?) -> Bool { sync.showQR(qrContent) }

    func signOut() {
        if !cerrandoSmartLife {
            cerrandoSmartLife = true
            Task { @MainActor [weak self] in
                await self?.gestorProveedores.desconectar(marca: .tuya)
                self?.cerrandoSmartLife = false
            }
        }
        smartLife.signOut()
        smartLifeConnected = false
        smartLifeAccount = ""
        smartLifeExpired = false
        pollTimer?.invalidate()
        pollTimer = nil
    }
    #endif

    // MARK: - Home Assistant, Hue, Homebridge, Roborock, Apple Home

    func connectHomeAssistant(url: String, token: String) async throws {
        try await hub.connectHomeAssistant(url: url, token: token)
        connectionsChanged()
        Haptics.shared.play("success")
    }

    /// True una vez enlazado; false mientras nadie haya pulsado aún el botón del puente.
    func pairHue(host: String, bridgeId: String?, name: String?) async throws -> Bool {
        do {
            try await hub.pairHue(host: host, bridgeId: bridgeId, name: name)
        } catch is HueService.ButtonNotPressed {
            return false
        }
        connectionsChanged()
        Haptics.shared.play("success")
        return true
    }

    /// Lanza `HomebridgeService.CodeRequired` cuando la cuenta pide un código de dos factores.
    func connectHomebridge(url: String, username: String, password: String, code: String?) async throws {
        try await hub.connectHomebridge(url: url, username: username, password: password, code: code)
        connectionsChanged()
        Haptics.shared.play("success")
    }

    /// Pide a Roborock que envíe por correo un código de inicio a la dirección de la cuenta.
    func requestRoborockCode(email: String) async throws {
        try await hub.roborockRequestCode(email: email)
    }

    /// Inicia sesión en Roborock con el código enviado por correo.
    func connectRoborock(email: String, code: String) async throws {
        try await hub.connectRoborock(email: email, code: code)
        connectionsChanged()
        Haptics.shared.play("success")
    }

    func disconnect(service: String) {
        if let marca = ProviderID(rawValue: service), marca != .tuya {
            Task { @MainActor in
                await gestorProveedores.desconectar(marca: marca)
                connectionsChanged()
            }
            return
        }
        hub.disconnect(service: service)
        connectionsChanged()
    }

    /// Una plataforma se conectó o desconectó aquí: leer los dispositivos otra vez, decírselo al Mac.
    private func connectionsChanged() {
        refreshConnections()
        reloadLinks()
        startPolling()
        poll()
        sync.sendConnections(hub.shareableConnections, userCode: smartLifeUserCode)
        editorWeb?.call("servicesChanged", hub.servicesInfo)
    }

    var homeAssistantInfo: [String: Any] { hub.homeAssistant.info }

    /// True cuando se pueden enlazar los dispositivos de al menos una plataforma.
    var hasAnyConnection: Bool {
        if case .ready = homeKit { return true }
        return smartLifeConnected || homeAssistantName != nil || hueName != nil || homebridgeName != nil || roborockName != nil
            || gestorProveedores.algunaConectada
    }
    var hueInfo: [String: Any] { hub.hue.info }
    var homebridgeInfo: [String: Any] { hub.homebridge.info }
    var roborockInfo: [String: Any] { hub.roborock.info }
    /// Cuántos televisores están enlazados (aquí o en el Mac enlazado).
    var tvCount: Int { hub.tvs.records.count }

    private func refreshConnections() {
        let ha = hub.homeAssistant.info
        homeAssistantName = ha["connected"] as? Bool == true ? (ha["name"] as? String ?? "Home Assistant") : nil
        let hue = hub.hue.info
        hueName = hue["connected"] as? Bool == true ? (hue["name"] as? String ?? "Hue Bridge") : nil
        let homebridge = hub.homebridge.info
        homebridgeName = homebridge["connected"] as? Bool == true ? (homebridge["name"] as? String ?? "Homebridge") : nil
        homebridgeExpired = homebridge["expired"] as? Bool == true
        let roborock = hub.roborock.info
        roborockName = roborock["connected"] as? Bool == true
            ? [roborock["nickname"], roborock["email"]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? "Roborock" : nil
        roborockNeedsSignIn = roborock["needsSignIn"] as? Bool == true
        let info = homeKitService.info
        if !homeKitService.isEnabled {
            homeKit = .off
        } else if homeKitService.isDenied {
            homeKit = .denied
        } else if info["connected"] as? Bool == true {
            homeKit = .ready(homes: info["homes"] as? [String] ?? [], accessories: info["accessories"] as? Int ?? 0)
        } else {
            homeKit = .waiting
        }
        linkedDevices = hub.linkedDeviceCount
    }

    /// Activa Apple Home: iOS pide permiso la primera vez.
    func connectHomeKit() {
        homeKit = .waiting
        Task { @MainActor in
            await homeKitService.enable()
            refreshConnections()
            sendCatalog()
            startPolling()
            editorWeb?.call("servicesChanged", hub.servicesInfo)
            if case .ready = homeKit { Haptics.shared.play("success") }
        }
    }

    func disconnectHomeKit() {
        homeKitService.disconnect()
        sync.sendCatalog([])
        refreshConnections()
    }

    /// El Mac no puede ver Apple Home, así que este teléfono le dice qué hay, para el editor.
    private func sendCatalog() {
        guard homeKitService.isConnected, sync.isPaired else { return }
        Task { @MainActor in
            guard let devices = try? await homeKitService.devices() else { return }
            sync.sendCatalog(devices.map { $0.dictionary(service: "homekit") })
        }
    }

    // MARK: - Bienvenida, avisos

    enum WelcomeChoice { case setUpHere, pair, demo }

    func finishWelcome(_ choice: WelcomeChoice) {
        UserDefaults.standard.set(true, forKey: "welcomed")
        showWelcome = false
        guard choice != .demo else { return }
        if choice == .pair { settingsPath = [.pairing] }
        // Una hoja tiene que haberse ido antes de que la siguiente pueda subir. «Configurar mi casa» abre
        // conectar primero: las cuentas conectadas ya saben las habitaciones, y la casa a
        // mano queda como alternativa visible dentro de esa misma pantalla.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            if choice == .pair { showSettings = true } else { showNewHome = true }
        }
    }

    func show(_ new: Banner) {
        bannerTask?.cancel()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) { banner = new }
        bannerTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { banner = nil }
        }
    }
}

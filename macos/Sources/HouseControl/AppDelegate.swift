import AppKit
import WebKit
import UniformTypeIdentifiers
import HouseCore
import HouseSmartLife
import HouseProviders
import HouseProvidersBridge

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let plans = PlanStore()
    /// Proveedores directos (Aqara, Tapo, Xiaomi, Ring, SmartThings,
    /// 4HEAT, Ariston NET y Tuya): credenciales en el archivo privado de
    /// conexiones y organización de casas sin secretos, junto al plano.
    private lazy var gestorProveedores = GestorProveedoresDirectos(
        almacen: AlmacenSeguroEnSecretStore(
            secreto: FileSecretStore(
                url: plans.directory.appendingPathComponent("proveedores.json"))),
        organizacionURL: plans.directory.appendingPathComponent(
            "casas-proveedores.json"))
    /// El lado Smart Life / Tuya: enlaces de dispositivos, comandos y estado.
    private lazy var hub = DeviceHub(
        directory: plans.directory, cloud: SmartLifePlatform.init,
        serviciosExtra: gestorProveedores.serviciosParaHub())
    /// Smart Life siempre forma parte de la aplicación de Mac.
    private var smartLife: SmartLifePlatform { hub.smartLife! }
    /// Entrega el plano a los iPhone emparejados en la red local.
    private lazy var sync = SyncServer(store: FileSecretStore(url: plans.directory.appendingPathComponent("sync.json")))
    private var island: IslandController?
    private var pairingWindow: QRWindowController?
    private var loginWindow: QRWindowController?
    private var loginWindowExpiry: DispatchWorkItem?
    private var statusItem: NSStatusItem!
    private var panel: PanelController!
    private var editor: EditorController?
    /// Dónde se abre una ventana nueva del editor («service:hue», …), cuando Ajustes pidió una conexión.
    private var editorSection: String?
    private var settings: SettingsWindowController?
    private var pollTimer: Timer?
    private var proveedoresTimer: Timer?
    /// Acceso IA: el enlace privado que usa un asistente de IA para controlar la casa.
    private lazy var agent: AgentController = {
        let agent = AgentController(plans: plans, panel: { [unowned self] in self.panel.host }, reloadAll: { [unowned self] in
            self.reloadAll()
            self.editor?.host.load()
        })
        agent.onLiveChange = { [weak self] live in
            guard let self else { return }
            self.panel.host.call("agentLive", live)
            self.refreshStatusIcon()
            self.refreshSettings()
        }
        return agent
    }()
    private var lastSummary: [String: Any] = [:]
    /// El código de usuario de Smart Life con el que entró un iPhone emparejado, para no teclearlo aquí.
    private var phoneUserCode = ""
    /// Widgets de escritorio y controles del Centro de control: qué muestran y qué pidieron.
    private let widgets = WidgetBridge()

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        stopTunnelOnSignals()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = symbol("house.fill")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "House Control"
        }

        let host = WebHost(mode: "panel", transparent: true) { [unowned self] in self.bootPayload() }
        host.onMessage = { [weak self, unowned host] message in self?.handle(message, from: host) }
        panel = PanelController(host: host)
        panel.onVisibilityChange = { [weak self] visible in self?.setPolling(visible) }
        hub.onStale = { [weak self] in self?.poll() }
        // Tuya generalizado en el gestor, reutilizando la sesión Smart
        // Life de este Mac; desconectarlo cierra esa sesión de verdad.
        gestorProveedores.anadirProveedorTuya(
            smartLife.proveedorDirecto(),
            desconectar: { [weak self] in
                guard let self else { return }
                smartLife.signOut()
                connectionsChanged()
                editor?.host.call("smartLifeChanged", smartLife.smartLifeInfo)
                editor?.host.call("servicesChanged", hub.servicesInfo)
            },
            conectar: { [weak self] usuario, contrasena, pais, app, codigo in
                guard let self else {
                    return .necesitaClaves(detalle: "House Control se "
                        + "está cerrando; vuelve a abrirlo e inténtalo.")
                }
                do {
                    try await smartLife.conectarConContrasena(
                        usuario: usuario, contrasena: contrasena,
                        pais: pais,
                        app: TuyaApp(rawValue: app) ?? .smartLife,
                        codigo: codigo)
                    connectionsChanged()
                    editor?.host.call("smartLifeChanged",
                                      smartLife.smartLifeInfo)
                    editor?.host.call("servicesChanged", hub.servicesInfo)
                    return .conectado
                } catch ErrorTuyaMovil.necesitaCodigoMFA {
                    return .necesitaCodigo(detalle:
                        "Tuya pide un código de verificación para esta "
                        + "cuenta. Introdúcelo y confirma; no se pide "
                        + "en bucle.")
                } catch let error as ErrorTuyaMovil {
                    if case .faltaIdentidad = error {
                        return .necesitaClaves(
                            detalle: error.localizedDescription)
                    }
                    throw error
                }
            })
        // Smart Life dejó de aceptar la sesión de este Mac, o volvió a aceptarla tras entrar de nuevo.
        smartLife.onSmartLifeExpiredChange = { [weak self] _ in
            guard let self else { return }
            self.refreshSettings()
            self.editor?.host.call("smartLifeChanged", self.smartLife.smartLifeInfo)
            self.editor?.host.call("servicesChanged", self.hub.servicesInfo)
        }
        widgets.onActions = { [weak self] run, adopt in
            guard let self else { return }
            if !run.isEmpty { self.panel.host.call("widget", run) }
            if let adopt { self.panel.host.call("adopt", adopt) }
        }
        reloadLinks()
        host.load()
        startSync()
        // Autoconexión de proveedores directos en paralelo; una marca que
        // necesite código, QR o claves deja su estado en Ajustes y no
        // bloquea a las demás. Después, sondeo prudente por marca.
        Task { @MainActor [weak self] in
            guard let self else { return }
            await gestorProveedores.arrancar()
            refreshSettings()
            editor?.host.call("servicesChanged", hub.servicesInfo)
        }
        proveedoresTimer = Timer.scheduledTimer(
            withTimeInterval: 60, repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { @MainActor in
                    await self.gestorProveedores.sondearSiToca()
                    self.refreshSettings()
                }
            }
        }
        if islandEnabled { showIsland() }
        LoginItem.followMove()

        // HOUSE_SNAPSHOT_DIR=<carpeta> escribe ahí panel.png e island.png (y settings.png) unos segundos
        // tras arrancar: un vistazo a la interfaz sin pantalla (ver HOUSE_RENDER_HIDDEN).
        if let folder = ProcessInfo.processInfo.environment["HOUSE_SNAPSHOT_DIR"] {
            let directory = URL(fileURLWithPath: folder, isDirectory: true)
            let delay = Double(ProcessInfo.processInfo.environment["HOUSE_SNAPSHOT_DELAY"] ?? "") ?? 6
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.panel.host.snapshot(to: directory.appendingPathComponent("panel.png"))
                self?.island?.host.snapshot(to: directory.appendingPathComponent("island.png"))
                self?.settings?.snapshot(to: directory.appendingPathComponent("settings.png"))
            }
        }
        if let folder = ProcessInfo.processInfo.environment["HOUSE_EVAL_DIR"] {
            watchShellCommands(in: URL(fileURLWithPath: folder, isDirectory: true))
        }
        if ProcessInfo.processInfo.environment["HOUSE_OPEN_PAIRING"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.pairPhone() }
        }
        if let pane = ProcessInfo.processInfo.environment["HOUSE_OPEN_SETTINGS"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showSettings(pane: pane.isEmpty || pane == "1" ? nil : pane) }
        }
        if ProcessInfo.processInfo.environment["HOUSE_OPEN_EDITOR"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.openEditor() }
        }
        if let open = ProcessInfo.processInfo.environment["HOUSE_OPEN_AGENT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.openAgent()
                if open == "start" { self?.agent.start() }
            }
        }
        if ProcessInfo.processInfo.environment["HOUSE_OPEN_ON_LAUNCH"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.togglePanel() }
        }
    }

    /// `housecontrol://open[?device=…]`: un clic en un widget abre el panel (en esa lámpara, aire o habitación).
    func application(_ application: NSApplication, open urls: [URL]) {
        // Vuelta de la autorización de Aqara o SmartThings en el
        // navegador: se completa sola, sin copiar el código.
        if let retorno = urls.first(where: {
            $0.scheme == SyncPairing.scheme
                && ($0.host == "aqara" || $0.host == "smartthings")
        }) {
            Task { @MainActor in
                await gestorProveedores.procesarRetornoOAuth(retorno)
            }
            return
        }
        guard let url = urls.first, url.scheme == SyncPairing.scheme, url.host == "open" else { return }
        if !panel.isVisible { togglePanel() }
        if let device = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "device" })?.value {
            panel.host.call("openDevice", device)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Salir pregunta antes si el editor tiene cambios sin guardar; sale de nuevo cuando se
    /// guardan o descartan, y Cancelar mantiene la aplicación en marcha.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let editor, editor.isDirty else { return .terminateNow }
        editor.confirmUnsaved { proceed in
            if proceed { NSApp.terminate(nil) }
        }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        agent.stop(reason: cadena("House Control quit"))
    }

    /// `kill`, cerrar sesión o Ctrl-C terminan la aplicación sin applicationWillTerminate: el túnel de
    /// Acceso IA no debe sobrevivirla.
    private var signalSources: [DispatchSourceSignal] = []
    private func stopTunnelOnSignals() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.agent.stop(reason: cadena("House Control quit")) }
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    /// HOUSE_EVAL_DIR=<carpeta>: la mitad nativa de las comprobaciones automatizadas (la de la página está en
    /// WebHost). Un archivo `shell.cmd` ahí se ejecuta y se borra: `close` pulsa el botón de cerrar del
    /// editor, `quit` sale como ⌘Q, `button:<título>` pulsa ese botón de la hoja
    /// del editor. Lo que se ve después va a `shell.json`. Solo para instancias de prueba.
    private var shellTimer: Timer?
    private func watchShellCommands(in folder: URL) {
        let script = folder.appendingPathComponent("shell.cmd")
        let result = folder.appendingPathComponent("shell.json")
        shellTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let raw = try? String(contentsOf: script, encoding: .utf8) else { return }
                try? FileManager.default.removeItem(at: script)
                let command = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                var done = true
                switch command {
                case "close": self.editor?.window.performClose(nil)
                case "quit": NSApp.terminate(nil)
                default:
                    if command.hasPrefix("button:"), let sheet = self.editor?.window.attachedSheet {
                        let title = String(command.dropFirst(7))
                        let buttons = (sheet.contentView?.subviews ?? []).flatMap { [$0] + $0.subviews }.compactMap { $0 as? NSButton }
                        if let button = buttons.first(where: { $0.title == title }) { button.performClick(nil) } else { done = false }
                    } else { done = false }
                }
                // El estado de las ventanas tras dar un momento a que el comando se asiente.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    let sheet = self?.editor?.window.attachedSheet
                    let texts = (sheet?.contentView?.subviews ?? []).flatMap { [$0] + $0.subviews }
                        .compactMap { ($0 as? NSTextField)?.stringValue ?? ($0 as? NSButton)?.title }
                    let state: [String: Any] = ["command": command, "done": done,
                                                "editorOpen": self?.editor?.window.isVisible ?? false,
                                                "sheet": texts, "sheetWindow": sheet?.windowNumber ?? 0,
                                                "editorWindow": self?.editor?.window.windowNumber ?? 0]
                    if let data = try? JSONSerialization.data(withJSONObject: state, options: .prettyPrinted) {
                        try? data.write(to: result, options: .atomic)
                    }
                }
            }
        }
    }

    // MARK: - Elemento de la barra de menú

    private func symbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "House Control")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .medium))
        image?.isTemplate = true
        return image
    }

    private func updateStatus(_ summary: [String: Any]) {
        lastSummary = summary
        refreshStatusIcon()
    }

    /// La casa, con destellos al lado mientras un asistente de IA tiene enlace activo.
    private func refreshStatusIcon() {
        guard let button = statusItem.button else { return }
        let summary = lastSummary
        let lights = summary["lightsOn"] as? Int ?? 0
        let acOn = summary["acOn"] as? Int ?? 0
        var parts: [String] = []
        if lights > 0 { parts.append("\(lights)") }
        if acOn > 0, let target = summary["acTarget"] as? Int { parts.append("\(target)°") }
        let house = lights > 0 || acOn > 0 ? "house.fill" : "house"
        button.image = agent.isLive ? pair(house, "sparkles") : symbol(house)
        button.attributedTitle = NSAttributedString(
            string: parts.isEmpty ? "" : " " + parts.joined(separator: " · "),
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)])
    }

    /// Dos símbolos lado a lado como una sola imagen plantilla.
    private func pair(_ first: String, _ second: String) -> NSImage? {
        guard let a = symbol(first), let b = NSImage(systemSymbolName: second, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)) else { return symbol(first) }
        let size = NSSize(width: a.size.width + b.size.width + 1, height: max(a.size.height, b.size.height))
        let image = NSImage(size: size, flipped: false) { _ in
            a.draw(in: NSRect(x: 0, y: (size.height - a.size.height) / 2, width: a.size.width, height: a.size.height))
            b.draw(in: NSRect(x: a.size.width + 1, y: size.height - b.size.height, width: b.size.width, height: b.size.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            panel.hide()
            let menu = NSMenu()
            let settingsItem = menu.addItem(withTitle: cadena("Settings…"), action: #selector(openSettings), keyEquivalent: ",")
            settingsItem.target = self
            settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
            menu.addItem(.separator())
            if smartLife.isSmartLifeExpired {
                // Todo comando de Smart Life falla hasta entonces: decirlo donde se ve primero.
                let item = menu.addItem(withTitle: cadena("Smart Life Sign-In Expired — Reconnect…"), action: #selector(reconnectSmartLife), keyEquivalent: "")
                item.target = self
                item.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            }
            menu.addItem(withTitle: cadena("Edit Home…"), action: #selector(openEditor), keyEquivalent: "").target = self
            menu.addItem(withTitle: cadena("Load Floor Plan…"), action: #selector(loadPlan), keyEquivalent: "").target = self
            menu.addItem(withTitle: cadena("Reveal Plan File"), action: #selector(revealPlan), keyEquivalent: "").target = self
            if let earlier = earlierHomesMenuItem() { menu.addItem(earlier) }
            menu.addItem(withTitle: cadena("Reveal Device Log"), action: #selector(revealLog), keyEquivalent: "").target = self
            menu.addItem(.separator())
            let islandItem = menu.addItem(withTitle: cadena("Show Island", comment: "Menú: la Isla en lo alto de la pantalla, encendida o apagada"), action: #selector(toggleIsland), keyEquivalent: "")
            islandItem.target = self
            islandItem.state = island?.isShown == true ? .on : .off
            let login = LoginItem.state
            let loginItem = menu.addItem(withTitle: login == .needsApproval ? cadena("Open at Login — Allow in Settings…") : cadena("Open at Login"),
                                         action: #selector(toggleOpenAtLogin), keyEquivalent: "")
            loginItem.target = self
            loginItem.state = login == .on ? .on : login == .needsApproval ? .mixed : .off
            menu.addItem(withTitle: cadena("Pair Phone…"), action: #selector(pairPhone), keyEquivalent: "").target = self
            let aiItem = menu.addItem(withTitle: agent.isLive ? cadena("AI Access — Live") : cadena("AI Access…"), action: #selector(openAgent), keyEquivalent: "")
            aiItem.target = self
            aiItem.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
            if agent.isLive {
                menu.addItem(withTitle: cadena("Stop AI Access"), action: #selector(stopAgent), keyEquivalent: "").target = self
            }
            for device in sync.connectedDevices {
                let item = menu.addItem(withTitle: cadena("\(device) is connected", comment: "Menú: un teléfono enlazado que está conectado ahora"), action: nil, keyEquivalent: "")
                item.image = NSImage(systemSymbolName: "iphone", accessibilityDescription: nil)
            }
            menu.addItem(.separator())
            menu.addItem(aboutMenuItem())
            menu.addItem(withTitle: cadena("Reload", comment: "Menú: carga el panel, la isla y el editor otra vez"), action: #selector(reloadAll), keyEquivalent: "").target = self
            menu.addItem(withTitle: cadena("Quit House Control"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        togglePanel()
    }

    private func togglePanel() {
        guard let button = statusItem.button else { return }
        panel.toggle(below: button)
        // También puede apagarse en Ajustes del Sistema: el menú del panel muestra lo que es verdad ahora.
        if panel.isVisible { panel.host.call("openAtLogin", LoginItem.state.rawValue) }
    }

    // MARK: - Planos

    private func bootPayload() -> [String: Any] {
        var boot = plans.bootPayload()
        boot["tuya"] = smartLife.tuyaInfo
        var account = smartLife.smartLifeInfo
        // Aún sin sesión aquí: ofrecer el código de usuario con el que entró un iPhone emparejado.
        if !smartLife.isSmartLifeConnected, !phoneUserCode.isEmpty { account["userCode"] = phoneUserCode }
        boot["smartLife"] = account
        boot["services"] = hub.servicesInfo
        if let section = editorSection { boot["section"] = section }
        switch ProcessInfo.processInfo.environment["HOUSE_OPEN_EDITOR"] {
        case "smartlife": boot["section"] = "service:smartlife"
        case "homeassistant", "hue", "homebridge", "roborock", "tv", "homekit", "connections":
            let section = ProcessInfo.processInfo.environment["HOUSE_OPEN_EDITOR"]!
            boot["section"] = section == "connections" ? "connections" : "service:\(section)"
        default: break
        }
        boot["agentLive"] = agent.isLive
        boot["openAtLogin"] = LoginItem.state.rawValue
        // HOUSE_OPEN_DEVICE=<id> abre el panel en la ficha de esa luz o aire acondicionado.
        if let device = ProcessInfo.processInfo.environment["HOUSE_OPEN_DEVICE"] { boot["openDevice"] = device }
        return boot
    }

    private func reloadLinks() {
        hub.setLinks(from: plans.activePlan == "custom" ? plans.customPlan() : nil)
    }

    /// Una plataforma se conectó o desconectó: leer los dispositivos de nuevo y avisar a los teléfonos.
    private func connectionsChanged() {
        reloadLinks()
        setPolling(false) // lee al momento mientras el panel o la isla están abiertos
        sync.broadcast()
        refreshSettings()
    }

    @objc private func reloadAll() {
        reloadLinks()
        widgets.isReady = false
        panel.host.load()
        if island?.isShown == true { island?.host.load() }
        sync.broadcast()
        refreshSettings()
    }

    @objc private func loadPlan() {
        panel.hide()
        NSApp.activate(ignoringOtherApps: true)
        let open = NSOpenPanel()
        open.title = cadena("Choose a floor plan")
        open.allowedContentTypes = [.json]
        guard open.runModal() == .OK, let url = open.url else { return }
        do {
            try plans.importPlan(from: url)
            reloadAll()
            editor?.host.load()
        } catch {
            alert(cadena("Could not load this floor plan"), error.localizedDescription)
        }
    }

    /// «Casas anteriores»: las guardadas antes de que algo las sustituyera (un escaneo, un teléfono, un archivo).
    private func earlierHomesMenuItem() -> NSMenuItem? {
        let kept = plans.earlierHomes().prefix(12)
        guard !kept.isEmpty else { return nil }
        let menu = NSMenu()
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = .short
        for home in kept {
            let rooms = cadena("\(home.rooms) rooms"), devices = cadena("\(home.devices) devices")
            let item = menu.addItem(withTitle: "\(home.name) · \(rooms) · \(devices) · \(format.string(from: home.date))",
                                    action: #selector(restoreEarlier(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = home.url
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: cadena("Show in Finder"), action: #selector(revealEarlier), keyEquivalent: "").target = self
        let item = NSMenuItem(title: cadena("Earlier Homes"), action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @objc private func restoreEarlier(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL,
              let home = plans.earlierHomes().first(where: { $0.url == url }) else { return }
        panel.hide()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = cadena("Bring back \(home.name)?")
        alert.informativeText = cadena("It becomes the home on this Mac and on the paired phones. The home here now is kept under Earlier Homes.")
        alert.addButton(withTitle: cadena("Bring Back"))
        alert.addButton(withTitle: cadena("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try plans.restore(home)
            reloadAll()
            editor?.host.load()
        } catch {
            self.alert(cadena("Could not bring this home back"), error.localizedDescription)
        }
    }

    @objc private func revealEarlier() {
        NSWorkspace.shared.activateFileViewerSelecting([plans.earlierDirectory])
    }

    @objc private func revealPlan() {
        let url = plans.hasCustomPlan ? plans.customPlanURL : WebHost.assetRoot.appendingPathComponent("plans/\(plans.activePlan).json")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// «Acerca de House Control»: la versión y los enlaces de ayuda.
    private func aboutMenuItem() -> NSMenuItem {
        let about = NSMenu()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        about.addItem(withTitle: "House Control\(version.map { " \($0)" } ?? "")", action: nil, keyEquivalent: "")
        about.addItem(.separator())
        let links: [(String, String, URL)] = [
            (cadena("Website"), "globe", About.website),
            (cadena("Privacy Policy"), "hand.raised", About.privacy),
            (cadena("Support"), "questionmark.circle", About.support),
        ]
        for (title, symbol, url) in links {
            guard !title.isEmpty else { about.addItem(.separator()); continue }
            let item = about.addItem(withTitle: title, action: #selector(openLink(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        let item = NSMenuItem(title: cadena("About House Control"), action: nil, keyEquivalent: "")
        item.submenu = about
        return item
    }

    @objc private func openLink(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    /// «Eliminar todo»: devuelve la app a como recién instalada. Borra
    /// casas y planos, dispositivos enlazados, sesiones y credenciales de
    /// todas las marcas, teléfonos emparejados, ajustes y datos web. No
    /// toca las cuentas de las marcas ni sus aplicaciones oficiales.
    private func eliminarTodo() {
        agent.stop()
        Task { @MainActor in
            await gestorProveedores.eliminarTodo()
            for servicio in hub.services { hub.disconnect(service: servicio.id) }
            smartLife.signOut()
            sync.disable()
            phoneUserCode = ""
            plans.borrarTodo()
            if let grupo = SharedHome.groupContainer() {
                let fm = FileManager.default
                for url in (try? fm.contentsOfDirectory(at: grupo, includingPropertiesForKeys: nil)) ?? [] {
                    try? fm.removeItem(at: url)
                }
            }
            if let id = Bundle.main.bundleIdentifier {
                UserDefaults.standard.removePersistentDomain(forName: id)
            }
            await WKWebsiteDataStore.default().removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                modifiedSince: .distantPast)
            editor?.host.load()
            reloadAll()
        }
    }

    @objc private func revealLog() {
        if !FileManager.default.fileExists(atPath: hub.log.fileURL.path) { hub.log.write("log started") }
        NSWorkspace.shared.activateFileViewerSelecting([hub.log.fileURL])
    }

    @objc private func openEditor() { showEditor(section: nil) }
    @objc private func reconnectSmartLife() { showEditor(section: "service:smartlife") }

    /// `section` («connections», «service:hue», …) abre el editor en esa pantalla.
    private func showEditor(section: String?) {
        panel.hide()
        if let section, let editor { editor.host.call("openSection", section) }
        editorSection = section
        if editor == nil {
            let host = WebHost(mode: "editor", transparent: false) { [unowned self] in self.bootPayload() }
            host.onMessage = { [weak self, unowned host] message in self?.handle(message, from: host) }
            let controller = EditorController(host: host)
            controller.onClose = { [weak self, unowned host] in
                host.webView.configuration.userContentController.removeScriptMessageHandler(forName: "house")
                self?.editor = nil
            }
            editor = controller
            host.load()
        }
        editorSection = nil
        editor?.show()
    }

    /// Una instantánea de cámara tomada en el panel, guardada en ~/Pictures/House Control.
    private func saveSnapshot(_ dataURL: String, name: String) {
        guard let comma = dataURL.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])) else { return }
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/House Control", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        try? data.write(to: folder.appendingPathComponent(safe), options: .atomic)
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    // MARK: - Mensajes de la interfaz web

    private func handle(_ message: [String: Any], from host: WebHost) {
        switch message["type"] as? String {
        case "ready", "summary":
            // Una vista recién cargada se hace cargo de lo que muestra el panel.
            if message["type"] as? String == "ready", host !== panel.host { panel.host.call("share") }
            if message["type"] as? String == "ready", host === panel.host { widgets.isReady = true }
            // Un editor recién (re)cargado muestra el plano guardado.
            if message["type"] as? String == "ready", host === editor?.host { editor?.setDirty(false) }
            if let summary = (message["summary"] as? [String: Any]) ?? (message["lightsOn"] != nil ? message : nil) {
                updateStatus(summary)
            }
        case "state":
            // El panel y la isla son dos vistas de una misma casa: lo que cambia en una se
            // muestra en la otra.
            var state = message
            state["type"] = nil
            for other in [panel.host, island?.host] where other !== host { other?.call("adopt", state) }
        case "command":
            hub.command(message) { [weak host] in host?.reply(to: message, $0) }
        case "camera.snapshot":
            let id = message["id"] as? String ?? ""
            Task { @MainActor [weak host] in
                do {
                    let jpeg = try await self.hub.cameraSnapshot(appId: id)
                    host?.reply(to: message, ["image": "data:image/jpeg;base64," + jpeg.base64EncodedString()])
                } catch {
                    host?.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "camera.stream":
            let id = message["id"] as? String ?? ""
            Task { @MainActor [weak host] in
                do {
                    host?.reply(to: message, try await self.hub.cameraStream(appId: id)?.dictionary ?? [:])
                } catch {
                    host?.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "saveImage":
            saveSnapshot(message["image"] as? String ?? "", name: message["name"] as? String ?? "Snapshot.jpg")
        case "widgets":
            if host === panel.host { widgets.publish(message) }
        case "close":
            panel.hide()
        case "selectPlan":
            if let plan = message["plan"] as? String {
                plans.select(plan)
                reloadAll()
                editor?.host.load()
            }
        case "restoreEarlier":
            if let id = message["id"] as? String,
               let home = plans.earlierHomes().first(where: { $0.id == id }) {
                let item = NSMenuItem()
                item.representedObject = home.url
                restoreEarlier(item)
            }
        case "loadPlan": loadPlan()
        case "openAgent": openAgent()
        case "revealPlan": revealPlan()
        case "openEditor": showEditor(section: message["section"] as? String)
        case "openSettings": showSettings()
        case "quit": NSApp.terminate(nil)
        case "setOpenAtLogin": setOpenAtLogin(message["on"] as? Bool ?? false)

        // Editor
        case "editorDirty":
            if host === editor?.host { editor?.setDirty(message["dirty"] as? Bool ?? false) }
        case "savePlan":
            guard let config = message["config"] as? [String: Any] else { return }
            do {
                try plans.saveCustom(config)
                reloadAll()
                host.reply(to: message, ["ok": true, "path": plans.customPlanURL.path])
            } catch {
                host.reply(to: message, ["error": error.localizedDescription])
            }
        case "importPlan":
            let open = NSOpenPanel()
            open.allowedContentTypes = [.json]
            guard open.runModal() == .OK, let url = open.url,
                  let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                host.reply(to: message, ["cancelled": true])
                return
            }
            host.reply(to: message, ["config": json])
        case "exportPlan":
            guard let config = message["config"] as? [String: Any] else { return }
            let save = NSSavePanel()
            save.allowedContentTypes = [.json]
            save.nameFieldStringValue = "\((config["name"] as? String ?? "home").lowercased()).json"
            guard save.runModal() == .OK, let url = save.url else {
                host.reply(to: message, ["cancelled": true])
                return
            }
            do {
                try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: url)
                host.reply(to: message, ["ok": true])
            } catch {
                host.reply(to: message, ["error": error.localizedDescription])
            }
        case "tuya.save":
            do {
                try smartLife.saveTuya(accessId: message["accessId"] as? String ?? "",
                                 accessSecret: message["accessSecret"] as? String ?? "",
                                 region: message["region"] as? String ?? "eu")
                host.reply(to: message, smartLife.tuyaInfo)
            } catch {
                host.reply(to: message, ["error": error.localizedDescription])
            }
        case "tuya.devices":
            Task { @MainActor in
                do {
                    host.reply(to: message, ["devices": try await smartLife.listDevices()])
                } catch {
                    host.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "smartlife.begin":
            let userCode = message["userCode"] as? String ?? ""
            Task { @MainActor in
                do {
                    let login = try await smartLife.beginLogin(userCode: userCode)
                    let png = QRCode.png(for: login.qrContent).map { "data:image/png;base64,\($0.base64EncodedString())" }
                    host.reply(to: message, ["token": login.token, "qr": png ?? ""])
                } catch {
                    host.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "smartlife.poll":
            let token = message["token"] as? String ?? ""
            let userCode = message["userCode"] as? String ?? ""
            Task { @MainActor in
                let done = await smartLife.finishLogin(token: token, userCode: userCode)
                host.reply(to: message, ["connected": done, "info": smartLife.smartLifeInfo])
                if done { sync.broadcast() }
            }
        case "smartlife.signOut":
            smartLife.signOut()
            host.reply(to: message, smartLife.smartLifeInfo)
            sync.broadcast()
        case "smartlife.scenes":
            Task { @MainActor in
                do { host.reply(to: message, ["scenes": try await smartLife.smartLifeScenes()]) }
                catch { host.reply(to: message, ["error": error.localizedDescription]) }
            }

        // Home Assistant, Philips Hue, Homebridge, Apple Home
        case "services.info":
            host.reply(to: message, hub.servicesInfo)
        case "devices.all":
            Task { @MainActor in
                let (devices, errors) = await hub.allDevices()
                host.reply(to: message, ["devices": devices, "errors": errors])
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
                host.reply(to: message, ["found": found])
            }
        case "homeassistant.connect":
            Task { @MainActor in
                do {
                    try await hub.connectHomeAssistant(url: message["url"] as? String ?? "", token: message["token"] as? String ?? "")
                    connectionsChanged()
                    host.reply(to: message, hub.servicesInfo)
                } catch {
                    host.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "hue.pair":
            Task { @MainActor in
                do {
                    try await hub.pairHue(host: message["host"] as? String ?? "", bridgeId: message["bridgeId"] as? String,
                                          name: message["name"] as? String)
                    connectionsChanged()
                    host.reply(to: message, hub.servicesInfo)
                } catch is HueService.ButtonNotPressed {
                    host.reply(to: message, ["waiting": true])
                } catch {
                    host.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "homebridge.connect":
            Task { @MainActor in
                do {
                    try await hub.connectHomebridge(url: message["url"] as? String ?? "", username: message["username"] as? String ?? "",
                                                    password: message["password"] as? String ?? "", code: message["code"] as? String)
                    connectionsChanged()
                    host.reply(to: message, hub.servicesInfo)
                } catch is HomebridgeService.CodeRequired {
                    host.reply(to: message, ["needsCode": true])
                } catch {
                    host.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "roborock.requestCode":
            Task { @MainActor in
                do {
                    try await hub.roborockRequestCode(email: message["email"] as? String ?? "")
                    host.reply(to: message, ["sent": true])
                } catch {
                    host.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "roborock.connect":
            Task { @MainActor in
                do {
                    try await hub.connectRoborock(email: message["email"] as? String ?? "", code: message["code"] as? String ?? "")
                    connectionsChanged()
                    host.reply(to: message, hub.servicesInfo)
                } catch {
                    host.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case let name? where name.hasPrefix("tv."):
            Task { @MainActor in
                do {
                    guard let answer = try await hub.handleTV(name, message) else { return }
                    if name != "tv.discover" { connectionsChanged() }
                    host.reply(to: message, answer)
                } catch {
                    host.reply(to: message, ["error": error.localizedDescription])
                }
            }
        case "service.disconnect":
            hub.disconnect(service: message["service"] as? String ?? "")
            connectionsChanged()
            host.reply(to: message, hub.servicesInfo)
        default:
            break
        }
    }

    // MARK: - Acceso IA

    @objc private func openAgent() {
        panel.hide()
        agent.showWindow()
    }

    @objc private func stopAgent() { agent.stop() }

    // MARK: - Estado de dispositivos

    /// Los dispositivos reales se leen mientras haya algo en pantalla donde mostrarlos.
    private func setPolling(_ requested: Bool) {
        let on = requested || panel.isVisible || island?.isExpanded == true
        pollTimer?.invalidate()
        pollTimer = nil
        guard on, hub.canPoll else { return }
        poll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        Task { @MainActor in
            guard let update = await hub.poll() else { return }
            panel.host.call("applyRemote", update) // la isla lo adopta del panel
        }
    }

    // MARK: - Isla

    /// Activada salvo que se apague en el menú (o con HOUSE_ISLAND=0 en una ejecución).
    private var islandEnabled: Bool {
        if let forced = ProcessInfo.processInfo.environment["HOUSE_ISLAND"] { return forced != "0" }
        return UserDefaults.standard.object(forKey: "island") as? Bool ?? true
    }

    private func showIsland() {
        if island == nil {
            let host = WebHost(mode: "island", transparent: true) { [unowned self] in
                var boot = self.plans.bootPayload()
                boot["island"] = self.island?.bootInfo ?? [:]
                return boot
            }
            host.onMessage = { [weak self, unowned host] message in self?.handle(message, from: host) }
            let controller = IslandController(host: host)
            controller.onExpandedChange = { [weak self] open in self?.setPolling(open) }
            island = controller
        }
        island?.show()
    }

    @objc private func toggleIsland() {
        let show = island?.isShown != true
        UserDefaults.standard.set(show, forKey: "island")
        if show { showIsland() } else { island?.hide() }
        refreshSettings()
    }

    // MARK: - Abrir al iniciar sesión

    /// Esperar aprobación cuenta como apagado: elegirlo de nuevo lleva a Ajustes del Sistema.
    @objc private func toggleOpenAtLogin() { setOpenAtLogin(LoginItem.state != .on) }

    private func setOpenAtLogin(_ on: Bool) {
        if on, LoginItem.isTemporaryCopy {
            alert(cadena("Move House Control to Applications first"),
                  cadena("It is running from the disk image or from a temporary copy of the download, which is gone after a restart. Drag House Control into the Applications folder, open it from there, then turn on Open at Login."))
            return
        }
        do {
            try LoginItem.set(on)
        } catch {
            alert(on ? cadena("Could not add House Control to Login Items") : cadena("Could not remove House Control from Login Items"),
                  error.localizedDescription + "\n\n" + cadena("You can change it in System Settings → General → Login Items."))
        }
        panel.host.call("openAtLogin", LoginItem.state.rawValue)
        // El primer registro puede tardar un momento en verse en el estado.
        refreshSettings()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.panel.host.call("openAtLogin", LoginItem.state.rawValue)
            self?.refreshSettings()
        }
    }

    // MARK: - Sincronización con iPhone

    /// El nombre que ven los iPhone emparejados (HOUSE_COMPUTER_NAME lo sustituye en capturas).
    private var computerName: String {
        ProcessInfo.processInfo.environment["HOUSE_COMPUTER_NAME"] ?? Host.current().localizedName ?? "Mac"
    }

    private func startSync() {
        sync.snapshot = { [unowned self] in
            SyncState(macName: self.computerName,
                      revision: self.plans.customPlanRevision ?? "",
                      plan: try? Data(contentsOf: self.plans.customPlanURL),
                      userCode: self.smartLife.userCode,
                      smartLifeConnected: self.smartLife.isSmartLifeConnected,
                      connections: self.hub.shareableConnections)
        }
        sync.onCatalog = { [weak self] devices, phone in
            guard let self, let catalog = self.hub.homeKit as? RemoteCatalogService else { return }
            catalog.update(devices: devices, from: phone)
            self.editor?.host.call("servicesChanged", self.hub.servicesInfo)
        }
        // Una casa creada o editada en el iPhone pasa a ser también la de este Mac.
        sync.onPlan = { [weak self] data, phone in self?.receivedPlan(data, from: phone) }
        sync.onConnections = { [weak self] shared, userCode, _ in
            guard let self else { return }
            if !userCode.isEmpty { self.phoneUserCode = userCode }
            if self.hub.adoptConnections(shared) {
                self.connectionsChanged()
                self.editor?.host.call("servicesChanged", self.hub.servicesInfo)
            }
        }
        sync.onPeersChanged = { [weak self] in
            self?.refreshPairingWindow()
            self?.refreshSettings()
        }
        sync.onShowQR = { [weak self] content, device in self?.showLoginCode(content, for: device) }
        sync.start() // solo escucha una vez que se ha enlazado un teléfono
    }

    /// Guarda un plano que guardó un iPhone. El primero pasa a ser la casa activa; los siguientes
    /// la sustituyen (un Mac que pasó a un plano de demostración se queda ahí, como el teléfono).
    private func receivedPlan(_ data: Data, from phone: String) {
        let first = !plans.hasCustomPlan
        do {
            try plans.saveCustom(data: data, select: first || plans.activePlan == "custom")
        } catch {
            NSLog("House Control: no se pudo guardar el plano de %@: %@", phone, error.localizedDescription)
            return
        }
        reloadLinks()
        widgets.isReady = false
        panel.host.load()
        if island?.isShown == true { island?.host.load() }
        sync.broadcast()
        // Un editor abierto toma el plano nuevo salvo que tenga cambios propios sin guardar.
        if let editor, let plan = plans.customPlan() { editor.host.call("planArrived", plan, phone) }
    }

    /// Muestra el código QR que un teléfono escanea una vez para encontrar este Mac y recibir su plano.
    @objc private func pairPhone() {
        panel.hide()
        let pairing = sync.enable(name: computerName)
        if pairingWindow == nil {
            let window = QRWindowController(title: cadena("Pair Phone", comment: "Título de ventana"))
            window.onClose = { [weak self] in self?.pairingWindow = nil }
            window.addButton(cadena("Copy Pairing Link")) { [weak self] in
                guard let link = self?.sync.pairing?.link else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link, forType: .string)
            }
            window.addButton(cadena("Reset Pairing…")) { [weak self] in self?.resetPairing() }
            pairingWindow = window
        }
        pairingWindow?.show(code: pairing.link,
                            headline: cadena("Scan with House Control on your phone"),
                            detail: cadena("On the phone, Android or iPhone, open Settings → Pair with Mac or PC (Pair with Mac in older versions). Both devices must be on the same Wi-Fi. Your floor plan, device links and connections stay the same on both, whichever one you edit; they travel straight between them, encrypted with the key in this code."))
        refreshPairingWindow()
    }

    private func resetPairing() {
        let alert = NSAlert()
        alert.messageText = cadena("Reset pairing?")
        alert.informativeText = cadena("Every phone paired so far stops syncing until it scans the new code.")
        alert.addButton(withTitle: cadena("Reset", comment: "Botón: restablecer el enlace"))
        alert.addButton(withTitle: cadena("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        sync.reset(name: computerName)
        pairPhone()
    }

    private func refreshPairingWindow() {
        let devices = sync.connectedDevices
        if !devices.isEmpty {
            pairingWindow?.setStatus(cadena("Connected: \(devices.formatted(.list(type: .and)))", comment: "Ventana de enlace: los teléfonos conectados ahora"), active: true)
        } else if sync.isAdvertised {
            pairingWindow?.setStatus(cadena("Waiting for a phone…"), active: false)
        } else {
            // Hasta que macOS deje usar la red local, ningún teléfono puede encontrar este Mac.
            pairingWindow?.setStatus(cadena("Allow Local Network access for House Control in System Settings → Privacy & Security"),
                                     active: false)
        }
    }

    /// Un iPhone emparejado entra en Smart Life por su cuenta, pero su código de acceso debe
    /// escanearlo la aplicación Smart Life de ese mismo teléfono, así que toma prestada la pantalla de este Mac.
    ///
    /// La ventana no sigue la conexión del teléfono: para escanear el código el usuario cambia
    /// a Smart Life, nuestra aplicación pasa a segundo plano e iOS la desconecta. Se cierra cuando
    /// el teléfono dice que entró (o que se rindió), cuando el usuario la cierra o tras diez
    /// minutos, cuando el vale de acceso ya caducó de sobra.
    private func showLoginCode(_ content: String?, for device: String) {
        loginWindowExpiry?.cancel()
        loginWindowExpiry = nil
        guard let content, content.hasPrefix("tuyaSmart--qrLogin?token=") else {
            loginWindow?.close()
            loginWindow = nil
            return
        }
        let expiry = DispatchWorkItem { [weak self] in
            self?.loginWindow?.close()
            self?.loginWindow = nil
        }
        loginWindowExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 600, execute: expiry)
        if loginWindow == nil {
            let window = QRWindowController(title: cadena("Smart Life Sign-In for \(device)"))
            window.onClose = { [weak self] in self?.loginWindow = nil }
            loginWindow = window
        }
        loginWindow?.show(code: content,
                          headline: cadena("Scan with the Smart Life app on \(device)"),
                          detail: cadena("Switch to Smart Life on the phone, tap the scanner on its Home tab and confirm the login. Then return to House Control: this window closes once the phone is signed in."))
        loginWindow?.setStatus(cadena("Requested by \(device)"), active: true)
    }

    // MARK: - Ajustes

    @objc private func openSettings() { showSettings() }
    @objc private func openAbout() { showSettings(pane: "About") }

    private func showSettings(pane: String? = nil) {
        panel.hide()
        if settings == nil {
            let controller = SettingsWindowController()
            let model = controller.model
            model.setOpenAtLogin = { [weak self] on in self?.setOpenAtLogin(on) }
            model.setIsland = { [weak self] on in
                guard let self, on != (self.island?.isShown == true) else { return }
                self.toggleIsland()
            }
            model.selectPlan = { [weak self] plan in
                guard let self, plan != self.plans.activePlan else { return }
                self.plans.select(plan)
                self.reloadAll()
                self.editor?.host.load()
            }
            model.editHome = { [weak self] in self?.openEditor() }
            model.eliminarCasa = { [weak self] in
                guard let self else { return }
                plans.removeCustom()
                reloadAll()
                editor?.host.load()
                refreshSettings()
            }
            model.loadPlan = { [weak self] in self?.loadPlan() }
            model.revealPlan = { [weak self] in self?.revealPlan() }
            model.gestorProveedores = gestorProveedores
            model.alCambiarProveedores = { [weak self] in
                guard let self else { return }
                connectionsChanged()
                editor?.host.call("servicesChanged", hub.servicesInfo)
            }
            model.openConnection = { [weak self] id in
                guard let self else { return }
                // Las marcas directas y las casas abren su hoja nativa;
                // el resto sigue en el editor web de siempre.
                if id == "casas-proveedores" {
                    settings?.model.mostrarCasasProveedores = true
                } else if let marca = ProviderID(rawValue: id), marca != .tuya {
                    settings?.model.marcaEnHoja = marca
                } else {
                    showEditor(section: "service:\(id)")
                }
            }
            model.pairPhone = { [weak self] in self?.pairPhone() }
            model.openAgent = { [weak self] in self?.openAgent() }
            model.stopAgent = { [weak self] in self?.agent.stop() }
            model.revealLog = { [weak self] in self?.revealLog() }
            model.eliminarTodo = { [weak self] in self?.eliminarTodo() }
            model.aplicarContorno = { [weak self] casa in
                guard let self else { return false }
                let actual = plans.hasCustomPlan ? plans.customPlan() : nil
                guard let plan = Catastro.planoConContorno(
                    actual: actual,
                    nombre: plans.customPlanName ?? casa.direccion ?? "Mi casa",
                    casa: casa) else { return false }
                do {
                    try plans.saveCustom(plan)
                    reloadAll()
                    editor?.host.load()
                    refreshSettings()
                    return true
                } catch {
                    return false
                }
            }
            controller.onShow = { [weak self] in self?.refreshSettings() }
            settings = controller
        }
        settings?.show(pane: pane)
    }

    /// Pone lo que es verdad ahora en una ventana de Ajustes abierta.
    private func refreshSettings() {
        guard let model = settings?.model else { return }
        model.openAtLogin = LoginItem.state
        model.islandShown = island?.isShown == true
        var choices = PlanStore.bundled.map { id in
            SettingsModel.Plan(id: id, name: Self.demoNames[id] ?? "Demo · \(id.capitalized)")
        }
        if plans.hasCustomPlan { choices.insert(.init(id: "custom", name: plans.customPlanName ?? cadena("My home")), at: 0) }
        model.plans = choices
        model.activePlan = plans.activePlan
        model.tieneCasaPropia = plans.hasCustomPlan
        model.nombreCasaPropia = plans.customPlanName ?? cadena("My home")
        let info = hub.servicesInfo
        func entry(_ id: String) -> [String: Any] { info[id] as? [String: Any] ?? [:] }
        func connected(_ id: String) -> Bool { entry(id)["connected"] as? Bool ?? false }
        let homeKit = entry("homekit")
        let connectedText = cadena("Connected"), notConnected = cadena("Not connected")
        let signInAgain = cadena("Sign in again")
        model.connections = [
            .init(id: "smartlife", name: "Smart Life", symbol: "bolt.horizontal.fill", tint: .orange,
                  detail: smartLife.isSmartLifeExpired ? cadena("Sesión caducada: vuelve a entrar con usuario y contraseña")
                    : connected("smartlife") ? cadena("Signed in") : cadena("Not signed in"),
                  connected: connected("smartlife"), expired: smartLife.isSmartLifeExpired),
            .init(id: "homeassistant", name: "Home Assistant", symbol: "house.and.flag.fill", tint: .blue,
                  detail: connected("homeassistant") ? entry("homeassistant")["name"] as? String ?? connectedText : notConnected,
                  connected: connected("homeassistant")),
            .init(id: "hue", name: "Philips Hue", symbol: "lightbulb.2.fill", tint: .indigo,
                  detail: connected("hue") ? entry("hue")["name"] as? String ?? connectedText : cadena("Not paired"), connected: connected("hue")),
            .init(id: "homebridge", name: "Homebridge", symbol: "point.3.connected.trianglepath.dotted", tint: .purple,
                  detail: entry("homebridge")["expired"] as? Bool == true ? signInAgain
                    : connected("homebridge") ? entry("homebridge")["name"] as? String ?? connectedText : notConnected,
                  connected: connected("homebridge"), expired: entry("homebridge")["expired"] as? Bool == true),
            .init(id: "roborock", name: "Roborock", symbol: robotVacuumSymbol, tint: .teal,
                  detail: entry("roborock")["needsSignIn"] as? Bool == true ? signInAgain
                    : connected("roborock") ? [entry("roborock")["nickname"], entry("roborock")["email"]]
                        .compactMap { $0 as? String }.first { !$0.isEmpty } ?? connectedText : notConnected,
                  connected: connected("roborock"), expired: entry("roborock")["needsSignIn"] as? Bool == true),
            .init(id: "tv", name: cadena("TVs"), symbol: "tv", tint: .pink,
                  detail: connected("tv") ? cadena("\((entry("tv")["tvs"] as? [Any])?.count ?? 0) paired") : "Android TV, Samsung, LG, Roku",
                  connected: connected("tv")),
            .init(id: "homekit", name: "Apple Home", symbol: "homekit", tint: .yellow,
                  detail: connected("homekit")
                    ? cadena("\(cadena("\(homeKit["count"] as? Int ?? 0) devices")), from \(homeKit["from"] as? String ?? cadena("your iPhone"))",
                             comment: "Apple Home en Ajustes: cuántos dispositivos, y el iPhone enlazado que los listó")
                    : cadena("Comes from a paired iPhone"), connected: connected("homekit")),
        ]
        // Marcas directas y casas multifabricante, con su estado honesto.
        // Tuya no se duplica: ya es la fila Smart Life.
        for marca in gestorProveedores.marcas where marca != .tuya {
            let estado = gestorProveedores.estado(marca)
            let necesitaPaso: Bool
            switch estado {
            case .necesitaCodigo, .necesitaQR, .necesitaClaves:
                necesitaPaso = true
            default:
                necesitaPaso = false
            }
            model.connections.append(.init(
                id: marca.rawValue, name: marca.displayName,
                symbol: AspectoMarcaMac.simbolo(marca),
                tint: AspectoMarcaMac.tinte(marca),
                detail: gestorProveedores.textoEstado(marca),
                connected: gestorProveedores.estaConectada(marca),
                expired: necesitaPaso))
        }
        model.connections.append(.init(
            id: "casas-proveedores", name: "Casas y dispositivos",
            symbol: "house.fill", tint: .brown,
            detail: "Listado unificado y casas multifabricante",
            connected: gestorProveedores.algunaConectada))
        model.phones = sync.connectedDevices
        model.aiLive = agent.isLive
    }

    /// Los planos de demostración incluidos, como los nombra el menú de planos de la web.
    private static let demoNames = ["home": cadena("Demo · Apartment"),
                                    "studio": cadena("Demo · Studio"),
                                    "house": cadena("Demo · House on two floors")]

    /// Un robot aspirador donde el sistema lo tiene (macOS 15), un ventilador antes.
    private var robotVacuumSymbol: String {
        if #available(macOS 15, *) { return "robotic.vacuum.fill" }
        return "fan.fill"
    }

    // MARK: - Menú (da a la ventana del editor los atajos habituales)

    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: cadena("About House Control"), action: #selector(openAbout), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: cadena("Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: cadena("Quit House Control"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: cadena("Edit", comment: "El menú Edición"))
        edit.addItem(withTitle: cadena("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: cadena("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: cadena("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: cadena("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: cadena("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: cadena("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: cadena("Window", comment: "El menú Ventana"))
        window.addItem(withTitle: cadena("Close", comment: "Menú Ventana: cierra la ventana"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: cadena("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = window
        main.addItem(windowItem)
        NSApp.mainMenu = main
    }
}

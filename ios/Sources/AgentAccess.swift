import SwiftUI
import HouseCore

/// Acceso IA en el iPhone: el anfitrión que le faltaba a iOS, análogo al
/// `AgentController` del Mac pero sin túnel.
///
/// House Control no tiene modelo propio ni mira fotos: la persona enseña las fotos a
/// su asistente (Claude, ChatGPT…) en la app de ese asistente, y el asistente edita el
/// plano a través de la pasarela (`AgentGateway`: guía, enlaces de acción, MCP y API
/// HTTP), cuyas herramientas ejecuta la página del panel (`incoming.agent`, ver
/// `HomeWeb.agentRequest`). En el Mac el enlace llega desde internet por un túnel de
/// Cloudflare (`cloudflared`, solo Mac); iOS no puede correr ese proceso, así que aquí
/// el enlace es de red local y solo existe si la persona lo enciende expresamente:
///
///     asistente en la misma Wi-Fi ─HTTP─▶ este iPhone (token en la ruta) ─▶ panel
///
/// Apagado por defecto, enlace nuevo en cada arranque, parada automática y parada al
/// salir la app a segundo plano. Un chat en la nube no puede abrir una dirección de la
/// Wi-Fi de casa; la pantalla lo dice tal cual y manda a Acceso IA del Mac para eso.
///
/// Hueco documentado, no fingido: foto→plano nativo dentro de la app (elegir fotos y
/// que House Control las interprete) no existe; la vía real es la de arriba, enseñar
/// las fotos al asistente externo. Si algún día hay un relevo propio con HTTPS, este
/// anfitrión es el sitio donde enchufarlo: la pasarela y el puente al panel ya están.
@MainActor
@Observable
final class AnfitrionIA: AgentBackend {
    enum Phase: Equatable { case off, starting, live, failed(String) }

    /// Por qué se paró, para decirlo en la actividad sin inventar.
    enum MotivoParada { case manual, automatica, segundoPlano }

    @ObservationIgnored let gateway: AgentGateway
    @ObservationIgnored private let server: LoopbackHTTPServer
    /// El modelo de la app: su panel ejecuta las herramientas y su almacén guarda el plano.
    @ObservationIgnored weak var model: AppModel?

    private(set) var phase: Phase = .off
    private(set) var activity: [AgentActivity] = []
    /// Direcciones de la red local donde se escucha, la primera es la del enlace.
    private(set) var direcciones: [String] = []
    private(set) var puerto: UInt16?
    private(set) var startedAt: Date?
    private(set) var stopsAt: Date?
    /// Cómo era el plano antes de cada cambio de una IA, el más reciente al final.
    private var history: [(data: Data?, active: String)] = []
    @ObservationIgnored private var stopTimer: Timer?

    // Permisos y parada automática, guardados como en el Mac (mismas claves). Se
    // cambian con los `fijar…` de abajo, que guardan y avisan a la pasarela al momento.
    private(set) var control: Bool
    private(set) var edit: Bool
    /// «1h», «8h» o «never». En el iPhone el defecto es 1 h: el enlace es de red local
    /// y la app tiene que seguir en primer plano, así que no hace falta que dure más.
    private(set) var autoStop: String

    func fijarControl(_ value: Bool) {
        control = value
        UserDefaults.standard.set(value, forKey: "agent.control")
        sincronizarPermisos()
    }

    func fijarEdit(_ value: Bool) {
        edit = value
        UserDefaults.standard.set(value, forKey: "agent.edit")
        sincronizarPermisos()
    }

    func fijarAutoStop(_ value: String) {
        autoStop = value
        UserDefaults.standard.set(value, forKey: "agent.autoStop")
        if phase == .live { scheduleAutoStop() }
    }

    init() {
        let gateway = AgentGateway()
        self.gateway = gateway
        server = LoopbackHTTPServer { request in await gateway.handle(request) }
        let defaults = UserDefaults.standard
        control = defaults.object(forKey: "agent.control") as? Bool ?? true
        edit = defaults.object(forKey: "agent.edit") as? Bool ?? true
        autoStop = defaults.string(forKey: "agent.autoStop") ?? "1h"
        gateway.backend = self
        gateway.permissions = AgentPermissions(control: control, edit: edit)
        gateway.onActivity = { [weak self] entry in self?.log(entry) }
    }

    var isLive: Bool { phase == .live }
    var puedeDeshacer: Bool { !history.isEmpty }
    /// El enlace privado, solo mientras está encendido.
    var linkURL: String? { isLive ? gateway.linkURL : nil }
    var mcpURL: String? { isLive ? gateway.mcpURL : nil }
    /// El token va dentro del enlace; se enseña aparte para clientes que lo piden suelto.
    var token: String? { isLive ? gateway.token : nil }
    /// El mismo enlace por las demás direcciones de la red local, si hay varias.
    var enlacesAlternativos: [String] {
        guard isLive, let puerto else { return [] }
        return direcciones.dropFirst().map { "http://\($0):\(puerto)/\(gateway.token)" }
    }
    /// Sin dirección de Wi-Fi el enlace solo vale en este aparato: la pantalla lo dice.
    var sinDireccionLocal: Bool { isLive && direcciones.isEmpty }

    private func sincronizarPermisos() {
        gateway.permissions = AgentPermissions(control: control, edit: edit)
    }

    // MARK: - Encender y apagar (solo con el consentimiento de la pantalla)

    func start() {
        switch phase {
        case .starting, .live: return
        default: break
        }
        gateway.rotateToken()
        sincronizarPermisos()
        phase = .starting
        // Red local solo aquí, porque la persona ha pulsado «encender» en la pantalla
        // que explica qué significa; el servidor por defecto sigue siendo loopback.
        server.start(preferredPort: 7419, reach: .localNetwork) { [weak self] result in
            guard let self, self.phase == .starting else { return }
            switch result {
            case .success(let port):
                self.puerto = port
                self.direcciones = LoopbackHTTPServer.localNetworkAddresses()
                let host = self.direcciones.first ?? "127.0.0.1"
                self.gateway.publicBase = "http://\(host):\(port)"
                self.phase = .live
                self.startedAt = Date()
                self.scheduleAutoStop()
                self.model?.web.call("agentLive", true)
                self.log(AgentActivity(client: "House Control",
                                       title: String(localized: "Started on this network",
                                                     comment: "AI Access activity: the local link went live"),
                                       ok: true, quiet: false))
            case .failure:
                self.server.stop()
                self.phase = .failed(String(localized: "The local server could not start. Try again.",
                                            comment: "AI Access: starting the local link failed"))
            }
        }
    }

    func stop(motivo: MotivoParada = .manual) {
        guard phase != .off else { return }
        let wasLive = phase == .live
        server.stop()
        stopTimer?.invalidate()
        stopTimer = nil
        stopsAt = nil
        startedAt = nil
        puerto = nil
        direcciones = []
        phase = .off
        gateway.rotateToken() // el enlace viejo muere aunque vuelva la misma dirección
        if wasLive {
            model?.web.call("agentLive", false)
            let title: String
            switch motivo {
            case .manual:
                title = String(localized: "Stopped — the link no longer works",
                               comment: "AI Access activity: stopped by hand")
            case .automatica:
                title = String(localized: "Stopped automatically — the link no longer works",
                               comment: "AI Access activity: the auto-stop timer fired")
            case .segundoPlano:
                title = String(localized: "Stopped because House Control left the foreground — the link no longer works",
                               comment: "AI Access activity: the app went to the background")
            }
            log(AgentActivity(client: "House Control", title: title, ok: true, quiet: false))
        }
    }

    /// iOS pausa la app en segundo plano y el enlace dejaría de responder sin avisar:
    /// se apaga de verdad y la actividad dice por qué.
    func detenerPorSegundoPlano() {
        if phase == .live || phase == .starting { stop(motivo: .segundoPlano) }
    }

    /// Enlace nuevo sin apagar: el anterior deja de funcionar al instante.
    func nuevoEnlace() {
        guard phase == .live else { return }
        gateway.rotateToken()
        log(AgentActivity(client: "House Control",
                          title: String(localized: "New link — the old one no longer works",
                                        comment: "AI Access activity: the link was rotated"),
                          ok: true, quiet: false))
    }

    private func scheduleAutoStop() {
        stopTimer?.invalidate()
        stopTimer = nil
        let hours: Double? = ["1h": 1, "8h": 8][autoStop]
        guard let hours, let startedAt else { stopsAt = nil; return }
        let when = startedAt.addingTimeInterval(hours * 3600)
        stopsAt = when
        stopTimer = Timer.scheduledTimer(withTimeInterval: max(1, when.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop(motivo: .automatica) }
        }
    }

    private func log(_ entry: AgentActivity) {
        activity.append(entry)
        if activity.count > 200 { activity.removeFirst(activity.count - 200) }
    }

    // MARK: - Peticiones del asistente (AgentBackend)

    func agentRequest(_ request: [String: Any]) async throws -> [String: Any] {
        guard let model else { throw AgentError("House Control is not ready yet. Try again in a moment.") }
        // Una petición que llega mientras el plano se está sustituyendo espera a la
        // página nueva, como en el Mac.
        for _ in 0..<150 where !model.web.isReady {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard model.web.isReady else {
            throw AgentError("House Control is busy loading the home. Try again in a moment.")
        }
        var result = try await model.web.agentRequest(request)
        if let plan = result["savePlan"] as? [String: Any] {
            result["savePlan"] = nil
            do {
                try savePlan(plan)
            } catch {
                result = ["content": [["type": "text", "text": "Error: \(error.localizedDescription)"]], "isError": true,
                          "summary": "Floor plan not saved: \(error.localizedDescription)"]
            }
        }
        if result["undo"] as? Bool == true {
            result["undo"] = nil
            do {
                try undo()
                result["content"] = [["type": "text", "text": "Undone: the floor plan is back to how it was before the last change. The 3D model is updating."]]
            } catch {
                result = ["content": [["type": "text", "text": "Error: \(error.localizedDescription)"]], "isError": true, "summary": error.localizedDescription]
            }
        }
        return result
    }

    private func savePlan(_ plan: [String: Any]) throws {
        guard let model else { throw AgentError("House Control is not ready yet. Try again in a moment.") }
        if model.plans.activePlan != "custom", model.plans.hasCustomPlan {
            throw AgentError("The user is looking at a demo plan, and their own home is saved separately. Ask them to switch to \"My home\" first.")
        }
        let previous = model.plans.hasCustomPlan ? try? Data(contentsOf: model.plans.customPlanURL) : nil
        let previousActive = model.plans.activePlan
        // Guardar por el modelo: recarga el panel y el cambio viaja al Mac emparejado.
        try model.savePlan(plan)
        history.append((previous, previousActive))
        if history.count > 30 { history.removeFirst() }
    }

    func undo() throws {
        guard let model else { throw AgentError("House Control is not ready yet. Try again in a moment.") }
        guard let last = history.popLast() else { throw AgentError("There is no floor plan change to undo.") }
        if let data = last.data,
           let plan = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            try model.savePlan(plan)
        } else {
            model.removeCustomPlan()
            model.selectPlan(last.active)
        }
        log(AgentActivity(client: "House Control",
                          title: String(localized: "Undid the last floor plan change",
                                        comment: "AI Access activity: undo from the screen or the assistant"),
                          ok: true, quiet: false))
    }

    struct AgentError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}

/// La pantalla «Acceso IA»: encender con consentimiento, enlace y token, permisos,
/// cómo conectar el asistente y enseñarle las fotos, y la actividad en directo.
struct AccesoIAView: View {
    @Environment(AppModel.self) private var model
    @State private var copiado: String?

    var body: some View {
        @Bindable var acceso = model.accesoIA
        ScrollView {
            VStack(spacing: 26) {
                cabecera
                estado(acceso)
                if acceso.isLive { enlace(acceso) }
                permisos(acceso)
                comoConectar
                actividad(acceso)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .background(Theme.background)
        .navigationTitle("AI Access")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
    }

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Let your assistant see and edit this home")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text("House Control has no AI of its own and does not look at your photos. You show the photos to your assistant (Claude, ChatGPT…) in its own app, and the assistant edits the floor plan here through a private link.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private func estado(_ acceso: AnfitrionIA) -> some View {
        VStack(spacing: 10) {
            Card(padding: 16) {
                HStack(alignment: .top, spacing: 14) {
                    IconBadge(symbol: "sparkles", tint: acceso.isLive ? Theme.green : Theme.muted)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            if acceso.isLive { StatusDot(color: Theme.green, pulsing: false) }
                            Text(verbatim: tituloEstado(acceso))
                                .font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                        }
                        Text(verbatim: detalleEstado(acceso))
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            switch acceso.phase {
            case .off, .failed:
                Button { acceso.start() } label: {
                    Label("Turn on AI Access on this network", systemImage: "wifi")
                }
                .buttonStyle(PrimaryButtonStyle())
            case .starting:
                Button {} label: { Label("Starting…", systemImage: "wifi") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(true)
            case .live:
                HStack(spacing: 10) {
                    Button { acceso.nuevoEnlace() } label: { Label("New link", systemImage: "arrow.triangle.2.circlepath") }
                        .buttonStyle(SecondaryButtonStyle())
                    Button { acceso.stop() } label: { Text("Stop AI Access") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.red))
                }
            }
            Footnote(text: String(localized: "Anyone on this Wi-Fi network who has the link can do what the switches below allow, until you stop it. It is off by default, each start makes a new link, and it stops by itself when the app leaves the foreground.",
                                  comment: "AI Access: the consent warning under the start button"))
        }
    }

    private func tituloEstado(_ acceso: AnfitrionIA) -> String {
        switch acceso.phase {
        case .off: return String(localized: "Off. Nothing is listening.", comment: "AI Access: state while off")
        case .starting: return String(localized: "Starting…", comment: "AI Access: state while starting")
        case .live: return String(localized: "On this Wi-Fi network", comment: "AI Access: state while live")
        case .failed: return String(localized: "It could not start", comment: "AI Access: state after a failed start")
        }
    }

    private func detalleEstado(_ acceso: AnfitrionIA) -> String {
        switch acceso.phase {
        case .off:
            return String(localized: "Your assistant cannot reach this home until you turn it on.",
                          comment: "AI Access: under the off state")
        case .starting:
            return String(localized: "Opening the private link on this network…",
                          comment: "AI Access: under the starting state")
        case .live:
            if acceso.sinDireccionLocal {
                return String(localized: "No Wi-Fi address was found, so the link only works on this device. Join a Wi-Fi network and start again.",
                              comment: "AI Access: live but without a local address")
            }
            var text = String(localized: "Keep House Control in the foreground and on the same Wi-Fi as your assistant.",
                              comment: "AI Access: under the live state")
            if let stopsAt = acceso.stopsAt {
                text += " " + String(localized: "It stops by itself at", comment: "AI Access: before the auto-stop time")
                    + " " + stopsAt.formatted(date: .omitted, time: .shortened) + "."
            }
            return text
        case .failed(let message):
            return message
        }
    }

    @ViewBuilder
    private func enlace(_ acceso: AnfitrionIA) -> some View {
        VStack(spacing: 10) {
            SectionTitle("Private link")
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    if let link = acceso.linkURL {
                        Text(verbatim: link)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 10) {
                            botonCopiar(link, id: "link", titulo: "Copy link", symbol: "doc.on.doc")
                            ShareLink(item: link) { Label("Share link", systemImage: "square.and.arrow.up") }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                    }
                    if let mcp = acceso.mcpURL {
                        Divider().overlay(Theme.line)
                        Text("MCP address").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.muted)
                        Text(verbatim: mcp)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        botonCopiar(mcp, id: "mcp", titulo: "Copy MCP address", symbol: "doc.on.doc")
                    }
                    if let token = acceso.token {
                        Divider().overlay(Theme.line)
                        Text("Token").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.muted)
                        Text(verbatim: token)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                        botonCopiar(token, id: "token", titulo: "Copy token", symbol: "key.fill")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Footnote(text: String(localized: "The token is already inside the link; you only need it on its own for clients that ask for it separately. Treat the link like a house key.",
                                  comment: "AI Access: under the link, MCP address and token"))
            if !acceso.enlacesAlternativos.isEmpty {
                Card(padding: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Also reachable at").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.muted)
                        ForEach(acceso.enlacesAlternativos, id: \.self) { otro in
                            Text(verbatim: otro)
                                .font(.system(size: 13.5, design: .monospaced))
                                .foregroundStyle(Theme.text)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func permisos(_ acceso: AnfitrionIA) -> some View {
        VStack(spacing: 10) {
            SectionTitle("What it may do")
            Card(padding: 16) {
                VStack(spacing: 14) {
                    Toggle("Lights, climate and scenes", isOn: Binding(get: { acceso.control }, set: { acceso.fijarControl($0) }))
                    Divider().overlay(Theme.line)
                    Toggle("Edit the floor plan", isOn: Binding(get: { acceso.edit }, set: { acceso.fijarEdit($0) }))
                    Divider().overlay(Theme.line)
                    Picker("Stop automatically", selection: Binding(get: { acceso.autoStop }, set: { acceso.fijarAutoStop($0) })) {
                        Text("After 1 hour").tag("1h")
                        Text("After 8 hours").tag("8h")
                        Text("Never").tag("never")
                    }
                }
                .font(.system(size: 16))
                .foregroundStyle(Theme.text)
                .tint(Theme.accent)
            }
            if acceso.puedeDeshacer {
                Button { try? acceso.undo() } label: { Label("Undo home edit", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var comoConectar: some View {
        VStack(spacing: 10) {
            SectionTitle("How to connect your assistant")
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    paso("1. Turn AI Access on here and keep House Control in the foreground, on the same Wi-Fi as the assistant.")
                    paso("2. Copy the private link (for a chat) or the MCP address (for Claude Code, Cursor or another MCP client on that network).")
                    paso("3. Show your assistant the photos of the room in its own app and ask it to rebuild the room in House Control. It reads the guide, edits the plan and can render the home to check its work.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Footnote(text: String(localized: "A chat in the cloud (ChatGPT or Claude on the web) cannot open an address on your Wi-Fi, and iOS cannot run the tunnel the Mac uses. For those, use AI Access on the Mac; from this iPhone the assistant has to be on the same network.",
                                  comment: "AI Access: the honest limit of the local link"))
        }
    }

    private func paso(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.system(size: 14.5))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func actividad(_ acceso: AnfitrionIA) -> some View {
        VStack(spacing: 10) {
            SectionTitle("Activity")
            if acceso.activity.isEmpty {
                Card(padding: 16) {
                    Text("No assistant has connected yet.")
                        .font(.system(size: 14.5)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Card {
                    ForEach(Array(acceso.activity.suffix(30).reversed().enumerated()), id: \.offset) { index, entry in
                        if index > 0 { RowDivider() }
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: entry.ok ? "sparkles" : "exclamationmark.triangle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(entry.ok ? Theme.accent : Theme.red)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: entry.title)
                                    .font(.system(size: 14.5)).foregroundStyle(Theme.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(verbatim: entry.client + " · " + entry.date.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 12.5)).foregroundStyle(Theme.faint)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func botonCopiar(_ text: String, id: String, titulo: LocalizedStringKey, symbol: String) -> some View {
        Button { copiar(text, id: id) } label: {
            if copiado == id {
                Label("Copied", systemImage: "checkmark")
            } else {
                Label(titulo, systemImage: symbol)
            }
        }
        .buttonStyle(SecondaryButtonStyle())
    }

    private func copiar(_ text: String, id: String) {
        UIPasteboard.general.string = text
        copiado = id
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiado == id { copiado = nil }
        }
    }
}

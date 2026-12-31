import SwiftUI
import WebKit
import OSLog
import HouseCore

/// Una WKWebView que muestra la interfaz web, más el puente JSON en ambas direcciones: la casa 3D y
/// su panel («panel», la misma página que el Mac muestra en su desplegable de la barra de menús) o el editor de la casa
/// («editor», la ventana del editor del Mac adaptada a un teléfono).
@MainActor
final class HomeWeb: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let mode: String
    var onMessage: (([String: Any]) -> Void)?
    private let configuration: WKWebViewConfiguration
    private var view: WKWebView?
    private var boot: (() -> [String: Any])?
    /// Lo pone el mensaje «ready» de la página; una carga que nunca llega se reintenta.
    /// El anfitrión de Acceso IA lo espera antes de pasarle peticiones del asistente.
    private(set) var isReady = false
    private var retries = 0
    private var watchdog: DispatchWorkItem?

    /// La interfaz web compilada dentro del paquete de la app.
    static var assetRoot: URL {
        (Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")).appendingPathComponent("dist")
    }

    init(persistent: Bool, mode: String = "panel") {
        self.mode = mode
        configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(AssetSchemeHandler(root: Self.assetRoot), forURLScheme: AssetSchemeHandler.scheme)
        configuration.allowsInlineMediaPlayback = true
        // Una ejecución contra una carpeta de datos desechable tampoco debe tocar el estado guardado del panel.
        if !persistent { configuration.websiteDataStore = .nonPersistent() }
        super.init()
        configuration.userContentController.add(self, name: "house")
    }

    /// La vista web, creada la primera vez que SwiftUI la pone en pantalla. Una creada antes, antes de que la
    /// app tenga su ventana (el modelo se crea al arrancar), aborta la app en el primer toque en
    /// iOS 17: al grafo de gestos de UIKit le falta un nodo para los gestos de WebKit
    /// («Invalid parameter not satisfying: targetNode»).
    var webView: WKWebView {
        if let view { return view }
        let webView = FoldWebView(frame: .zero, configuration: configuration)
        webView.onFold = { [weak self] _ in self?.sendFold() }
        webView.onCorners = { [weak self] _ in self?.sendCorners() }
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = UIColor(Theme.background)
        webView.scrollView.backgroundColor = UIColor(Theme.background)
        webView.scrollView.isScrollEnabled = false
        // La página evita que los campos de texto la amplíen (`maximum-scale=1` en index.html).
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsLinkPreview = false
        #if DEBUG
        webView.isInspectable = true
        #endif
        view = webView
        if boot != nil { reload() }
        return webView
    }

    /// Carga la página ahora si la vista web está en pantalla, si no en cuanto lo esté.
    func load(boot: @escaping () -> [String: Any]) {
        self.boot = boot
        if view != nil { reload() }
    }

    /// Una recarga pedida desde fuera (cambio de casa, proceso de WebContent
    /// descartado por iOS) empieza de cero el contador de reintentos: antes
    /// quedaba agotado para siempre tras dos arranques sin respuesta y la
    /// vista ya no se recuperaba aunque se recargara. Solo el propio
    /// vigilante pasa `reintentando: true` para no reiniciarlo.
    func reload(reintentando: Bool = false) {
        guard let view, let boot else { return }
        if !reintentando { retries = 0 }
        let controller = configuration.userContentController
        controller.removeAllUserScripts()
        var payload = boot()
        payload["mode"] = mode
        payload["platform"] = "ios"
        // El idioma de la app (la elección del usuario, si no la del dispositivo), para el texto propio de la página.
        payload["lang"] = AppLanguage.code
        payload["apariencia"] = Theme.aparienciaWeb
        // Un iPad dispone los controles para su pantalla más grande.
        payload["device"] = UIDevice.current.userInterfaceIdiom == .pad ? "pad" : "phone"
        controller.addUserScript(WKUserScript(source: "window.__HOUSE_BOOT__ = \(WebJSON.literal(payload));",
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: Self.errorReporter, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        view.load(URLRequest(url: URL(string: "\(AssetSchemeHandler.indexURL)?mode=\(mode)")!))

        // Justo después de un arranque en frío los procesos de WebKit pueden ser tan lentos que pierdan la primera
        // carga; una página que no ha dado señales se carga otra vez. Cada
        // reintento espera más que el anterior (un arranque lento no debe
        // cortarse a los 8 s una y otra vez) y, si aun así no responde, se
        // deja constancia en el registro en vez de quedarse en blanco en
        // silencio: el siguiente cambio de casa o reapertura recarga con el
        // contador a cero.
        isReady = false
        armWatchdog(after: 8 + Double(retries) * 7)
    }

    private func armWatchdog(after seconds: Double) {
        watchdog?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self, !self.isReady else { return }
            guard self.retries < 4 else {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "HouseControl", category: "web-\(self.mode)")
                    .error("La página no respondió tras \(self.retries) reintentos; se espera a la próxima recarga")
                return
            }
            self.retries += 1
            self.reload(reintentando: true)
        }
        watchdog = check
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: check)
    }

    /// Los errores de script de la página acaban en el registro del dispositivo (Consola, `log stream`).
    private static let errorReporter = """
        (() => {
          const tell = (text) => window.webkit.messageHandlers.house.postMessage({ type: 'log', text: String(text) });
          window.addEventListener('error', (e) => tell(`${e.message} (${(e.filename || '').split('/').pop()}:${e.lineno})`), true);
          window.addEventListener('unhandledrejection', (e) => tell(`unhandled: ${e.reason && e.reason.message || e.reason}`));
        })();
        """

    /// Evita que la página responda (el manejador de mensajes retiene este objeto).
    func detach() {
        watchdog?.cancel()
        configuration.userContentController.removeScriptMessageHandler(forName: "house")
        view?.stopLoading()
    }

    /// Llama a `window.house.<función>(…args)` en la página.
    func call(_ function: String, _ args: Any...) {
        view?.evaluateJavaScript(WebJSON.call(function, args), completionHandler: nil)
    }

    /// Dónde se pliega la pantalla de un iPhone Duo, para que la página se disponga alrededor (FoldWebView).
    private func sendFold() {
        guard isReady, mode == "panel" else { return }
        if let fold = (view as? FoldWebView)?.fold {
            call("setFold", ["x": fold.minX, "y": fold.minY, "width": fold.width, "height": fold.height])
        } else {
            call("setFold", NSNull())
        }
    }

    /// Las esquinas superiores que algo cubre (la barra de estado del iPhone Duo), como variables CSS de las que las barras
    /// superiores del panel y del editor mantienen alejados sus botones (style.css, editor.css).
    private func sendCorners() {
        guard isReady, let corners = (view as? FoldWebView)?.corners else { return }
        let script = """
            (() => { const s = document.documentElement.style;
              s.setProperty('--corner-top', '\(Int(corners.top))px');
              s.setProperty('--corner-left', '\(Int(corners.left))px');
              s.setProperty('--corner-right', '\(Int(corners.right))px'); })();
            """
        view?.evaluateJavaScript(script, completionHandler: nil)
    }

    /// Una petición de Acceso IA, ejecutada en la página del panel, donde vive el estado
    /// de cada dispositivo (`incoming.agent` en web/src/main.js, herramientas en
    /// web/src/agent/tools.js). Es el mismo puente que usa el Mac en AgentController:
    /// la casa no tiene modelo propio, la edita el asistente externo de la persona.
    func agentRequest(_ request: [String: Any]) async throws -> [String: Any] {
        let raw = try await webView.callAsyncJavaScript("return await window.house.agent(request)",
                                                        arguments: ["request": request], contentWorld: .page)
        guard let text = raw as? String, let data = text.data(using: .utf8),
              let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AgentWebError.notUnderstood
        }
        return result
    }

    enum AgentWebError: LocalizedError {
        case notUnderstood
        var errorDescription: String? { "House Control did not understand the request." }
    }

    func reply(to message: [String: Any], _ result: Any) {
        guard let id = message["callId"] as? Int else { return }
        call("reply", id, result)
    }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let body = message.body as? [String: Any] else { return }
            if body["type"] as? String == "log" {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "HouseControl", category: "web-\(mode)").error("\(body["text"] as? String ?? "", privacy: .public)")
                return
            }
            if body["type"] as? String == "booting" {
                // La página vive y está arrancando (main.js lo manda antes
                // del trabajo pesado): no es «ready» todavía, pero tampoco
                // un WebContent sin respuesta, así que el vigilante le da
                // más margen en vez de cortarla a los 8 s.
                if !isReady { armWatchdog(after: 25) }
                return
            }
            if body["type"] as? String == "ready" {
                isReady = true
                retries = 0
                if (view as? FoldWebView)?.fold != nil { sendFold() }
                sendCorners()
            }
            onMessage?(body)
        }
    }

    nonisolated func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                             decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        MainActor.assumeIsolated {
            // La interfaz nunca navega fuera; todo lo externo se abre en Safari.
            if let url = action.request.url, let scheme = url.scheme, ["http", "https"].contains(scheme),
               action.navigationType == .linkActivated {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }

    /// iOS puede descartar el proceso de la página mientras la app está en segundo plano.
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        MainActor.assumeIsolated { reload() }
    }

    /// Una navegación que falla antes de «ready» (proceso de WebContent
    /// caído al arrancar) no debe esperar al vigilante ni quedarse en
    /// blanco: se reintenta por la misma vía con espera creciente. La
    /// cancelación es nuestra (enlaces externos a Safari) y se ignora.
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                             withError error: Error) {
        MainActor.assumeIsolated { navigationFailed(error) }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { navigationFailed(error) }
    }

    private func navigationFailed(_ error: Error) {
        guard !isReady, (error as NSError).code != NSURLErrorCancelled else { return }
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "HouseControl", category: "web-\(mode)")
            .error("Navegación fallida antes de ready: \(error.localizedDescription, privacy: .public)")
        armWatchdog(after: 1 + Double(retries) * 7)
    }
}

struct HomeWebView: UIViewRepresentable {
    let web: HomeWeb

    func makeUIView(context: Context) -> WKWebView { web.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

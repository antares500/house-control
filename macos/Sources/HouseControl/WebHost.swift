import AppKit
import WebKit
import HouseCore

/// Recibe el clic que llega a una ventana que no es la principal (la isla nunca lo es:
/// pasar sobre la muesca no debe robar el teclado a la aplicación en la que escribes).
private final class FirstMouseWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Un WKWebView que muestra la interfaz web en uno de sus modos («panel», «editor», «island» o «agent»),
/// más el puente de mensajes JSON en ambos sentidos.
final class WebHost: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: WKWebView
    let mode: String
    var onMessage: (([String: Any]) -> Void)?
    /// Verdadero cuando la página ha arrancado e informado «ready»; falso de nuevo mientras recarga.
    private(set) var isReady = false
    private var bootProvider: () -> [String: Any]
    private var evalTimer: Timer?

    /// Dónde vive la interfaz web: la carpeta indicada por el entorno, el bundle de la
    /// aplicación empaquetada o, al ejecutar el ejecutable suelto desde Xcode/SwiftPM,
    /// el `web/dist` del repositorio buscado subiendo desde el ejecutable y el directorio
    /// actual. Sin esto, el panel transparente se abría vacío y el clic parecía no hacer nada:
    /// solo `scripts/build-app.sh` copia la web dentro de `HouseControl.app`.
    static var assetRoot: URL {
        if let dir = ProcessInfo.processInfo.environment["HOUSE_WEB_DIR"] { return URL(fileURLWithPath: dir) }
        let enBundle = (Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")).appendingPathComponent("web")
        if FileManager.default.fileExists(atPath: enBundle.appendingPathComponent("index.html").path) {
            return enBundle
        }
        var inicios: [URL] = [URL(fileURLWithPath: FileManager.default.currentDirectoryPath)]
        if let ejecutable = Bundle.main.executableURL { inicios.append(ejecutable.deletingLastPathComponent()) }
        for inicio in inicios {
            var carpeta = inicio
            for _ in 0..<10 {
                for candidato in ["web/dist", "web"] {
                    let ruta = carpeta.appendingPathComponent(candidato)
                    if FileManager.default.fileExists(atPath: ruta.appendingPathComponent("index.html").path) {
                        return ruta
                    }
                }
                let padre = carpeta.deletingLastPathComponent()
                if padre.path == carpeta.path { break }
                carpeta = padre
            }
        }
        return enBundle
    }

    /// Los idiomas a los que está traducida la aplicación, inglés primero (AppLanguage.all de iPhone).
    static let languages = ["en", "ja", "fr", "es", "de", "it", "el", "tr", "zh-Hant", "ru"]

    /// El idioma de los textos: el primero del usuario para el que hay traducción (ver Localizacion).
    /// Sin aplicación empaquetada no hay .lproj en Bundle.main y todo caía al inglés.
    /// `-AppleLanguages '(es)'` en la línea de comandos elige uno para una ejecución.
    static var language: String { Localizacion.idioma }

    init(mode: String, transparent: Bool, boot: @escaping () -> [String: Any]) {
        self.mode = mode
        self.bootProvider = boot
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AssetSchemeHandler(root: Self.assetRoot), forURLScheme: AssetSchemeHandler.scheme)
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        // Una ejecución con carpeta de datos desechable tampoco debe tocar el estado guardado del panel.
        if ProcessInfo.processInfo.environment["HOUSE_DATA_DIR"] != nil { config.websiteDataStore = .nonPersistent() }
        webView = FirstMouseWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.add(self, name: "house")
        webView.navigationDelegate = self
        if transparent {
            webView.setValue(false, forKey: "drawsBackground")
            if #available(macOS 12.0, *) { webView.underPageBackgroundColor = .clear }
        }
        webView.allowsMagnification = false
        // WebKit deja de dibujar en ventanas que el sistema marca ocultas, que son todas
        // con la pantalla bloqueada. HOUSE_RENDER_HIDDEN=1 mantiene la página dibujando
        // ahí, para poder capturar en un Mac sin nadie delante.
        if ProcessInfo.processInfo.environment["HOUSE_RENDER_HIDDEN"] != nil,
           webView.responds(to: Selector(("_setWindowOcclusionDetectionEnabled:"))) {
            webView.setValue(false, forKey: "windowOcclusionDetectionEnabled")
        }
        if let folder = ProcessInfo.processInfo.environment["HOUSE_EVAL_DIR"] { watchScripts(in: URL(fileURLWithPath: folder)) }
    }

    /// HOUSE_EVAL_DIR=<carpeta>: comprobaciones automatizadas de interfaz. Un archivo `<modo>.js` ahí se ejecuta en esa
    /// página como cuerpo de una función asíncrona y luego se borra; lo que devuelve se escribe en
    /// `<modo>.json` (o `{"error": …}`). Solo para instancias de prueba.
    private func watchScripts(in folder: URL) {
        let script = folder.appendingPathComponent("\(mode).js")
        let result = folder.appendingPathComponent("\(mode).json")
        evalTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            guard let self, let source = try? String(contentsOf: script, encoding: .utf8) else { return }
            try? FileManager.default.removeItem(at: script)
            self.webView.callAsyncJavaScript(source, arguments: [:], in: nil, in: .page) { outcome in
                let value: Any
                switch outcome {
                case .success(let v): value = ["result": v]
                case .failure(let e): value = ["error": "\(e)"]
                }
                let data = (try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .fragmentsAllowed]))
                    ?? Data("{\"result\": \"(not JSON)\"}".utf8)
                try? data.write(to: result, options: .atomic)
            }
        }
    }

    func load() {
        isReady = false
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        var boot = bootProvider()
        boot["mode"] = mode
        // Las vistas web hablan el idioma de los menús y ventanas del Mac.
        if boot["lang"] == nil { boot["lang"] = Self.language }
        let json = WebJSON.literal(boot)
        controller.addUserScript(WKUserScript(source: "window.__HOUSE_BOOT__ = \(json);",
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: Self.errorReporter, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // Si la web no está (ejecutable suelto sin compilar `web/`), se dice en pantalla
        // en vez de enseñar un panel transparente que parece no responder al clic.
        if ProcessInfo.processInfo.environment["HOUSE_DEV_URL"] == nil,
           !FileManager.default.fileExists(atPath: Self.assetRoot.appendingPathComponent("index.html").path) {
            NSLog("House Control: no se encuentra la interfaz web en %@. Ejecuta scripts/build-app.sh o define HOUSE_WEB_DIR.", Self.assetRoot.path)
            webView.loadHTMLString("""
                <!doctype html><meta charset="utf-8">
                <body style="font:16px -apple-system;margin:40px;color:#111;background:#fff">
                <h1>Falta la interfaz web</h1>
                <p>Esta copia se ejecutó sin empaquetar. Compila la aplicación con
                <code>scripts/build-app.sh</code> y abre <code>build/HouseControl.app</code>,
                o define <code>HOUSE_WEB_DIR</code> apuntando a <code>web/dist</code>.</p></body>
                """, baseURL: nil)
            return
        }
        let base = ProcessInfo.processInfo.environment["HOUSE_DEV_URL"] ?? AssetSchemeHandler.indexURL
        webView.load(URLRequest(url: URL(string: "\(base)?mode=\(mode)")!))
    }

    /// Escribe un PNG de lo que muestra la página. Funciona con una ventana fuera de pantalla,
    /// cosa que una captura de pantalla no hace.
    func snapshot(to url: URL) {
        webView.takeSnapshot(with: nil) { image, _ in
            guard let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return }
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    /// Los errores de script de la página van al registro de la aplicación (stderr, Consola).
    private static let errorReporter = """
        (() => {
          const tell = (text) => window.webkit.messageHandlers.house.postMessage({ type: 'log', text: String(text) });
          window.addEventListener('error', (e) => tell(`${e.message} (${(e.filename || '').split('/').pop()}:${e.lineno})`), true);
          window.addEventListener('unhandledrejection', (e) => tell(`unhandled: ${e.reason && e.reason.message || e.reason}`));
        })();
        """

    /// Llama a `window.house.<función>(…args)` en la página.
    func call(_ function: String, _ args: Any...) {
        webView.evaluateJavaScript(WebJSON.call(function, args), completionHandler: nil)
    }

    func reply(to message: [String: Any], _ result: Any) {
        guard let id = message["callId"] as? Int else { return }
        call("reply", id, result)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if body["type"] as? String == "log" {
            NSLog("House Control web (%@): %@", mode, body["text"] as? String ?? "")
            return
        }
        if body["type"] as? String == "ready" { isReady = true }
        onMessage?(body)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // La interfaz nunca navega fuera; todo lo externo se abre en el navegador predeterminado.
        if let url = action.request.url, let scheme = url.scheme,
           ["http", "https"].contains(scheme), url.host != "localhost", action.navigationType == .linkActivated {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
}

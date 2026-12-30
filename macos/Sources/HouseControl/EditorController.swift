import AppKit
import WebKit

/// Ventana normal que aloja el editor de la casa (habitaciones, dispositivos, enlaces Smart Life).
final class EditorController: NSObject, NSWindowDelegate {
    let host: WebHost
    let window: NSWindow
    var onClose: (() -> Void)?
    /// El plano del editor difiere del guardado (lo informa la página, ver `editorDirty`).
    private(set) var isDirty = false

    init(host: WebHost) {
        self.host = host
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = cadena("House Control — Edit Home", comment: "Título de la ventana del editor")
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(calibratedRed: 0.04, green: 0.055, blue: 0.1, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 980, height: 640)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = host.webView
        window.center()
        window.setFrameAutosaveName("HouseControlEditor")
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func setDirty(_ dirty: Bool) {
        isDirty = dirty
        window.isDocumentEdited = dirty // el punto en el botón de cerrar
    }

    /// El botón de cerrar y ⌘W preguntan antes si hay cambios sin guardar.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard isDirty else { return true }
        confirmUnsaved { [weak self] proceed in
            if proceed { self?.window.close() }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    /// Guardar / Cancelar / Descartar, como hoja sobre el editor. `done(true)` cuando los cambios se guardan
    /// (igual que «Guardar y aplicar») o se descartan; `done(false)` si el usuario cancela o el
    /// guardado falla (el editor dice por qué). No se llama si la pregunta ya está en pantalla.
    func confirmUnsaved(_ done: @escaping (Bool) -> Void) {
        guard isDirty else { done(true); return }
        show()
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = cadena("Save the changes to this home?")
        alert.informativeText = cadena("Your edits to the plan are not saved yet. If you don’t save them, they are lost.")
        alert.addButton(withTitle: cadena("Save"))
        alert.addButton(withTitle: cadena("Cancel"))
        let discard = alert.addButton(withTitle: cadena("Discard", comment: "Botón: tirar los cambios sin guardar"))
        discard.keyEquivalent = "d"
        discard.keyEquivalentModifierMask = .command
        if #available(macOS 11.0, *) { discard.hasDestructiveAction = true }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                self.host.webView.callAsyncJavaScript("return await window.house.saveForClose()", arguments: [:],
                                                      in: nil, in: .page) { [weak self] result in
                    if case .success(let saved) = result, saved as? Bool == true {
                        self?.setDirty(false)
                        done(true)
                    } else {
                        done(false)
                    }
                }
            case .alertThirdButtonReturn:
                self.setDirty(false)
                done(true)
            default:
                done(false)
            }
        }
    }
}

import UIKit

/// La mitad nativa de las cámaras del panel: las fotos fijas que pide la página viajan como
/// URL de datos, y una captura que hace la persona va a la hoja de compartir (Guardar imagen la pone en Fotos).
enum CameraSupport {
    static func dataURL(_ jpeg: Data) -> String { "data:image/jpeg;base64," + jpeg.base64EncodedString() }

    static func image(fromDataURL text: String) -> UIImage? {
        guard let comma = text.firstIndex(of: ","), let data = Data(base64Encoded: String(text[text.index(after: comma)...])) else { return nil }
        return UIImage(data: data)
    }

    /// Ofrece `image` para guardar o enviar, desde la ventana en la que está `view`.
    @MainActor
    static func share(_ image: UIImage, from view: UIView) {
        guard var top = view.window?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY * 0.6, width: 1, height: 1)
        }
        top.present(sheet, animated: true)
    }
}

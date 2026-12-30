import UIKit
import WebKit

/// La vista web, diciéndole a la página dónde se parte en dos una pantalla plegable (iPhone Duo), para que la
/// casa 3D y los controles se queden cada uno en una mitad en vez de sentarse sobre el pliegue
/// (web/src/ui/layout.js). El pliegue es la región de división activa de la pantalla: está solo mientras
/// el dispositivo está medio plegado. UIKit vuelve a disponer la vista cuando cambian las regiones, así que se
/// leen en cada disposición, y en cada actualización de la bisagra por si acaso.
///
/// También le dice a la página sobre qué esquinas superiores se sienta algo: la barra de estado del iPhone Duo
/// está en la esquina superior final de la pantalla, fuera del área segura, donde la propia
/// barra superior de la página tiene sus botones. Esas son las regiones de oclusión activas cerca del borde superior.
final class FoldWebView: WKWebView {
    /// El pliegue activo en coordenadas de la vista (px de página), o nil mientras la pantalla está plana.
    var onFold: ((CGRect?) -> Void)?
    private(set) var fold: CGRect?
    /// Cuánto hacia dentro desde los bordes izquierdo y derecho están cubiertas las esquinas superiores (px de página), y cuánto
    /// hacia abajo. Cero donde nada las cubre.
    var onCorners: ((UIEdgeInsets) -> Void)?
    private(set) var corners: UIEdgeInsets = .zero
    private var hinge: UIInteraction?
    private var halfOpen = false

    /// Cuánto de ancho se toma el pliegue donde el sistema no nombra ninguno (abajo).
    private static let crease: CGFloat = 24

    override func layoutSubviews() {
        super.layoutSubviews()
        readFold()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), window != nil, hinge == nil {
            let interaction = UIHingeInteraction { [weak self] _, update in
                self?.halfOpen = update.hinge?.status == .partiallyOpen
                self?.readFold()
            }
            addInteraction(interaction)
            hinge = interaction
        }
        #endif
        readFold()
    }

    private func readFold() {
        var next: CGRect?
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            let regions = reservedRegions(kind: .division, options: .includeInactive)
            next = regions.filter(\.isActive).map(\.frame).map { $0.intersection(bounds) }
                .first { !$0.isNull && !$0.isEmpty }
                .map(\.integral)
            // Un sistema que no nombra ninguna división, activa o no, mientras la bisagra dice medio
            // abierto (el simulador del iPhone Duo hace esto): el pliegue va por el centro de la pantalla.
            if regions.isEmpty, halfOpen { next = middleOfScreen() }
            readCorners()
        }
        #endif
        guard next != fold else { return }
        fold = next
        onFold?(next)
    }

    /// Solo cuenta lo que yace a lo largo del borde superior, y solo algo más estrecho que la mitad de la
    /// vista: una esquina, no una banda a lo ancho de la pantalla (para eso está el área segura).
    private static let topBand: CGFloat = 96

    #if compiler(>=6.4)
    @available(iOS 27.1, *)
    private func readCorners() {
        var next = UIEdgeInsets.zero
        for region in reservedRegions(kind: .occlusion) where region.isActive {
            let rect = region.frame.intersection(bounds)
            guard !rect.isNull, !rect.isEmpty, rect.minY < Self.topBand, rect.width < bounds.width / 2 else { continue }
            if rect.midX > bounds.midX {
                next.right = max(next.right, bounds.maxX - rect.minX)
            } else {
                next.left = max(next.left, rect.maxX - bounds.minX)
            }
            next.top = max(next.top, rect.maxY)
        }
        next = UIEdgeInsets(top: next.top.rounded(.up), left: next.left.rounded(.up),
                            bottom: 0, right: next.right.rounded(.up))
        guard next != corners else { return }
        corners = next
        onCorners?(next)
    }
    #endif

    private func middleOfScreen() -> CGRect? {
        guard let screen = window?.windowScene?.screen else { return nil }
        let size = screen.bounds.size
        let centre = convert(CGPoint(x: size.width / 2, y: size.height / 2), from: screen.coordinateSpace)
        guard bounds.insetBy(dx: Self.crease, dy: Self.crease).contains(centre) else { return nil }
        let half = Self.crease / 2
        return size.width > size.height
            ? CGRect(x: centre.x - half, y: 0, width: Self.crease, height: bounds.height).integral
            : CGRect(x: 0, y: centre.y - half, width: bounds.width, height: Self.crease).integral
    }
}

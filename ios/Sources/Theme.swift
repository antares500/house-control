import SwiftUI

/// La paleta del panel 3D, para que las pantallas nativas se lean como la misma app.
enum Theme {
    static let background = Color(red: 0.039, green: 0.055, blue: 0.102)
    static let raised = Color(red: 0.075, green: 0.094, blue: 0.157)
    static let surface = Color.white.opacity(0.055)
    static let surfaceHigh = Color.white.opacity(0.1)
    static let line = Color.white.opacity(0.085)
    static let text = Color(red: 0.953, green: 0.961, blue: 0.98)
    static let muted = Color(red: 0.87, green: 0.9, blue: 0.97).opacity(0.6)
    static let faint = Color(red: 0.87, green: 0.9, blue: 0.97).opacity(0.36)
    static let accent = Color(red: 0.239, green: 0.545, blue: 1)
    static let warm = Color(red: 1, green: 0.706, blue: 0.42)
    static let green = Color(red: 0.29, green: 0.87, blue: 0.5)
    static let red = Color(red: 1, green: 0.47, blue: 0.43)
}

extension View {
    /// Mantiene el contenido de una pantalla a un ancho de mano, centrado, cuando la pantalla es más ancha que
    /// un teléfono (iPhone Duo abierto): las filas de ajustes estiradas a 900 puntos se leen mal.
    func readableWidth(_ width: CGFloat = 620) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}

/// Un panel de cristal redondeado: el contenedor de cada grupo de ajustes.
struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.line))
    }
}

/// En qué se ejecuta la app, para las frases que lo nombran («este iPhone», «este iPad»): cada una tiene
/// su propia clave, para que una traducción nunca pegue el nombre del dispositivo dentro de una frase.
enum Device {
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
}

/// El título en versalitas sobre un grupo de filas.
struct SectionTitle: View {
    let text: Text
    /// Un título escrito en el código: viene del catálogo de cadenas.
    init(_ key: LocalizedStringKey) { text = Text(key) }
    /// Un nombre de los datos del usuario (una habitación), tal cual.
    init(verbatim name: String) { text = Text(verbatim: name) }

    var body: some View {
        // En mayúsculas como las escribe el idioma (el griego pierde los acentos).
        text
            .textCase(.uppercase)
            .font(.system(size: 12, weight: .bold))
            .kerning(1.1)
            .foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// El cuadrado redondeado con un símbolo que abre una fila.
struct IconBadge: View {
    let symbol: String
    var tint: Color = Theme.accent
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct StatusDot: View {
    let color: Color
    var pulsing = false
    @State private var on = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .shadow(color: color.opacity(0.9), radius: 4)
            .opacity(pulsing && on ? 0.35 : 1)
            .animation(pulsing ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: on)
            .onAppear { on = true }
            .accessibilityHidden(true)
    }
}

struct RowDivider: View {
    var body: some View {
        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 66)
    }
}

/// La llamada a la acción azul.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(
                LinearGradient(colors: [Color(red: 0.353, green: 0.635, blue: 1), Color(red: 0.184, green: 0.482, blue: 0.949)],
                               startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Theme.accent.opacity(enabled ? 0.45 : 0), radius: 14, y: 8)
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.text

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Las filas se iluminan al pulsarlas, como una celda de lista.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(configuration.isPressed ? Theme.surfaceHigh : .clear)
    }
}

/// Un botón cápsula pequeño al final de una fila («Conectar», «Apagar»).
struct PillButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(tint == Theme.accent ? .white : tint)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(tint == Theme.accent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.surfaceHigh), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

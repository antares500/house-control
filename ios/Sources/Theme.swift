import SwiftUI

/// Sistema visual de las pantallas nativas: tinta sólida, superficies
/// neutras con profundidad sutil y el color solo en el icono y en la
/// acción. Sin degradados, sin bordes genéricos de lista y sin
/// chevrons de navegación: una tarjeta se entiende por su título y su
/// detalle, no por un «>» a la derecha. El único chevron permitido es
/// el de un desplegable real (`SeccionDesplegable`, hacia abajo) y el
/// del PTZ de una cámara.
enum Theme {
    /// Fondo tinta, sólido.
    static let background = Color(red: 0.035, green: 0.043, blue: 0.059)
    /// Superficie de tarjeta, sólida (no un velo blanco translúcido).
    static let raised = Color(red: 0.078, green: 0.094, blue: 0.122)
    static let surface = Color(red: 0.086, green: 0.102, blue: 0.133)
    /// Superficie pulsada / botón secundario / chip.
    static let surfaceHigh = Color(red: 0.125, green: 0.145, blue: 0.184)
    /// Solo divisores y el filo superior de una tarjeta.
    static let line = Color.white.opacity(0.07)
    static let text = Color(red: 0.961, green: 0.969, blue: 0.988)
    static let muted = Color(red: 0.624, green: 0.663, blue: 0.722)
    static let faint = Color(red: 0.431, green: 0.471, blue: 0.537)
    /// Acción principal.
    static let accent = Color(red: 0.220, green: 0.510, blue: 0.961)
    /// Avisos y lo cálido (luces).
    static let warm = Color(red: 1, green: 0.706, blue: 0.420)
    /// Conectado / se queda.
    static let green = Color(red: 0.302, green: 0.851, blue: 0.549)
    /// Solo eliminar y errores.
    static let red = Color(red: 1, green: 0.451, blue: 0.420)

    /// Radios coherentes en toda la app.
    static let radiusCard: CGFloat = 20
    static let radiusControl: CGFloat = 16
    static let radiusField: CGFloat = 12
}

extension View {
    /// Mantiene el contenido de una pantalla a un ancho de mano, centrado, cuando la pantalla es más ancha que
    /// un teléfono (iPhone Duo abierto): las filas de ajustes estiradas a 900 puntos se leen mal.
    func readableWidth(_ width: CGFloat = 620) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }

    /// El fondo de toda tarjeta: superficie sólida, filo de luz de un
    /// pelo y sombra corta. Seleccionada, el filo es el acento; nunca
    /// un borde plano de lista ni un degradado.
    func fondoTarjeta(seleccionado: Bool = false,
                      radio: CGFloat = Theme.radiusCard) -> some View {
        background(Theme.surface,
                   in: RoundedRectangle(cornerRadius: radio, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radio, style: .continuous)
                    .strokeBorder(seleccionado ? Theme.accent : Theme.line,
                                  lineWidth: seleccionado ? 1.5 : 1))
            .shadow(color: seleccionado
                        ? Theme.accent.opacity(0.18)
                        : Color.black.opacity(0.32),
                    radius: 10, y: 4)
    }
}

/// El contenedor de cada grupo: una tarjeta, no una sección de lista.
struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fondoTarjeta()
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
            .font(.system(size: 12, weight: .semibold))
            .kerning(1.2)
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// El cuadrado redondeado con un símbolo que abre una fila: el único
/// sitio donde vive el color de una marca o de una acción.
struct IconBadge: View {
    let symbol: String
    var tint: Color = Theme.accent
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: size * 0.30,
                                             style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .strokeBorder(tint.opacity(0.22)))
            .accessibilityHidden(true)
    }
}

/// Etiqueta pequeña de estado («Beta», «Recomendado», «En pantalla»).
struct EtiquetaEstado: View {
    let texto: String
    var tint: Color = Theme.warm

    var body: some View {
        Text(verbatim: texto)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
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
        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 64)
    }
}

/// Un desplegable real: título y un chevron hacia abajo, sutil, que
/// gira al abrir. Sustituye a `DisclosureGroup`, cuyo «>» lateral se
/// lee como navegación y no como «esto se despliega aquí dentro».
struct SeccionDesplegable<Content: View>: View {
    let titulo: String
    @Binding var expandido: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { expandido.toggle() }
                Haptics.shared.play("tick")
            } label: {
                HStack(spacing: 8) {
                    Text(verbatim: titulo)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.faint)
                        .rotationEffect(.degrees(expandido ? 180 : 0))
                }
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(expandido ? .isSelected : [])
            if expandido {
                content
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// La llamada a la acción: acento sólido, sin degradado.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16.5, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.accent,
                        in: RoundedRectangle(cornerRadius: Theme.radiusControl,
                                             style: .continuous))
            .shadow(color: Theme.accent.opacity(enabled ? 0.30 : 0),
                    radius: 12, y: 6)
            .opacity(enabled ? (configuration.isPressed ? 0.88 : 1) : 0.38)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.75),
                       value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.text
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.surfaceHigh,
                        in: RoundedRectangle(cornerRadius: Theme.radiusControl,
                                             style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusControl,
                                 style: .continuous)
                    .strokeBorder(Theme.line))
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.38)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.75),
                       value: configuration.isPressed)
    }
}

/// Las filas dentro de una tarjeta se iluminan al pulsarlas.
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
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background(tint == Theme.accent
                            ? AnyShapeStyle(Theme.accent)
                            : AnyShapeStyle(Theme.surfaceHigh),
                        in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    tint == Theme.accent ? Color.clear : Theme.line))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.75),
                       value: configuration.isPressed)
    }
}

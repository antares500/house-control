import SwiftUI

/// Sistema visual de las pantallas nativas: el cristal azul oscuro
/// original del panel 3D y de la web (`--bg`, `--glass`, `--glass-hi`,
/// `--line`, `--accent`). Superficies translúcidas suaves sobre el
/// fondo, sin bordes marcados ni filos duros: un grupo se entiende
/// por su título y su contenido, no por un marco. Sin chevrons de
/// navegación; el único chevron es el de un desplegable real
/// (`SeccionDesplegable`, hacia abajo) y el del PTZ de una cámara.
enum Theme {
    // Apariencia elegida en Ajustes › Apariencia y persistida:
    // tema de interfaz (oscuro, sepia o claro), estilo de la casa 3D
    // (arcilla, realista o contraste, lo aplica la web) y acento.
    // Sin elección: oscuro, el diseño original.
    static var tema: String {
        UserDefaults.standard.string(forKey: "apariencia.tema") ?? "oscuro"
    }
    static var estiloCasa: String {
        UserDefaults.standard.string(forKey: "apariencia.estiloCasa") ?? "realista"
    }
    static var acentoHex: String {
        UserDefaults.standard.string(forKey: "apariencia.acento") ?? "#3d8bff"
    }
    /// Lo que se pasa a la web en el boot y al cambiar en Ajustes.
    static var aparienciaWeb: [String: String] {
        ["tema": tema, "estiloCasa": estiloCasa, "acento": acentoHex]
    }
    static var esquema: ColorScheme { tema == "claro" ? .light : .dark }

    private static func c(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r, green: g, blue: b)
    }
    private static var claro: Bool { tema == "claro" }
    private static var sepia: Bool { tema == "sepia" }

    static var background: Color {
        claro ? c(0.933, 0.945, 0.965) : sepia ? c(0.129, 0.102, 0.071)
            : c(0.039, 0.055, 0.102)
    }
    static var raised: Color {
        claro ? .white : sepia ? c(0.18, 0.141, 0.094) : c(0.075, 0.094, 0.157)
    }
    /// Cristal: velo translúcido sobre el fondo, como `--glass`.
    static var surface: Color {
        claro ? Color.black.opacity(0.05) : sepia
            ? Color(red: 1, green: 0.91, blue: 0.78).opacity(0.06)
            : Color.white.opacity(0.055)
    }
    /// Cristal más presente (pulsado, botón secundario), como `--glass-hi`.
    static var surfaceHigh: Color {
        claro ? Color.black.opacity(0.09) : sepia
            ? Color(red: 1, green: 0.91, blue: 0.78).opacity(0.11)
            : Color.white.opacity(0.1)
    }
    /// Solo divisores entre filas de un mismo contenedor.
    static var line: Color {
        claro ? Color.black.opacity(0.1) : sepia
            ? Color(red: 1, green: 0.91, blue: 0.78).opacity(0.1)
            : Color.white.opacity(0.085)
    }
    static var text: Color {
        claro ? c(0.086, 0.125, 0.227) : sepia ? c(0.965, 0.925, 0.863)
            : c(0.953, 0.961, 0.98)
    }
    /// Texto secundario con contraste de verdad sobre el fondo de
    /// cada tema (antes 0,62/0,4 se quedaba en ~3:1 y ~2,4:1).
    static var muted: Color { text.opacity(0.8) }
    static var faint: Color { text.opacity(0.62) }
    /// Acción principal: el acento elegido (azul original por defecto).
    static var accent: Color { Color(hex: acentoHex) ?? c(0.239, 0.545, 1) }
    /// Componentes del acento, para oscurecerlo o elegir el texto
    /// que va encima según su luminancia.
    private static var acentoRGB: (Double, Double, Double) {
        var texto = acentoHex.trimmingCharacters(in: .whitespaces)
        if texto.hasPrefix("#") { texto.removeFirst() }
        guard texto.count == 6, let valor = UInt64(texto, radix: 16)
        else { return (0.239, 0.545, 1) }
        return (Double((valor >> 16) & 0xff) / 255,
                Double((valor >> 8) & 0xff) / 255,
                Double(valor & 0xff) / 255)
    }
    /// Acento sólido bajo texto: oscurecido para que el blanco
    /// llegue a 4,5:1 (el azul original se quedaba en 3,3:1).
    static var accentStrong: Color {
        let (r, g, b) = acentoRGB
        return c(r * 0.72, g * 0.72, b * 0.88)
    }
    /// Texto sobre el acento sólido, acorde a su fondo: blanco en
    /// acentos oscuros, tinta en acentos claros (amarillo, menta…).
    static var onAccent: Color {
        let (r, g, b) = acentoRGB
        let luminancia = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminancia > 0.55 ? c(0.086, 0.125, 0.227) : .white
    }
    /// Avisos y lo cálido (luces).
    static var warm: Color {
        claro ? c(0.851, 0.486, 0.118) : sepia ? c(0.91, 0.647, 0.345)
            : c(1, 0.706, 0.42)
    }
    /// Conectado / se queda.
    static var green: Color {
        claro ? c(0.114, 0.62, 0.341) : c(0.29, 0.87, 0.5)
    }
    /// Solo eliminar y errores.
    static var red: Color {
        claro ? c(0.839, 0.227, 0.18) : c(1, 0.47, 0.43)
    }

    /// Radios del diseño original: contenedor 22, acción 18/16, campo 12.
    static let radiusCard: CGFloat = 22
    static let radiusControl: CGFloat = 16
    static let radiusField: CGFloat = 12
}

extension View {
    /// Mantiene el contenido de una pantalla a un ancho de mano, centrado, cuando la pantalla es más ancha que
    /// un teléfono (iPhone Duo abierto): las filas de ajustes estiradas a 900 puntos se leen mal.
    func readableWidth(_ width: CGFloat = 620) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }

    /// El fondo de un contenedor: cristal translúcido redondeado,
    /// sin borde ni sombra. Seleccionado, el cristal se tiñe de
    /// acento en vez de marcarse con un filo.
    func fondoTarjeta(seleccionado: Bool = false,
                      radio: CGFloat = Theme.radiusCard) -> some View {
        background(seleccionado ? Theme.accent.opacity(0.16) : Theme.surface,
                   in: RoundedRectangle(cornerRadius: radio, style: .continuous))
    }
}

/// Un panel de cristal redondeado: el contenedor de cada grupo.
struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fondoTarjeta()
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusCard,
                                        style: .continuous))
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
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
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
            .background(tint.opacity(0.16),
                        in: RoundedRectangle(cornerRadius: size * 0.30,
                                             style: .continuous))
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
            .background(tint.opacity(0.16), in: Capsule())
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
        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 66)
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
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Theme.accentStrong,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Theme.accent.opacity(enabled ? 0.45 : 0), radius: 14, y: 8)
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
            .foregroundStyle(tint == Theme.accent ? Theme.onAccent : tint)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background(tint == Theme.accent
                            ? AnyShapeStyle(Theme.accentStrong)
                            : AnyShapeStyle(Theme.surfaceHigh),
                        in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.75),
                       value: configuration.isPressed)
    }
}

extension Color {
    /// «#rrggbb» tal como lo guarda el selector de acento.
    init?(hex: String) {
        var texto = hex.trimmingCharacters(in: .whitespaces)
        if texto.hasPrefix("#") { texto.removeFirst() }
        guard texto.count == 6, let valor = UInt64(texto, radix: 16) else { return nil }
        self.init(red: Double((valor >> 16) & 0xff) / 255,
                  green: Double((valor >> 8) & 0xff) / 255,
                  blue: Double(valor & 0xff) / 255)
    }
}

import AppKit
import SwiftUI
import HouseProviders
import HouseProvidersBridge

// Panel de salud de conexiones en Mac: la misma foto que en iPhone, desde el
// mismo gestor y el mismo informe saneado del núcleo. Copiar deja el texto
// listo para pegar en un mensaje de soporte, sin credenciales ni
// identificadores.

struct VistaSaludConexionesMac: View {
    @ObservedObject var gestor: GestorProveedoresDirectos
    @Environment(\.dismiss) private var dismiss

    @State private var ocupado = false
    @State private var copiado = false
    @State private var problema: String?

    private var informe: InformeSaludConexiones {
        gestor.informeSalud(plataforma: "Mac", versionApp: version)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "–") "
            + "(\(info?["CFBundleVersion"] as? String ?? "–"))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Salud de conexiones")
                        .font(.title3.weight(.semibold))
                    Text(verbatim: informe.resumen)
                        .font(.callout)
                        .foregroundStyle(AspectoMac.textoSecundario)
                }
                Spacer()
                if ocupado { ProgressView().controlSize(.small) }
                Button { dismiss() } label: { Text(verbatim: "Cerrar") }
                    .buttonStyle(.bordered)
                    .fontWeight(.semibold)
                    .keyboardShortcut(.cancelAction)
            }

            if let problema {
                Text(verbatim: problema)
                    .font(.callout)
                    .foregroundStyle(AspectoMac.rojo)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView {
                TarjetaMac {
                    ForEach(Array(informe.marcas.enumerated()),
                            id: \.element.id) { indice, salud in
                        if indice > 0 { SeparadorMac() }
                        HStack(spacing: 12) {
                            IconoMac(
                                simbolo: AspectoMarcaMac.simbolo(salud.marca),
                                tinte: AspectoMarcaMac.tinte(salud.marca))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Circle().fill(color(salud.nivel))
                                        .frame(width: 7, height: 7)
                                    Text(verbatim: salud.marca.displayName)
                                        .fontWeight(.semibold)
                                }
                                Text(verbatim: detalle(salud))
                                    .font(.callout)
                                    .foregroundStyle(AspectoMac.textoSecundario)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .frame(minHeight: 220)

            TituloSeccionMac("Diagnóstico para soporte")
            Text(verbatim: "Lo que se copia, sin credenciales, "
                + "correos, URLs ni identificadores:")
                .font(.callout)
                .foregroundStyle(AspectoMac.textoSecundario)
            ScrollView {
                Text(verbatim: informe.texto())
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 150)
            .background(AspectoMac.superficie,
                        in: RoundedRectangle(
                            cornerRadius: AspectoMac.radioTarjeta,
                            style: .continuous))
            .overlay(RoundedRectangle(
                cornerRadius: AspectoMac.radioTarjeta, style: .continuous)
                .strokeBorder(AspectoMac.borde, lineWidth: 1))

            HStack(spacing: 10) {
                Button {
                    actualizar()
                } label: {
                    Label("Actualizar ahora", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .fontWeight(.semibold)
                .disabled(ocupado)

                Button {
                    let portapapeles = NSPasteboard.general
                    portapapeles.clearContents()
                    portapapeles.setString(informe.texto(), forType: .string)
                    copiado = true
                } label: {
                    Label(copiado ? "Copiado" : "Copiar diagnóstico",
                          systemImage: copiado ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .fontWeight(.semibold)

                ShareLink(item: informe.texto()) {
                    Label("Compartir", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .fontWeight(.semibold)
                Spacer()
            }
        }
        .padding(22)
        .frame(width: 560)
        .fondoTintaMac()
        .task { await gestor.refrescarSalud() }
    }

    private func detalle(_ salud: SaludMarca) -> String {
        var partes = [salud.textoEstado]
        if salud.dispositivos > 0 {
            partes.append("\(salud.dispositivos) dispositivos "
                + "(\(salud.enLinea) en línea, \(salud.sinConexion) sin conexión)")
        }
        if let fecha = salud.ultimaSincronizacion {
            partes.append("última sincronización "
                + InformeSaludConexiones.textoAntiguedad(desde: fecha))
        } else if salud.configurada {
            partes.append("sin sincronizar en esta sesión")
        }
        if salud.fallosSeguidos > 0 {
            partes.append("\(salud.fallosSeguidos) fallos seguidos")
        }
        return partes.joined(separator: " · ")
    }

    private func color(_ nivel: NivelSaludMarca) -> Color {
        switch nivel {
        case .bien: return AspectoMac.menta
        case .atencion: return AspectoMac.ambar
        case .error: return AspectoMac.rojo
        case .sinConectar: return AspectoMac.textoTerciario
        }
    }

    private func actualizar() {
        ocupado = true
        problema = nil
        copiado = false
        Task {
            let fallidas = await gestor.actualizarMarcasConectadas()
            ocupado = false
            if !fallidas.isEmpty {
                problema = "No respondieron: "
                    + fallidas.map(\.displayName).joined(separator: ", ")
                    + ". Su estado queda arriba y en el diagnóstico."
            }
        }
    }
}

import SwiftUI
import UIKit
import HouseProviders
import HouseProvidersBridge

// Panel de salud de conexiones: estado por marca, última sincronización y
// diagnóstico saneado para copiar y pegar en soporte. No enseña credenciales
// ni nombres de dispositivos; el texto copiado sale de
// `InformeSaludConexiones.texto()`, que ya viene saneado del núcleo.

struct SaludConexionesView: View {
    @ObservedObject var gestor: GestorProveedoresDirectos

    @State private var ocupado = false
    @State private var copiado = false
    @State private var problema: String?

    private var informe: InformeSaludConexiones {
        gestor.informeSalud(plataforma: plataforma, versionApp: version)
    }

    private var plataforma: String { Device.isPad ? "iPad" : "iPhone" }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "–") "
            + "(\(info?["CFBundleVersion"] as? String ?? "–"))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                cabecera
                if let problema {
                    Text(verbatim: problema)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                marcas
                acciones
                vistaPrevia
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .background(Theme.background)
        .navigationTitle("Salud de conexiones")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if ocupado { ProgressView().tint(Theme.muted) }
            }
        }
        .task { await gestor.refrescarSalud() }
    }

    private var cabecera: some View {
        Card(padding: 16) {
            HStack(spacing: 14) {
                IconBadge(
                    symbol: informe.conProblemas == 0
                        ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                    tint: informe.conProblemas == 0 ? Theme.green : Theme.warm)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: informe.resumen)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: "Estado por marca y última sincronización. "
                        + "El diagnóstico para soporte no lleva credenciales, "
                        + "correos ni identificadores.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
            }
        }
    }

    private var marcas: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Marcas directas")
            Card {
                ForEach(Array(informe.marcas.enumerated()), id: \.element.id) {
                    indice, salud in
                    if indice > 0 { RowDivider() }
                    fila(salud)
                }
                if informe.marcas.isEmpty {
                    Text(verbatim: "Esta edición no incluye marcas directas.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                        .padding(16)
                }
            }
        }
    }

    private func fila(_ salud: SaludMarca) -> some View {
        HStack(spacing: 14) {
            IconBadge(
                symbol: AspectoMarca.simbolo(salud.marca),
                tint: AspectoMarca.tinte(salud.marca))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    StatusDot(color: color(salud.nivel), pulsing: false)
                    Text(verbatim: salud.marca.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text).lineLimit(1)
                }
                Text(verbatim: detalle(salud))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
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
        case .bien: return Theme.green
        case .atencion: return Theme.warm
        case .error: return Theme.red
        case .sinConectar: return Theme.faint
        }
    }

    private var acciones: some View {
        VStack(spacing: 10) {
            Button {
                actualizar()
            } label: {
                Label("Actualizar ahora", systemImage: "arrow.clockwise")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(ocupado)

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = informe.texto()
                    copiado = true
                } label: {
                    Label(copiado ? "Copiado" : "Copiar diagnóstico",
                          systemImage: copiado ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(SecondaryButtonStyle())

                ShareLink(item: informe.texto()) {
                    Label("Compartir", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var vistaPrevia: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Lo que se copia")
            Card(padding: 16) {
                Text(verbatim: informe.texto())
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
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

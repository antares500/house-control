import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    /// Cambiar el tema en Ajustes repinta la raíz con la paleta nueva.
    @AppStorage("apariencia.tema") private var temaApariencia = "oscuro"
    @AppStorage("apariencia.acento") private var acento = "#3d8bff"

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()
            HomeWebView(web: model.web)
                .ignoresSafeArea()
                #if ROOM_SCAN
                .fullScreenCover(isPresented: $model.showScan) { ScanScreen().environment(model) }
                #endif
            if let banner = model.banner {
                BannerView(banner: banner)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        // A cada una se le pasa el modelo mismo: en un Mac (la app de iPhone ejecutándose ahí) SwiftUI dimensiona
        // una hoja antes de que tenga el entorno de la vista de la que viene, y una vista que lee
        // el modelo entonces detiene la app («No Observable object of type AppModel found»).
        .sheet(isPresented: $model.showSettings) { SettingsView().environment(model).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $model.showWelcome) { WelcomeView().environment(model) }
        // Crear la casa empieza conectando las cuentas («conectar primero»); la casa a mano
        // es una alternativa dentro de esa pantalla, no la primera que se ve.
        .sheet(isPresented: $model.showNewHome) { ConectarPrimeroView().environment(model) }
        .fullScreenCover(isPresented: $model.showEditor, onDismiss: { model.editorClosed() }) { EditorScreen().environment(model) }
        .alert("Which home do you keep?", isPresented: Binding(get: { model.planChoice != nil && !model.showEditor },
                                                               set: { if !$0, model.planChoice != nil { model.planChoice = nil } }),
               presenting: model.planChoice) { choice in
            Button(Device.isPad ? String(localized: "Keep this iPad’s", comment: "Botón de alerta: mantener el plano de este dispositivo")
                   : String(localized: "Keep this iPhone’s", comment: "Botón de alerta: mantener el plano de este dispositivo")) {
                model.resolvePlanChoice(keepPhone: true)
            }
            Button(String(localized: "Keep \(choice.macName)’s", comment: "Botón de alerta: mantener el plano del ordenador enlazado; el marcador es su nombre")) {
                model.resolvePlanChoice(keepPhone: false)
            }
            Button("Decide later", role: .cancel) {}
        } message: { choice in
            Text(choice.macPlanName == choice.phonePlanName
                 ? String(localized: "“\(choice.phonePlanName)” was changed both here and on \(choice.macName) since they last synced. The one you keep replaces the other on both.",
                          comment: "Alerta; los marcadores son el nombre de la casa y el nombre del ordenador enlazado")
                 : Device.isPad
                 ? String(localized: "This iPad has “\(choice.phonePlanName)”, \(choice.macName) has “\(choice.macPlanName)”. The one you keep replaces the other on both.",
                          comment: "Alerta; los marcadores son la casa de este dispositivo, el nombre del ordenador enlazado y su casa")
                 : String(localized: "This iPhone has “\(choice.phonePlanName)”, \(choice.macName) has “\(choice.macPlanName)”. The one you keep replaces the other on both.",
                          comment: "Alerta; los marcadores son la casa de este dispositivo, el nombre del ordenador enlazado y su casa"))
        }
        .onOpenURL { model.open($0) }
        .preferredColorScheme(Theme.esquema)
        .tint(Theme.accent)
    }
}

private struct BannerView: View {
    let banner: Banner

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: banner.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(banner.tint)
            Text(banner.text)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
        .frame(maxWidth: 520)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

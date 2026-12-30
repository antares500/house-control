import SwiftUI

/// Ajustes › Idioma: los idiomas del dispositivo, o una de las traducciones de House Control.
/// iOS fija el idioma de una app al arrancar, así que un cambio surte efecto cuando la app se abre otra vez.
/// Tomado de GlassDash (`UI/LanguagePage.swift`), con el aspecto de los ajustes de aquí.
struct LanguagePage: View {
    @State private var chosen = AppLanguage.chosen
    @State private var askReopen = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Card { row(nil) }
                footnote(Device.isPad
                    ? String(localized: "House Control uses the first of your iPad's languages that it speaks, else English.",
                             comment: "Ajustes de idioma: bajo la elección que sigue los idiomas del dispositivo")
                    : String(localized: "House Control uses the first of your iPhone's languages that it speaks, else English.",
                             comment: "Ajustes de idioma: bajo la elección que sigue los idiomas del dispositivo"))
                Card {
                    ForEach(Array(AppLanguage.all.enumerated()), id: \.element) { index, language in
                        if index > 0 { RowDivider().padding(.leading, -52) }
                        row(language)
                    }
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .background(Theme.background)
        .navigationTitle(String(localized: "Language", comment: "Ajustes: el idioma de la app"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .languageReopenAlert(isPresented: $askReopen)
    }

    private func row(_ language: String?) -> some View {
        Button {
            guard language != chosen else { return }
            chosen = language
            AppLanguage.choose(language)
            askReopen = AppLanguage.next != AppLanguage.code
            Haptics.shared.play("tick")
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.map(AppLanguage.ownName) ?? LanguageChoice.sameAsDevice)
                        .font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                    if let detail = detail(language) {
                        Text(detail).font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: language == chosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(language == chosen ? Theme.accent : Theme.faint)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 60)
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityAddTraits(language == chosen ? .isSelected : [])
    }

    /// Bajo un idioma su nombre en el idioma propio de la app; bajo la elección del dispositivo, qué es eso ahora.
    private func detail(_ language: String?) -> String? {
        guard let language else { return AppLanguage.ownName(AppLanguage.device) }
        let name = AppLanguage.name(language)
        return name == AppLanguage.ownName(language) ? nil : name
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// La fila Idioma de Ajustes: le pasa a su etiqueta en qué está puesta la app, leído otra vez cada vez que
/// la fila vuelve a pantalla (después de la página de idioma).
struct LanguageRow<Label: View>: View {
    @ViewBuilder var label: (String) -> Label
    @State private var detail = LanguageChoice.current

    var body: some View {
        label(detail).onAppear { detail = LanguageChoice.current }
    }
}

enum LanguageChoice {
    /// El nombre propio del idioma elegido, o «Igual que el iPhone».
    static var current: String { AppLanguage.chosen.map(AppLanguage.ownName) ?? sameAsDevice }

    static var sameAsDevice: String {
        Device.isPad
            ? String(localized: "Same as iPad", comment: "Ajustes de idioma: seguir los idiomas del dispositivo")
            : String(localized: "Same as iPhone", comment: "Ajustes de idioma: seguir los idiomas del dispositivo")
    }
}

extension View {
    /// Después de que cambia el idioma: House Control lo toma cuando se abre otra vez, así que ofrece cerrarla ahora.
    func languageReopenAlert(isPresented: Binding<Bool>) -> some View {
        alert(String(localized: "Reopen House Control", comment: "Título de alerta tras elegir otro idioma"), isPresented: isPresented) {
            Button(String(localized: "Close House Control", comment: "Botón de alerta: sale de la app para que se abra en el idioma nuevo")) {
                // iOS solo da a una app su idioma al arrancar.
                exit(0)
            }
            Button(String(localized: "Later", comment: "Botón de alerta: seguir usando la app en el idioma actual por ahora"), role: .cancel) {}
        } message: {
            Text("House Control will be in \(AppLanguage.ownName(AppLanguage.next)) the next time it opens.",
                 comment: "Alerta tras elegir otro idioma; el marcador es el nombre propio del idioma, p. ej. Deutsch")
        }
    }
}

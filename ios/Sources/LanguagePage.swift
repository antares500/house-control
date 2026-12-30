import SwiftUI

/// Ajustes › Idioma: los idiomas como botones-tarjeta, no como lista.
/// El del dispositivo ocupa todo el ancho y cada traducción es un botón
/// en rejilla, con su nombre en su propio idioma para reconocerlo aunque
/// la app esté en otro. iOS fija el idioma de una app al arrancar, así
/// que un cambio surte efecto cuando la app se abre otra vez.
/// Tomado de GlassDash (`UI/LanguagePage.swift`), con el aspecto de aquí.
struct LanguagePage: View {
    @State private var chosen = AppLanguage.chosen
    @State private var askReopen = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                boton(nil)
                footnote(Device.isPad
                    ? String(localized: "House Control uses the first of your iPad's languages that it speaks, else English.",
                             comment: "Ajustes de idioma: bajo la elección que sigue los idiomas del dispositivo")
                    : String(localized: "House Control uses the first of your iPhone's languages that it speaks, else English.",
                             comment: "Ajustes de idioma: bajo la elección que sigue los idiomas del dispositivo"))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 12)],
                          spacing: 12) {
                    ForEach(AppLanguage.all, id: \.self) { language in
                        boton(language)
                    }
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
            .animation(.snappy, value: chosen)
        }
        .background(Theme.background)
        .navigationTitle(String(localized: "Language", comment: "Ajustes: el idioma de la app"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .languageReopenAlert(isPresented: $askReopen)
    }

    /// Un idioma como botón: nombre propio grande, el nombre en el idioma
    /// actual debajo si difiere, y la marca de elegido en la esquina.
    private func boton(_ language: String?) -> some View {
        Button {
            guard language != chosen else { return }
            chosen = language
            AppLanguage.choose(language)
            askReopen = AppLanguage.next != AppLanguage.code
            Haptics.shared.play("tick")
        } label: {
            ContenidoTarjetaDescriptiva(
                symbol: language == nil ? "iphone" : "character.bubble.fill",
                tint: Theme.accent,
                title: language.map(AppLanguage.ownName) ?? LanguageChoice.sameAsDevice,
                detail: detail(language) ?? "",
                seleccionado: language == chosen, chevron: false,
                horizontal: language == nil,
                alturaMinima: language == nil ? 96 : 132)
        }
        .buttonStyle(TarjetaBotonStyle())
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

import Foundation

/// El idioma en el que está el texto de la app: el primero de los idiomas del usuario para el que la app tiene
/// traducción (inglés si ninguno). La interfaz web recibe el mismo (la carga de arranque de HomeWeb).
/// Tomado de GlassDash, que habla los mismos idiomas.
enum AppLanguage {
    static var code: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// Los idiomas a los que está traducida la app, inglés primero.
    static let all = ["en", "ja", "fr", "es", "de", "it", "el", "tr", "zh-Hant", "ru"]

    /// El idioma elegido en los ajustes de la app (o en el ajuste por app de iOS, que lo guarda
    /// en el mismo sitio), nil cuando la app sigue al dispositivo.
    static var chosen: String? {
        let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        return (own?["AppleLanguages"] as? [String])?.first.map(ours)
    }

    /// Uno de `all` para un identificador de idioma («de-AT» → «de», «zh-Hant-TW» → «zh-Hant»).
    static func ours(_ identifier: String) -> String {
        all.first { identifier == $0 || identifier.hasPrefix($0 + "-") } ?? String(identifier.prefix(2))
    }

    /// En qué abre la app la próxima vez: el idioma elegido, si no el del dispositivo (como lo elige iOS).
    static var next: String { chosen ?? device }

    /// El idioma que la app toma de la lista propia del dispositivo.
    static var device: String {
        let languages = UserDefaults.standard.stringArray(forKey: "deviceLanguages") ?? Locale.preferredLanguages
        return Bundle.preferredLocalizations(from: all, forPreferences: languages).first ?? "en"
    }

    /// Guarda los idiomas del dispositivo mientras la app los sigue: una vez que la app tiene un idioma
    /// propio, iOS solo le muestra ese (`Locale.preferredLanguages`).
    static func noteDevice() {
        if chosen == nil { UserDefaults.standard.set(Locale.preferredLanguages, forKey: "deviceLanguages") }
    }

    /// Fija el idioma de la app (nil: de vuelta al del dispositivo). iOS lo lee cuando la app arranca,
    /// así que el texto cambia en el siguiente arranque.
    static func choose(_ language: String?) {
        if let language { UserDefaults.standard.set([language], forKey: "AppleLanguages") }
        else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
    }

    /// El nombre de un idioma en sí mismo («Deutsch», «日本語»).
    static func ownName(_ language: String) -> String {
        let here = Locale(identifier: language)
        return here.localizedString(forIdentifier: language).map { capitalizedFirst($0, in: here) } ?? language
    }

    /// El nombre de un idioma en el idioma de la app («alemán»).
    static func name(_ language: String) -> String {
        let here = Locale(identifier: code)
        return here.localizedString(forIdentifier: language).map { capitalizedFirst($0, in: here) } ?? language
    }

    private static func capitalizedFirst(_ s: String, in locale: Locale) -> String {
        s.prefix(1).uppercased(with: locale) + s.dropFirst()
    }
}

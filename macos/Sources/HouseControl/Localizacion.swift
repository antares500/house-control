import Foundation

/// Dónde están las cadenas traducidas y en qué idioma se muestran.
///
/// En la aplicación empaquetada, `scripts/build-app.sh` copia las carpetas `.lproj`
/// dentro de `HouseControl.app` y `Bundle.main` las encuentra. Al ejecutar el
/// ejecutable suelto desde Xcode/SwiftPM no hay aplicación ni `Info.plist`: las
/// cadenas viven en el bundle de recursos del módulo, junto al ejecutable, y
/// `String(localized:)` —que busca en `Bundle.main`— caía siempre al inglés de
/// la clave. Por eso los menús salían en inglés aunque el catálogo tiene español.
enum Localizacion {
    /// Los idiomas a los que está traducida la aplicación, inglés primero.
    static let idiomas = ["en", "ja", "fr", "es", "de", "it", "el", "tr", "zh-Hant", "ru"]

    /// El primer idioma del usuario para el que hay traducción; inglés si ninguno.
    /// `-AppleLanguages '(es)'` en la línea de comandos elige uno para una ejecución,
    /// porque entra en `Locale.preferredLanguages`.
    static let idioma: String = {
        for preferido in Locale.preferredLanguages {
            if let encontrado = idiomas.first(where: { preferido == $0 || preferido.hasPrefix($0 + "-") }) {
                return encontrado
            }
        }
        return "en"
    }()

    /// El bundle que de verdad contiene `Localizable` en el idioma elegido: el de la
    /// aplicación empaquetada o, en su defecto, el de recursos del módulo SwiftPM.
    static let bundle: Bundle = {
        var candidatos: [Bundle] = [Bundle.main]
        var carpetas: [URL] = []
        if let recursos = Bundle.main.resourceURL { carpetas.append(recursos) }
        if let ejecutable = Bundle.main.executableURL {
            carpetas.append(ejecutable.deletingLastPathComponent())
        }
        for carpeta in carpetas {
            let ruta = carpeta.appendingPathComponent("HouseControl_HouseControl.bundle")
            if let modulo = Bundle(url: ruta) { candidatos.append(modulo) }
        }
        for candidato in candidatos
        where candidato.path(forResource: "Localizable", ofType: "strings",
                             inDirectory: nil, forLocalization: idioma) != nil {
            return candidato
        }
        return Bundle.main
    }()
}

extension Bundle {
    /// El bundle de las cadenas traducidas, esté la aplicación empaquetada o no.
    static var cadenas: Bundle { Localizacion.bundle }
}

extension Locale {
    /// El idioma de la interfaz, para que las cadenas no dependan del `Info.plist`.
    static var cadenas: Locale { Locale(identifier: Localizacion.idioma) }
}

/// Una cadena visible, traducida desde el catálogo en el idioma del usuario.
/// Sustituye a `String(localized:)`, que sin aplicación empaquetada no encuentra
/// el catálogo y devuelve la clave en inglés.
func cadena(_ valor: String.LocalizationValue, comment: StaticString? = nil) -> String {
    String(localized: valor, bundle: .cadenas, locale: .cadenas, comment: comment)
}

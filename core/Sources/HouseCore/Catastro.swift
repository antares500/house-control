import Foundation

/// La casa completa desde cartografía pública española, sin claves:
/// CartoCiudad (IGN) busca la dirección y da la referencia catastral, el
/// Catastro (INSPIRE WFS) da el contorno de parcela y edificio con plantas,
/// superficie y uso, y OpenStreetMap (Overpass) aporta el entorno: calles,
/// edificios vecinos con su altura si está cartografiada y árboles.
///
/// Licencias: Catastro y CartoCiudad/IGN, CC BY 4.0 con atribución;
/// OpenStreetMap, ODbL con atribución a sus colaboradores. La atribución
/// viaja en `CasaCompleta.atribucion` y la pantalla la muestra siempre.
/// País Vasco y Navarra tienen catastros forales: ahí el servicio estatal
/// no devuelve parcela y se degrada con mensaje honesto, sin inventar.
public enum Catastro {

    // MARK: - Modelos

    /// Un punto geográfico (EPSG:4326).
    public struct Punto: Equatable, Sendable {
        public var lat: Double
        public var lon: Double
        public init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }
    }

    /// Un candidato de dirección de CartoCiudad.
    public struct Candidato: Identifiable, Equatable, Sendable {
        public var id: String { direccion + "|" + (referencia ?? "") }
        public var direccion: String
        public var municipio: String?
        public var codigoPostal: String?
        public var punto: Punto?
        /// Referencia catastral del portal, si CartoCiudad la trae.
        public var referencia: String?
    }

    /// Un edificio del Catastro dentro de la parcela.
    public struct Edificio: Equatable, Sendable {
        public var contorno: [Punto]
        public var plantas: Int?
        public var superficie: Double?
        public var uso: String?
        public var ano: Int?
        public init(contorno: [Punto], plantas: Int? = nil,
                    superficie: Double? = nil, uso: String? = nil,
                    ano: Int? = nil) {
            self.contorno = contorno
            self.plantas = plantas
            self.superficie = superficie
            self.uso = uso
            self.ano = ano
        }
    }

    /// Una calle del entorno (OpenStreetMap).
    public struct Calle: Equatable, Sendable {
        public var nombre: String?
        public var linea: [Punto]
        public init(nombre: String? = nil, linea: [Punto]) {
            self.nombre = nombre
            self.linea = linea
        }
    }

    /// Un edificio vecino del entorno, con altura o plantas si OSM los trae.
    public struct Vecino: Equatable, Sendable {
        public var contorno: [Punto]
        public var altura: Double?
        public var plantas: Int?
        public init(contorno: [Punto], altura: Double? = nil,
                    plantas: Int? = nil) {
            self.contorno = contorno
            self.altura = altura
            self.plantas = plantas
        }
    }

    /// Una vivienda (inmueble) dentro de la parcela: en un bloque hay
    /// varias y hay que preguntar piso y puerta; en una casa única, una.
    public struct Vivienda: Identifiable, Equatable, Sendable {
        public var referencia: String
        public var escalera: String?
        public var planta: String?
        public var puerta: String?
        public var uso: String?
        public var superficie: Double?
        public var id: String { referencia }
        /// «Escalera 1 · Planta 3 · Puerta A», o «Casa única».
        public var etiqueta: String {
            var partes: [String] = []
            if let escalera, !escalera.isEmpty { partes.append("Escalera \(escalera)") }
            if let planta, !planta.isEmpty { partes.append("Planta \(planta)") }
            if let puerta, !puerta.isEmpty { partes.append("Puerta \(puerta)") }
            return partes.isEmpty ? "Casa única" : partes.joined(separator: " · ")
        }
        public var numeroPlanta: Int? { planta.flatMap { Int($0) } }
        public init(referencia: String, escalera: String? = nil,
                    planta: String? = nil, puerta: String? = nil,
                    uso: String? = nil, superficie: Double? = nil) {
            self.referencia = referencia
            self.escalera = escalera
            self.planta = planta
            self.puerta = puerta
            self.uso = uso
            self.superficie = superficie
        }
    }

    /// Todo lo que se sabe de la casa y su entorno, listo para dibujar.
    public struct CasaCompleta: Equatable, Sendable {
        public var referencia: String
        /// Dirección postal, siempre secundaria: nunca es el nombre
        /// de la casa (ese lo pone la persona y es editable).
        public var direccion: String?
        /// De dónde salió la dirección: «CartoCiudad» si la trajo el
        /// candidato elegido, «Catastro» si vino del inmueble.
        public var direccionFuente: String?
        public var centro: Punto?
        /// Contorno de la parcela catastral.
        public var parcela: [Punto] = []
        public var edificios: [Edificio] = []
        public var calles: [Calle] = []
        public var vecinos: [Vecino] = []
        public var arboles: [Punto] = []
        /// Uso, superficie y año del inmueble (datos no protegidos).
        public var uso: String?
        public var superficie: Double?
        public var ano: Int?
        /// Viviendas de la parcela, para preguntar piso y puerta si hay
        /// varias o confirmar la casa única si solo hay una.
        public var viviendas: [Vivienda] = []
        /// Todos los locales del inmueble por planta (viviendas,
        /// comerciales, garajes, escalera, patio de luces…): el
        /// modelo por plantas que orienta junto al mapa del robot.
        public var locales: [Vivienda] = []
        /// Avisos honestos de lo que no se pudo traer.
        public var avisos: [String] = []

        public init(referencia: String, direccion: String? = nil,
                    direccionFuente: String? = nil, centro: Punto? = nil,
                    parcela: [Punto] = [], edificios: [Edificio] = [],
                    calles: [Calle] = [], vecinos: [Vecino] = [],
                    arboles: [Punto] = [], uso: String? = nil,
                    superficie: Double? = nil, ano: Int? = nil,
                    viviendas: [Vivienda] = [], locales: [Vivienda] = [],
                    avisos: [String] = []) {
            self.referencia = referencia
            self.direccion = direccion
            self.direccionFuente = direccionFuente
            self.centro = centro
            self.parcela = parcela
            self.edificios = edificios
            self.calles = calles
            self.vecinos = vecinos
            self.arboles = arboles
            self.uso = uso
            self.superficie = superficie
            self.ano = ano
            self.viviendas = viviendas
            self.locales = locales
            self.avisos = avisos
        }

        public static let atribucion =
            "© Dirección General del Catastro · CartoCiudad © Instituto Geográfico Nacional (CC BY 4.0) · © colaboradores de OpenStreetMap (ODbL)"
    }

    /// Cómo se ve la casa con su dirección puesta: en su edificio
    /// real, a su planta sobre la calle de verdad (CartoCiudad,
    /// Catastro y OSM), o a ras de tierra como siempre, sin
    /// edificio ni calle. Lo elige la persona; sin dirección no
    /// hay nada que elegir y se ve a ras de tierra.
    public enum ModoEntorno: String, CaseIterable, Sendable {
        case realista
        case suelo
        public var etiqueta: String {
            switch self {
            case .realista: return "En su edificio, sobre la calle real"
            case .suelo: return "A ras de tierra, como siempre"
            }
        }
    }

    public enum Fallo: Error, LocalizedError {
        case sinResultados
        case referenciaInvalida
        case servicio(String)
        public var errorDescription: String? {
            switch self {
            case .sinResultados: return "No se encontró esa dirección en CartoCiudad."
            case .referenciaInvalida: return "La referencia catastral debe tener 14, 18 o 20 caracteres."
            case .servicio(let que): return que
            }
        }
    }

    // MARK: - Referencia catastral

    /// Normaliza una referencia escrita a mano; `nil` si no tiene forma válida.
    public static func normalizarReferencia(_ texto: String) -> String? {
        let limpia = texto.uppercased().filter { $0.isLetter || $0.isNumber }
        guard [14, 18, 20].contains(limpia.count) else { return nil }
        return limpia
    }

    /// ¿El texto parece una referencia catastral y no una dirección?
    public static func pareceReferencia(_ texto: String) -> Bool {
        normalizarReferencia(texto) != nil && !texto.contains(" ")
    }

    // MARK: - Red

    /// Trae una URL pública. El OVC del Catastro cierra a veces la conexión
    /// sin responder y contesta al reintentar (probado en vivo), así que un
    /// error de conexión se reintenta una sola vez tras una espera breve
    /// antes de degradar con aviso. Un HTTP de error no se reintenta: es
    /// una respuesta del servicio, no un corte.
    private static func traer(_ url: URL) async throws -> Data {
        var peticion = URLRequest(url: url)
        peticion.setValue("HouseControl/1.0 (cartografia publica)", forHTTPHeaderField: "User-Agent")
        peticion.timeoutInterval = 25
        do {
            return try await traerUnaVez(peticion)
        } catch let error as URLError where error.code != .cancelled {
            try? await Task.sleep(nanoseconds: 800_000_000)
            return try await traerUnaVez(peticion)
        }
    }

    private static func traerUnaVez(_ peticion: URLRequest) async throws -> Data {
        let (datos, respuesta) = try await URLSession.shared.data(for: peticion)
        if let http = respuesta as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Fallo.servicio("El servicio respondió \(http.statusCode). Inténtalo de nuevo en un rato.")
        }
        return datos
    }

    private static func url(_ base: String, _ parametros: [(String, String)]) -> URL {
        var componentes = URLComponents(string: base)!
        componentes.queryItems = parametros.map { URLQueryItem(name: $0.0, value: $0.1) }
        return componentes.url!
    }

    /// Busca una dirección en CartoCiudad y devuelve candidatos con su
    /// referencia catastral cuando el portal la trae.
    public static func buscarDireccion(_ texto: String) async throws -> [Candidato] {
        let datos = try await traer(url(
            "https://www.cartociudad.es/geocoder/api/geocoder/candidates",
            [("q", texto), ("limit", "8")]))
        let candidatos = analizarCandidatos(datos)
        if candidatos.isEmpty { throw Fallo.sinResultados }
        return candidatos
    }

    /// Trae la casa completa por referencia catastral: parcela, edificios,
    /// datos del inmueble y entorno. Cada fuente que falla deja aviso y las
    /// demás siguen; solo si no hay ni parcela ni edificios se lanza error.
    public static func casaCompleta(referencia: String, direccion: String? = nil,
                                    centro: Punto? = nil) async throws -> CasaCompleta {
        guard let ref = normalizarReferencia(referencia) else { throw Fallo.referenciaInvalida }
        let parcelaRef = String(ref.prefix(14))
        var casa = CasaCompleta(referencia: ref, direccion: direccion, centro: centro)
        if direccion != nil { casa.direccionFuente = "CartoCiudad" }

        async let parcelaDatos = try? traer(url(
            "https://ovc.catastro.meh.es/INSPIRE/wfsCP.aspx",
            [("service", "wfs"), ("version", "2.0.0"), ("request", "GetFeature"),
             ("STOREDQUERY_ID", "GetParcel"), ("refcat", parcelaRef), ("srsname", "EPSG:4326")]))
        async let edificiosDatos = try? traer(url(
            "https://ovc.catastro.meh.es/INSPIRE/wfsBU.aspx",
            [("service", "wfs"), ("version", "2.0.0"), ("request", "GetFeature"),
             ("STOREDQUERY_ID", "GetBuildingByParcel"), ("refcat", parcelaRef), ("srsname", "EPSG:4326")]))
        async let inmuebleDatos = try? traer(url(
            "https://ovc.catastro.meh.es/ovcservweb/OVCSWLocalizacionRC/OVCCallejero.asmx/Consulta_DNPRC",
            [("Provincia", ""), ("Municipio", ""), ("RC", ref)]))

        if let datos = await parcelaDatos {
            casa.parcela = analizarParcela(datos)
        }
        if casa.parcela.isEmpty {
            casa.avisos.append("El Catastro no devolvió el contorno de la parcela (en País Vasco y Navarra manda el catastro foral).")
        }
        if let datos = await edificiosDatos {
            casa.edificios = analizarEdificios(datos)
        }
        if casa.edificios.isEmpty {
            casa.avisos.append("Sin edificios catastrales en esta parcela: puede ser un solar o un dato no publicado.")
        }
        if let datos = await inmuebleDatos {
            casa.locales = analizarLocales(datos)
            casa.viviendas = analizarViviendas(datos)
        }
        if let datos = await inmuebleDatos, let inmueble = analizarInmueble(datos) {
            casa.uso = inmueble.uso
            casa.superficie = inmueble.superficie
            casa.ano = inmueble.ano
            if casa.direccion == nil {
                casa.direccion = inmueble.direccion
                if inmueble.direccion != nil {
                    casa.direccionFuente = "Catastro"
                }
            }
        }

        if casa.centro == nil {
            casa.centro = centroDe(casa.parcela) ?? centroDe(casa.edificios.first?.contorno ?? [])
        }
        if let centro = casa.centro {
            do {
                let entorno = try await entornoOSM(centro: centro)
                casa.calles = entorno.calles
                casa.vecinos = entorno.vecinos
                casa.arboles = entorno.arboles
            } catch {
                casa.avisos.append("El entorno de OpenStreetMap no respondió; la casa se muestra sin calles ni árboles.")
            }
        }
        if casa.parcela.isEmpty && casa.edificios.isEmpty {
            throw Fallo.servicio(casa.avisos.first
                ?? "No hay datos catastrales para esta referencia.")
        }
        return casa
    }

    /// Referencia catastral desde coordenadas (OVCCoordenadas), para ubicar
    /// la propiedad dentro de su edificio partiendo de un punto del mapa.
    public static func referenciaEn(_ punto: Punto) async throws -> String {
        let datos: Data
        do {
            datos = try await traer(url(
            "https://ovc.catastro.meh.es/ovcservweb/OVCSWLocalizacionRC/OVCCoordenadas.asmx/Consulta_RCCOOR",
            [("SRS", "EPSG:4326"), ("Coordenada_X", "\(punto.lon)"), ("Coordenada_Y", "\(punto.lat)")]))
        } catch let fallo as Fallo {
            throw fallo
        } catch {
            throw Fallo.servicio("El Catastro no respondió al buscar la referencia de ese punto. Inténtalo de nuevo en un rato.")
        }
        let texto = String(decoding: datos, as: UTF8.self)
        guard let ref = extraer(texto, etiqueta: "pc1").flatMap({ pc1 in
            extraer(texto, etiqueta: "pc2").map { pc1 + $0 }
        }) else { throw Fallo.sinResultados }
        return ref
    }

    /// Calles, edificios vecinos y árboles en unos 120 m a la redonda,
    /// de OpenStreetMap vía Overpass. Una sola consulta acotada.
    public static func entornoOSM(centro: Punto, radio: Double = 120) async throws
        -> (calles: [Calle], vecinos: [Vecino], arboles: [Punto]) {
        let dLat = radio / 111_320
        let dLon = radio / (111_320 * max(0.2, cos(centro.lat * .pi / 180)))
        let caja = "\(centro.lat - dLat),\(centro.lon - dLon),\(centro.lat + dLat),\(centro.lon + dLon)"
        let consulta = """
        [out:json][timeout:20];
        (way["highway"](\(caja));way["building"](\(caja));node["natural"="tree"](\(caja)););
        out geom;
        """
        var peticion = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!)
        peticion.httpMethod = "POST"
        peticion.setValue("HouseControl/1.0 (cartografia publica)", forHTTPHeaderField: "User-Agent")
        peticion.httpBody = ("data=" + (consulta.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics) ?? "")).data(using: .utf8)
        peticion.timeoutInterval = 30
        let (datos, respuesta) = try await URLSession.shared.data(for: peticion)
        if let http = respuesta as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Fallo.servicio("OpenStreetMap respondió \(http.statusCode).")
        }
        return analizarEntorno(datos)
    }

    // MARK: - Análisis (puro, probado con datos de ejemplo)

    /// Candidatos de CartoCiudad: acepta la lista JSON tal cual la sirve.
    public static func analizarCandidatos(_ datos: Data) -> [Candidato] {
        guard let lista = (try? JSONSerialization.jsonObject(with: datos)) as? [[String: Any]] else {
            return []
        }
        return lista.compactMap { item in
            guard let direccion = item["address"] as? String, !direccion.isEmpty else { return nil }
            let lat = (item["lat"] as? NSNumber)?.doubleValue
            let lon = (item["lng"] as? NSNumber)?.doubleValue
            return Candidato(
                direccion: direccion,
                municipio: (item["muni"] as? String) ?? (item["poblacion"] as? String)
                    ?? (item["municipality"] as? String),
                codigoPostal: item["postalCode"] as? String,
                punto: lat.flatMap { la in lon.map { Punto(lat: la, lon: $0) } },
                referencia: (item["refCatastral"] as? String).flatMap(normalizarReferencia))
        }
    }

    /// Contorno de parcela desde el GML INSPIRE: el primer `posList`.
    public static func analizarParcela(_ datos: Data) -> [Punto] {
        let texto = String(decoding: datos, as: UTF8.self)
        return posLists(texto).first ?? []
    }

    /// Edificios desde el GML INSPIRE BU: un contorno y sus datos por
    /// cada `Building`/`BuildingPart`.
    public static func analizarEdificios(_ datos: Data) -> [Edificio] {
        let texto = String(decoding: datos, as: UTF8.self)
        // Cada edificio empieza en su etiqueta de apertura. Ojo: cortar por
        // «:Building» a secas también parte «BuildingGeometry» y separa la
        // geometría de los metadatos que van tras ella (uso, superficie y
        // año salían siempre vacíos con el GML real); se corta solo por la
        // apertura de Building/BuildingPart, con o sin atributos.
        return trozosDeEdificio(texto).compactMap { trozo in
            guard let contorno = posLists(trozo).first, contorno.count >= 3 else { return nil }
            return Edificio(
                contorno: contorno,
                plantas: extraer(trozo, etiqueta: "numberOfFloorsAboveGround").flatMap { Int($0) },
                // officialArea es complejo: el valor va en su hijo value.
                superficie: extraerAnidado(trozo, padre: "officialArea", hijo: "value")
                    .flatMap { Double($0) }
                    ?? extraer(trozo, etiqueta: "officialArea").flatMap { Double($0) },
                uso: extraer(trozo, etiqueta: "currentUse").map(usoLegible),
                // dateOfConstruction es complejo: el año va en beginning.
                ano: (extraerAnidado(trozo, padre: "dateOfConstruction", hijo: "beginning")
                    ?? extraer(trozo, etiqueta: "dateOfConstruction"))
                    .flatMap { Int($0.prefix(4)) })
        }
    }

    /// Trozos del GML BU, uno por edificio o parte de edificio.
    static func trozosDeEdificio(_ texto: String) -> [String] {
        var inicios: [String.Index] = []
        var resto = texto[...]
        while let apertura = resto.range(of: "<") {
            let desde = apertura.lowerBound
            // Nombre local de la etiqueta: tras el prefijo, hasta «>» o espacio.
            let nombre = resto[resto.index(after: desde)...]
                .prefix { $0 != ">" && $0 != " " && $0 != "/" }
            let local = nombre.split(separator: ":").last.map(String.init) ?? ""
            if local == "Building" || local == "BuildingPart" {
                inicios.append(desde)
            }
            resto = resto[resto.index(after: desde)...]
        }
        return inicios.enumerated().map { indice, inicio in
            let fin = indice + 1 < inicios.count ? inicios[indice + 1] : texto.endIndex
            return String(texto[inicio..<fin])
        }.filter { $0.contains("posList") }
    }

    /// El texto de una etiqueta hija dentro de su etiqueta padre compleja
    /// (p. ej. value dentro de officialArea, beginning dentro de
    /// dateOfConstruction), buscando solo dentro del padre.
    static func extraerAnidado(_ texto: String, padre: String, hijo: String) -> String? {
        for patron in ["<\(padre)>", ":\(padre)>", ":\(padre) "] {
            guard let inicio = texto.range(of: patron) else { continue }
            let interior = String(texto[inicio.upperBound...])
            if let valor = extraer(interior, etiqueta: hijo) { return valor }
        }
        return nil
    }

    /// El uso INSPIRE llega como código («4_1_office»); se enseña en
    /// español cuando se conoce y tal cual cuando no, sin inventar.
    static func usoLegible(_ codigo: String) -> String {
        let limpio = codigo.trimmingCharacters(in: .whitespacesAndNewlines)
        let conocidos = [
            "residential": "Residencial",
            "1_residential": "Residencial",
            "2_agriculture": "Agricultura",
            "3_industrial": "Industrial",
            "4_1_office": "Oficinas",
            "4_2_trade": "Comercio",
            "4_3_publicServices": "Servicios públicos",
            "5_other": "Otro uso",
        ]
        return conocidos[limpio] ?? limpio
    }

    /// Datos no protegidos del inmueble (Consulta_DNPRC, XML).
    public static func analizarInmueble(_ datos: Data)
        -> (uso: String?, superficie: Double?, ano: Int?, direccion: String?)? {
        let texto = String(decoding: datos, as: UTF8.self)
        let uso = extraer(texto, etiqueta: "luso")
        let superficie = extraer(texto, etiqueta: "sfc").flatMap { Double($0) }
        let ano = extraer(texto, etiqueta: "ant").flatMap { Int($0) }
        guard uso != nil || superficie != nil || ano != nil else { return nil }
        return (uso, superficie, ano, extraer(texto, etiqueta: "ldt"))
    }

    /// Viviendas de la parcela desde Consulta_DNPRC: con la referencia
    /// de parcela (14) devuelve un `rcdnp` por inmueble, con escalera
    /// (`es`), planta (`pt`) y puerta (`pu`) cuando es un bloque.
    /// Todos los locales, sin filtrar: por planta orientan el
    /// inmueble entero (comerciales en PB, patio, escalera…).
    public static func analizarLocales(_ datos: Data) -> [Vivienda] {
        let texto = String(decoding: datos, as: UTF8.self)
        var viviendas: [Vivienda] = []
        var resto = Substring(texto)
        while let inicio = resto.range(of: "<rcdnp>"),
              let cierre = resto.range(of: "</rcdnp>"),
              inicio.lowerBound < cierre.lowerBound {
            let bloque = String(resto[inicio.lowerBound..<cierre.upperBound])
            resto = resto[cierre.upperBound...]
            let partes = ["pc1", "pc2", "car", "cc1", "cc2"]
                .map { extraer(bloque, etiqueta: $0) ?? "" }
            let referencia = partes.joined()
            guard referencia.count >= 14 else { continue }
            viviendas.append(Vivienda(
                referencia: referencia,
                escalera: extraer(bloque, etiqueta: "es"),
                planta: extraer(bloque, etiqueta: "pt"),
                puerta: extraer(bloque, etiqueta: "pu"),
                uso: extraer(bloque, etiqueta: "luso"),
                superficie: extraer(bloque, etiqueta: "sfc")
                    .flatMap { Double($0) }))
        }
        return viviendas
    }

    /// Solo las viviendas: garajes y trasteros no se ofrecen como casa.
    public static func analizarViviendas(_ datos: Data) -> [Vivienda] {
        let locales = analizarLocales(datos)
        let habitables = locales.filter(\.esHabitable)
        return habitables.isEmpty ? locales : habitables
    }

    /// Entorno Overpass: calles, edificios con altura/plantas y árboles.
    public static func analizarEntorno(_ datos: Data)
        -> (calles: [Calle], vecinos: [Vecino], arboles: [Punto]) {
        guard let raiz = (try? JSONSerialization.jsonObject(with: datos)) as? [String: Any],
              let elementos = raiz["elements"] as? [[String: Any]] else {
            return ([], [], [])
        }
        var calles: [Calle] = []
        var vecinos: [Vecino] = []
        var arboles: [Punto] = []
        for elemento in elementos {
            let etiquetas = elemento["tags"] as? [String: String] ?? [:]
            if elemento["type"] as? String == "node", etiquetas["natural"] == "tree",
               let lat = (elemento["lat"] as? NSNumber)?.doubleValue,
               let lon = (elemento["lon"] as? NSNumber)?.doubleValue {
                arboles.append(Punto(lat: lat, lon: lon))
                continue
            }
            let linea = (elemento["geometry"] as? [[String: Any]] ?? []).compactMap { nodo -> Punto? in
                guard let lat = (nodo["lat"] as? NSNumber)?.doubleValue,
                      let lon = (nodo["lon"] as? NSNumber)?.doubleValue else { return nil }
                return Punto(lat: lat, lon: lon)
            }
            if etiquetas["highway"] != nil, linea.count >= 2 {
                calles.append(Calle(nombre: etiquetas["name"], linea: linea))
            } else if etiquetas["building"] != nil, linea.count >= 3 {
                vecinos.append(Vecino(
                    contorno: linea,
                    altura: etiquetas["height"].flatMap { Double($0.filter { $0.isNumber || $0 == "." }) },
                    plantas: etiquetas["building:levels"].flatMap { Int($0) }))
            }
        }
        return (calles, vecinos, arboles)
    }

    /// Todos los `posList` de un GML, como polígonos lat/lon. En EPSG:4326
    /// el GML INSPIRE ordena latitud y longitud; si los valores delatan lo
    /// contrario (España: lat 36–44, lon −10–4), se intercambian.
    static func posLists(_ texto: String) -> [[Punto]] {
        var resultado: [[Punto]] = []
        var resto = Substring(texto)
        while let inicio = resto.range(of: "<gml:posList"),
              let cierre = resto.range(of: "</gml:posList>"),
              inicio.lowerBound < cierre.lowerBound {
            let bloque = resto[inicio.lowerBound..<cierre.lowerBound]
            if let mayor = bloque.firstIndex(of: ">") {
                let numeros = bloque[bloque.index(after: mayor)...]
                    .split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" })
                    .compactMap { Double($0) }
                var puntos: [Punto] = []
                var i = 0
                while i + 1 < numeros.count {
                    puntos.append(Punto(lat: numeros[i], lon: numeros[i + 1]))
                    i += 2
                }
                if let primero = puntos.first, !(20...50).contains(primero.lat),
                   (20...50).contains(primero.lon) {
                    puntos = puntos.map { Punto(lat: $0.lon, lon: $0.lat) }
                }
                if puntos.count >= 3 { resultado.append(puntos) }
            }
            resto = resto[cierre.upperBound...]
        }
        return resultado
    }

    /// El texto de la primera etiqueta con ese nombre local, con o sin prefijo.
    static func extraer(_ texto: String, etiqueta: String) -> String? {
        // Con o sin prefijo y con o sin atributos («value uom="m2"»):
        // tras el nombre se salta hasta el «>» de la apertura. Una etiqueta
        // autocerrada («... xsi:nil="true"/>») no tiene texto: no cuenta.
        for patron in ["<\(etiqueta)>", ":\(etiqueta)>",
                       "<\(etiqueta) ", ":\(etiqueta) "] {
            guard let inicio = texto.range(of: patron) else { continue }
            // Si el patrón ya trae el «>» de apertura, el valor
            // empieza justo después; buscar otro «>» se comería el
            // cierre y devolvería la etiqueta siguiente como valor.
            let mayor = patron.hasSuffix(">")
                ? texto.range(of: ">",
                              range: (texto.index(before: inicio.upperBound)..<texto.endIndex))
                : texto.range(of: ">",
                              range: inicio.upperBound..<texto.endIndex)
            guard let mayor,
                  texto[texto.index(before: mayor.lowerBound)] != "/",
                  let cierre = texto.range(
                    of: "</", range: mayor.upperBound..<texto.endIndex)
            else { continue }
            let valor = texto[mayor.upperBound..<cierre.lowerBound]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !valor.isEmpty { return valor }
        }
        return nil
    }

    static func centroDe(_ puntos: [Punto]) -> Punto? {
        guard !puntos.isEmpty else { return nil }
        return Punto(lat: puntos.map(\.lat).reduce(0, +) / Double(puntos.count),
                     lon: puntos.map(\.lon).reduce(0, +) / Double(puntos.count))
    }


    // MARK: - Nombre propio y entorno guardado en el plano

    /// Altura estimada por planta, en metros, cuando solo constan
    /// las plantas (Catastro/OSM rara vez dan la altura exacta).
    public static let alturaPorPlanta = 3.0

    /// El nombre de la casa es de la persona, editable, y nunca la
    /// dirección ni la referencia catastral por defecto: si lo
    /// propuesto es eso (o está vacío), la casa se llama «Mi casa»
    /// y la dirección queda como dato secundario del plano.
    public static func nombrePropio(
        _ propuesto: String?, direccion: String? = nil,
        referencia: String? = nil
    ) -> String {
        let limpio = (propuesto ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty else { return "Mi casa" }
        func clave(_ texto: String) -> String {
            texto.folding(options: [.diacriticInsensitive, .caseInsensitive],
                          locale: nil)
                .filter { $0.isLetter || $0.isNumber }
        }
        if let direccion, !direccion.isEmpty,
           clave(limpio) == clave(direccion) {
            return "Mi casa"
        }
        if pareceReferencia(limpio) { return "Mi casa" }
        if let referencia, !referencia.isEmpty,
           clave(limpio) == clave(referencia) {
            return "Mi casa"
        }
        // Un plano antiguo puede traer la dirección como nombre sin
        // traer `direccion`/`entorno` con qué compararla: se reconoce
        // por su forma (tipo de vía y número, código postal, o la
        // dirección postal en mayúsculas que devuelve el Catastro).
        if pareceDireccion(limpio) { return "Mi casa" }
        return limpio
    }

    /// ¿El texto tiene forma de dirección postal y no de nombre que
    /// una persona le pondría a su casa? Conservador: «Casa 12» o
    /// «Plaza» a secas no cuentan; hace falta tipo de vía con número,
    /// código postal, o la línea postal completa en mayúsculas.
    public static func pareceDireccion(_ texto: String) -> Bool {
        let limpio = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty else { return false }
        let plegado = limpio.folding(
            options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let palabras = plegado
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        guard palabras.count >= 2 else { return false }
        let tieneNumero = palabras.contains { $0.first?.isNumber == true }
        let tieneCodigoPostal = palabras.contains {
            $0.count == 5 && $0.allSatisfy(\.isNumber)
        }
        let tiposDeVia: Set<String> = [
            "calle", "cl", "avenida", "avda", "av", "plaza", "pl",
            "paseo", "ps", "camino", "cm", "carretera", "cr", "ronda",
            "travesia", "urbanizacion", "urb", "via", "glorieta",
            "alameda", "cuesta", "pasaje",
        ]
        if let primera = palabras.first, tiposDeVia.contains(primera),
           tieneNumero {
            return true
        }
        if tieneCodigoPostal,
           limpio.contains(",") || palabras.contains(where: tiposDeVia.contains) {
            return true
        }
        // La dirección tal como la devuelve el Catastro: todo en
        // mayúsculas, con número y municipio tras la coma.
        let letras = limpio.filter(\.isLetter)
        let mayusculas = letras.filter(\.isUppercase).count
        if palabras.count >= 3, tieneNumero, limpio.contains(","),
           !letras.isEmpty, Double(mayusculas) / Double(letras.count) > 0.8 {
            return true
        }
        return false
    }

    /// La calle de una dirección de CartoCiudad/Catastro, sin número
    /// ni municipio: «Calle Mayor 12, 28001 Madrid» -> «Calle Mayor».
    public static func calleDeDireccion(_ direccion: String?) -> String? {
        guard let direccion else { return nil }
        var calle = direccion.split(separator: ",").first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        // Fuera el número de portal y lo que siga («12», «12B», «s/n»).
        while let ultimo = calle.split(separator: " ").last,
              ultimo.first?.isNumber == true || ultimo == "s/n" {
            calle = calle.split(separator: " ").dropLast()
                .joined(separator: " ")
        }
        return calle.isEmpty ? nil : calle
    }

    /// Todo el entorno público, listo para guardar en el plano
    /// (`plan["entorno"]`) y dibujarlo o sobrevolarlo («fly») sin
    /// volver a pedirlo: calle y dirección (CartoCiudad/Catastro),
    /// calles, vecinos y árboles (OSM) en lat/lon y en metros desde
    /// el centro, parcela y edificio con plantas y altura, y la
    /// vivienda elegida con su planta y su altura sobre el suelo.
    /// La dirección y la referencia van aquí, como dato secundario;
    /// el nombre de la casa va aparte y es de la persona.
    public static func entornoParaPlan(
        _ casa: CasaCompleta, vivienda: Vivienda? = nil,
        modo: ModoEntorno = .realista
    ) -> [String: Any] {
        let centro = casa.centro ?? centroDe(casa.parcela)
            ?? centroDe(casa.edificios.first?.contorno ?? [])
        func redondear(_ valor: Double, _ decimales: Double) -> Double {
            (valor * decimales).rounded() / decimales
        }
        func latLon(_ puntos: [Punto]) -> [[Double]] {
            puntos.prefix(300).map {
                [redondear($0.lat, 1e6), redondear($0.lon, 1e6)]
            }
        }
        func metros(_ puntos: [Punto]) -> [[Double]] {
            guard let centro else { return [] }
            let metrosLon = 111_320.0 * cos(centro.lat * .pi / 180)
            return puntos.prefix(300).map {
                [redondear(($0.lon - centro.lon) * metrosLon, 100),
                 redondear((centro.lat - $0.lat) * 111_320.0, 100)]
            }
        }
        var entorno: [String: Any] = [
            "fuente": "catastro+cartociudad+osm",
            "atribucion": CasaCompleta.atribucion,
            "referencia": casa.referencia,
            "modo": modo.rawValue,
        ]
        if let direccion = casa.direccion {
            entorno["direccion"] = direccion
            if let calle = calleDeDireccion(direccion) {
                entorno["calle"] = calle
            }
            if let fuente = casa.direccionFuente {
                entorno["direccionFuente"] = fuente
            }
        }
        if let centro {
            entorno["centro"] = [redondear(centro.lat, 1e6),
                                 redondear(centro.lon, 1e6)]
        }
        if casa.parcela.count >= 3 {
            entorno["parcela"] = latLon(casa.parcela)
            entorno["parcelaMetros"] = metros(casa.parcela)
        }
        if let edificio = casa.edificios.first {
            var datos: [String: Any] = [
                "contorno": latLon(edificio.contorno),
                "contornoMetros": metros(edificio.contorno),
            ]
            if let plantas = edificio.plantas {
                datos["plantas"] = plantas
                datos["altura"] = Double(plantas) * alturaPorPlanta
            }
            if let superficie = edificio.superficie {
                datos["superficie"] = superficie
            }
            if let uso = edificio.uso { datos["uso"] = uso }
            if let ano = edificio.ano { datos["ano"] = ano }
            entorno["edificio"] = datos
        }
        // Todos los edificios de la parcela, no solo el primero:
        // el modelo 3D bruto exterior es la parcela entera tal
        // como la publica el Catastro (contorno, plantas, uso).
        entorno["edificios"] = casa.edificios.prefix(20).map {
            edificio -> [String: Any] in
            var datos: [String: Any] = [
                "contorno": latLon(edificio.contorno),
                "contornoMetros": metros(edificio.contorno),
            ]
            if let plantas = edificio.plantas {
                datos["plantas"] = plantas
                datos["altura"] = Double(plantas) * alturaPorPlanta
            }
            if let superficie = edificio.superficie {
                datos["superficie"] = superficie
            }
            if let uso = edificio.uso { datos["uso"] = uso }
            if let ano = edificio.ano { datos["ano"] = ano }
            return datos
        }
        // Los locales que componen el inmueble (viviendas, bajos
        // comerciales, garajes…): referencia, planta, puerta, uso
        // y superficie de cada uno, para señalar la vivienda
        // elegida entre los demás y no fingir que el piso es
        // todo el edificio.
        entorno["locales"] = (casa.locales.isEmpty ? casa.viviendas : casa.locales).prefix(200).map {
            local -> [String: Any] in
            var datos: [String: Any] = [
                "referencia": local.referencia,
                "etiqueta": local.etiqueta,
            ]
            if let escalera = local.escalera {
                datos["escalera"] = escalera
            }
            if let planta = local.planta { datos["planta"] = planta }
            if let puerta = local.puerta { datos["puerta"] = puerta }
            if let uso = local.uso { datos["uso"] = uso }
            if let superficie = local.superficie {
                datos["superficie"] = superficie
            }
            if let numero = local.numeroPlanta {
                datos["numeroPlanta"] = numero
            }
            if local.referencia == vivienda?.referencia {
                datos["elegido"] = true
            }
            return datos
        }
        // El inmueble por plantas (PB, 1, 2…), como el visor del
        // Catastro: qué locales hay en cada planta y cuáles son
        // comunes, para orientarse y cruzar con el mapa del robot.
        entorno["plantasInmueble"] = plantasDelInmueble(
            casa.locales.isEmpty ? casa.viviendas : casa.locales
        ).map { planta -> [String: Any] in
            var datos: [String: Any] = [
                "planta": planta.planta,
                "etiqueta": planta.etiqueta,
                "locales": planta.locales.map(\.etiquetaCorta),
                "comunes": planta.comunes.map(\.etiquetaCorta),
            ]
            if let total = planta.superficieTotal {
                datos["superficieTotal"] = total
            }
            return datos
        }
        if let orientacion = orientacionPortal(casa) {
            entorno["portal"] = [
                "lado": orientacion.lado,
                "calle": orientacion.calle ?? "",
                "fuente": "CartoCiudad",
            ]
        }
        // Calles de OSM con su nombre y su trazado; la de la
        // dirección (CartoCiudad) va arriba en «calle».
        entorno["calles"] = casa.calles.prefix(40).map { calle -> [String: Any] in
            var datos: [String: Any] = [
                "linea": latLon(calle.linea),
                "lineaMetros": metros(calle.linea),
            ]
            if let nombre = calle.nombre { datos["nombre"] = nombre }
            return datos
        }
        entorno["vecinos"] = casa.vecinos.prefix(60).map { vecino -> [String: Any] in
            var datos: [String: Any] = [
                "contorno": latLon(vecino.contorno),
                "contornoMetros": metros(vecino.contorno),
            ]
            if let plantas = vecino.plantas {
                datos["plantas"] = plantas
                datos["altura"] = vecino.altura
                    ?? Double(plantas) * alturaPorPlanta
            } else if let altura = vecino.altura {
                datos["altura"] = altura
            }
            return datos
        }
        entorno["arboles"] = latLon(casa.arboles)
        entorno["arbolesMetros"] = metros(casa.arboles)
        if let uso = casa.uso { entorno["uso"] = uso }
        if let superficie = casa.superficie {
            entorno["superficie"] = superficie
        }
        if let ano = casa.ano { entorno["ano"] = ano }
        // La vivienda elegida: su planta y a qué altura queda, para
        // señalarla en el volumen y para el sobrevuelo.
        let plantasEdificio = casa.edificios.first?.plantas
        var vuelo: [String: Any] = [:]
        if let plantasEdificio {
            vuelo["plantasEdificio"] = plantasEdificio
            vuelo["alturaEdificio"] =
                Double(plantasEdificio) * alturaPorPlanta
            vuelo["alturaCamara"] =
                Double(plantasEdificio) * alturaPorPlanta + 15
        }
        if let vivienda {
            var datos: [String: Any] = [
                "referencia": vivienda.referencia,
                "etiqueta": vivienda.etiqueta,
            ]
            if let escalera = vivienda.escalera {
                datos["escalera"] = escalera
            }
            if let planta = vivienda.planta { datos["planta"] = planta }
            if let puerta = vivienda.puerta { datos["puerta"] = puerta }
            if let superficie = vivienda.superficie {
                datos["superficie"] = superficie
            }
            if let numero = vivienda.numeroPlanta {
                datos["numeroPlanta"] = numero
                datos["alturaSobreSuelo"] =
                    Double(numero) * alturaPorPlanta
                vuelo["planta"] = numero
                vuelo["alturaPlanta"] = Double(numero) * alturaPorPlanta
            }
            entorno["vivienda"] = datos
        }
        if !vuelo.isEmpty { entorno["vuelo"] = vuelo }
        return entorno
    }

    /// Deja el plano con nombre propio (nunca dirección/referencia),
    /// la dirección como dato secundario y el entorno guardado.
    static func conNombreYEntorno(
        _ plan: [String: Any], nombre: String,
        casa: CasaCompleta, vivienda: Vivienda?,
        modo: ModoEntorno = .realista,
        actualizarEdificio: Bool = false
    ) -> [String: Any] {
        var plan = plan
        plan["name"] = nombrePropio(
            (plan["name"] as? String) ?? nombre,
            direccion: casa.direccion, referencia: casa.referencia)
        if plan["name"] as? String == "Mi casa",
           nombrePropio(nombre, direccion: casa.direccion,
                        referencia: casa.referencia) != "Mi casa" {
            plan["name"] = nombrePropio(
                nombre, direccion: casa.direccion,
                referencia: casa.referencia)
        }
        if let direccion = casa.direccion {
            plan["direccion"] = direccion
            plan["location"] = direccion
        }
        plan["entorno"] = entornoParaPlan(casa, vivienda: vivienda,
                                          modo: modo)
        // La web lee dónde está la vivienda en su edificio de
        // `plan["building"]` (floor/floors/height, ver config.js):
        // sin esto una planta alta se apoyaba en suelo genérico
        // aunque el entorno guardara planta y altura. Se rellena
        // desde la vivienda elegida y el edificio del Catastro sin
        // pisar lo que la persona ya hubiera ajustado en el editor.
        var building = plan["building"] as? [String: Any] ?? [:]
        building["modo"] = modo.rawValue
        // Al poner una dirección nueva el edificio es otro: sus
        // plantas y su planta se actualizan; al crear el plano
        // desde Casa completa no se pisa lo ajustado en el editor.
        if actualizarEdificio || building["floor"] == nil,
           let planta = vivienda?.numeroPlanta {
            building["floor"] = planta
        }
        if let plantas = casa.edificios.first?.plantas {
            if actualizarEdificio || building["floors"] == nil {
                building["floors"] = plantas
            }
            if actualizarEdificio || building["height"] == nil {
                building["height"] = Double(plantas) * alturaPorPlanta
            }
        }
        if building["floorHeight"] == nil, !building.isEmpty {
            building["floorHeight"] = alturaPorPlanta
        }
        // Coordenadas para la calle real Carto/OSM en planta alta
        // (config.js buildingOf); sin ellas no se inventa suelo.
        let centro = casa.centro ?? centroDe(casa.parcela)
            ?? centroDe(casa.edificios.first?.contorno ?? [])
        if let centro {
            if actualizarEdificio || building["lat"] == nil {
                building["lat"] = centro.lat
            }
            if actualizarEdificio || building["lon"] == nil {
                building["lon"] = centro.lon
            }
        }
        if !building.isEmpty { plan["building"] = building }
        return plan
    }

    /// La dirección como campo secundario de una casa que ya
    /// existe: nombre propio editable, dirección debajo, y con
    /// ella la referencia catastral, el modelo 3D bruto exterior
    /// (parcela, edificios y locales) y la calle real guardados
    /// en el entorno. Lo dibujado no se toca. Sin `casa` (solo
    /// se escribió la dirección, o se borró) se guarda el texto
    /// y el modo, y el entorno anterior se retira si la
    /// dirección se borra: ya no describe esta casa.
    public static func aplicarDireccionAPlan(
        _ actual: [String: Any], nombre: String,
        direccion: String, casa: CasaCompleta?,
        vivienda: Vivienda?, modo: ModoEntorno
    ) -> [String: Any] {
        var plan = actual
        let limpia = direccion
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let casa {
            return conNombreYEntorno(
                plan, nombre: nombre, casa: casa,
                vivienda: vivienda, modo: modo,
                actualizarEdificio: true)
        }
        plan["name"] = nombrePropio(
            nombre, direccion: limpia.isEmpty ? nil : limpia)
        if limpia.isEmpty {
            plan.removeValue(forKey: "direccion")
            plan.removeValue(forKey: "location")
            plan.removeValue(forKey: "entorno")
            var building = plan["building"] as? [String: Any] ?? [:]
            building.removeValue(forKey: "modo")
            building.removeValue(forKey: "lat")
            building.removeValue(forKey: "lon")
            if building.isEmpty { plan.removeValue(forKey: "building") }
            else { plan["building"] = building }
        } else {
            plan["direccion"] = limpia
            plan["location"] = limpia
            var building = plan["building"] as? [String: Any] ?? [:]
            building["modo"] = modo.rawValue
            plan["building"] = building
            if var entorno = plan["entorno"] as? [String: Any] {
                entorno["modo"] = modo.rawValue
                entorno["direccion"] = limpia
                plan["entorno"] = entorno
            }
        }
        return plan
    }

    /// De un candidato de CartoCiudad a la casa completa: su
    /// referencia si la trae, o la del punto si no, y con ella
    /// parcela, edificios, locales y calle real del Catastro.
    public static func casaDeCandidato(
        _ candidato: Candidato
    ) async throws -> CasaCompleta {
        var referencia = candidato.referencia
        if referencia == nil, let punto = candidato.punto {
            referencia = try await referenciaEn(punto)
        }
        guard let referencia else { throw Fallo.sinResultados }
        return try await casaCompleta(
            referencia: referencia,
            direccion: candidato.direccion,
            centro: candidato.punto)
    }

    // MARK: - Contorno como base del plano

    /// El contorno en metros locales (x este, z sur) desde su esquina
    /// noroeste, listo para `PlanEditor.addRoom(polygon:)`.
    public static func contornoEnMetros(_ puntos: [Punto]) -> [[Double]] {
        guard let primero = puntos.first else { return [] }
        let metrosLat = 111_320.0
        let metrosLon = 111_320.0 * cos(primero.lat * .pi / 180)
        let xs = puntos.map { ($0.lon - primero.lon) * metrosLon }
        let zs = puntos.map { (primero.lat - $0.lat) * metrosLat }
        let minX = xs.min() ?? 0
        let minZ = zs.min() ?? 0
        return zip(xs, zs).map { [$0 - minX, $1 - minZ] }
    }

    /// Añade el contorno catastral como base sin pisar lo dibujado: si ya
    /// hay casa propia, entra como una estancia más al este de las demás;
    /// si no, nace una casa nueva con ese contorno. Devuelve el plano.
    public static func planoConContorno(actual: [String: Any]?, nombre: String,
                                        casa: CasaCompleta,
                                        vivienda: Vivienda? = nil) -> [String: Any]? {
        let contorno = casa.edificios.first?.contorno ?? casa.parcela
        let metros = contornoEnMetros(contorno)
        guard metros.count >= 3 else { return nil }
        let ancho = (metros.map { $0[0] }.max() ?? 0)
        let fondo = (metros.map { $0[1] }.max() ?? 0)
        guard ancho > 0.5, fondo > 0.5 else { return nil }
        var editor = PlanEditor(plan: actual ?? PlanEditor.blank(name: nombre))
        if actual == nil {
            // La casa nueva nace solo con el contorno, sin la habitación de ejemplo.
            var plan = PlanEditor.blank(name: nombre)
            plan["rooms"] = [[String: Any]]()
            editor = PlanEditor(plan: plan)
        }
        editor.addRoom(
            named: "Contorno catastral",
            x: 0, z: 0, width: ancho, depth: fondo,
            polygon: metros,
            source: ["servicio": "catastro", "referencia": casa.referencia])
        // Si había casa, la estancia nueva se coloca al este en vez de encima:
        // addRoom con x/z fijos la pondría sobre lo dibujado, así que se
        // desplaza su rect y su polígono tras crearla.
        var plan = editor.plan
        if actual != nil, var habitaciones = plan["rooms"] as? [[String: Any]],
           habitaciones.count > 1 {
            let previas = habitaciones.dropLast()
            let maxX = previas.compactMap { ($0["rect"] as? [NSNumber])?.map(\.doubleValue) }
                .filter { $0.count == 4 }.map { $0[0] + $0[2] }.max() ?? 0
            var nueva = habitaciones[habitaciones.count - 1]
            if var rect = (nueva["rect"] as? [NSNumber])?.map(\.doubleValue), rect.count == 4 {
                rect[0] += maxX + 1
                nueva["rect"] = rect
            }
            if let poligono = nueva["polygon"] as? [[NSNumber]] {
                nueva["polygon"] = poligono.map { [$0[0].doubleValue + maxX + 1, $0[1].doubleValue] }
            }
            habitaciones[habitaciones.count - 1] = nueva
            plan["rooms"] = habitaciones
        }
        return conNombreYEntorno(plan, nombre: nombre, casa: casa,
                                 vivienda: vivienda)
    }

    // MARK: - Propuesta de plano: habitaciones sin dibujar desde cero

    /// Habitaciones propuestas según la superficie pública de la
    /// vivienda: punto de partida para corregir, no una verdad. La
    /// persona añade, quita o renombra antes de crear el plano.
    public static func habitacionesPropuestas(superficie: Double?) -> [String] {
        let m2 = superficie ?? 80
        var lista = ["Salón", "Cocina", "Dormitorio", "Baño"]
        if m2 >= 55 { lista.insert("Dormitorio 2", at: 3) }
        if m2 >= 85 { lista.insert("Dormitorio 3", at: 4) }
        if m2 >= 110 { lista.append("Baño 2") }
        if m2 >= 140 { lista.append("Estudio") }
        if m2 >= 180 { lista.append("Terraza") }
        return lista
    }

    /// Peso relativo de cada estancia al repartir la superficie: el
    /// salón se lleva la parte grande y el baño la pequeña.
    static func pesoHabitacion(_ nombre: String) -> Double {
        let n = nombre.lowercased()
        if n.contains("salón") || n.contains("salon") { return 3.2 }
        if n.contains("cocina") { return 1.6 }
        if n.contains("dormitorio") { return 2.2 }
        if n.contains("baño") || n.contains("bano") { return 0.8 }
        if n.contains("terraza") || n.contains("patio") { return 1.4 }
        if n.contains("pasillo") || n.contains("recibidor") { return 0.7 }
        return 1.5
    }

    /// Forma del pasillo que cose la propuesta. La mayoría de casas
    /// no tienen un pasillo recto de punta a punta: gira en L, se
    /// bifurca en T o en Y, rodea en U o quiebra en Z. `automatica`
    /// elige según tamaño, proporción y número de estancias; la
    /// persona puede pedir otra y corregirla en el editor.
    public enum FormaPasillo: String, CaseIterable, Sendable {
        case automatica, recto, ele, te, u, zeta, ye

        public var etiqueta: String {
            switch self {
            case .automatica: return "Automático"
            case .recto: return "Recto"
            case .ele: return "En L"
            case .te: return "En T"
            case .u: return "En U"
            case .zeta: return "En Z"
            case .ye: return "En Y"
            }
        }
    }

    typealias PuntoPlano = [Double] // [x, z] en metros

    static func areaPoligono(_ p: [PuntoPlano]) -> Double {
        guard p.count >= 3 else { return 0 }
        var suma = 0.0
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count]
            suma += a[0] * b[1] - b[0] * a[1]
        }
        return abs(suma) / 2
    }

    static func cajaPoligono(_ p: [PuntoPlano]) -> [Double] {
        let xs = p.map { $0[0] }, zs = p.map { $0[1] }
        let x0 = xs.min() ?? 0, z0 = zs.min() ?? 0
        return [x0, z0, (xs.max() ?? x0) - x0, (zs.max() ?? z0) - z0]
    }

    /// Recorta un polígono por el semiplano `n·p <= c`
    /// (Sutherland–Hodgman): así una zona se parte con un corte
    /// inclinado y las estancias salen trapecios, no rectángulos
    /// clonados.
    static func recortar(_ p: [PuntoPlano], normal n: PuntoPlano, c: Double)
        -> [PuntoPlano] {
        guard !p.isEmpty else { return [] }
        var salida: [PuntoPlano] = []
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count]
            let da = n[0] * a[0] + n[1] * a[1] - c
            let db = n[0] * b[0] + n[1] * b[1] - c
            if da <= 0 { salida.append(a) }
            if (da < 0) != (db < 0) {
                let t = da / (da - db)
                salida.append([a[0] + (b[0] - a[0]) * t,
                               a[1] + (b[1] - a[1]) * t])
            }
        }
        return salida
    }

    /// Parte una zona poligonal entre estancias por peso, cortando
    /// por el eje largo con una inclinación que alterna: trapecios
    /// que comparten el corte inclinado, sin huecos ni solapes.
    static func partirZona(_ zona: [PuntoPlano], nombres: [String],
                           inclinacion: Double)
        -> [(nombre: String, poligono: [PuntoPlano])] {
        guard nombres.count > 1 else {
            return nombres.map { ($0, zona) }
        }
        let caja = cajaPoligono(zona)
        let horizontal = caja[2] >= caja[3]
        // Normal del corte: casi perpendicular al eje largo, con la
        // inclinación pedida para que el tabique no sea recto.
        var n: PuntoPlano = horizontal ? [1, inclinacion]
                                  : [inclinacion, 1]
        let modulo = (n[0] * n[0] + n[1] * n[1]).squareRoot()
        n = [n[0] / modulo, n[1] / modulo]
        let pesos = nombres.map(pesoHabitacion)
        let fraccion = pesos[0] / pesos.reduce(0, +)
        let objetivo = areaPoligono(zona) * fraccion
        let proyecciones = zona.map { n[0] * $0[0] + n[1] * $0[1] }
        var bajo = proyecciones.min() ?? 0
        var alto = proyecciones.max() ?? 0
        // Bisección sobre el corte hasta dar a la primera estancia
        // su parte de superficie.
        for _ in 0..<40 {
            let medio = (bajo + alto) / 2
            if areaPoligono(recortar(zona, normal: n, c: medio))
                < objetivo { bajo = medio } else { alto = medio }
        }
        let c = (bajo + alto) / 2
        let primera = recortar(zona, normal: n, c: c)
        let resto = recortar(zona, normal: [-n[0], -n[1]], c: -c)
        guard primera.count >= 3, resto.count >= 3 else {
            return nombres.map { ($0, zona) }
        }
        return [(nombres[0], primera)]
            + partirZona(resto, nombres: Array(nombres.dropFirst()),
                         inclinacion: -inclinacion)
    }

    /// Chaflán en una esquina exterior de la huella: la esquina se
    /// sustituye por una o dos caras inclinadas (pentágono, o medio
    /// hexágono en la esquina del salón, como un mirador). Solo se
    /// toca el vértice que coincide con la esquina de la huella.
    static func achaflanar(_ p: [PuntoPlano], ancho: Double, fondo: Double,
                           medioHexagono: Bool) -> [PuntoPlano] {
        let esquinas: [PuntoPlano] = [[0, 0], [ancho, 0], [ancho, fondo],
                                 [0, fondo]]
        guard let indice = p.firstIndex(where: { punto in
            esquinas.contains {
                abs($0[0] - punto[0]) < 0.01
                    && abs($0[1] - punto[1]) < 0.01
            }
        }) else { return p }
        let esquina = p[indice]
        let anterior = p[(indice + p.count - 1) % p.count]
        let siguiente = p[(indice + 1) % p.count]
        func hacia(_ destino: PuntoPlano, _ distancia: Double) -> PuntoPlano {
            let dx = destino[0] - esquina[0]
            let dz = destino[1] - esquina[1]
            let largo = max(0.001, (dx * dx + dz * dz).squareRoot())
            let d = min(distancia, largo * 0.45)
            return [esquina[0] + dx / largo * d,
                    esquina[1] + dz / largo * d]
        }
        var caras: [PuntoPlano]
        if medioHexagono {
            // Dos caras inclinadas y una intermedia: medio hexágono.
            let a = hacia(anterior, 1.9)
            let b = hacia(siguiente, 1.9)
            let centro: PuntoPlano = [
                esquina[0] + (a[0] - esquina[0]) * 0.32
                    + (b[0] - esquina[0]) * 0.32,
                esquina[1] + (a[1] - esquina[1]) * 0.32
                    + (b[1] - esquina[1]) * 0.32]
            caras = [a, centro, b]
        } else {
            caras = [hacia(anterior, 0.9), hacia(siguiente, 0.9)]
        }
        var salida = p
        salida.replaceSubrange(indice...indice, with: caras)
        return salida
    }

    /// Pasillo y zonas que deja a su alrededor, para cada forma, en
    /// una huella `ancho × fondo` con el eje largo en horizontal.
    /// El pasillo es una sola estancia poligonal (su contorno en L,
    /// T, U, Z o Y) y las zonas se reparten entre habitaciones.
    static func pasilloYZonas(forma: FormaPasillo, ancho W: Double,
                              fondo D: Double)
        -> (pasillo: [PuntoPlano], zonas: [[PuntoPlano]]) {
        let h = min(1.35, max(1.0, D * 0.13)) // ancho del pasillo
        let s0 = max(2.0, D * 0.44 - h / 2)   // borde norte del eje
        let s1 = s0 + h                       // borde sur del eje
        func rect(_ x: Double, _ z: Double, _ w: Double, _ d: Double)
            -> [PuntoPlano] {
            [[x, z], [x + w, z], [x + w, z + d], [x, z + d]]
        }
        let norte = rect(0, 0, W, s0)
        switch forma {
        case .automatica, .recto:
            return (rect(0, s0, W, h),
                    [norte, rect(0, s1, W, D - s1)])
        case .ele:
            let xL = W * 0.72
            let pasillo: [PuntoPlano] = [[0, s0], [xL, s0], [xL, D],
                                    [xL - h, D], [xL - h, s1], [0, s1]]
            return (pasillo, [norte,
                              rect(0, s1, xL - h, D - s1),
                              rect(xL, s0, W - xL, D - s0)])
        case .te:
            let cx = W / 2
            let pasillo: [PuntoPlano] = [
                [0, s0], [W, s0], [W, s1], [cx + h / 2, s1],
                [cx + h / 2, D], [cx - h / 2, D], [cx - h / 2, s1],
                [0, s1]]
            return (pasillo, [norte,
                              rect(0, s1, cx - h / 2, D - s1),
                              rect(cx + h / 2, s1, W - cx - h / 2,
                                   D - s1)])
        case .u:
            let a = W * 0.16, b = W * 0.84
            let pasillo: [PuntoPlano] = [
                [0, s0], [W, s0], [W, s1], [b + h / 2, s1],
                [b + h / 2, D], [b - h / 2, D], [b - h / 2, s1],
                [a + h / 2, s1], [a + h / 2, D], [a - h / 2, D],
                [a - h / 2, s1], [0, s1]]
            return (pasillo, [norte,
                              rect(0, s1, a - h / 2, D - s1),
                              rect(a + h / 2, s1, b - a - h, D - s1),
                              rect(b + h / 2, s1, W - b - h / 2,
                                   D - s1)])
        case .zeta:
            let xT = W * 0.68, xB = W * 0.32
            let pasillo: [PuntoPlano] = [
                [0, s0], [xT, s0], [xT, D - h], [W, D - h], [W, D],
                [xB, D], [xB, D - h], [xT - h, D - h],
                [xT - h, s1], [0, s1]]
            return (pasillo, [norte,
                              rect(0, s1, xB, D - s1),
                              rect(xB, s1, xT - h - xB, D - h - s1),
                              rect(xT, s0, W - xT, D - h - s0)])
        case .ye:
            // Tallo al sur y dos brazos en diagonal hacia las
            // esquinas norte: el contorno es un solo polígono.
            let cx = W / 2
            let jz = s1 // altura de la bifurcación
            let tl = W * 0.16, tr = W * 0.84
            let hw = h * 0.72 // semiancho horizontal del brazo
            let muesca = max(0.7, s0 - 1.3)
            let pasillo: [PuntoPlano] = [
                [cx - h / 2, D], [cx - h / 2, jz], [tl - hw, 0],
                [tl + hw, 0], [cx - 0.8, muesca], [cx + 0.8, muesca],
                [tr - hw, 0],
                [tr + hw, 0], [cx + h / 2, jz], [cx + h / 2, D]]
            let oeste: [PuntoPlano] = [[0, 0], [tl - hw, 0],
                                  [cx - h / 2, jz], [cx - h / 2, D],
                                  [0, D]]
            // Entre los brazos queda un trapecio, no un triángulo.
            let centro: [PuntoPlano] = [[tl + hw, 0], [tr - hw, 0],
                                   [cx + 0.8, muesca],
                                   [cx - 0.8, muesca]]
            let este: [PuntoPlano] = [[tr + hw, 0], [W, 0], [W, D],
                                 [cx + h / 2, D], [cx + h / 2, jz]]
            return (pasillo, [oeste, centro, este])
        }
    }

    static func formaAutomatica(habitaciones: Int, ancho: Double,
                                fondo: Double) -> FormaPasillo {
        let largo = max(ancho, fondo), corto = min(ancho, fondo)
        if corto < 5 || habitaciones <= 3 { return .recto }
        if habitaciones <= 4 { return .ele }
        if habitaciones >= 8 && largo / corto >= 1.25 { return .ye }
        if habitaciones >= 7 && largo / corto >= 1.45 { return .zeta }
        if habitaciones >= 6 && largo / corto < 1.3 { return .u }
        return .te
    }

    /// Reparte la huella entre las habitaciones cosidas por un
    /// pasillo con forma (recto, L, T, U, Z o Y): las estancias
    /// quedan alrededor del pasillo, con tabiques inclinados
    /// (trapecios), esquinas en chaflán y el salón con medio
    /// hexágono si toca esquina. Cada pieza trae su polígono
    /// `[x, z]` y su caja `rect` envolvente.
    public static func repartoPropuesta(
        habitaciones: [String], ancho: Double, fondo: Double,
        forma: FormaPasillo = .automatica
    ) -> [(nombre: String, rect: [Double], poligono: [[Double]])] {
        let limpias = habitaciones
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !limpias.isEmpty, ancho > 0.5, fondo > 0.5 else {
            return []
        }
        // Si la persona ya puso pasillo/recibidor en la lista, ese
        // es el nombre del pasillo generado; no se duplica.
        let nombrePasillo = limpias.first {
            let n = $0.lowercased()
            return n.contains("pasillo") || n.contains("recibidor")
        } ?? "Pasillo"
        let estancias = limpias.filter { $0 != nombrePasillo }
        guard !estancias.isEmpty else {
            let p: [PuntoPlano] = [[0, 0], [ancho, 0], [ancho, fondo],
                              [0, fondo]]
            return [(nombrePasillo, [0, 0, ancho, fondo], p)]
        }
        // Se trabaja con el eje largo en horizontal y se transpone
        // al final si la huella es más honda que ancha.
        let transponer = fondo > ancho
        let W = transponer ? fondo : ancho
        let D = transponer ? ancho : fondo
        func salida(_ nombre: String, _ poligono: [PuntoPlano])
            -> (nombre: String, rect: [Double], poligono: [[Double]]) {
            let p = transponer ? poligono.map { [$0[1], $0[0]] }
                               : poligono
            return (nombre, cajaPoligono(p), p)
        }
        // Casa pequeña o de dos estancias: sin pasillo que cosa,
        // reparto directo con tabiques inclinados.
        if estancias.count < 3 || D < 4.2 {
            let huella: [PuntoPlano] = [[0, 0], [W, 0], [W, D], [0, D]]
            return partirZona(huella, nombres: estancias,
                              inclinacion: 0.22)
                .map { salida($0.nombre, $0.poligono) }
        }
        let formaReal = forma == .automatica
            ? formaAutomatica(habitaciones: estancias.count,
                              ancho: ancho, fondo: fondo)
            : forma
        let (pasillo, zonas) = pasilloYZonas(forma: formaReal,
                                             ancho: W, fondo: D)
        // Cada estancia a la zona con más capacidad libre según su
        // superficie: las grandes primero, ninguna zona vacía si
        // hay estancias para todas.
        let areaZonas = zonas.map(areaPoligono)
        let areaTotal = max(1, areaZonas.reduce(0, +))
        let pesoTotal = estancias.map(pesoHabitacion).reduce(0, +)
        var capacidad = areaZonas.map { $0 / areaTotal * pesoTotal }
        var porZona: [[String]] = zonas.map { _ in [] }
        let ordenadas = estancias.sorted {
            pesoHabitacion($0) > pesoHabitacion($1)
        }
        for nombre in ordenadas {
            let vacias = porZona.indices.filter { porZona[$0].isEmpty }
            let quedan = ordenadas.count
                - porZona.flatMap { $0 }.count
            let candidatas = (!vacias.isEmpty && quedan <= vacias.count)
                ? vacias : Array(zonas.indices)
            let destino = candidatas.max {
                capacidad[$0] < capacidad[$1]
            } ?? 0
            porZona[destino].append(nombre)
            capacidad[destino] -= pesoHabitacion(nombre)
        }
        // Dentro de cada zona, salón y cocina hacia el extremo de
        // entrada del corte y dormitorios al fondo.
        func prioridad(_ nombre: String) -> Int {
            let n = nombre.lowercased()
            if n.contains("salón") || n.contains("salon")
                || n.contains("cocina") { return 0 }
            if n.contains("baño") || n.contains("bano") { return 1 }
            if n.contains("dormitorio") { return 3 }
            return 2
        }
        var piezas: [(nombre: String, rect: [Double],
                      poligono: [[Double]])] = []
        for (indice, zona) in zonas.enumerated()
        where !porZona[indice].isEmpty {
            let nombres = porZona[indice].sorted {
                prioridad($0) < prioridad($1)
            }
            for pieza in partirZona(zona, nombres: nombres,
                                    inclinacion: indice % 2 == 0
                                        ? 0.22 : -0.22) {
                let n = pieza.nombre.lowercased()
                let esSalon = n.contains("salón") || n.contains("salon")
                let poligono = achaflanar(pieza.poligono, ancho: W,
                                          fondo: D,
                                          medioHexagono: esSalon)
                piezas.append(salida(pieza.nombre, poligono))
            }
        }
        piezas.append(salida(nombrePasillo, pasillo))
        // El orden de la lista original manda en la vista previa,
        // con el pasillo al final.
        return piezas.sorted { a, b in
            let ia = limpias.firstIndex(of: a.nombre) ?? Int.max
            let ib = limpias.firstIndex(of: b.nombre) ?? Int.max
            return ia < ib
        }
    }

    /// Puertas de la propuesta: cada estancia abre al pasillo por
    /// el tramo de pared que comparten (también si es diagonal, en
    /// los brazos de la Y) y el pasillo abre a la calle por su
    /// tramo de fachada. Sin pasillo, puertas entre estancias
    /// vecinas. Devuelve aberturas `door` del plano.
    static func puertasPropuesta(
        piezas: [(nombre: String, rect: [Double],
                  poligono: [[Double]])],
        ancho: Double, fondo: Double, desplazamiento: Double
    ) -> [[String: Any]] {
        func esPasillo(_ nombre: String) -> Bool {
            let n = nombre.lowercased()
            return n.contains("pasillo") || n.contains("recibidor")
        }
        // Tramo compartido más largo entre dos polígonos: bordes
        // colineales que se solapan.
        func tramoCompartido(_ a: [PuntoPlano], _ b: [PuntoPlano])
            -> (desde: PuntoPlano, hasta: PuntoPlano, largo: Double)? {
            var mejor: (PuntoPlano, PuntoPlano, Double)?
            for i in a.indices {
                let a1 = a[i], a2 = a[(i + 1) % a.count]
                let dax = a2[0] - a1[0], daz = a2[1] - a1[1]
                let largoA = (dax * dax + daz * daz).squareRoot()
                guard largoA > 0.01 else { continue }
                let ux = dax / largoA, uz = daz / largoA
                for j in b.indices {
                    let b1 = b[j], b2 = b[(j + 1) % b.count]
                    // Colineal: ambos extremos sobre la recta de a.
                    let d1 = abs((b1[0] - a1[0]) * uz
                                 - (b1[1] - a1[1]) * ux)
                    let d2 = abs((b2[0] - a1[0]) * uz
                                 - (b2[1] - a1[1]) * ux)
                    guard d1 < 0.02, d2 < 0.02 else { continue }
                    let t1 = (b1[0] - a1[0]) * ux + (b1[1] - a1[1]) * uz
                    let t2 = (b2[0] - a1[0]) * ux + (b2[1] - a1[1]) * uz
                    let desde = max(0, min(t1, t2))
                    let hasta = min(largoA, max(t1, t2))
                    guard hasta - desde > 0.85 else { continue }
                    if mejor == nil || hasta - desde > mejor!.2 {
                        mejor = ([a1[0] + ux * desde,
                                  a1[1] + uz * desde],
                                 [a1[0] + ux * hasta,
                                  a1[1] + uz * hasta],
                                 hasta - desde)
                    }
                }
            }
            return mejor
        }
        func puerta(en tramo: (desde: PuntoPlano, hasta: PuntoPlano,
                               largo: Double)) -> [String: Any] {
            // Hoja de 0,8 m centrada en el tramo, sin pegarse a
            // las esquinas.
            let centro: PuntoPlano = [(tramo.desde[0] + tramo.hasta[0]) / 2,
                                 (tramo.desde[1] + tramo.hasta[1]) / 2]
            let ux = (tramo.hasta[0] - tramo.desde[0]) / tramo.largo
            let uz = (tramo.hasta[1] - tramo.desde[1]) / tramo.largo
            let mitad = 0.4
            return ["type": "door",
                    "from": [centro[0] - ux * mitad + desplazamiento,
                             centro[1] - uz * mitad],
                    "to": [centro[0] + ux * mitad + desplazamiento,
                           centro[1] + uz * mitad]]
        }
        var puertas: [[String: Any]] = []
        let pasillo = piezas.first { esPasillo($0.nombre) }
        for pieza in piezas where !esPasillo(pieza.nombre) {
            var tramo = pasillo.flatMap {
                tramoCompartido(pieza.poligono, $0.poligono)
            }
            if tramo == nil {
                // Sin pasillo (o sin pared con él): puerta a la
                // vecina con la que más pared comparte.
                tramo = piezas.filter { $0.nombre != pieza.nombre }
                    .compactMap {
                        tramoCompartido(pieza.poligono, $0.poligono)
                    }
                    .max { $0.largo < $1.largo }
            }
            if let tramo { puertas.append(puerta(en: tramo)) }
        }
        // Entrada: tramo de fachada del pasillo, prefiriendo el
        // extremo sur de una pata y si no el oeste del eje.
        if let pasillo {
            var candidatos: [(tramo: (desde: PuntoPlano, hasta: PuntoPlano,
                                       largo: Double),
                              peso: Int)] = []
            let p = pasillo.poligono
            for i in p.indices {
                let a = p[i], b = p[(i + 1) % p.count]
                let enFachada = (abs(a[1] - fondo) < 0.01
                                 && abs(b[1] - fondo) < 0.01)
                    || (abs(a[0]) < 0.01 && abs(b[0]) < 0.01)
                    || (abs(a[0] - ancho) < 0.01
                        && abs(b[0] - ancho) < 0.01)
                    || (abs(a[1]) < 0.01 && abs(b[1]) < 0.01)
                guard enFachada else { continue }
                let largo = ((b[0] - a[0]) * (b[0] - a[0])
                             + (b[1] - a[1]) * (b[1] - a[1]))
                    .squareRoot()
                guard largo > 0.85 else { continue }
                let peso = abs(a[1] - fondo) < 0.01 ? 3
                    : abs(a[0]) < 0.01 ? 2 : 1
                candidatos.append(((a, b, largo), peso))
            }
            if let entrada = candidatos.max(by: {
                $0.peso < $1.peso
            }) {
                puertas.append(puerta(en: entrada.tramo))
            }
        }
        return puertas
    }

    /// Crea el plano con la propuesta: las habitaciones aceptadas
    /// repartidas dentro del contorno público, escalado a la
    /// superficie de la vivienda si consta (un piso no ocupa toda la
    /// huella del edificio), cosidas por un pasillo con la forma
    /// pedida y con sus puertas. Con casa previa, la propuesta
    /// entra al este sin pisar lo dibujado. Todo queda editable en
    /// el editor: corregir detalles, no dibujar desde cero.
    public static func planoConPropuesta(
        actual: [String: Any]?, nombre: String, casa: CasaCompleta,
        habitaciones: [String], superficieVivienda: Double?,
        vivienda: Vivienda? = nil,
        forma: FormaPasillo = .automatica
    ) -> [String: Any]? {
        let contorno = casa.edificios.first?.contorno ?? casa.parcela
        let metros = contornoEnMetros(contorno)
        guard metros.count >= 3 else { return nil }
        var ancho = metros.map { $0[0] }.max() ?? 0
        var fondo = metros.map { $0[1] }.max() ?? 0
        guard ancho > 0.5, fondo > 0.5 else { return nil }
        if let superficie = superficieVivienda ?? casa.superficie,
           superficie > 10 {
            let escala = (superficie / (ancho * fondo)).squareRoot()
            if escala < 1 { ancho *= escala; fondo *= escala }
        }
        let reparto = repartoPropuesta(habitaciones: habitaciones,
                                       ancho: ancho, fondo: fondo,
                                       forma: forma)
        guard !reparto.isEmpty else { return nil }
        var editor: PlanEditor
        var desplazamiento = 0.0
        if let actual {
            editor = PlanEditor(plan: actual)
            let previas = (actual["rooms"] as? [[String: Any]]) ?? []
            desplazamiento = (previas.compactMap {
                ($0["rect"] as? [NSNumber])?.map(\.doubleValue)
            }.filter { $0.count == 4 }.map { $0[0] + $0[2] }.max() ?? -1) + 1
        } else {
            var plan = PlanEditor.blank(name: nombre)
            plan["rooms"] = [[String: Any]]()
            editor = PlanEditor(plan: plan)
        }
        for pieza in reparto {
            editor.addRoom(
                named: pieza.nombre,
                x: pieza.rect[0] + desplazamiento, z: pieza.rect[1],
                width: pieza.rect[2], depth: pieza.rect[3],
                polygon: pieza.poligono.map {
                    [$0[0] + desplazamiento, $0[1]]
                },
                source: ["servicio": "catastro-propuesta",
                         "referencia": casa.referencia])
        }
        var plan = editor.plan
        if var habitaciones = plan["rooms"] as? [[String: Any]] {
            for i in habitaciones.indices
            where (habitaciones[i]["source"] as? [String: Any])?["servicio"]
                as? String == "catastro-propuesta" {
                habitaciones[i]["approxRect"] = nil
            }
            plan["rooms"] = habitaciones
        }
        var aberturas = plan["openings"] as? [[String: Any]] ?? []
        aberturas += puertasPropuesta(piezas: reparto, ancho: ancho,
                                      fondo: fondo,
                                      desplazamiento: desplazamiento)
        plan["openings"] = aberturas
        return conNombreYEntorno(plan, nombre: nombre,
                                 casa: casa, vivienda: vivienda)
    }
}

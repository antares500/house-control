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
    }

    /// Una calle del entorno (OpenStreetMap).
    public struct Calle: Equatable, Sendable {
        public var nombre: String?
        public var linea: [Punto]
    }

    /// Un edificio vecino del entorno, con altura o plantas si OSM los trae.
    public struct Vecino: Equatable, Sendable {
        public var contorno: [Punto]
        public var altura: Double?
        public var plantas: Int?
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
        /// Avisos honestos de lo que no se pudo traer.
        public var avisos: [String] = []

        public static let atribucion =
            "© Dirección General del Catastro · CartoCiudad © Instituto Geográfico Nacional (CC BY 4.0) · © colaboradores de OpenStreetMap (ODbL)"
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
    public static func analizarViviendas(_ datos: Data) -> [Vivienda] {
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
        // Solo viviendas cuando el uso lo dice o no hay otro filtro:
        // garajes y trasteros no se ofrecen como casa.
        let habitables = viviendas.filter {
            let uso = ($0.uso ?? "").lowercased()
            return uso.isEmpty || uso.contains("vivienda")
                || uso.contains("residencial")
        }
        return habitables.isEmpty ? viviendas : habitables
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
            guard let inicio = texto.range(of: patron),
                  let mayor = texto.range(
                    of: ">", range: inicio.upperBound..<texto.endIndex),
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
        _ casa: CasaCompleta, vivienda: Vivienda? = nil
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
        casa: CasaCompleta, vivienda: Vivienda?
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
        }
        plan["entorno"] = entornoParaPlan(casa, vivienda: vivienda)
        // La web lee dónde está la vivienda en su edificio de
        // `plan["building"]` (floor/floors/height, ver config.js):
        // sin esto una planta alta se apoyaba en suelo genérico
        // aunque el entorno guardara planta y altura. Se rellena
        // desde la vivienda elegida y el edificio del Catastro sin
        // pisar lo que la persona ya hubiera ajustado en el editor.
        var building = plan["building"] as? [String: Any] ?? [:]
        if building["floor"] == nil, let planta = vivienda?.numeroPlanta {
            building["floor"] = planta
        }
        if let plantas = casa.edificios.first?.plantas {
            if building["floors"] == nil { building["floors"] = plantas }
            if building["height"] == nil {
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
            if building["lat"] == nil { building["lat"] = centro.lat }
            if building["lon"] == nil { building["lon"] = centro.lon }
        }
        if !building.isEmpty { plan["building"] = building }
        return plan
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

    /// Reparte un rectángulo (ancho × fondo, en metros) entre las
    /// habitaciones cortando siempre el lado largo en proporción a
    /// sus pesos: propuesta automática dentro del contorno público.
    /// Devuelve nombre y rect `[x, z, ancho, fondo]` de cada una.
    public static func repartoPropuesta(
        habitaciones: [String], ancho: Double, fondo: Double
    ) -> [(nombre: String, rect: [Double])] {
        let limpias = habitaciones
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !limpias.isEmpty, ancho > 0.5, fondo > 0.5 else { return [] }
        func repartir(_ nombres: [String], _ x: Double, _ z: Double,
                      _ w: Double, _ d: Double)
            -> [(nombre: String, rect: [Double])] {
            guard nombres.count > 1 else {
                return [(nombres[0], [x, z, w, d])]
            }
            let pesos = nombres.map(pesoHabitacion)
            let total = pesos.reduce(0, +)
            // Corte por la mitad del peso, sin dejar una estancia sola
            // con una franja imposible si se puede evitar.
            var acumulado = 0.0
            var corte = 1
            for i in 0..<(nombres.count - 1) {
                acumulado += pesos[i]
                corte = i + 1
                if acumulado >= total / 2 { break }
            }
            let fraccion = pesos[..<corte].reduce(0, +) / total
            if w >= d {
                let w1 = w * fraccion
                return repartir(Array(nombres[..<corte]), x, z, w1, d)
                    + repartir(Array(nombres[corte...]), x + w1, z, w - w1, d)
            }
            let d1 = d * fraccion
            return repartir(Array(nombres[..<corte]), x, z, w, d1)
                + repartir(Array(nombres[corte...]), x, z + d1, w, d - d1)
        }
        return repartir(limpias, 0, 0, ancho, fondo)
    }

    /// Crea el plano con la propuesta: las habitaciones aceptadas
    /// repartidas dentro del contorno público, escalado a la
    /// superficie de la vivienda si consta (un piso no ocupa toda la
    /// huella del edificio). Con casa previa, la propuesta entra al
    /// este sin pisar lo dibujado. Todo queda editable en el editor:
    /// corregir detalles, no dibujar desde cero.
    public static func planoConPropuesta(
        actual: [String: Any]?, nombre: String, casa: CasaCompleta,
        habitaciones: [String], superficieVivienda: Double?,
        vivienda: Vivienda? = nil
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
                                       ancho: ancho, fondo: fondo)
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
                polygon: nil,
                source: ["servicio": "catastro-propuesta",
                         "referencia": casa.referencia])
        }
        return conNombreYEntorno(editor.plan, nombre: nombre,
                                 casa: casa, vivienda: vivienda)
    }
}

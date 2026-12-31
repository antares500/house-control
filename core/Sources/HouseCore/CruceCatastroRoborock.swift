import Foundation

/// Cantidad con su sustantivo en español, singular correcto:
/// «1 planta», «2 plantas». Vive una sola vez en el núcleo para que
/// el resumen del inmueble y las vistas de iPhone y Mac digan lo
/// mismo (antes cada sitio escribía «\(n) plantas» y salía
/// «1 plantas», «1 calles» o «1 locales»).
public func textoCantidad(
    _ cantidad: Int, singular: String, plural: String
) -> String {
    cantidad == 1 ? "1 \(singular)" : "\(cantidad) \(plural)"
}

/// Cruce de tres fuentes públicas/reales para identificar el inmueble
/// y sus zonas sin inventar nada:
///
/// - Catastro (Consulta_DNPRC): todos los locales del inmueble por
///   planta y puerta (1º A, 1º B, patio de luces, escalera…), con uso
///   y superficie. Es el modelo por plantas de la foto de Andres.
/// - CartoCiudad (IGN): la dirección y el punto del portal, que dice
///   a qué calle da el edificio y hacia qué lado queda la fachada.
/// - Roborock: el suelo que el robot recorre, por estancias y m².
///
/// El robot no sabe en qué planta ni en qué puerta está; el Catastro
/// no sabe cómo es tu salón. Cruzando superficies (el suelo del robot
/// es menor que la superficie construida del local) y la huella del
/// edificio se puede proponer qué vivienda es la del mapa y qué zonas
/// comunes de su planta (escalera, patio) quedan fuera del mapa y
/// orientan la entrada. Es una propuesta con confianza, nunca una
/// afirmación: la persona confirma piso y puerta.
extension Catastro {

    /// Foto de fachada del Catastro (servicio libre OVCFotoFachada):
    /// por referencia de parcela (14 caracteres). Si el Catastro
    /// no tiene foto de ese inmueble, el servicio no devuelve
    /// imagen y la pantalla lo dice; no se sustituye por otra.
    public static func urlFotoFachada(referencia: String) -> URL? {
        guard let ref = normalizarReferencia(referencia) else {
            return nil
        }
        var componentes = URLComponents()
        componentes.scheme = "https"
        componentes.host = "ovc.catastro.meh.es"
        componentes.path =
            "/OVCServWeb/OVCWcfLibres/OVCFotoFachada.svc/RecuperarFotoFachadaGet"
        componentes.queryItems = [URLQueryItem(
            name: "ReferenciaCatastral", value: String(ref.prefix(14)))]
        return componentes.url
    }


    /// Visor 3D oficial del Catastro para esta referencia: el
    /// mismo de la foto de Andres (plantas, locales, croquis de
    /// planta, foto de fachada y exportar modelo). Se abre fuera;
    /// dentro de la app mandan parcela 3D, croquis y locales.
    public static func urlVisor3D(referencia: String) -> URL? {
        guard let ref = normalizarReferencia(referencia) else {
            return nil
        }
        var componentes = URLComponents()
        componentes.scheme = "https"
        componentes.host = "www1.sedecatastro.gob.es"
        componentes.path = "/Cartografia/FXCC/Visor3D.aspx"
        componentes.queryItems = [
            URLQueryItem(name: "refcat", value: ref),
            URLQueryItem(name: "final", value: ""),
        ]
        return componentes.url
    }

    /// Una planta del inmueble con todos sus locales, como el
    /// selector PB/1/2… del visor del Catastro.
    public struct PlantaInmueble: Identifiable, Equatable, Sendable {
        /// «PB», «1», «2»… tal como lo publica el Catastro.
        public var planta: String
        public var locales: [Vivienda]
        public var id: String { planta }
        public var etiqueta: String {
            planta == "00" || planta.uppercased() == "PB"
                ? "Planta baja" : "Planta \(planta)"
        }
        /// Superficie construida total de la planta, si consta.
        public var superficieTotal: Double? {
            let valores = locales.compactMap(\.superficie)
            return valores.isEmpty ? nil : valores.reduce(0, +)
        }
        /// Zonas comunes de la planta (escalera, patio de luces…):
        /// no son de nadie y el robot no entra, pero orientan.
        public var comunes: [Vivienda] { locales.filter(\.esComun) }
    }

    /// Los locales agrupados por planta, de abajo arriba.
    public static func plantasDelInmueble(
        _ locales: [Vivienda]
    ) -> [PlantaInmueble] {
        var porPlanta: [String: [Vivienda]] = [:]
        for local in locales {
            porPlanta[local.planta ?? "—", default: []].append(local)
        }
        func orden(_ planta: String) -> Int {
            if planta.uppercased() == "PB" { return 0 }
            return Int(planta) ?? 999
        }
        return porPlanta.keys.sorted { orden($0) < orden($1) }.map {
            PlantaInmueble(planta: $0, locales: porPlanta[$0] ?? [])
        }
    }

    /// Hacia dónde da la fachada del portal según CartoCiudad: el
    /// punto de la dirección frente al centro del edificio del
    /// Catastro. Sin punto o sin edificio no se inventa orientación.
    public struct OrientacionPortal: Equatable, Sendable {
        /// «norte», «sur», «este», «oeste» o compuesto («noreste»).
        public var lado: String
        public var calle: String?
        public var explicacion: String {
            if let calle {
                return "El portal da a \(calle), hacia el \(lado) del edificio (CartoCiudad)."
            }
            return "El portal queda hacia el \(lado) del edificio (CartoCiudad)."
        }
    }

    public static func orientacionPortal(
        _ casa: CasaCompleta
    ) -> OrientacionPortal? {
        guard let portal = casa.centro,
              let edificio = casa.edificios.first,
              let centro = centroDe(edificio.contorno) else { return nil }
        let dLat = portal.lat - centro.lat
        let dLon = (portal.lon - centro.lon)
            * cos(centro.lat * .pi / 180)
        // Portal dentro de la huella: no dice fachada, no se inventa.
        guard abs(dLat) > 0.00003 || abs(dLon) > 0.00003 else {
            return nil
        }
        let vertical = abs(dLat) > abs(dLon) * 0.4
            ? (dLat > 0 ? "norte" : "sur") : ""
        let horizontal = abs(dLon) > abs(dLat) * 0.4
            ? (dLon > 0 ? "este" : "oeste") : ""
        let lado: String
        switch (vertical, horizontal) {
        case ("norte", "este"): lado = "noreste"
        case ("norte", "oeste"): lado = "noroeste"
        case ("sur", "este"): lado = "sureste"
        case ("sur", "oeste"): lado = "suroeste"
        default: lado = vertical.isEmpty ? horizontal : vertical
        }
        return OrientacionPortal(
            lado: lado, calle: calleDeDireccion(casa.direccion))
    }

    /// Una vivienda candidata a ser la del mapa del robot.
    public struct CandidataRoborock: Equatable, Sendable {
        public var vivienda: Vivienda
        /// 0…1, solo para ordenar y decir «probable/dudosa».
        public var confianza: Double
        public var motivos: [String]
    }

    /// El resultado de cruzar el mapa del robot con el inmueble.
    public struct CruceRoborock: Equatable, Sendable {
        /// Suelo total que recorre el robot, en m².
        public var sueloRobot: Double
        public var estancias: Int
        /// Candidatas ordenadas, la más probable primero.
        public var candidatas: [CandidataRoborock]
        /// Zonas comunes de la planta de la candidata principal.
        public var comunesDeSuPlanta: [Vivienda]
        public var orientacion: OrientacionPortal?
        public var resumen: String {
            guard let primera = candidatas.first else {
                return "El robot recorre \(Int(sueloRobot.rounded())) m² en " + textoCantidad(estancias, singular: "estancia", plural: "estancias") + "; sin locales del Catastro no se puede decir de qué vivienda es."
            }
            let nivel = primera.confianza >= 0.7 ? "probablemente"
                : primera.confianza >= 0.45 ? "quizá" : "dudosamente"
            var texto = "El robot recorre \(Int(sueloRobot.rounded())) m² en " + textoCantidad(estancias, singular: "estancia", plural: "estancias") + ": \(nivel) es \(primera.vivienda.etiquetaCorta)"
            if let superficie = primera.vivienda.superficie {
                texto += " (\(Int(superficie.rounded())) m² construidos en el Catastro)"
            }
            texto += ". Confírmalo tú: el robot no sabe su planta."
            return texto
        }
    }

    /// Cruza el mapa de Roborock con los locales del Catastro y el
    /// portal de CartoCiudad. Puntuación transparente: el suelo del
    /// robot suele ser el 65–95 % de la superficie construida del
    /// local (muros, muebles y zonas sin recorrer explican el resto);
    /// si el suelo supera lo construido, esa vivienda no puede ser.
    public static func cruceConRoborock(
        mapa: RoborockMapa, casa: CasaCompleta
    ) -> CruceRoborock {
        let suelo = mapa.segmentos.reduce(0) { $0 + $1.area }
        let locales = casa.locales.isEmpty ? casa.viviendas : casa.locales
        let habitables = locales.filter(\.esHabitable)
        var candidatas: [CandidataRoborock] = []
        for vivienda in habitables {
            guard let superficie = vivienda.superficie,
                  superficie > 0, suelo > 0 else { continue }
            let ratio = suelo / superficie
            var confianza: Double
            var motivos: [String] = []
            switch ratio {
            case 0.65...0.95:
                confianza = 0.85
                motivos.append("El suelo del robot es el \(Int((ratio * 100).rounded())) % de sus \(Int(superficie.rounded())) m² construidos, lo normal descontando muros y muebles.")
            case 0.5..<0.65:
                confianza = 0.55
                motivos.append("El robot solo recorre el \(Int((ratio * 100).rounded())) % de sus m²: puede haber estancias sin segmentar o cerradas.")
            case 0.95...1.05:
                confianza = 0.5
                motivos.append("El suelo casi iguala lo construido, raro: la superficie catastral puede ser útil, no construida.")
            default:
                confianza = 0.1
                motivos.append(ratio > 1.05
                    ? "El robot recorre más suelo del que el Catastro da a esta vivienda: no puede ser esta."
                    : "El robot recorre muy poco suelo para esta vivienda.")
            }
            // Huella del edificio: el mapa no puede ser más ancho
            // que el edificio que lo contiene (con margen).
            if let edificio = casa.edificios.first,
               !edificio.contorno.isEmpty, !mapa.segmentos.isEmpty {
                let huella = contornoEnMetros(edificio.contorno)
                let anchoEdificio = (huella.map { $0[0] }.max() ?? 0)
                    - (huella.map { $0[0] }.min() ?? 0)
                let fondoEdificio = (huella.map { $0[1] }.max() ?? 0)
                    - (huella.map { $0[1] }.min() ?? 0)
                let rects = mapa.segmentos.map {
                    $0.rect(altoRejilla: mapa.alto)
                }
                let anchoMapa = (rects.map { $0[0] + $0[2] }.max() ?? 0)
                    - (rects.map { $0[0] }.min() ?? 0)
                let fondoMapa = (rects.map { $0[1] + $0[3] }.max() ?? 0)
                    - (rects.map { $0[1] }.min() ?? 0)
                let cabe = min(anchoMapa, fondoMapa)
                    <= min(anchoEdificio, fondoEdificio) + 1
                    && max(anchoMapa, fondoMapa)
                    <= max(anchoEdificio, fondoEdificio) + 1
                if cabe {
                    confianza = min(1, confianza + 0.05)
                    motivos.append("El mapa cabe en la huella del edificio del Catastro.")
                } else {
                    confianza = max(0, confianza - 0.3)
                    motivos.append("El mapa es más grande que la huella del edificio: revisa que sea este inmueble.")
                }
            }
            candidatas.append(CandidataRoborock(
                vivienda: vivienda, confianza: confianza,
                motivos: motivos))
        }
        candidatas.sort { $0.confianza > $1.confianza }
        let plantaPrincipal = candidatas.first?.vivienda.planta
        let comunes = locales.filter {
            $0.esComun && $0.planta == plantaPrincipal
        }
        return CruceRoborock(
            sueloRobot: suelo, estancias: mapa.segmentos.count,
            candidatas: candidatas, comunesDeSuPlanta: comunes,
            orientacion: orientacionPortal(casa))
    }
}

extension Catastro.CasaCompleta {
    /// Calles reales del entorno con nombre, sin repetir y en el
    /// orden en que las trae la cartografía. Sin nombre no se
    /// inventa ninguno: esa calle simplemente no se nombra.
    public var callesConNombre: [String] {
        var vistas: Set<String> = []
        return calles.compactMap { calle in
            guard let nombre = calle.nombre?
                .trimmingCharacters(in: .whitespaces),
                  !nombre.isEmpty, vistas.insert(nombre).inserted
            else { return nil }
            return nombre
        }
    }

    /// El inmueble en una frase, solo con datos que constan:
    /// edificios de la parcela con sus plantas, locales por
    /// planta, uso, superficie y año del Catastro.
    public var resumenInmueble: String? {
        var partes: [String] = []
        if !edificios.isEmpty {
            let plantas = edificios.compactMap(\.plantas).max()
            partes.append(edificios.count == 1
                ? "1 edificio en la parcela"
                    + (plantas.map {
                        " de " + textoCantidad(
                            $0, singular: "planta", plural: "plantas")
                    } ?? "")
                : "\(edificios.count) edificios en la parcela"
                    + (plantas.map {
                        ", el mayor de " + textoCantidad(
                            $0, singular: "planta", plural: "plantas")
                    } ?? ""))
        }
        let todos = locales.isEmpty ? viviendas : locales
        if !todos.isEmpty {
            let plantas = Catastro.plantasDelInmueble(todos).count
            partes.append(
                textoCantidad(todos.count, singular: "local",
                              plural: "locales")
                + " en "
                + textoCantidad(plantas, singular: "planta",
                                plural: "plantas"))
        }
        if let uso, !uso.isEmpty { partes.append("uso \(uso.lowercased())") }
        if let superficie {
            partes.append("\(Int(superficie.rounded())) m²")
        }
        if let ano { partes.append("de \(ano)") }
        return partes.isEmpty ? nil
            : partes.joined(separator: " · ") + " (Catastro)."
    }

    /// Los alrededores reales en una frase: calles con nombre,
    /// edificios vecinos y árboles cartografiados. Lo que la
    /// cartografía no trae no aparece; nada se rellena.
    public var resumenAlrededores: String? {
        var partes: [String] = []
        let nombres = callesConNombre
        if !nombres.isEmpty {
            partes.append("calles " + nombres.prefix(4)
                .joined(separator: ", "))
        } else if !calles.isEmpty {
            partes.append(textoCantidad(calles.count, singular: "calle",
                                    plural: "calles")
                          + " sin nombre cartografiado")
        }
        if !vecinos.isEmpty {
            partes.append(textoCantidad(
                vecinos.count, singular: "edificio vecino",
                plural: "edificios vecinos"))
        }
        if !arboles.isEmpty {
            partes.append(textoCantidad(
                arboles.count, singular: "árbol", plural: "árboles"))
        }
        return partes.isEmpty ? nil
            : "Alrededores: " + partes.joined(separator: " · ")
                + " (OpenStreetMap)."
    }
}

extension Catastro.Vivienda {
    /// «1º A», «PB · Comercial»… como en el visor del Catastro.
    public var etiquetaCorta: String {
        var partes: [String] = []
        if let planta, !planta.isEmpty {
            partes.append(planta == "00" || planta.uppercased() == "PB"
                ? "PB" : "\(Int(planta) ?? 0)º")
        }
        if let puerta, !puerta.isEmpty { partes.append(puerta) }
        if partes.isEmpty, let uso, !uso.isEmpty { partes.append(uso) }
        return partes.isEmpty ? etiqueta : partes.joined(separator: " ")
    }

    /// Escalera, patio de luces y demás elementos comunes.
    public var esComun: Bool {
        let uso = (uso ?? "").lowercased()
        return uso.contains("común") || uso.contains("comun")
            || uso.contains("escalera") || uso.contains("patio")
    }

    /// Donde puede vivir el robot: vivienda o uso residencial.
    public var esHabitable: Bool {
        let uso = (uso ?? "").lowercased()
        return uso.isEmpty || uso.contains("vivienda")
            || uso.contains("residencial")
    }
}

extension Catastro {
    /// El modelo del Catastro descargado una vez y reutilizable sin
    /// red: parcela, edificios con plantas, locales por planta,
    /// portal de CartoCiudad y foto de fachada. Sirve para situar
    /// la propiedad dentro de su edificio en España (planta, puerta,
    /// altura, fachada a la calle) sin volver a pedirlo, y para
    /// cruzarlo con Roborock cuando el robot conteste.
    public struct ModeloDescargado: Codable, Equatable, Sendable {
        public var referencia: String
        public var direccion: String?
        /// «CartoCiudad» o «Catastro»: de dónde salió la dirección.
        /// Opcional para que los modelos ya descargados sigan
        /// leyéndose sin este dato.
        public var direccionFuente: String?
        public var portalLat: Double?
        public var portalLon: Double?
        public var parcela: [[Double]]
        public var edificios: [EdificioDescargado]
        public var locales: [LocalDescargado]
        /// Alrededores reales (OpenStreetMap): calles con su
        /// trazado y nombre si consta, edificios vecinos y
        /// árboles. Opcionales por los modelos ya descargados,
        /// que no los traían; sin ellos no se inventa nada.
        public var calles: [CalleDescargada]?
        public var vecinos: [VecinoDescargado]?
        public var arboles: [[Double]]?
        public var fotoFachada: String?
        public var descargadoEl: String
        public var atribucion: String

        public struct EdificioDescargado: Codable, Equatable, Sendable {
            public var contorno: [[Double]]
            public var plantas: Int?
            public var superficie: Double?
            public var uso: String?
            public var ano: Int?
        }
        public struct LocalDescargado: Codable, Equatable, Sendable {
            public var referencia: String
            public var escalera: String?
            public var planta: String?
            public var puerta: String?
            public var uso: String?
            public var superficie: Double?
        }
        public struct CalleDescargada: Codable, Equatable, Sendable {
            public var nombre: String?
            public var linea: [[Double]]
        }
        public struct VecinoDescargado: Codable, Equatable, Sendable {
            public var contorno: [[Double]]
            public var altura: Double?
            public var plantas: Int?
        }

        public init(casa: CasaCompleta, fecha: Date = Date()) {
            referencia = casa.referencia
            direccion = casa.direccion
            direccionFuente = casa.direccionFuente
            portalLat = casa.centro?.lat
            portalLon = casa.centro?.lon
            parcela = casa.parcela.map { [$0.lat, $0.lon] }
            edificios = casa.edificios.map {
                EdificioDescargado(
                    contorno: $0.contorno.map { [$0.lat, $0.lon] },
                    plantas: $0.plantas, superficie: $0.superficie,
                    uso: $0.uso, ano: $0.ano)
            }
            locales = (casa.locales.isEmpty ? casa.viviendas
                       : casa.locales).map {
                LocalDescargado(
                    referencia: $0.referencia, escalera: $0.escalera,
                    planta: $0.planta, puerta: $0.puerta,
                    uso: $0.uso, superficie: $0.superficie)
            }
            calles = casa.calles.prefix(40).map {
                CalleDescargada(
                    nombre: $0.nombre,
                    linea: $0.linea.prefix(300).map { [$0.lat, $0.lon] })
            }
            vecinos = casa.vecinos.prefix(60).map {
                VecinoDescargado(
                    contorno: $0.contorno.prefix(300)
                        .map { [$0.lat, $0.lon] },
                    altura: $0.altura, plantas: $0.plantas)
            }
            arboles = casa.arboles.prefix(300).map { [$0.lat, $0.lon] }
            fotoFachada = urlFotoFachada(
                referencia: casa.referencia)?.absoluteString
            let formato = ISO8601DateFormatter()
            descargadoEl = formato.string(from: fecha)
            atribucion = CasaCompleta.atribucion
        }

        /// De vuelta a CasaCompleta, sin tocar la red.
        public func aCasaCompleta() -> CasaCompleta {
            var casa = CasaCompleta(referencia: referencia)
            casa.direccion = direccion
            casa.direccionFuente = direccionFuente
            if let portalLat, let portalLon {
                casa.centro = Punto(lat: portalLat, lon: portalLon)
            }
            casa.parcela = parcela.compactMap {
                $0.count == 2 ? Punto(lat: $0[0], lon: $0[1]) : nil
            }
            casa.edificios = edificios.map {
                Edificio(
                    contorno: $0.contorno.compactMap {
                        $0.count == 2
                            ? Punto(lat: $0[0], lon: $0[1]) : nil
                    },
                    plantas: $0.plantas, superficie: $0.superficie,
                    uso: $0.uso, ano: $0.ano)
            }
            casa.locales = locales.map {
                Vivienda(referencia: $0.referencia,
                         escalera: $0.escalera, planta: $0.planta,
                         puerta: $0.puerta, uso: $0.uso,
                         superficie: $0.superficie)
            }
            casa.viviendas = casa.locales.filter(\.esHabitable)
            func puntos(_ pares: [[Double]]) -> [Punto] {
                pares.compactMap {
                    $0.count == 2 ? Punto(lat: $0[0], lon: $0[1]) : nil
                }
            }
            casa.calles = (calles ?? []).map {
                Calle(nombre: $0.nombre, linea: puntos($0.linea))
            }
            casa.vecinos = (vecinos ?? []).map {
                Vecino(contorno: puntos($0.contorno),
                       altura: $0.altura, plantas: $0.plantas)
            }
            casa.arboles = puntos(arboles ?? [])
            return casa
        }

        /// Dónde queda la propiedad dentro del inmueble, en una
        /// frase: planta y puerta, altura sobre la calle y fachada.
        public func situacion(vivienda: Vivienda?) -> String {
            let casa = aCasaCompleta()
            var partes: [String] = []
            if let vivienda {
                partes.append(vivienda.etiqueta)
                if let planta = vivienda.numeroPlanta, planta > 0 {
                    partes.append(
                        "a unos \(Int(Double(planta) * alturaPorPlanta)) m sobre la calle")
                }
                let plantas = plantasDelInmueble(casa.locales)
                if let suya = plantas.first(where: {
                    $0.planta == vivienda.planta
                }), suya.locales.count > 1 {
                    partes.append(
                        "comparte planta con " + textoCantidad(suya.locales.count - 1, singular: "local", plural: "locales") + " más")
                }
            }
            if let orientacion = orientacionPortal(casa) {
                partes.append(orientacion.explicacion)
            }
            if partes.isEmpty {
                return "Modelo descargado el \(descargadoEl): elige piso y puerta para situar tu propiedad."
            }
            return partes.joined(separator: " · ") + (partes.last?.hasSuffix(".") == true ? "" : ".")
        }
    }

    /// Guarda el modelo descargado dentro del plano (JSON), para
    /// reutilizarlo sin red y que viaje con la casa.
    public static func guardarModelo(
        _ modelo: ModeloDescargado, en plan: [String: Any]
    ) -> [String: Any] {
        var plan = plan
        if let datos = try? JSONEncoder().encode(modelo),
           let objeto = try? JSONSerialization.jsonObject(with: datos) {
            plan["modeloCatastro"] = objeto
        }
        return plan
    }

    public static func modeloGuardado(
        en plan: [String: Any]
    ) -> ModeloDescargado? {
        guard let objeto = plan["modeloCatastro"],
              let datos = try? JSONSerialization.data(
                withJSONObject: objeto) else { return nil }
        return try? JSONDecoder().decode(
            ModeloDescargado.self, from: datos)
    }
}

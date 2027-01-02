import CommonCrypto
import Compression
import Foundation

/// El mapa actual de una aspiradora Roborock (protocolo «1.0», pv1.0), ya descifrado y
/// descomprimido, en una forma pura y testeable: la rejilla de celdas de 50 mm, la base,
/// el robot, las zonas y los segmentos (las estancias que la aspiradora ha segmentado).
///
/// El formato de bloques «rr» y el transporte del protocolo 301 son hechos del protocolo
/// documentados por proyectos abiertos (python-roborock y vacuum-map-parser-roborock,
/// Apache-2.0; véase NOTICE). La implementación de aquí es propia: solo se han portado
/// los hechos del formato, no código.
///
/// Límites que conviene no olvidar al enseñarlo: el contorno de cada segmento es el suelo
/// segmentado que la aspiradora ha recorrido, no los muros ni las puertas de la casa, y
/// solo se importa el mapa actual del robot, no los mapas guardados de otras plantas.
public struct RoborockMapa: Equatable {
    /// Lado de cada celda de la rejilla, en metros (50 mm).
    public static let celda = 0.05

    /// Un punto del mapa en las unidades del robot: milímetros desde su origen.
    public struct Punto: Equatable {
        public var x: Int
        public var y: Int
        /// Orientación del robot, si el bloque la trae.
        public var angulo: Int?
        public init(x: Int, y: Int, angulo: Int? = nil) {
            self.x = x
            self.y = y
            self.angulo = angulo
        }
    }

    /// Una zona dibujada en el mapa: `tipo` es el tipo de bloque «rr» y
    /// `puntos` sus esquinas en milímetros del robot. Tipos constatados en los
    /// proyectos abiertos de la cabecera: 6 zona que se está limpiando, 9 no
    /// ingreso, 10 pared virtual (dos puntos), 12 sin fregona, 19 sin alfombra.
    public struct Zona: Equatable {
        public var tipo: Int
        public var puntos: [Punto]
        public init(tipo: Int, puntos: [Punto]) {
            self.tipo = tipo
            self.puntos = puntos
        }
    }

    /// Una estancia segmentada por la aspiradora.
    public struct Segmento: Equatable, Identifiable {
        /// Identificador del segmento en el mapa (el de `get_room_mapping` y de la
        /// limpieza por estancias).
        public var id: Int
        /// Caja que envuelve el segmento, en celdas de la rejilla: columna y fila de la
        /// esquina superior izquierda, ancho y alto.
        public var columna: Int
        public var fila: Int
        public var anchoCeldas: Int
        public var altoCeldas: Int
        /// Centro de gravedad del suelo del segmento, en celdas (columna, fila).
        public var centroideColumna: Double
        public var centroideFila: Double
        /// Celdas de suelo del segmento.
        public var celdas: Int
        /// Contorno simplificado del suelo segmentado, en metros respecto a la esquina
        /// de la rejilla y con la Y ya invertida para el plano (`x`, `z`). Vacío si no
        /// se pudo trazar; en ese caso manda la caja.
        public var contorno: [[Double]]

        /// Superficie de suelo segmentado, en metros cuadrados.
        public var area: Double { Double(celdas) * RoborockMapa.celda * RoborockMapa.celda }

        /// La caja del segmento como rectángulo del plano (`x`, `z`, ancho, fondo, en
        /// metros), con la Y invertida: la fila 0 de la rejilla es el fondo del plano.
        /// Es una aproximación: una estancia en L entra como su caja, y el contorno
        /// guardado aparte dice la forma de verdad.
        /// Contorno en geometría simple: tramos rectos en cualquier
        /// dirección y curvas con pocos puntos, sin la escalera de
        /// celdas del lidar y sin que los muebles pegados a la pared
        /// (sofá, cocina, armario, cama) cuenten como pared. Las
        /// columnas y las formas grandes (L, T…) se conservan. Es
        /// una propuesta: la pantalla deja comparar con el contorno
        /// tal cual y elegir.
        public var contornoNormalizado: [[Double]] { RoborockMapa.normalizar(contorno) }

        public func rect(altoRejilla: Int) -> [Double] {
            [RoborockMapa.redondea(Double(columna) * RoborockMapa.celda),
             RoborockMapa.redondea(Double(altoRejilla - fila - altoCeldas) * RoborockMapa.celda),
             RoborockMapa.redondea(Double(anchoCeldas) * RoborockMapa.celda),
             RoborockMapa.redondea(Double(altoCeldas) * RoborockMapa.celda)]
        }
    }

    /// Ancho y alto de la rejilla, en celdas.
    public var ancho: Int
    public var alto: Int
    /// Posición de la rejilla en el mapa completo del robot, en celdas.
    public var izquierda: Int
    public var arriba: Int
    /// La rejilla tal cual: un byte por celda, fila a fila desde arriba. En el suelo
    /// segmentado los tres bits bajos valen 7 y el resto es el segmento.
    public var rejilla: [UInt8]
    /// La base de carga y el robot, si el mapa los trae.
    public var base: Punto?
    public var robot: Punto?
    public var zonas: [Zona]
    /// Estancias segmentadas, ordenadas por identificador. Vacío si el mapa no está
    /// segmentado: entonces no hay estancias que importar y no se inventa ninguna.
    public var segmentos: [Segmento]
    /// Bloques «rr» que el mapa trae y esta versión aún no sabe
    /// interpretar (camino, obstáculos, alfombras…), contados por
    /// tipo de bloque. Se conservan para anunciarlos en solo
    /// lectura en vez de descartarlos en silencio: su significado
    /// no se inventa, pero que el mapa trae algo más sí consta.
    public var bloquesNoLeidos: [Int: Int]

    public init(ancho: Int, alto: Int, izquierda: Int, arriba: Int, rejilla: [UInt8],
                base: Punto? = nil, robot: Punto? = nil, zonas: [Zona] = [],
                segmentos: [Segmento] = [],
                bloquesNoLeidos: [Int: Int] = [:]) {
        self.ancho = ancho
        self.alto = alto
        self.izquierda = izquierda
        self.arriba = arriba
        self.rejilla = rejilla
        self.base = base
        self.robot = robot
        self.zonas = zonas
        self.segmentos = segmentos
        self.bloquesNoLeidos = bloquesNoLeidos
    }

    /// Metros al milímetro, para que 7 celdas sean 0,35 y no 0,35000000000000003.
    static func redondea(_ metros: Double) -> Double { (metros * 1000).rounded() / 1000 }

    public enum ErrorMapa: LocalizedError, Equatable {
        case corto
        case cabecera
        case sinImagen
        case bloque
        case descifrado
        case descompresion

        public var errorDescription: String? {
            switch self {
            case .corto: return "El mapa de Roborock llegó incompleto."
            case .cabecera: return "El mapa de Roborock no tiene el formato esperado."
            case .sinImagen: return "El mapa de Roborock no trae la planta de la casa."
            case .bloque: return "Una parte del mapa de Roborock no se pudo leer."
            case .descifrado: return "No se pudo descifrar el mapa de Roborock."
            case .descompresion: return "No se pudo descomprimir el mapa de Roborock."
            }
        }
    }

    // MARK: - Transporte (protocolo 301)

    /// El identificador de petición que trae la cabecera de transporte de 24 bytes del
    /// protocolo 301 (little-endian, tras el endpoint de 8 bytes y 8 bytes reservados),
    /// o `nil` si la carga es demasiado corta.
    public static func identificadorPeticion(carga301: Data) -> Int? {
        let bytes = [UInt8](carga301)
        guard bytes.count >= 24 else { return nil }
        return Int(bytes[16]) | Int(bytes[17]) << 8
    }

    /// Descifra y descomprime la carga del protocolo 301: cabecera de transporte de
    /// 24 bytes, después AES-128-CBC con clave igual al nonce de la petición e IV cero
    /// (con relleno PKCS#7), y dentro un gzip con los bloques «rr».
    public static func datosRR(carga301: Data, nonce: Data) throws -> Data {
        guard carga301.count > 24 else { throw ErrorMapa.corto }
        let cifrado = carga301.dropFirst(24)
        let claro = try aesCBC(Data(cifrado), clave: nonce)
        return try gunzip(claro)
    }

    /// AES-128-CBC con IV cero y relleno PKCS#7, que es como viaja el cuerpo del mapa.
    static func aesCBC(_ entrada: Data, clave: Data) throws -> Data {
        guard clave.count == kCCKeySizeAES128, !entrada.isEmpty,
              entrada.count % kCCBlockSizeAES128 == 0 else { throw ErrorMapa.descifrado }
        var salida = Data(count: entrada.count + kCCBlockSizeAES128)
        let capacidad = salida.count
        var movidos = 0
        let iv = Data(count: kCCBlockSizeAES128)
        let estado = salida.withUnsafeMutableBytes { salidaBytes in
            entrada.withUnsafeBytes { entradaBytes in
                clave.withUnsafeBytes { claveBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                claveBytes.baseAddress, clave.count, ivBytes.baseAddress,
                                entradaBytes.baseAddress, entrada.count,
                                salidaBytes.baseAddress, capacidad, &movidos)
                    }
                }
            }
        }
        guard estado == kCCSuccess else { throw ErrorMapa.descifrado }
        return salida.prefix(movidos)
    }

    /// Descomprime un gzip con el framework Compression del sistema: se salta la
    /// cabecera gzip (con sus campos opcionales) y la cola de 8 bytes, y el resto es
    /// DEFLATE crudo, que es lo que `COMPRESSION_ZLIB` espera.
    static func gunzip(_ datos: Data) throws -> Data {
        let bytes = [UInt8](datos)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else {
            throw ErrorMapa.descompresion
        }
        let banderas = bytes[3]
        var pos = 10
        if banderas & 0x04 != 0 { // FEXTRA
            guard pos + 2 <= bytes.count else { throw ErrorMapa.descompresion }
            pos += 2 + (Int(bytes[pos]) | Int(bytes[pos + 1]) << 8)
        }
        if banderas & 0x08 != 0 { // FNAME
            while pos < bytes.count, bytes[pos] != 0 { pos += 1 }
            pos += 1
        }
        if banderas & 0x10 != 0 { // FCOMMENT
            while pos < bytes.count, bytes[pos] != 0 { pos += 1 }
            pos += 1
        }
        if banderas & 0x02 != 0 { pos += 2 } // FHCRC
        guard pos < bytes.count - 8 else { throw ErrorMapa.descompresion }
        let deflate = Data(bytes[pos..<(bytes.count - 8)])
        // El tamaño descomprimido no se sabe de antemano (la cola gzip solo trae el
        // módulo 2^32): se prueba con un búfer que crece hasta que sobra sitio.
        var capacidad = max(65_536, deflate.count * 4)
        while capacidad <= 64 * 1024 * 1024 {
            var destino = [UInt8](repeating: 0, count: capacidad)
            let escritos = deflate.withUnsafeBytes { origen in
                compression_decode_buffer(&destino, capacidad,
                                          origen.baseAddress!.assumingMemoryBound(to: UInt8.self),
                                          deflate.count, nil, COMPRESSION_ZLIB)
            }
            if escritos == 0 { throw ErrorMapa.descompresion }
            if escritos < capacidad { return Data(destino.prefix(escritos)) }
            capacidad *= 2
        }
        throw ErrorMapa.descompresion
    }

    // MARK: - Bloques «rr»

    /// Lee los bloques «rr» ya descomprimidos. Cada bloque: tipo (2 bytes LE), longitud
    /// de su cabecera (2 bytes LE), longitud de sus datos (4 bytes LE), el resto de la
    /// cabecera y los datos. La cabecera principal dice dónde empieza el primer bloque.
    public static func analizar(_ datos: Data) throws -> RoborockMapa {
        let bytes = [UInt8](datos)
        guard bytes.count >= 12 else { throw ErrorMapa.corto }
        guard bytes[0] == 0x72, bytes[1] == 0x72 else { throw ErrorMapa.cabecera } // "rr"
        func u16(_ pos: Int) -> Int { Int(bytes[pos]) | Int(bytes[pos + 1]) << 8 }
        func u32(_ pos: Int) -> Int { u16(pos) | u16(pos + 2) << 16 }
        var pos = u16(2)
        guard pos > 0, pos <= bytes.count else { throw ErrorMapa.cabecera }

        var ancho = 0, alto = 0, izquierda = 0, arriba = 0
        var rejilla: [UInt8] = []
        var base: Punto?, robot: Punto?
        var zonas: [Zona] = []
        var bloquesNoLeidos: [Int: Int] = [:]

        while pos + 8 <= bytes.count {
            let tipo = u16(pos)
            let cabecera = u16(pos + 2)
            let longitud = u32(pos + 4)
            guard cabecera >= 8, pos + cabecera <= bytes.count,
                  longitud >= 0, pos + cabecera + longitud <= bytes.count else {
                throw ErrorMapa.bloque
            }
            let datosPos = pos + cabecera
            // Cuántos registros dice la cabecera que hay (zonas y paredes), si lo dice.
            let registros = cabecera >= 10 ? u16(pos + 8) : Int.max
            switch tipo {
            case 1: // base de carga: x, y en milímetros
                if longitud >= 8 { base = Punto(x: u32(datosPos), y: u32(datosPos + 4)) }
            case 2: // imagen: la cabecera termina en arriba, izquierda, alto, ancho
                guard cabecera >= 16 else { throw ErrorMapa.bloque }
                arriba = u32(pos + cabecera - 16)
                izquierda = u32(pos + cabecera - 12)
                alto = u32(pos + cabecera - 8)
                ancho = u32(pos + cabecera - 4)
                guard ancho > 0, alto > 0, ancho <= 10_000, alto <= 10_000,
                      longitud >= ancho * alto else { throw ErrorMapa.bloque }
                rejilla = Array(bytes[datosPos..<(datosPos + ancho * alto)])
            case 6, 9, 12, 19: // zonas de cuatro esquinas (x, y en milímetros, 2 bytes)
                let cuantos = min(registros, longitud / 16)
                for i in 0..<cuantos {
                    let p = datosPos + i * 16
                    zonas.append(Zona(tipo: tipo, puntos: (0..<4).map {
                        Punto(x: u16(p + $0 * 4), y: u16(p + $0 * 4 + 2))
                    }))
                }
            case 8: // robot: x, y y, si viene, su orientación
                if longitud >= 8 {
                    robot = Punto(x: u32(datosPos), y: u32(datosPos + 4),
                                  angulo: longitud >= 12 ? u32(datosPos + 8) : nil)
                }
            case 10: // paredes virtuales: pares de puntos
                let cuantos = min(registros, longitud / 8)
                for i in 0..<cuantos {
                    let p = datosPos + i * 8
                    zonas.append(Zona(tipo: tipo, puntos: [
                        Punto(x: u16(p), y: u16(p + 2)), Punto(x: u16(p + 4), y: u16(p + 6)),
                    ]))
                }
            default:
                // Camino, obstáculos, alfombras…: no se interpretan
                // (su formato no consta probado aquí), pero tampoco
                // se descartan en silencio: quedan contados por tipo
                // para anunciarlos en la hoja como partes del mapa
                // que esta versión aún no sabe enseñar.
                bloquesNoLeidos[tipo, default: 0] += 1
            }
            pos += cabecera + longitud
        }
        guard !rejilla.isEmpty else { throw ErrorMapa.sinImagen }
        return RoborockMapa(ancho: ancho, alto: alto, izquierda: izquierda, arriba: arriba,
                            rejilla: rejilla, base: base, robot: robot, zonas: zonas,
                            segmentos: segmentos(rejilla: rejilla, ancho: ancho, alto: alto),
                            bloquesNoLeidos: bloquesNoLeidos)
    }

    /// La rejilla reducida para enseñarla en la hoja del aspirador (solo lectura):
    /// filas de texto, un carácter por bloque de celdas. Cada segmento va con su
    /// carácter en `segments` (su id es el índice en esa cadena), para cruzarlo
    /// con los nombres de `get_room_mapping`. El suelo que el robot recorrió pero
    /// no segmentó también es dato del mapa y ya no se pierde: `*` es suelo sin
    /// segmentar (byte 255) y `+` suelo sin clasificar (byte 7), los dos valores
    /// que el analizador ya constataba; sin ellos, un mapa sin segmentar salía
    /// en blanco como si el robot no hubiera recorrido nada. `.` queda para lo
    /// que no consta como suelo (desconocido, pared u obstáculo: no se
    /// distinguen entre sí). En cada bloque reducido manda la clase con más
    /// celdas (segmento, suelo sin segmentar, suelo sin clasificar o resto, en
    /// ese orden si empatan), y `floorAreas` trae la superficie de cada suelo
    /// sin segmento en metros cuadrados de rejilla: es el suelo que el mapa
    /// marca, no la superficie real de ninguna estancia.
    ///
    /// También van las zonas que el mapa ya trae, en solo lectura y en
    /// coordenadas de la rejilla reducida (la misma escala que `rows`): la zona
    /// que se estaba limpiando al pedir el mapa (bloque 6, que el analizador ya
    /// leía y se tiraba por no ser una restricción), zona de no ingreso (9),
    /// pared virtual (10, dos puntos), sin fregona (12) y sin alfombra (19). La
    /// conversión es la documentada por los proyectos abiertos citados en la
    /// cabecera: milímetros del robot a celdas de 50 mm restando la posición de
    /// la imagen (`izquierda`/`arriba`).
    ///
    /// Y la posición del robot (bloque 8) y de la base (bloque 1), que el
    /// analizador ya leía y nadie enseñaba, con la misma conversión: es dónde
    /// estaban al pedir el mapa, no una posición en vivo (el mapa se pide bajo
    /// demanda y no se sondea). La orientación del robot no se emite: su
    /// referencia angular no consta probada y un rumbo girado sería un dato
    /// falso. Cada segmento lleva además su superficie de suelo segmentado en
    /// metros cuadrados (`areas`, por id de segmento): es el suelo que el
    /// robot ha segmentado, no la superficie real de la estancia.
    /// Y `unreadBlocks`, si el mapa traía bloques que esta versión
    /// no interpreta, con cuántos hay de cada tipo: se anuncian en
    /// la leyenda sin inventar qué son.
    public func paraPanel(maxLado: Int = 160) -> [String: Any] {
        let alfabeto = Array("0123456789abcdefghijklmnopqrstu")
        let factor = max(1, Int(ceil(Double(max(ancho, alto)) / Double(max(1, maxLado)))))
        var filas: [String] = []
        var celdasSinSegmentar = 0
        var celdasSinClasificar = 0
        var fila = 0
        while fila < alto {
            var texto = ""
            var columna = 0
            while columna < ancho {
                var cuentas: [Int: Int] = [:]
                var sinSegmentar = 0
                var sinClasificar = 0
                var resto = 0
                for f in fila..<min(alto, fila + factor) {
                    for c in columna..<min(ancho, columna + factor) {
                        let byte = rejilla[f * ancho + c]
                        if byte == 255 {
                            sinSegmentar += 1
                        } else if byte == 7 {
                            sinClasificar += 1
                        } else if byte & 7 == 7 {
                            let segmento = Int(byte >> 3)
                            if segmento > 0, segmento < alfabeto.count {
                                cuentas[segmento, default: 0] += 1
                            } else {
                                resto += 1
                            }
                        } else {
                            resto += 1
                        }
                    }
                }
                celdasSinSegmentar += sinSegmentar
                celdasSinClasificar += sinClasificar
                let mejorSegmento = cuentas.max { $0.value < $1.value }
                // Manda la clase con más celdas del bloque; en empate,
                // el suelo segmentado antes que el resto de suelo y
                // este antes que lo que no consta como suelo.
                if let mejorSegmento,
                   mejorSegmento.value >= sinSegmentar,
                   mejorSegmento.value >= sinClasificar,
                   mejorSegmento.value >= resto {
                    texto.append(alfabeto[mejorSegmento.key])
                } else if sinSegmentar > 0, sinSegmentar >= sinClasificar,
                          sinSegmentar >= resto {
                    texto.append("*")
                } else if sinClasificar > 0, sinClasificar >= resto {
                    texto.append("+")
                } else {
                    texto.append(".")
                }
                columna += factor
            }
            filas.append(texto)
            fila += factor
        }
        func enRejilla(_ punto: Punto) -> [Double] {
            [Self.redondea((Double(punto.x) / 50 - Double(izquierda)) / Double(factor)),
             Self.redondea((Double(punto.y) / 50 - Double(arriba)) / Double(factor))]
        }
        // La zona en limpieza (6) primero, para pintarla debajo de
        // las restricciones si se solapan.
        let zonasPanel: [[String: Any]] = zonas
            .filter { [6, 9, 10, 12, 19].contains($0.tipo) }
            .sorted { ($0.tipo == 6 ? 0 : 1) < ($1.tipo == 6 ? 0 : 1) }
            .map { zona in
                ["type": zona.tipo,
                 "points": zona.puntos.map(enRejilla)]
            }
        var superficiesSuelo: [String: Double] = [:]
        if celdasSinSegmentar > 0 {
            superficiesSuelo["unsegmented"] = Self.redondea(
                Double(celdasSinSegmentar) * Self.celda * Self.celda)
        }
        if celdasSinClasificar > 0 {
            superficiesSuelo["unclassified"] = Self.redondea(
                Double(celdasSinClasificar) * Self.celda * Self.celda)
        }
        var panel: [String: Any] = [
            "rows": filas, "segments": String(alfabeto),
            "zones": zonasPanel,
            "areas": Dictionary(uniqueKeysWithValues: segmentos.map {
                (String($0.id), Self.redondea($0.area))
            }),
        ]
        if !superficiesSuelo.isEmpty {
            panel["floorAreas"] = superficiesSuelo
        }
        if !bloquesNoLeidos.isEmpty {
            panel["unreadBlocks"] = Dictionary(
                uniqueKeysWithValues: bloquesNoLeidos.map {
                    (String($0.key), $0.value)
                })
        }
        if let robot { panel["robot"] = enRejilla(robot) }
        if let base { panel["dock"] = enRejilla(base) }
        return panel
    }

    /// Geometría simple de una estancia desde el contorno del lidar.
    ///
    /// El robot ve a ras de suelo: un sofá, los muebles de cocina, un
    /// armario o una cama pegados a la pared le parecen pared, y una
    /// pared en chaflán o curva le sale como una escalera de celdas.
    /// Aquí la estancia queda en su geometría simple —tramos rectos
    /// en cualquier dirección y curvas con pocos puntos— y los
    /// muebles dejan de ser pared: el entrante rectangular que dejan
    /// contra la pared se rellena. Las formas grandes de verdad
    /// (L, T, un entrante profundo y ancho) y las columnas pequeñas
    /// se conservan. Es una propuesta: la pantalla deja comparar con
    /// el contorno tal cual lo vio el robot y elegir.
    public static func normalizar(_ contorno: [[Double]]) -> [[Double]] {
        guard contorno.count >= 4 else { return contorno }
        let areaOriginal = abs(areaPoligono(contorno))
        for tolerancia in [0.07, 0.035] {
            let simple = geometriaSimple(contorno, tolerancia: tolerancia)
            guard simple.count >= 4 else { continue }
            // Rellenar muebles agranda el suelo a propósito, pero no
            // tanto como para inventar otra estancia: si el área se
            // dispara, se reintenta conservando más detalle.
            let area = abs(areaPoligono(simple))
            if areaOriginal == 0 || area <= areaOriginal * 1.35 + 0.5 {
                return simple
            }
        }
        return contorno
    }

    static func geometriaSimple(_ contorno: [[Double]],
                                tolerancia: Double) -> [[Double]] {
        var puntos = quitarAlineados(contorno)
        // Primero fuera la escalera de celdas: una pared diagonal o
        // curva queda como tramo recto o arco de pocos puntos, y los
        // entrantes de mueble se ven como rectángulos limpios.
        puntos = simplificar(puntos, tolerancia: 0.05)
        puntos = rellenarMuebles(puntos)
        if esOrtogonal(puntos) {
            // Estrías de tubos y rodapiés solo en paredes a escuadra:
            // alinear coordenadas en una pared diagonal la destrozaría.
            for _ in 0..<6 {
                let antes = puntos
                puntos = alinear(puntos)
                puntos = quitarAlineados(puntos)
                puntos = fundirEscalones(puntos)
                puntos = rellenarMuebles(puntos)
                puntos = quitarAlineados(puntos)
                if puntos == antes || puntos.count < 4 { break }
            }
        }
        puntos = simplificar(puntos, tolerancia: tolerancia)
        puntos = enderezarCasiEjes(puntos)
        puntos = quitarAlineados(puntos)
        puntos = quitarTramosCortos(puntos)
        return puntos.map { [redondea($0[0]), redondea($0[1])] }
    }

    static func areaPoligono(_ p: [[Double]]) -> Double {
        guard p.count >= 3 else { return 0 }
        var suma = 0.0
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count]
            suma += a[0] * b[1] - b[0] * a[1]
        }
        return suma / 2
    }

    /// ¿Casi todo el perímetro va a escuadra? Entonces alinear
    /// coordenadas ayuda; en una estancia diagonal o curva, no.
    static func esOrtogonal(_ p: [[Double]]) -> Bool {
        var total = 0.0, aEscuadra = 0.0
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count]
            let dx = abs(b[0] - a[0]), dy = abs(b[1] - a[1])
            total += max(dx, dy)
            if min(dx, dy) < 0.08 { aEscuadra += max(dx, dy) }
        }
        return total > 0 && aEscuadra / total > 0.8
    }

    /// Douglas-Peucker sobre el polígono cerrado: quita los puntos
    /// que no se apartan de la recta entre sus vecinos más de la
    /// tolerancia. La escalera de una pared en chaflán se vuelve un
    /// tramo recto y la de una pared curva, un arco de pocos puntos.
    static func simplificar(_ p: [[Double]],
                            tolerancia: Double) -> [[Double]] {
        guard p.count > 4 else { return p }
        // Dos anclas opuestas parten el bucle en dos cadenas abiertas.
        let centroide = [p.map { $0[0] }.reduce(0, +) / Double(p.count),
                         p.map { $0[1] }.reduce(0, +) / Double(p.count)]
        func distancia(_ a: [Double], _ b: [Double]) -> Double {
            hypot(a[0] - b[0], a[1] - b[1])
        }
        let anclaA = p.indices.max {
            distancia(p[$0], centroide) < distancia(p[$1], centroide)
        } ?? 0
        let anclaB = p.indices.max {
            distancia(p[$0], p[anclaA]) < distancia(p[$1], p[anclaA])
        } ?? 0
        guard anclaA != anclaB else { return p }
        func cadena(desde: Int, hasta: Int) -> [[Double]] {
            var salida: [[Double]] = []
            var i = desde
            while true {
                salida.append(p[i])
                if i == hasta { break }
                i = (i + 1) % p.count
            }
            return salida
        }
        func douglasPeucker(_ cadena: [[Double]]) -> [[Double]] {
            guard cadena.count > 2 else { return cadena }
            let a = cadena.first!, b = cadena.last!
            var lejos = -1.0, indice = 0
            for i in 1..<(cadena.count - 1) {
                let d = distanciaPuntoSegmento(cadena[i], a, b)
                if d > lejos { lejos = d; indice = i }
            }
            guard lejos > tolerancia else { return [a, b] }
            let izquierda = douglasPeucker(Array(cadena[...indice]))
            let derecha = douglasPeucker(Array(cadena[indice...]))
            return izquierda + derecha.dropFirst()
        }
        let una = douglasPeucker(cadena(desde: anclaA, hasta: anclaB))
        let otra = douglasPeucker(cadena(desde: anclaB, hasta: anclaA))
        let salida = una + otra.dropFirst().dropLast()
        return salida.count >= 4 ? salida : p
    }

    static func distanciaPuntoSegmento(_ punto: [Double],
                                       _ a: [Double],
                                       _ b: [Double]) -> Double {
        let dx = b[0] - a[0], dy = b[1] - a[1]
        let largo2 = dx * dx + dy * dy
        guard largo2 > 0 else { return hypot(punto[0] - a[0],
                                             punto[1] - a[1]) }
        let t = max(0, min(1, ((punto[0] - a[0]) * dx
                               + (punto[1] - a[1]) * dy) / largo2))
        return hypot(punto[0] - (a[0] + t * dx),
                     punto[1] - (a[1] + t * dy))
    }

    /// Un tramo casi a eje (la pared es recta y el lidar la dejó a
    /// unos centímetros) se pone a eje del todo; un chaflán o una
    /// curva no se tocan.
    static func enderezarCasiEjes(_ p: [[Double]]) -> [[Double]] {
        var salida = p
        for i in p.indices {
            let j = (i + 1) % p.count
            let dx = abs(salida[j][0] - salida[i][0])
            let dy = abs(salida[j][1] - salida[i][1])
            if dx > 0, dx < 0.07, dy > 0.4 {
                let x = redondea((salida[i][0] + salida[j][0]) / 2)
                salida[i][0] = x; salida[j][0] = x
            } else if dy > 0, dy < 0.07, dx > 0.4 {
                let y = redondea((salida[i][1] + salida[j][1]) / 2)
                salida[i][1] = y; salida[j][1] = y
            }
        }
        return salida
    }

    /// Tramos de menos de 12 cm no son geometría de una estancia:
    /// son ruido del lidar pegado a una esquina.
    static func quitarTramosCortos(_ p: [[Double]]) -> [[Double]] {
        var salida = p
        var cambio = true
        while cambio, salida.count > 4 {
            cambio = false
            for i in salida.indices {
                let j = (i + 1) % salida.count
                if hypot(salida[j][0] - salida[i][0],
                         salida[j][1] - salida[i][1]) < 0.12 {
                    salida.remove(at: j)
                    cambio = true
                    break
                }
            }
        }
        return salida
    }

    static func quitarAlineados(_ p: [[Double]]) -> [[Double]] {
        guard p.count > 3 else { return p }
        return p.indices.filter { i in
            let a = p[(i + p.count - 1) % p.count], b = p[i], c = p[(i + 1) % p.count]
            return abs((b[0]-a[0])*(c[1]-b[1]) - (b[1]-a[1])*(c[0]-b[0])) > 0.0001
        }.map { p[$0] }
    }

    /// Alinea x y z que casi coinciden (estrías de tubos/rodapié) a su mediana.
    static func alinear(_ p: [[Double]]) -> [[Double]] {
        var salida = p
        for eje in 0...1 {
            var grupos: [[Int]] = []
            for i in p.indices.sorted(by: { p[$0][eje] < p[$1][eje] }) {
                if let ultimo = grupos.last, let ref = ultimo.first,
                   abs(p[i][eje] - p[ref][eje]) < 0.07 { grupos[grupos.count-1].append(i) }
                else { grupos.append([i]) }
            }
            for grupo in grupos where grupo.count > 1 {
                let valores = grupo.map { p[$0][eje] }.sorted()
                let mediana = redondea(valores[valores.count/2])
                for i in grupo { salida[i][eje] = mediana }
            }
        }
        return salida
    }

    /// Un escalón corto entre dos paredes paralelas no es una columna: se funde.
    static func fundirEscalones(_ p: [[Double]]) -> [[Double]] {
        guard p.count > 4 else { return p }
        var salida = p
        for i in p.indices {
            let a = p[i], b = p[(i+1) % p.count]
            let largo = abs(b[0]-a[0]) + abs(b[1]-a[1])
            // Solo entre dos paredes largas: los escalones de una
            // pared en chaflán tienen vecinos cortos y no se tocan,
            // que simplificar ya los vuelve un tramo recto.
            let antes = p[(i + p.count - 1) % p.count]
            let despues = p[(i + 2) % p.count]
            let paredAntes = hypot(a[0]-antes[0], a[1]-antes[1])
            let paredDespues = hypot(despues[0]-b[0], despues[1]-b[1])
            if largo > 0, largo < 0.28,
               paredAntes > 0.5, paredDespues > 0.5 {
                // Se mueve b sobre la línea de a en el eje del escalón.
                if abs(b[0]-a[0]) > abs(b[1]-a[1]) { salida[(i+1) % p.count][0] = a[0] }
                else { salida[(i+1) % p.count][1] = a[1] }
            }
        }
        return salida
    }

    /// Muebles pegados a la pared, no pared: el contorno entra,
    /// recorre el frente del mueble y sale (a-b-c-d con b-c paralelo
    /// a la pared a-d). Se rellena quitando b y c, en cualquier
    /// orientación de pared. Tamaños de mueble: fondo hasta 1,1 m
    /// (sofá, cocina, armario) o hasta 2,1 m si el frente no pasa de
    /// 2,2 m (una cama contra la pared); frente hasta 3,6 m (una
    /// cocina corrida). Un entrante más profundo y ancho es forma
    /// de la estancia (L, T, alcoba) y se conserva, y un saliente
    /// pequeño y cuadrado es una columna y también. El mismo patrón
    /// aplana un radiador o un cajón de tubos que sobresale poco.
    static func rellenarMuebles(_ p: [[Double]]) -> [[Double]] {
        guard p.count > 4 else { return p }
        var salida = p
        var i = 0
        while i < salida.count, salida.count > 4 {
            let n = salida.count
            let a = salida[i], b = salida[(i+1)%n]
            let c = salida[(i+2)%n], d = salida[(i+3)%n]
            let u = [b[0]-a[0], b[1]-a[1]]       // entra
            let w = [c[0]-b[0], c[1]-b[1]]       // frente del mueble
            let v = [d[0]-c[0], d[1]-c[1]]       // sale
            let pared = [d[0]-a[0], d[1]-a[1]]
            let fondo = hypot(u[0], u[1])
            let frente = hypot(w[0], w[1])
            let esMueble = fondo >= 0.12 && frente >= 0.3 && frente <= 3.6
                && (fondo <= 1.1 || (fondo <= 2.1 && frente <= 2.2))
                && !(frente < 0.45 && fondo < 0.45) // columna
                // Sale por donde entró y el frente va con la pared.
                && hypot(v[0]+u[0], v[1]+u[1]) < 0.3
                && hypot(w[0]-pared[0], w[1]-pared[1]) < 0.3
                // El frente es perpendicular a la entrada, no una
                // diagonal de la estancia.
                && abs(u[0]*w[0] + u[1]*w[1]) < 0.35 * fondo * frente
            if esMueble {
                let quitar: Set<Int> = [(i+1)%n, (i+2)%n]
                salida = salida.indices.filter { !quitar.contains($0) }
                    .map { salida[$0] }
                i = 0
            } else { i += 1 }
        }
        return salida
    }

    /// Agrupa las celdas de suelo segmentado (bits bajos 7, segmento en el resto; el
    /// 255 es suelo sin segmentar y el 7, suelo sin clasificar) y calcula de cada
    /// segmento su caja, su centroide, su superficie y su contorno simplificado.
    static func segmentos(rejilla: [UInt8], ancho: Int, alto: Int) -> [Segmento] {
        var celdasPorSegmento: [Int: [(columna: Int, fila: Int)]] = [:]
        for fila in 0..<alto {
            for columna in 0..<ancho {
                let byte = rejilla[fila * ancho + columna]
                guard byte & 7 == 7 else { continue }
                let segmento = Int(byte >> 3)
                guard segmento > 0, segmento < 31 else { continue }
                celdasPorSegmento[segmento, default: []].append((columna, fila))
            }
        }
        return celdasPorSegmento.keys.sorted().map { id in
            let celdas = celdasPorSegmento[id] ?? []
            let columnas = celdas.map(\.columna), filas = celdas.map(\.fila)
            let minColumna = columnas.min() ?? 0, maxColumna = columnas.max() ?? 0
            let minFila = filas.min() ?? 0, maxFila = filas.max() ?? 0
            return Segmento(
                id: id, columna: minColumna, fila: minFila,
                anchoCeldas: maxColumna - minColumna + 1,
                altoCeldas: maxFila - minFila + 1,
                centroideColumna: Double(columnas.reduce(0, +)) / Double(max(1, celdas.count)),
                centroideFila: Double(filas.reduce(0, +)) / Double(max(1, celdas.count)),
                celdas: celdas.count,
                contorno: contorno(celdas: Set(celdas.map { $0.fila * ancho + $0.columna }),
                                   ancho: ancho, alto: alto))
        }
    }

    /// El contorno del suelo de un segmento como polígono en metros (`x`, `z`, con la Y
    /// invertida), simplificado quitando los puntos alineados. Se trazan las aristas
    /// entre celdas del segmento y celdas ajenas y se encadena el bucle más largo, que
    /// es el contorno exterior; los huecos interiores no se guardan.
    static func contorno(celdas: Set<Int>, ancho: Int, alto: Int) -> [[Double]] {
        // Aristas dirigidas con el interior a la derecha (en coordenadas de rejilla,
        // con la fila creciendo hacia abajo): arriba, derecha, abajo, izquierda.
        struct Arista: Hashable { var x0: Int; var y0: Int; var x1: Int; var y1: Int }
        var aristas: Set<Arista> = []
        var salidas: [Int: [Arista]] = [:] // esquina (y * (ancho+1) + x) -> aristas
        func dentro(_ columna: Int, _ fila: Int) -> Bool {
            columna >= 0 && fila >= 0 && columna < ancho && fila < alto
                && celdas.contains(fila * ancho + columna)
        }
        for celda in celdas {
            let columna = celda % ancho, fila = celda / ancho
            var lados: [Arista] = []
            if !dentro(columna, fila - 1) { lados.append(Arista(x0: columna, y0: fila, x1: columna + 1, y1: fila)) }
            if !dentro(columna + 1, fila) { lados.append(Arista(x0: columna + 1, y0: fila, x1: columna + 1, y1: fila + 1)) }
            if !dentro(columna, fila + 1) { lados.append(Arista(x0: columna + 1, y0: fila + 1, x1: columna, y1: fila + 1)) }
            if !dentro(columna - 1, fila) { lados.append(Arista(x0: columna, y0: fila + 1, x1: columna, y1: fila)) }
            for arista in lados {
                aristas.insert(arista)
                salidas[arista.y0 * (ancho + 1) + arista.x0, default: []].append(arista)
            }
        }
        // Encadenar bucles; en un cruce (celdas que se tocan en diagonal) se prefiere
        // girar a la derecha, que mantiene el bucle pegado al mismo suelo.
        var mejor: [(x: Int, y: Int)] = []
        while let primera = aristas.first {
            var bucle: [(x: Int, y: Int)] = [(primera.x0, primera.y0)]
            var actual = primera
            aristas.remove(actual)
            while actual.x1 != bucle[0].x || actual.y1 != bucle[0].y {
                bucle.append((actual.x1, actual.y1))
                let candidatas = (salidas[actual.y1 * (ancho + 1) + actual.x1] ?? [])
                    .filter { aristas.contains($0) }
                guard !candidatas.isEmpty else { break }
                let dx = actual.x1 - actual.x0, dy = actual.y1 - actual.y0
                let siguiente = candidatas.max { a, b in
                    // Producto vectorial con la dirección de llegada: girar a la
                    // derecha (en rejilla) puntúa más que seguir o girar a la izquierda.
                    func giro(_ e: Arista) -> Int { dx * (e.y1 - e.y0) - dy * (e.x1 - e.x0) }
                    return giro(a) < giro(b)
                } ?? candidatas[0]
                aristas.remove(siguiente)
                actual = siguiente
            }
            if bucle.count > mejor.count { mejor = bucle }
        }
        guard mejor.count >= 4 else { return [] }
        // Fuera los puntos alineados con sus vecinos.
        var simplificado: [(x: Int, y: Int)] = []
        for i in mejor.indices {
            let antes = mejor[(i + mejor.count - 1) % mejor.count]
            let punto = mejor[i]
            let despues = mejor[(i + 1) % mejor.count]
            let cruz = (punto.x - antes.x) * (despues.y - punto.y)
                - (punto.y - antes.y) * (despues.x - punto.x)
            if cruz != 0 { simplificado.append(punto) }
        }
        guard simplificado.count >= 3 else { return [] }
        // A metros del plano, con la Y invertida.
        return simplificado.map {
            [redondea(Double($0.x) * celda), redondea(Double(alto - $0.y) * celda)]
        }
    }
}

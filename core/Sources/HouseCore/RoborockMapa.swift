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

    /// Una zona dibujada en el mapa (prohibida, pared virtual, sin fregona…):
    /// `tipo` es el tipo de bloque «rr» (6, 9, 10, 12 o 19) y `puntos` sus esquinas.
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
        /// Contorno con las paredes normalizadas a rectas: el lidar va a ras de suelo
        /// y toma sofás, muebles de cocina, tubos y rodapiés por pared, dejando
        /// entrantes y estrías. Aquí se quitan los entrantes pequeños, se alinean
        /// los tramos casi coincidentes y se borran los escalones cortos; las
        /// columnas y las formas grandes (L, T…) se conservan. Es una propuesta:
        /// la pantalla deja comparar con el contorno tal cual y elegir.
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

    public init(ancho: Int, alto: Int, izquierda: Int, arriba: Int, rejilla: [UInt8],
                base: Punto? = nil, robot: Punto? = nil, zonas: [Zona] = [],
                segmentos: [Segmento] = []) {
        self.ancho = ancho
        self.alto = alto
        self.izquierda = izquierda
        self.arriba = arriba
        self.rejilla = rejilla
        self.base = base
        self.robot = robot
        self.zonas = zonas
        self.segmentos = segmentos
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
                break // camino, obstáculos, alfombras…: no hacen falta para la planta
            }
            pos += cabecera + longitud
        }
        guard !rejilla.isEmpty else { throw ErrorMapa.sinImagen }
        return RoborockMapa(ancho: ancho, alto: alto, izquierda: izquierda, arriba: arriba,
                            rejilla: rejilla, base: base, robot: robot, zonas: zonas,
                            segmentos: segmentos(rejilla: rejilla, ancho: ancho, alto: alto))
    }

    /// Normaliza un contorno ortogonal a paredes rectas. Pasos, repetidos hasta
    /// que no cambia: fuera puntos alineados; escalón corto (< 0,35 m) entre dos
    /// tramos paralelos se funde en uno; entrante estrecho y poco profundo
    /// (< 1,2 m de ancho, < 0,7 m de fondo: un mueble pegado a la pared) se
    /// rellena; coordenadas que distan < 0,15 m se alinean a la dominante.
    public static func normalizar(_ contorno: [[Double]]) -> [[Double]] {
        guard contorno.count >= 4 else { return contorno }
        var puntos = contorno
        for _ in 0..<12 {
            let antes = puntos
            puntos = alinear(puntos)
            puntos = quitarAlineados(puntos)
            puntos = fundirEscalones(puntos)
            puntos = rellenarEntrantes(puntos)
            puntos = quitarAlineados(puntos)
            if puntos == antes || puntos.count < 4 { break }
        }
        return puntos.count >= 4 ? puntos : contorno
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
                   abs(p[i][eje] - p[ref][eje]) < 0.15 { grupos[grupos.count-1].append(i) }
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
            if largo > 0, largo < 0.35 {
                // Se mueve b sobre la línea de a en el eje del escalón.
                if abs(b[0]-a[0]) > abs(b[1]-a[1]) { salida[(i+1) % p.count][0] = a[0] }
                else { salida[(i+1) % p.count][1] = a[1] }
            }
        }
        return salida
    }

    /// Entrante de mueble: dos giros seguidos que entran y salen poco. Se rellena
    /// quitando los dos vértices interiores si el hueco es estrecho y somero.
    static func rellenarEntrantes(_ p: [[Double]]) -> [[Double]] {
        guard p.count > 6 else { return p }
        var salida = p
        var i = 0
        while i < salida.count, salida.count > 6 {
            let n = salida.count
            let a = salida[i], b = salida[(i+1)%n], c = salida[(i+2)%n], d = salida[(i+3)%n]
            let ancho = abs(d[0]-a[0]) + abs(d[1]-a[1])
            let fondo = max(abs(b[0]-a[0]) + abs(b[1]-a[1]), abs(c[0]-d[0]) + abs(c[1]-d[1]))
            // a-b y c-d paralelos y en sentido contrario, b-c paralelo a a-d.
            let entrante = ancho > 0.1 && ancho < 1.2 && fondo > 0.1 && fondo < 0.7
                && abs(abs(b[0]-a[0]) - abs(c[0]-d[0])) < 0.2
                && abs(abs(b[1]-a[1]) - abs(c[1]-d[1])) < 0.2
            if entrante {
                let quitar: Set<Int> = [(i+1)%n, (i+2)%n]
                salida = salida.indices.filter { !quitar.contains($0) }.map { salida[$0] }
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

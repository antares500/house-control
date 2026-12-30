import Foundation

/// Propuesta de habitaciones sacada de las cuentas ya conectadas, antes de dibujar nada.
///
/// La idea del orden nuevo de la aplicación: primero se conectan las cuentas y después se
/// crea la casa, porque cada plataforma ya sabe en qué habitación está cada dispositivo.
/// Esta pieza es lógica pura sobre los diccionarios que lista `DeviceHub.allDevices`
/// (`service`, `id`, `name`, `kind`, `room`…), así que se puede probar sin interfaz y la
/// pueden alimentar igual los proveedores futuros: basta con que su dispositivo traiga
/// `room` (o `roomName`) y, si lo sabe, `homeName` con el nombre de su casa en origen.
public struct PropuestaHabitaciones {
    /// Una habitación propuesta: el nombre que se enseñará, de qué servicios viene y qué
    /// dispositivos suyos entrarían en ella.
    public struct Habitacion: Identifiable {
        /// Clave normalizada del nombre: «Salón», «salon» y «SALÓN» son la misma habitación.
        public let id: String
        /// Nombre tal como lo escribió la primera plataforma que la nombró.
        public var nombre: String
        /// Servicios que aportan esta habitación o dispositivos en ella, sin repetir.
        public var servicios: [String]
        /// Dispositivos de la habitación, tal como los listó `allDevices`.
        public var dispositivos: [[String: Any]]

        /// Cuántos de esos dispositivos se colocan ya enlazados en el plano al crear la casa
        /// (luces y aires acondicionados; el resto se añade luego desde el editor).
        public var enlazables: Int {
            dispositivos.filter { ["light", "ac"].contains($0["kind"] as? String ?? "") }.count
        }
    }

    /// Habitaciones propuestas, ordenadas por nombre.
    public var habitaciones: [Habitacion]
    /// Dispositivos sin habitación conocida: se enseñan como «Sin asignar», no se esconden.
    public var sinAsignar: [[String: Any]]
    /// Nombre de casa que alguna plataforma ya conoce (Apple Home, un proveedor futuro),
    /// para ofrecerlo como nombre de la casa nueva. `nil` si ninguna lo dice.
    public var nombreCasaSugerido: String?

    public init(habitaciones: [Habitacion] = [], sinAsignar: [[String: Any]] = [],
                nombreCasaSugerido: String? = nil) {
        self.habitaciones = habitaciones
        self.sinAsignar = sinAsignar
        self.nombreCasaSugerido = nombreCasaSugerido
    }

    /// Agrupa los dispositivos por habitación normalizada.
    ///
    /// - El prefijo «casa · » que Apple Home pone delante cuando hay varias casas se quita:
    ///   la habitación es «Cocina», no «Mi casa · Cocina», y ese prefijo queda como nombre
    ///   de casa sugerido. Lo mismo vale para cualquier dispositivo con `homeName`.
    /// - La deduplicación no distingue mayúsculas ni acentos, así que la «Cocina» de Hue y
    ///   la «cocina» de Home Assistant caen en la misma habitación propuesta.
    /// - Una aspiradora aporta además las habitaciones que conoce su mapa
    ///   (`features.rooms`, cada una con `id` y `name`), aunque todavía no tengan ningún
    ///   dispositivo: son habitaciones de la casa igual que las demás.
    public static func agrupar(dispositivos: [[String: Any]]) -> PropuestaHabitaciones {
        var porClave: [String: Habitacion] = [:]
        var orden: [String] = []
        var sinAsignar: [[String: Any]] = []
        var casaSugerida: String?
        var vistos: Set<String> = []

        // Crea la habitación si es la primera vez que se nombra y devuelve su clave.
        func asegurar(nombre: String, servicio: String) -> String {
            let claveHabitacion = clave(nombre)
            if porClave[claveHabitacion] == nil {
                porClave[claveHabitacion] = Habitacion(id: claveHabitacion, nombre: nombre, servicios: [], dispositivos: [])
                orden.append(claveHabitacion)
            }
            if !servicio.isEmpty, var habitacion = porClave[claveHabitacion],
               !habitacion.servicios.contains(servicio) {
                habitacion.servicios.append(servicio)
                porClave[claveHabitacion] = habitacion
            }
            return claveHabitacion
        }

        for dispositivo in dispositivos {
            let servicio = dispositivo["service"] as? String ?? ""
            // El mismo dispositivo listado dos veces por su plataforma cuenta una sola vez.
            if let id = dispositivo["id"] as? String, !id.isEmpty {
                let huella = "\(servicio)|\(id)"
                if vistos.contains(huella) { continue }
                vistos.insert(huella)
            }
            if casaSugerida == nil {
                casaSugerida = texto(dispositivo["homeName"]) ?? texto(dispositivo["home"])
            }
            let cruda = texto(dispositivo["room"]) ?? texto(dispositivo["roomName"])
            if let cruda {
                let (habitacion, casa) = separarCasa(cruda, servicio: servicio,
                                                    casaConocida: texto(dispositivo["homeName"]) ?? texto(dispositivo["home"]))
                if casaSugerida == nil { casaSugerida = casa }
                if let habitacion {
                    let clave = asegurar(nombre: habitacion, servicio: servicio)
                    if var propuesta = porClave[clave] {
                        propuesta.dispositivos.append(dispositivo)
                        porClave[clave] = propuesta
                    }
                } else {
                    sinAsignar.append(dispositivo)
                }
            } else {
                sinAsignar.append(dispositivo)
            }
            // Las habitaciones del mapa de una aspiradora entran aunque estén vacías.
            for nombre in habitacionesDelMapa(dispositivo) {
                _ = asegurar(nombre: nombre, servicio: servicio)
            }
        }

        let habitaciones = orden.compactMap { porClave[$0] }
            .sorted { $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending }
        return PropuestaHabitaciones(habitaciones: habitaciones, sinAsignar: sinAsignar,
                                     nombreCasaSugerido: casaSugerida)
    }

    /// El plano de la casa nueva a partir de las habitaciones aceptadas, ya con sus luces y
    /// aires acondicionados colocados y enlazados.
    ///
    /// Parte de `PlanEditor.blank` pero sustituye su habitación inicial por las aceptadas,
    /// repartidas en filas de tres como mucho para que el plano nazca parecido a una casa y
    /// no como una fila infinita; luego cada habitación se mueve y se estira en el editor.
    /// Sin habitaciones aceptadas devuelve la casa vacía de una habitación, como siempre.
    public static func crearPlano(nombre: String,
                                  habitaciones: [(nombre: String, dispositivos: [[String: Any]])]) -> [String: Any] {
        let aceptadas = habitaciones.filter { !$0.nombre.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !aceptadas.isEmpty else { return PlanEditor.blank(name: nombre) }
        var plan = PlanEditor.blank(name: nombre)
        plan["rooms"] = [[String: Any]]() // fuera la habitación inicial: mandan las propuestas
        var editor = PlanEditor(plan: plan)
        let columnas = min(3, aceptadas.count)
        let ancho = 4.2
        let fondo = 3.6
        for (indice, habitacion) in aceptadas.enumerated() {
            let id = editor.addRoom(named: habitacion.nombre.trimmingCharacters(in: .whitespaces),
                                    x: Double(indice % columnas) * ancho,
                                    z: Double(indice / columnas) * fondo,
                                    width: ancho, depth: fondo)
            editor.add(habitacion.dispositivos, to: id)
        }
        return editor.plan
    }

    /// Una habitación aceptada que ya trae su sitio en el plano (el mapa de Roborock):
    /// su rectángulo en metros, su contorno si lo hay y de dónde salió.
    public struct HabitacionConPlano {
        public var nombre: String
        public var dispositivos: [[String: Any]]
        /// `x`, `z`, ancho y fondo en metros, tal como lo dibuja el editor.
        public var rect: [Double]
        /// Contorno de la estancia (`[x, z]` en metros); el rectángulo es su caja.
        public var poligono: [[Double]]
        /// Origen de la forma, para guardarlo en la habitación (`source`).
        public var origen: [String: Any]?

        public init(nombre: String, dispositivos: [[String: Any]] = [], rect: [Double],
                    poligono: [[Double]] = [], origen: [String: Any]? = nil) {
            self.nombre = nombre
            self.dispositivos = dispositivos
            self.rect = rect
            self.poligono = poligono
            self.origen = origen
        }
    }

    /// El plano de la casa nueva desde estancias con su disposición real, en vez de en
    /// filas: cada habitación nace donde estaba en el mapa importado (trasladado para
    /// que la esquina de la casa quede en el origen), con su contorno y su origen, y
    /// con sus luces y aires ya enlazados como en la propuesta por nombres.
    public static func crearPlano(nombre: String,
                                  habitacionesConPlano habitaciones: [HabitacionConPlano]) -> [String: Any] {
        let aceptadas = habitaciones.filter {
            !$0.nombre.trimmingCharacters(in: .whitespaces).isEmpty && $0.rect.count == 4
                && $0.rect[2] > 0 && $0.rect[3] > 0
        }
        guard !aceptadas.isEmpty else { return PlanEditor.blank(name: nombre) }
        let minX = aceptadas.map { $0.rect[0] }.min() ?? 0
        let minZ = aceptadas.map { $0.rect[1] }.min() ?? 0
        var plan = PlanEditor.blank(name: nombre)
        plan["rooms"] = [[String: Any]]()
        var editor = PlanEditor(plan: plan)
        for habitacion in aceptadas {
            let poligono = habitacion.poligono.filter { $0.count >= 2 }.map { [$0[0] - minX, $0[1] - minZ] }
            let id = editor.addRoom(named: habitacion.nombre.trimmingCharacters(in: .whitespaces),
                                    x: habitacion.rect[0] - minX, z: habitacion.rect[1] - minZ,
                                    width: habitacion.rect[2], depth: habitacion.rect[3],
                                    polygon: poligono.isEmpty ? nil : poligono,
                                    source: habitacion.origen)
            editor.add(habitacion.dispositivos, to: id)
        }
        return editor.plan
    }

    /// Los dispositivos de la propuesta que caen en la habitación llamada así (sin
    /// distinguir mayúsculas ni acentos), para que una estancia importada de un mapa
    /// nazca con las luces y aires que las demás cuentas ya sitúan en ella.
    public func dispositivos(enHabitacion nombre: String) -> [[String: Any]] {
        habitaciones.first { Self.clave($0.nombre) == Self.clave(nombre) }?.dispositivos ?? []
    }

    // MARK: - Normalización

    /// Clave de comparación de un nombre de habitación: sin acentos, sin mayúsculas y con
    /// los espacios colapsados, para que «Salón», «salon» y « SALÓN » sean lo mismo.
    static func clave(_ nombre: String) -> String {
        let plegado = nombre.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                     locale: Locale(identifier: "es"))
        return plegado.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Separa «casa · habitación» en sus dos partes cuando el prefijo es la casa: porque el
    /// dispositivo declara su `homeName`, o porque viene de Apple Home, que es quien escribe
    /// la habitación así cuando hay varias casas. En cualquier otro servicio el «·» puede
    /// ser parte del nombre («Cocina · planta baja») y se respeta entero.
    static func separarCasa(_ cruda: String, servicio: String,
                            casaConocida: String?) -> (habitacion: String?, casa: String?) {
        let limpia = cruda.trimmingCharacters(in: .whitespaces)
        guard !limpia.isEmpty else { return (nil, nil) }
        if let casaConocida, limpia.hasPrefix(casaConocida + " · ") {
            let resto = String(limpia.dropFirst(casaConocida.count + 3)).trimmingCharacters(in: .whitespaces)
            return (resto.isEmpty ? nil : resto, casaConocida)
        }
        if servicio == "homekit", let corte = limpia.range(of: " · ") {
            let casa = String(limpia[..<corte.lowerBound]).trimmingCharacters(in: .whitespaces)
            let resto = String(limpia[corte.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !casa.isEmpty, !resto.isEmpty { return (resto, casa) }
        }
        return (limpia, nil)
    }

    /// Los nombres de habitación que una aspiradora declara en su mapa: `features.rooms`
    /// (también se aceptan `vacuumFeatures.rooms` y un `rooms` suelto, por si un proveedor
    /// futuro lo lista así). Cada entrada es `{"id": …, "name": …}` o el nombre a secas.
    static func habitacionesDelMapa(_ dispositivo: [String: Any]) -> [String] {
        let listas = [(dispositivo["features"] as? [String: Any])?["rooms"],
                      (dispositivo["vacuumFeatures"] as? [String: Any])?["rooms"],
                      dispositivo["rooms"]]
        for lista in listas {
            guard let entradas = lista as? [Any], !entradas.isEmpty else { continue }
            return entradas.compactMap { entrada in
                if let nombre = texto(entrada) { return nombre }
                if let diccionario = entrada as? [String: Any] { return texto(diccionario["name"]) }
                return nil
            }
        }
        return []
    }

    /// Un texto no vacío y sin espacios de sobra, o `nil`.
    private static func texto(_ valor: Any?) -> String? {
        guard let texto = valor as? String else { return nil }
        let limpio = texto.trimmingCharacters(in: .whitespaces)
        return limpio.isEmpty ? nil : limpio
    }
}

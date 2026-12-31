import Foundation

// Casas y habitaciones propias de House Control, multifabricante.
//
// Una cuenta puede traer varias casas y en una casa de House Control conviven
// dispositivos de marcas distintas: la casa y la habitación son del usuario,
// no del fabricante. Las casas/habitaciones que trae cada proveedor se
// importan solo como propuesta inicial editable; unir, mover y reasignar
// dispositivos entre casas y habitaciones no toca la cuenta del proveedor.
// Lo no asignado queda en «Sin asignar». Sin secretos: solo nombres,
// identificadores estables y asignaciones, persistibles tal cual.

/// Casa del usuario en House Control.
public struct Casa: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    /// Nombre propio, editable. Nunca la dirección ni una
    /// referencia por defecto: eso va en `direccion`, secundario.
    public var nombre: String
    /// Dirección postal, dato secundario del nombre.
    public var direccion: String?
    /// Origen de la propuesta inicial, si vino de un proveedor.
    public var origenProveedor: ProviderID?
    /// Nombre de la casa en el proveedor cuando se importó, como referencia.
    public var nombreOrigen: String?
    /// Plano de House Control al que la persona enlazó esta casa, si
    /// quiso enlazarla: «custom» para su plano propio. `nil` = sin
    /// enlazar; conectar una marca nunca enlaza nada por sí solo.
    public var planoID: String?

    public init(
        id: String = UUID().uuidString,
        nombre: String,
        direccion: String? = nil,
        origenProveedor: ProviderID? = nil,
        nombreOrigen: String? = nil,
        planoID: String? = nil
    ) {
        self.id = id
        self.nombre = nombre
        self.direccion = direccion
        self.origenProveedor = origenProveedor
        self.nombreOrigen = nombreOrigen
        self.planoID = planoID
    }
}

/// Habitación dentro de una casa de House Control.
public struct Habitacion: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var casaID: String
    public var nombre: String
    public var origenProveedor: ProviderID?
    public var nombreOrigen: String?

    public init(
        id: String = UUID().uuidString,
        casaID: String,
        nombre: String,
        origenProveedor: ProviderID? = nil,
        nombreOrigen: String? = nil
    ) {
        self.id = id
        self.casaID = casaID
        self.nombre = nombre
        self.origenProveedor = origenProveedor
        self.nombreOrigen = nombreOrigen
    }
}

/// Clave estable de un dispositivo entre marcas: proveedor + id del proveedor.
/// Para Xiaomi el id ya lleva la región («de|did»), así que el mismo did en
/// dos regiones se asigna por separado.
public struct ClaveDispositivo: Codable, Equatable, Hashable, Sendable {
    public var proveedor: ProviderID
    public var dispositivoID: String

    public init(proveedor: ProviderID, dispositivoID: String) {
        self.proveedor = proveedor
        self.dispositivoID = dispositivoID
    }

    public init(_ dispositivo: ProviderDevice) {
        self.init(proveedor: dispositivo.provider, dispositivoID: dispositivo.id)
    }

    /// Forma de texto para diccionarios persistidos: «proveedor|id».
    public var texto: String { "\(proveedor.rawValue)|\(dispositivoID)" }

    public init?(texto: String) {
        guard let separator = texto.firstIndex(of: "|"),
              let proveedor = ProviderID(
                  rawValue: String(texto[..<separator])
              ) else {
            return nil
        }
        self.proveedor = proveedor
        self.dispositivoID = String(texto[texto.index(after: separator)...])
    }
}

/// Asignación de un dispositivo a casa y, opcionalmente, habitación.
public struct AsignacionDispositivo: Codable, Equatable, Sendable {
    public var casaID: String
    public var habitacionID: String?

    public init(casaID: String, habitacionID: String? = nil) {
        self.casaID = casaID
        self.habitacionID = habitacionID
    }
}

/// Organización completa del usuario: casas, habitaciones y asignaciones.
/// Codable para persistirla en la app; identificadores estables entre
/// arranques y sin ningún secreto.
public struct OrganizacionCasas: Codable, Equatable, Sendable {
    public var casas: [Casa]
    public var habitaciones: [Habitacion]
    /// Asignaciones por clave de dispositivo en texto.
    public var asignaciones: [String: AsignacionDispositivo]

    public init(
        casas: [Casa] = [],
        habitaciones: [Habitacion] = [],
        asignaciones: [String: AsignacionDispositivo] = [:]
    ) {
        self.casas = casas
        self.habitaciones = habitaciones
        self.asignaciones = asignaciones
    }

    /// Nombre visible de lo no asignado.
    public static let sinAsignar = "Sin asignar"

    // MARK: - Consulta

    public func casa(id: String) -> Casa? {
        casas.first { $0.id == id }
    }

    public func habitacion(id: String) -> Habitacion? {
        habitaciones.first { $0.id == id }
    }

    public func habitaciones(de casaID: String) -> [Habitacion] {
        habitaciones.filter { $0.casaID == casaID }
    }

    public func asignacion(
        de clave: ClaveDispositivo
    ) -> AsignacionDispositivo? {
        asignaciones[clave.texto]
    }

    public func asignacion(
        de dispositivo: ProviderDevice
    ) -> AsignacionDispositivo? {
        asignacion(de: ClaveDispositivo(dispositivo))
    }

    /// Dispositivos de una casa, de cualquier marca, en el orden dado.
    public func dispositivos(
        enCasa casaID: String,
        de dispositivos: [ProviderDevice]
    ) -> [ProviderDevice] {
        dispositivos.filter { asignacion(de: $0)?.casaID == casaID }
    }

    public func dispositivos(
        enHabitacion habitacionID: String,
        de dispositivos: [ProviderDevice]
    ) -> [ProviderDevice] {
        dispositivos.filter { asignacion(de: $0)?.habitacionID == habitacionID }
    }

    /// Dispositivos sin casa asignada: quedan en «Sin asignar». También
    /// los asignados a una casa que ya no existe (organización restaurada
    /// de una copia antigua): sin esto quedarían invisibles en todas partes.
    public func sinAsignar(
        de dispositivos: [ProviderDevice]
    ) -> [ProviderDevice] {
        dispositivos.filter { dispositivo in
            guard let asignacion = asignacion(de: dispositivo) else { return true }
            return casa(id: asignacion.casaID) == nil
        }
    }

    // MARK: - Edición

    @discardableResult
    public mutating func crearCasa(nombre: String) -> Casa {
        let casa = Casa(nombre: nombre)
        casas.append(casa)
        return casa
    }

    @discardableResult
    public mutating func crearHabitacion(
        casaID: String,
        nombre: String
    ) -> Habitacion? {
        guard casa(id: casaID) != nil else { return nil }
        let habitacion = Habitacion(casaID: casaID, nombre: nombre)
        habitaciones.append(habitacion)
        return habitacion
    }

    /// Enlaza (o desenlaza, con `nil`) una casa a un plano de House
    /// Control. Varias casas de marcas distintas pueden apuntar al
    /// mismo plano; el enlace es solo de la persona.
    public mutating func enlazarCasa(id: String, planoID: String?) {
        guard let index = casas.firstIndex(where: { $0.id == id }) else { return }
        casas[index].planoID = planoID
    }

    public mutating func renombrarCasa(id: String, nombre: String) {
        guard let index = casas.firstIndex(where: { $0.id == id }) else { return }
        casas[index].nombre = nombre
    }

    public mutating func renombrarHabitacion(id: String, nombre: String) {
        guard let index = habitaciones.firstIndex(where: { $0.id == id })
        else { return }
        habitaciones[index].nombre = nombre
    }

    /// Asigna o mueve un dispositivo a una casa y habitación. Mover entre
    /// casas no toca la cuenta del proveedor: solo cambia esta organización.
    @discardableResult
    public mutating func asignar(
        _ clave: ClaveDispositivo,
        aCasa casaID: String,
        habitacionID: String? = nil
    ) -> Bool {
        guard casa(id: casaID) != nil else { return false }
        if let habitacionID {
            guard let habitacion = habitacion(id: habitacionID),
                  habitacion.casaID == casaID else { return false }
        }
        asignaciones[clave.texto] = AsignacionDispositivo(
            casaID: casaID, habitacionID: habitacionID
        )
        return true
    }

    @discardableResult
    public mutating func asignar(
        _ dispositivo: ProviderDevice,
        aCasa casaID: String,
        habitacionID: String? = nil
    ) -> Bool {
        asignar(
            ClaveDispositivo(dispositivo),
            aCasa: casaID, habitacionID: habitacionID
        )
    }

    /// Quita la asignación: el dispositivo vuelve a «Sin asignar».
    public mutating func desasignar(_ clave: ClaveDispositivo) {
        asignaciones[clave.texto] = nil
    }

    /// Une dos casas en una: habitaciones y dispositivos de la absorbida
    /// pasan a la destino y la absorbida desaparece.
    @discardableResult
    public mutating func unirCasas(destinoID: String, absorbidaID: String) -> Bool {
        guard destinoID != absorbidaID,
              casa(id: destinoID) != nil,
              casa(id: absorbidaID) != nil else { return false }
        for index in habitaciones.indices
        where habitaciones[index].casaID == absorbidaID {
            habitaciones[index].casaID = destinoID
        }
        for (clave, asignacion) in asignaciones
        where asignacion.casaID == absorbidaID {
            asignaciones[clave] = AsignacionDispositivo(
                casaID: destinoID, habitacionID: asignacion.habitacionID
            )
        }
        casas.removeAll { $0.id == absorbidaID }
        return true
    }

    /// Borra una casa y sus habitaciones; sus dispositivos quedan sin asignar.
    public mutating func borrarCasa(id: String) {
        let habitacionIDs = Set(habitaciones(de: id).map(\.id))
        habitaciones.removeAll { $0.casaID == id }
        asignaciones = asignaciones.filter { _, asignacion in
            asignacion.casaID != id
                && !(asignacion.habitacionID.map(habitacionIDs.contains) ?? false)
        }
        casas.removeAll { $0.id == id }
    }

    public mutating func borrarHabitacion(id: String) {
        habitaciones.removeAll { $0.id == id }
        for (clave, asignacion) in asignaciones
        where asignacion.habitacionID == id {
            asignaciones[clave] = AsignacionDispositivo(
                casaID: asignacion.casaID, habitacionID: nil
            )
        }
    }

    // MARK: - Importación como propuesta

    /// Importa casas y habitaciones de un proveedor como propuesta inicial
    /// editable, asignando solo dispositivos aún sin asignar. Lo ya
    /// organizado por el usuario no se pisa, y repetir la importación no
    /// duplica casas ni habitaciones con el mismo origen y nombre.
    public mutating func importarPropuesta(
        de dispositivos: [ProviderDevice]
    ) {
        for dispositivo in dispositivos {
            guard asignacion(de: dispositivo) == nil,
                  let homeName = dispositivo.homeName,
                  !homeName.isEmpty else {
                continue
            }
            let casa = casaImportada(
                proveedor: dispositivo.provider, nombreOrigen: homeName
            )
            var habitacionID: String?
            if let roomName = dispositivo.roomName, !roomName.isEmpty {
                habitacionID = habitacionImportada(
                    casaID: casa.id,
                    proveedor: dispositivo.provider,
                    nombreOrigen: roomName
                ).id
            }
            asignar(
                ClaveDispositivo(dispositivo),
                aCasa: casa.id, habitacionID: habitacionID
            )
        }
    }

    private mutating func casaImportada(
        proveedor: ProviderID,
        nombreOrigen: String
    ) -> Casa {
        if let existing = casas.first(where: {
            $0.origenProveedor == proveedor && $0.nombreOrigen == nombreOrigen
        }) {
            return existing
        }
        let casa = Casa(
            nombre: nombreOrigen,
            origenProveedor: proveedor,
            nombreOrigen: nombreOrigen
        )
        casas.append(casa)
        return casa
    }

    private mutating func habitacionImportada(
        casaID: String,
        proveedor: ProviderID,
        nombreOrigen: String
    ) -> Habitacion {
        if let existing = habitaciones.first(where: {
            $0.casaID == casaID
                && $0.origenProveedor == proveedor
                && $0.nombreOrigen == nombreOrigen
        }) {
            return existing
        }
        let habitacion = Habitacion(
            casaID: casaID,
            nombre: nombreOrigen,
            origenProveedor: proveedor,
            nombreOrigen: nombreOrigen
        )
        habitaciones.append(habitacion)
        return habitacion
    }
}

/// Cantidad de dispositivos en español, con el singular correcto:
/// «1 dispositivo», «2 dispositivos»; con `asignados`, «1 dispositivo
/// asignado» / «2 dispositivos asignados». Vive una sola vez en el
/// núcleo para que iPhone, Mac y el puente digan lo mismo (antes cada
/// vista escribía «\(n) dispositivos» y salía «1 dispositivos»).
public func textoCantidadDispositivos(
    _ cantidad: Int, asignados: Bool = false
) -> String {
    if cantidad == 1 {
        return asignados ? "1 dispositivo asignado" : "1 dispositivo"
    }
    return asignados
        ? "\(cantidad) dispositivos asignados"
        : "\(cantidad) dispositivos"
}

/// Espera en segundos en español, con el singular correcto:
/// «1 segundo», «2 segundos». La usan los mensajes de bloqueo y de
/// reenvío de las marcas (Aqara, Ariston NET, 4HEAT, Ring, Tapo y
/// Xiaomi), donde la cuenta atrás puede llegar a 1 y antes salía
/// «1 segundos».
public func textoCantidadSegundos(_ segundos: Int) -> String {
    segundos == 1 ? "1 segundo" : "\(segundos) segundos"
}

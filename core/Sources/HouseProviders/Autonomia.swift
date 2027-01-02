import Foundation
#if canImport(Security)
import Security
#endif

// Persistencia segura y autoconexión: al abrir la app, todo lo guardado se
// restaura y cada marca conecta sola, en paralelo y sin que una tumbe a
// otra. Los secretos —credenciales, sesiones, tokens, hardwareID,
// terminalUUID, claves, IDs y regiones— viven solo en el llavero, nunca en
// claro fuera de él, y se borran al desconectar la marca.

// MARK: - Almacén seguro

/// Almacén seguro abstracto: llavero en macOS/iOS, falso en pruebas.
public protocol AlmacenSeguro: Sendable {
    func guardar(clave: String, datos: Data) throws
    func leer(clave: String) throws -> Data?
    func borrar(clave: String) throws
    /// Borra todo lo guardado bajo un prefijo (p. ej. una marca entera).
    func borrarTodo(prefijo: String) throws
}

public extension AlmacenSeguro {
    /// Clave por marca: «marca|nombre». Todo lo de una marca comparte prefijo.
    static func clave(marca: ProviderID, nombre: String) -> String {
        "\(marca.rawValue)|\(nombre)"
    }

    /// La misma clave desde una instancia: el estático no se puede llamar
    /// sobre el metatipo del protocolo (`any AlmacenSeguro`), y con el mismo
    /// nombre Swift lo resuelve como el estático también en la instancia.
    func claveDe(marca: ProviderID, nombre: String) -> String {
        Self.clave(marca: marca, nombre: nombre)
    }

    func guardarCodable<T: Codable>(
        _ valor: T, marca: ProviderID, nombre: String
    ) throws {
        try guardar(
            clave: Self.clave(marca: marca, nombre: nombre),
            datos: JSONEncoder().encode(valor)
        )
    }

    func leerCodable<T: Codable>(
        _ tipo: T.Type, marca: ProviderID, nombre: String
    ) throws -> T? {
        guard let datos = try leer(
            clave: Self.clave(marca: marca, nombre: nombre)
        ) else { return nil }
        return try JSONDecoder().decode(tipo, from: datos)
    }

    func guardarTexto(_ texto: String, marca: ProviderID, nombre: String) throws {
        try guardar(
            clave: Self.clave(marca: marca, nombre: nombre),
            datos: Data(texto.utf8)
        )
    }

    func leerTexto(marca: ProviderID, nombre: String) throws -> String? {
        guard let datos = try leer(
            clave: Self.clave(marca: marca, nombre: nombre)
        ) else { return nil }
        return String(data: datos, encoding: .utf8)
    }

    /// Desconectar una marca borra todos sus secretos guardados.
    func borrarMarca(_ marca: ProviderID) throws {
        try borrarTodo(prefijo: "\(marca.rawValue)|")
    }
}

public enum AlmacenSeguroError: Error, Equatable, Sendable {
    case llavero(codigo: Int)
    case noDisponible
}

#if canImport(Security)
/// Llavero del sistema, compartido entre app y extensiones si se pasa el
/// grupo de acceso (App Group / keychain-access-groups).
public struct AlmacenLlavero: AlmacenSeguro {
    public var servicio: String
    public var grupoAcceso: String?

    public init(
        servicio: String = "com.tierra0.housecontrol",
        grupoAcceso: String? = nil
    ) {
        self.servicio = servicio
        self.grupoAcceso = grupoAcceso
    }

    private func consulta(clave: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servicio,
            kSecAttrAccount as String: clave,
        ]
        if let grupoAcceso {
            query[kSecAttrAccessGroup as String] = grupoAcceso
        }
        return query
    }

    public func guardar(clave: String, datos: Data) throws {
        var query = consulta(clave: clave)
        query[kSecValueData as String] = datos
        query[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlock
        var status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(
                consulta(clave: clave) as CFDictionary,
                [kSecValueData as String: datos] as CFDictionary
            )
        }
        guard status == errSecSuccess else {
            throw AlmacenSeguroError.llavero(codigo: Int(status))
        }
    }

    public func leer(clave: String) throws -> Data? {
        var query = consulta(clave: clave)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw AlmacenSeguroError.llavero(codigo: Int(status))
        }
        return item as? Data
    }

    public func borrar(clave: String) throws {
        let status = SecItemDelete(consulta(clave: clave) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AlmacenSeguroError.llavero(codigo: Int(status))
        }
    }

    public func borrarTodo(prefijo: String) throws {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servicio,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        if let grupoAcceso {
            query[kSecAttrAccessGroup as String] = grupoAcceso
        }
        var items: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &items)
        if status == errSecItemNotFound { return }
        guard status == errSecSuccess else {
            throw AlmacenSeguroError.llavero(codigo: Int(status))
        }
        for item in (items as? [[String: Any]]) ?? [] {
            guard let cuenta = item[kSecAttrAccount as String] as? String,
                  cuenta.hasPrefix(prefijo) else { continue }
            try borrar(clave: cuenta)
        }
    }
}
#endif

/// Almacén en memoria para pruebas. Nunca para secretos reales.
public final class AlmacenSeguroEnMemoria: AlmacenSeguro, @unchecked Sendable {
    private var valores: [String: Data] = [:]
    private let lock = NSLock()

    public init() {}

    public func guardar(clave: String, datos: Data) throws {
        lock.lock(); defer { lock.unlock() }
        valores[clave] = datos
    }

    public func leer(clave: String) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return valores[clave]
    }

    public func borrar(clave: String) throws {
        lock.lock(); defer { lock.unlock() }
        valores[clave] = nil
    }

    public func borrarTodo(prefijo: String) throws {
        lock.lock(); defer { lock.unlock() }
        valores = valores.filter { !$0.key.hasPrefix(prefijo) }
    }

    /// Claves presentes, para comprobar borrados en pruebas.
    public var claves: [String] {
        lock.lock(); defer { lock.unlock() }
        return valores.keys.sorted()
    }
}

// MARK: - Estado por marca

/// Estado de una marca para la interfaz tras la autoconexión.
public enum EstadoMarca: Equatable, Sendable {
    case conectado
    case necesitaCodigo
    case necesitaQR
    case necesitaClaves
    case bloqueadoHasta(Date)
    case error(String)
    case desconectado
    /// La conexión se cortó o se canceló sin que nadie la cerrara:
    /// no es un error, se reintenta sola con espera.
    case reconectando
}

/// Fuente de una marca: cómo construir su proveedor restaurando lo guardado
/// en el almacén seguro. Si no hay nada guardado, la fábrica puede lanzar o
/// devolver un proveedor que pedirá código/QR/claves al conectar.
public struct FuenteMarca: Sendable {
    public var marca: ProviderID
    /// Intervalo de sondeo adaptativo base, en segundos.
    public var intervaloSondeo: TimeInterval
    public var crear: @Sendable (any AlmacenSeguro) async throws -> any DeviceProvider

    public init(
        marca: ProviderID,
        intervaloSondeo: TimeInterval = 60,
        crear: @escaping @Sendable (any AlmacenSeguro) async throws -> any DeviceProvider
    ) {
        self.marca = marca
        self.intervaloSondeo = intervaloSondeo
        self.crear = crear
    }
}

/// Reintento acotado solo para lecturas: tras bloqueo o error de red se
/// espera lo indicado y se reintenta; las escrituras nunca pasan por aquí.
public func conReintentoLectura<T: Sendable>(
    intentos: Int = 3,
    esperaBase: TimeInterval = 1,
    sleep: @escaping @Sendable (TimeInterval) async -> Void = { segundos in
        try? await Task.sleep(nanoseconds: UInt64(segundos * 1_000_000_000))
    },
    operacion: @escaping @Sendable () async throws -> T
) async throws -> T {
    var ultimoError: Error?
    for intento in 0..<max(1, intentos) {
        do {
            return try await operacion()
        } catch {
            // Una cancelación no se reintenta en caliente: la recoge
            // la autoconexión con su espera.
            if error is CancellationError
                || (error as? URLError)?.code == .cancelled {
                throw error
            }
            ultimoError = error
            if intento + 1 < intentos {
                await sleep(esperaBase * pow(2, Double(intento)))
            }
        }
    }
    throw ultimoError ?? AlmacenSeguroError.noDisponible
}

/// Coordinador de autoconexión: restaura, conecta en paralelo, redescubre,
/// sondea con ritmo adaptativo y deja estado por marca.
public actor CoordinadorAutoconexion {
    private var fuentes: [FuenteMarca]
    private let almacen: any AlmacenSeguro
    private let sleep: @Sendable (TimeInterval) async -> Void
    private let now: @Sendable () -> Date

    public private(set) var estados: [ProviderID: EstadoMarca] = [:]
    public private(set) var dispositivos: [ProviderID: [ProviderDevice]] = [:]
    private var proveedores: [ProviderID: any DeviceProvider] = [:]
    private var ultimoSondeo: [ProviderID: Date] = [:]
    /// Último éxito por marca, para el panel de salud: `ultimoSondeo`
    /// marca el intento, esto marca cuándo respondió bien por última vez.
    private var ultimoExito: [ProviderID: Date] = [:]
    private var fallosSeguidos: [ProviderID: Int] = [:]

    public init(
        fuentes: [FuenteMarca],
        almacen: any AlmacenSeguro,
        sleep: @escaping @Sendable (TimeInterval) async -> Void = { segundos in
            try? await Task.sleep(nanoseconds: UInt64(segundos * 1_000_000_000))
        },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.fuentes = fuentes
        self.almacen = almacen
        self.sleep = sleep
        self.now = now
    }

    /// Arranque: restaura lo guardado y conecta todas las marcas en
    /// paralelo; una que falle deja su estado y no tumba a las demás.
    @discardableResult
    public func arrancar() async -> [ProviderID: EstadoMarca] {
        await withTaskGroup(
            of: (ProviderID, EstadoMarca, [ProviderDevice], (any DeviceProvider)?).self
        ) { grupo in
            for fuente in fuentes {
                grupo.addTask { [almacen, sleep, now] in
                    await Self.conectar(
                        fuente: fuente, almacen: almacen, sleep: sleep, now: now
                    )
                }
            }
            for await (marca, estado, dispositivos, proveedor) in grupo {
                estados[marca] = estado
                if let proveedor {
                    proveedores[marca] = proveedor
                }
                // El intento cuenta aunque falle: el reintento de las
                // marcas en error se espacia desde aquí, con backoff.
                ultimoSondeo[marca] = now()
                if estado == .conectado {
                    self.dispositivos[marca] = dispositivos
                    ultimoExito[marca] = now()
                    fallosSeguidos[marca] = 0
                } else if Self.esReintentable(estado) {
                    fallosSeguidos[marca] = (fallosSeguidos[marca] ?? 0) + 1
                }
            }
        }
        return estados
    }

    private static func conectar(
        fuente: FuenteMarca,
        almacen: any AlmacenSeguro,
        sleep: @escaping @Sendable (TimeInterval) async -> Void,
        now: @escaping @Sendable () -> Date
    ) async -> (ProviderID, EstadoMarca, [ProviderDevice], (any DeviceProvider)?) {
        do {
            let proveedor = try await fuente.crear(almacen)
            // Conectar renueva antes de caducar en cada proveedor; descubrir
            // y refrescar son lecturas con reintento acotado.
            try await proveedor.connect()
            var dispositivos = try await conReintentoLectura(sleep: sleep) {
                try await proveedor.discoverDevices()
            }
            let refrescados = try? await conReintentoLectura(sleep: sleep) {
                try await proveedor.refresh(deviceIDs: [])
            }
            // Hay cuentas cuyo descubrimiento inicial viene vacío y
            // el listado de verdad llega al refrescar: descartarlo
            // dejaba la marca «conectada» sin dispositivos ni casas
            // que enseñar tras conectar.
            if dispositivos.isEmpty, let refrescados,
               !refrescados.isEmpty {
                dispositivos = refrescados
            }
            return (fuente.marca, .conectado, dispositivos, proveedor)
        } catch {
            return (fuente.marca, clasificar(error, now: now), [], nil)
        }
    }

    /// Guarda el proveedor construido para sondeos y acciones posteriores.
    /// La fábrica de arranque lo registra a través de `registrar`.
    public func registrar(_ proveedor: any DeviceProvider, marca: ProviderID) {
        proveedores[marca] = proveedor
    }

    /// Estados que se reintentan solos: error de red/servidor o bloqueo
    /// ya vencido. Lo que pide código, QR o claves espera a la persona;
    /// reintentarlo solo gastaría cuota y podría bloquear la cuenta.
    private static func esReintentable(_ estado: EstadoMarca) -> Bool {
        switch estado {
        case .error, .bloqueadoHasta, .reconectando:
            return true
        case .conectado, .necesitaCodigo, .necesitaQR, .necesitaClaves,
             .desconectado:
            return false
        }
    }

    /// Sondeo adaptativo: refresca las marcas conectadas a las que les
    /// toca según su intervalo y sus fallos seguidos (backoff), en
    /// paralelo. Las que quedaron en error o bloqueadas se reconectan
    /// solas cuando toca (bloqueo vencido y backoff cumplido): sin esto
    /// un corte de red al arrancar dejaba la marca muerta hasta reiniciar.
    public func sondearSiToca() async {
        let ahora = now()
        var debidas: [(FuenteMarca, any DeviceProvider)] = []
        var reconectar: [FuenteMarca] = []
        for fuente in fuentes {
            let fallos = fallosSeguidos[fuente.marca] ?? 0
            let intervalo = fuente.intervaloSondeo * pow(2, Double(min(fallos, 4)))
            let toca = ultimoSondeo[fuente.marca].map {
                ahora.timeIntervalSince($0) >= intervalo
            } ?? true
            guard toca else { continue }
            switch estados[fuente.marca] {
            case .conectado:
                if let proveedor = proveedores[fuente.marca] {
                    debidas.append((fuente, proveedor))
                }
            case .error, .reconectando:
                reconectar.append(fuente)
            case .bloqueadoHasta(let hasta) where hasta <= ahora:
                reconectar.append(fuente)
            default:
                continue
            }
        }
        if !reconectar.isEmpty {
            await withTaskGroup(
                of: (ProviderID, EstadoMarca, [ProviderDevice], (any DeviceProvider)?).self
            ) { grupo in
                for fuente in reconectar {
                    grupo.addTask { [almacen, sleep, now] in
                        await Self.conectar(
                            fuente: fuente, almacen: almacen,
                            sleep: sleep, now: now)
                    }
                }
                for await (marca, estado, dispositivos, proveedor) in grupo {
                    estados[marca] = estado
                    ultimoSondeo[marca] = now()
                    if let proveedor {
                        proveedores[marca] = proveedor
                    }
                    if estado == .conectado {
                        self.dispositivos[marca] = dispositivos
                        ultimoExito[marca] = now()
                        fallosSeguidos[marca] = 0
                    } else if Self.esReintentable(estado) {
                        fallosSeguidos[marca] = (fallosSeguidos[marca] ?? 0) + 1
                    }
                }
            }
        }
        await withTaskGroup(
            of: (ProviderID, EstadoMarca, [ProviderDevice]?).self
        ) { grupo in
            for (fuente, proveedor) in debidas {
                grupo.addTask { [sleep, now] in
                    do {
                        let dispositivos = try await conReintentoLectura(
                            sleep: sleep
                        ) {
                            try await proveedor.refresh(deviceIDs: [])
                        }
                        return (fuente.marca, .conectado, dispositivos)
                    } catch {
                        return (fuente.marca, Self.clasificar(error, now: now), nil)
                    }
                }
            }
            for await (marca, estado, dispositivos) in grupo {
                estados[marca] = estado
                ultimoSondeo[marca] = now()
                if let dispositivos {
                    self.dispositivos[marca] = dispositivos
                    ultimoExito[marca] = now()
                    fallosSeguidos[marca] = 0
                } else {
                    fallosSeguidos[marca] = (fallosSeguidos[marca] ?? 0) + 1
                }
            }
        }
    }

    /// Proveedor vivo de una marca, si ya conectó o se adoptó uno guiado.
    public func proveedor(marca: ProviderID) -> (any DeviceProvider)? {
        proveedores[marca]
    }

    /// Adopta un proveedor que completó su paso guiado en la interfaz
    /// (código, QR, OAuth): queda registrado para sondeos y acciones, con
    /// su listado ya descubierto.
    public func adoptar(
        marca: ProviderID,
        proveedor: any DeviceProvider,
        dispositivos nuevos: [ProviderDevice]
    ) {
        proveedores[marca] = proveedor
        dispositivos[marca] = nuevos
        estados[marca] = .conectado
        ultimoSondeo[marca] = now()
        ultimoExito[marca] = now()
        fallosSeguidos[marca] = 0
    }

    /// Deja el estado de un paso guiado en curso, para que las filas de
    /// ajustes digan qué falta sin esperar al siguiente arranque.
    public func marcarEstado(_ estado: EstadoMarca, marca: ProviderID) {
        estados[marca] = estado
    }

    /// Refresca una marca ahora; si el refresco falla o no trae nada,
    /// redescubre el listado completo una vez. Devuelve lo descubierto.
    @discardableResult
    public func refrescar(marca: ProviderID) async throws -> [ProviderDevice] {
        guard let proveedor = proveedores[marca] else {
            throw AlmacenSeguroError.noDisponible
        }
        do {
            var nuevos = try await proveedor.refresh(deviceIDs: [])
            if nuevos.isEmpty {
                nuevos = try await proveedor.discoverDevices()
            }
            dispositivos[marca] = nuevos
            estados[marca] = .conectado
            ultimoSondeo[marca] = now()
            ultimoExito[marca] = now()
            fallosSeguidos[marca] = 0
            return nuevos
        } catch {
            estados[marca] = Self.clasificar(error, now: now)
            ultimoSondeo[marca] = now()
            fallosSeguidos[marca] = (fallosSeguidos[marca] ?? 0) + 1
            throw error
        }
    }

    /// Acción del usuario: sin reintentos, una escritura no se repite sola.
    public func perform(
        _ action: DeviceAction,
        marca: ProviderID,
        deviceID: String
    ) async throws {
        guard let proveedor = proveedores[marca] else {
            throw AlmacenSeguroError.noDisponible
        }
        try await proveedor.perform(action, on: deviceID)
    }

    /// Retira el proveedor vivo sin borrar el almacén: al cambiar la
    /// identidad de aplicación de una marca, su sesión anterior deja
    /// de valer y toca reconectar, pero las demás credenciales de la
    /// marca (p. ej. la otra vía de Aqara) se conservan. Con
    /// `soloSiEsCuentaAqara`, un proveedor de la Open API adoptado no
    /// se toca: cambiar la identidad privada no lo desconecta.
    public func retirar(marca: ProviderID, soloSiEsCuentaAqara: Bool = false) async {
        if soloSiEsCuentaAqara, !(proveedores[marca] is AqaraCuentaProvider) {
            return
        }
        await proveedores[marca]?.disconnect()
        proveedores[marca] = nil
        dispositivos[marca] = nil
        ultimoExito[marca] = nil
        fallosSeguidos[marca] = 0
        estados[marca] = .desconectado
    }

    /// Desconectar borra los secretos de la marca del almacén seguro.
    public func desconectar(marca: ProviderID) async {
        await proveedores[marca]?.disconnect()
        proveedores[marca] = nil
        dispositivos[marca] = nil
        ultimoExito[marca] = nil
        fallosSeguidos[marca] = 0
        estados[marca] = .desconectado
        try? almacen.borrarMarca(marca)
    }

    /// Foto de salud por marca para el panel y el diagnóstico exportable:
    /// última sincronización con éxito y fallos seguidos, sin secretos.
    public func fotoSalud() -> [ProviderID: FotoSaludMarca] {
        var foto: [ProviderID: FotoSaludMarca] = [:]
        for fuente in fuentes {
            foto[fuente.marca] = FotoSaludMarca(
                ultimaSincronizacion: ultimoExito[fuente.marca],
                fallosSeguidos: fallosSeguidos[fuente.marca] ?? 0)
        }
        return foto
    }

    /// Fuente que llega tarde (Tuya inyectado tras arrancar): se añade
    /// o sustituye y conecta ahora, sin esperar a reiniciar la app.
    public func anadirFuenteYConectar(_ fuente: FuenteMarca) async {
        fuentes.removeAll { $0.marca == fuente.marca }
        fuentes.append(fuente)
        estados[fuente.marca] = .reconectando
        let (marca, estado, dispositivos, proveedor) = await Self.conectar(
            fuente: fuente, almacen: almacen, sleep: sleep, now: now)
        estados[marca] = estado
        ultimoSondeo[marca] = now()
        if let proveedor { proveedores[marca] = proveedor }
        if estado == .conectado {
            self.dispositivos[marca] = dispositivos
            ultimoExito[marca] = now()
            fallosSeguidos[marca] = 0
        } else if Self.esReintentable(estado) {
            fallosSeguidos[marca] = (fallosSeguidos[marca] ?? 0) + 1
        }
    }

    /// Mensaje humano de un error: nunca el volcado técnico
    /// («Error Domain=NSURLErrorDomain Code=-999…») en pantalla.
    public static func mensajeHumano(_ error: Error) -> String {
        if let url = error as? URLError {
            switch url.code {
            case .cancelled:
                return "Conexión interrumpida. Se reintentará sola."
            case .notConnectedToInternet, .dataNotAllowed:
                return "Sin conexión a internet. Se reintentará sola."
            case .timedOut:
                return "El servidor tardó demasiado. Se reintentará sola."
            case .networkConnectionLost:
                return "Se cortó la conexión. Se reintentará sola."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "No se pudo llegar al servidor. Se reintentará sola."
            case .secureConnectionFailed, .serverCertificateUntrusted,
                 .serverCertificateHasBadDate, .serverCertificateNotYetValid:
                return "No se pudo verificar el servidor de forma segura."
            default:
                return "No se pudo conectar. Se reintentará sola."
            }
        }
        let texto = (error as? LocalizedError)?.errorDescription ?? ""
        if texto.isEmpty || texto.contains("Error Domain=")
            || texto.contains("NSURLError") || texto.contains("UserInfo=") {
            return "No se pudo conectar. Se reintentará sola."
        }
        return texto
    }

    /// Traduce el error de cada marca a un estado que la interfaz entiende.
    static func clasificar(
        _ error: Error,
        now: @escaping @Sendable () -> Date
    ) -> EstadoMarca {
        switch error {
        case AqaraError.necesitaCodigo, RingError.necesitaCodigoVerificacion,
             TapoError.necesitaCodigoMFA(_), XiaomiError.necesitaCodigo,
             XiaomiError.necesitaCaptcha,
             SmartThingsError.necesitaAutorizacion:
            return .necesitaCodigo
        case XiaomiError.necesitaLogin, XiaomiError.sesionCaducada:
            // En el móvil la vía es usuario y contraseña, nunca QR.
            return .necesitaClaves
        case AqaraError.sinSesion, SmartThingsError.sinSesion,
             RingError.faltaConexion, TapoError.faltaConexion,
             FourHeatError.sinSesion:
            return .necesitaClaves
        case AristonNetError.bloqueado(let segundos),
             RingError.bloqueado(let segundos),
             TapoError.bloqueado(let segundos),
             FourHeatError.bloqueado(let segundos):
            return .bloqueadoHasta(now().addingTimeInterval(TimeInterval(segundos)))
        case XiaomiError.regionEnEspera(_, let segundos):
            return .bloqueadoHasta(now().addingTimeInterval(TimeInterval(segundos)))
        case is CancellationError:
            // Cancelar una tarea no es un fallo de la marca.
            return .reconectando
        case let url as URLError where url.code == .cancelled:
            // -999 «Operación cancelada»: la petición se cortó (app a
            // segundo plano, vista cerrada…), no que la cuenta falle.
            return .reconectando
        default:
            return .error(mensajeHumano(error))
        }
    }
}

import Foundation
import Combine
import HouseCore
import HouseProviders

/// Paso siguiente de una conexión guiada: lo que la pantalla debe pedir
/// ahora. Conectado no pide nada; el resto son estados, no errores.
public enum PasoConexion: Equatable, Sendable {
    case conectado
    /// Código de verificación (Aqara, MFA de Tapo, Ring).
    case necesitaCodigo(detalle: String)
    /// Contenido a mostrar como código QR (Xiaomi en Mac; Tuya entra con
    /// usuario y contraseña y su QR solo es secundario en Mac).
    case necesitaQR(contenido: String)
    /// Autorización en el navegador (SmartThings OAuth).
    case necesitaAutorizacion(url: URL)
    /// Falta identidad o claves que solo la persona puede aportar.
    case necesitaClaves(detalle: String)
}

/// Gestor de los proveedores directos para las aplicaciones de Mac e iPhone.
///
/// Al arrancar restaura lo guardado y cada marca conecta sola en paralelo
/// (coordinador de autoconexión); una que falle deja su estado y no tumba a
/// las demás. El listado unificado junta los dispositivos de todas las
/// marcas conectadas y la organización de casas/habitaciones es propia de
/// House Control, multifabricante: se persiste aparte, sin secretos, y
/// mover un dispositivo entre casas no toca la cuenta del proveedor.
///
/// Tuya entra inyectado desde HouseSmartLife (`anadirProveedorTuya`), porque
/// su sesión ya vive allí; el resto de marcas se construyen con la fábrica.
/// El puente no conoce HouseSmartLife: el login de Tuya llega como cierre
/// inyectado que devuelve el paso guiado (conectado, código MFA o falta
/// identidad), igual que el cierre de desconexión.
/// Login de Tuya inyectado desde la aplicación (HouseSmartLife):
/// usuario, contraseña, prefijo de país, aplicación elegida
/// («smartLife»/«tuyaSmart») y código MFA si Tuya lo pidió.
public typealias ConectarTuya = @MainActor (
    _ usuario: String, _ contrasena: String, _ pais: String,
    _ app: String, _ codigo: String?
) async throws -> PasoConexion

@MainActor
public final class GestorProveedoresDirectos: ObservableObject {
    @Published public private(set) var estados: [ProviderID: EstadoMarca] = [:]
    @Published public private(set) var dispositivosPorMarca: [ProviderID: [ProviderDevice]] = [:]
    @Published public private(set) var organizacion = OrganizacionCasas()
    @Published public private(set) var arrancado = false
    /// Salud por marca para el panel y el diagnóstico saneado.
    @Published public private(set) var saludPorMarca: [ProviderID: SaludMarca] = [:]

    private let almacen: any AlmacenSeguro
    private let organizacionURL: URL
    private var coordinador: CoordinadorAutoconexion
    private var fuentes: [FuenteMarca]
    /// Proveedor a mitad de un paso guiado (código, QR, OAuth): el mismo
    /// objeto debe completar el paso que empezó.
    private var proveedoresEnCurso: [ProviderID: any DeviceProvider] = [:]
    private var nubeMFAEnCurso: TapoCloud?
    /// Si Xiaomi pidió captcha (true) o código (false) en el último intento
    /// con contraseña, para reenviar la verificación en su campo.
    private var xiaomiPideCaptcha = false
    private var estadoOAuthEnCurso: String?
    /// Autorización de cuenta Aqara en curso: estado y URI de redirección
    /// registrados para esa identidad, para validar la vuelta.
    private var aqaraOAuthEnCurso: (estado: String, urlRedireccion: String)?
    private var desconectarTuya: (@MainActor () -> Void)?
    private var conectarTuyaInyectado: ConectarTuya?
    /// El proveedor Tuya inyectado, para adoptarlo tras el login sin
    /// esperar al siguiente arranque (antes quedaba sin adoptar).
    private var proveedorTuyaInyectado: (any DeviceProvider)?
    private var servicios: [ServicioProveedorDirecto] = []
    /// Aviso a la app cuando cambian las casas de las cuentas
    /// conectadas (conectar, desconectar, otro listado): el panel
    /// web lee su desplegable de casas al cargar, así que sin este
    /// aviso las casas recién conectadas no aparecían hasta
    /// reiniciar la app. Enlazar sigue siendo opcional y manual.
    public var alCambiarCasas: (@MainActor () -> Void)?
    private var firmaCasasPublicada = ""

    public init(
        almacen: any AlmacenSeguro,
        organizacionURL: URL,
        fuentes: [FuenteMarca]? = nil
    ) {
        self.almacen = almacen
        self.organizacionURL = organizacionURL
        self.fuentes = fuentes ?? FabricaProveedores.fuentes()
        self.coordinador = CoordinadorAutoconexion(
            fuentes: self.fuentes, almacen: almacen)
        if let datos = try? Data(contentsOf: organizacionURL),
           let guardada = try? JSONDecoder().decode(
               OrganizacionCasas.self, from: datos) {
            organizacion = guardada
        }
    }

    /// Marcas con pantalla en las aplicaciones, en orden de presentación.
    /// Todas visibles siempre, igual que Philips Hue o Roborock:
    /// ninguna marca soportada se esconde tras una edición. Si a una
    /// compilación le falta identidad inyectada, su pantalla lo dice
    /// con claridad en vez de desaparecer.
    public var marcas: [ProviderID] {
        [.tuya] + FabricaProveedores.marcas
    }

    /// Inyecta el proveedor de Tuya de HouseSmartLife antes de arrancar.
    /// `desconectar` cierra las sesiones de Smart Life de verdad (móvil y
    /// QR; el proyecto cloud avanzado queda como estaba); sin él,
    /// desconectar Tuya aquí solo lo saca del listado. `conectar` es el
    /// login con usuario y contraseña de esa misma plataforma.
    public func anadirProveedorTuya(
        _ proveedor: any DeviceProvider,
        desconectar: (@MainActor () -> Void)? = nil,
        conectar: ConectarTuya? = nil
    ) {
        desconectarTuya = desconectar
        conectarTuyaInyectado = conectar
        proveedorTuyaInyectado = proveedor
        if arrancado {
            // Llegó tarde: antes se ignoraba y Tuya quedaba
            // «Desconectado» para siempre. Ahora conecta ya.
            let fuente = FuenteMarca(
                marca: .tuya,
                intervaloSondeo: FabricaProveedores.intervaloSondeo(.tuya)
            ) { _ in proveedor }
            fuentes.removeAll { $0.marca == .tuya }
            fuentes.append(fuente)
            Task { @MainActor in
                await coordinador.anadirFuenteYConectar(fuente)
                await sincronizarPublicado()
            }
            return
        }
        fuentes.removeAll { $0.marca == .tuya }
        fuentes.append(FuenteMarca(
            marca: .tuya,
            intervaloSondeo: FabricaProveedores.intervaloSondeo(.tuya)
        ) { _ in proveedor })
        coordinador = CoordinadorAutoconexion(fuentes: fuentes, almacen: almacen)
    }

    // MARK: - Arranque y sondeo

    /// Restaura y conecta todas las marcas configuradas, en paralelo.
    public func arrancar() async {
        guard !arrancado else { return }
        arrancado = true
        _ = await coordinador.arrancar()
        await sincronizarPublicado()
    }

    /// Sondeo adaptativo: cada marca a su ritmo, con espera tras fallos.
    /// Las aplicaciones lo llaman una vez por minuto; el coordinador decide
    /// a quién le toca.
    public func sondearSiToca() async {
        guard arrancado else { return }
        await coordinador.sondearSiToca()
        await sincronizarPublicado()
    }

    /// Refresca una marca ahora (botón de la pantalla), descubriendo de
    /// nuevo si el refresco no trae nada.
    public func refrescar(marca: ProviderID) async throws {
        do {
            _ = try await coordinador.refrescar(marca: marca)
        } catch {
            await sincronizarPublicado()
            throw error
        }
        await sincronizarPublicado()
    }

    private func sincronizarPublicado() async {
        var nuevosEstados = await coordinador.estados
        dispositivosPorMarca = await coordinador.dispositivos
        // La fábrica lanza «no configurado» antes de tocar la red; el
        // coordinador lo clasifica como error genérico. Para la interfaz
        // eso no es un fallo: es que faltan claves, identidad o sesión.
        for (marca, estado) in nuevosEstados {
            if case .error = estado, !estaConfigurada(marca) {
                // Tuya sin sesión no es un error ni pide QR: pide entrar
                // con usuario y contraseña.
                nuevosEstados[marca] = .necesitaClaves
            }
        }
        estados = nuevosEstados
        let foto = await coordinador.fotoSalud()
        saludPorMarca = Dictionary(uniqueKeysWithValues: marcas.map { marca in
            (marca, SaludMarca(
                marca: marca,
                estado: estado(marca),
                configurada: estaConfigurada(marca),
                dispositivos: dispositivosPorMarca[marca] ?? [],
                foto: foto[marca] ?? FotoSaludMarca()))
        })
        for servicio in servicios { servicio.notificarCambio() }
        let firma = firmaCasasDeCuentas()
        if firma != firmaCasasPublicada {
            firmaCasasPublicada = firma
            alCambiarCasas?()
        }
    }

    /// Huella de lo que el desplegable debe enseñar de las cuentas:
    /// marcas conectadas, sus casas y cuántos dispositivos trae
    /// cada una. Cambia al conectar, aunque la cuenta no traiga
    /// ningún dispositivo (también eso hay que enseñarlo).
    public func firmaCasasDeCuentas() -> String {
        marcas.filter { estaConectada($0) }.map { marca in
            let casas = casasDeMarca(marca)
            return marca.rawValue + ":"
                + (casas.isEmpty
                    ? "sin-dispositivos"
                    : casas.map { "\($0.nombre)=\($0.dispositivos.count)" }
                        .joined(separator: ","))
        }.joined(separator: ";")
    }

    /// Casas de todas las cuentas conectadas, marca a marca, para
    /// enseñarlas tras conectar (desplegable y «Casas y
    /// dispositivos») con el enlace a un plano como paso opcional.
    /// Una marca conectada sin dispositivos sale con lista vacía,
    /// no desaparece.
    public func casasDeCuentasConectadas()
        -> [(marca: ProviderID, casas: [CasaDeMarca])]
    {
        marcas.filter { estaConectada($0) }
            .map { (marca: $0, casas: casasDeMarca($0)) }
    }

    // MARK: - Estado para la interfaz

    public func estado(_ marca: ProviderID) -> EstadoMarca {
        estados[marca] ?? .desconectado
    }

    public func estaConectada(_ marca: ProviderID) -> Bool {
        estado(marca) == .conectado
    }

    public var algunaConectada: Bool {
        marcas.contains { estaConectada($0) }
    }

    /// Si hay credenciales o sesión guardadas con las que conectar solo.
    public func estaConfigurada(_ marca: ProviderID) -> Bool {
        if marca == .tuya {
            // La sesión vive en HouseSmartLife; aquí solo consta que se
            // entró alguna vez (usuario/país/app guardados, sin contraseña)
            // o que ya hay dispositivos.
            if estaConectada(.tuya)
                || dispositivosPorMarca[.tuya] != nil { return true }
            let guardado = try? almacen.leerCodable(
                CredencialesTuya.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            return !(guardado?.usuario ?? "").isEmpty
        }
        return FabricaProveedores.estaConfigurada(marca, almacen: almacen)
    }

    /// Texto corto del estado, para filas de Ajustes y «conectar primero».
    public func textoEstado(_ marca: ProviderID) -> String {
        switch estado(marca) {
        case .conectado:
            let cuenta = dispositivosPorMarca[marca]?.count ?? 0
            return "Conectado · "
                + textoCantidadDispositivos(cuenta)
        case .necesitaCodigo:
            return "Falta el código de verificación"
        case .necesitaQR:
            return "Falta escanear el código QR"
        case .necesitaClaves:
            if marca == .tuya || marca == .xiaomi {
                return "Entra con usuario y contraseña"
            }
            return marca == .tapo
                ? "Falta la identidad de la aplicación"
                : "Faltan las claves de conexión"
        case .bloqueadoHasta(let fecha):
            return "En espera hasta las "
                + fecha.formatted(date: .omitted, time: .shortened)
        case .error(let mensaje):
            return estaConfigurada(marca) ? mensaje : "Sin conectar"
        case .reconectando:
            return "Reconectando…"
        case .desconectado:
            return estaConfigurada(marca)
                ? "Desconectado · se reintentará solo" : "Sin conectar"
        }
    }

    // MARK: - Salud y diagnóstico

    /// Recalcula la salud publicada sin tocar la red: al abrir el panel,
    /// también antes de que la autoconexión haya terminado.
    public func refrescarSalud() async {
        await sincronizarPublicado()
    }

    /// «Actualizar ahora» del panel: refresca solo las marcas conectadas,
    /// una a una para que una lenta no bloquee a las demás en la interfaz.
    /// Devuelve las que fallaron; su estado ya queda en el panel.
    @discardableResult
    public func actualizarMarcasConectadas() async -> [ProviderID] {
        var fallidas: [ProviderID] = []
        for marca in marcas where estaConectada(marca) {
            do { try await refrescar(marca: marca) }
            catch { fallidas.append(marca) }
        }
        await sincronizarPublicado()
        return fallidas
    }

    /// Informe saneado para copiar y pegar en soporte. No lee el llavero
    /// ni incluye nombres de dispositivos, casas o habitaciones: solo
    /// estados, cuentas y fechas.
    public func informeSalud(
        plataforma: String, versionApp: String
    ) -> InformeSaludConexiones {
        let asignados = Set(organizacion.asignaciones.keys)
        let sinAsignar = dispositivosTodos.filter {
            !asignados.contains(ClaveDispositivo($0).texto)
        }.count
        return InformeSaludConexiones(
            plataforma: plataforma,
            versionApp: versionApp,
            marcas: marcas.map { marca in
                saludPorMarca[marca] ?? SaludMarca(
                    marca: marca,
                    estado: estado(marca),
                    configurada: estaConfigurada(marca),
                    dispositivos: dispositivosPorMarca[marca] ?? [])
            },
            casas: organizacion.casas.count,
            habitaciones: organizacion.habitaciones.count,
            dispositivosSinAsignar: sinAsignar)
    }

    /// Campos no secretos ya guardados, para rellenar la pantalla sin
    /// enseñar nunca una contraseña o clave secreta guardada.
    public func resumenConfiguracion(_ marca: ProviderID) -> [String: String] {
        switch marca {
        case .aqara:
            let c = try? almacen.leerCodable(
                CredencialesAqara.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            // Identidad privada: solo estado, región y host. Ni
            // appId, ni appKey, ni la clave RSA salen de aquí.
            let identidad = FabricaProveedores.identidadCuentaAqara(almacen)
            return ["appId": c?.appId ?? "", "keyId": c?.keyId ?? "",
                    "cuenta": c?.cuenta ?? "", "urlBase": c?.urlBase ?? "",
                    "identidadCuentaConfigurada": identidad == nil ? "no" : "si",
                    "identidadCuentaFuente":
                        FabricaProveedores.fuenteIdentidadCuentaAqara(almacen),
                    "identidadCuentaArea": identidad?.area ?? "EU",
                    "identidadCuentaHost":
                        identidad?.host.absoluteString
                        ?? "https://rpc-ger.aqara.com"]
        case .tapo:
            let c = try? almacen.leerCodable(
                CredencialesTapo.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            let identidad = c?.identidades[TapoCloud.tapo.rawValue]
                ?? c?.identidades[TapoCloud.kasa.rawValue]
            return ["correo": c?.correo ?? "",
                    "tipoApp": identidad?.tipoApp ?? "",
                    "versionApp": identidad?.versionApp ?? "",
                    "plataforma": identidad?.plataforma ?? "",
                    "urlBase": identidad?.urlBase ?? "",
                    "urlNBU": identidad?.urlNBU ?? ""]
        case .xiaomi:
            let c = try? almacen.leerCodable(
                CredencialesXiaomi.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            let usuarioGuardado = XiaomiProvider.normalizarUsuario(c?.usuario ?? "")
            let regionGuardada = c?.regiones.first ?? .europa
            return ["usuario": usuarioGuardado,
                    "region": (usuarioGuardado.hasPrefix("+34")
                        && regionGuardada == .singapur
                        ? XiaomiRegion.europa : regionGuardada).rawValue,
                    "buscarTodas": (c?.buscarTodasLasRegiones == false) ? "no" : "si"]
        case .ring:
            let c = try? almacen.leerCodable(
                CredencialesRing.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            return ["correo": c?.correo ?? ""]
        case .smartThings:
            let c = try? almacen.leerCodable(
                CredencialesSmartThings.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            return ["idCliente": c?.idCliente ?? "",
                    "urlRedireccion": c?.urlRedireccion ?? ""]
        case .fourHeat:
            let c = try? almacen.leerCodable(
                CredencialesCuatroHeat.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            return ["usuario": c?.usuario ?? "",
                    "idDispositivo": c?.idsDispositivos.first ?? ""]
        case .aristonNet:
            let c = try? almacen.leerCodable(
                CredencialesAriston.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            return ["usuario": c?.usuario ?? ""]
        case .tuya:
            let c = try? almacen.leerCodable(
                CredencialesTuya.self, marca: marca,
                nombre: GuardadoProveedor.credenciales)
            return ["usuario": c?.usuario ?? "",
                    "pais": (c?.pais ?? "").isEmpty
                        ? PaisTuya.codigoLocale() : (c?.pais ?? ""),
                    "app": (c?.app ?? "").isEmpty
                        ? "smartLife" : (c?.app ?? "")]
        }
    }

    // MARK: - Listado unificado y casas

    /// Todos los dispositivos de las marcas conectadas, ordenados por
    /// nombre. Los hijos/canal­es van con su `parentID`.
    public var dispositivosTodos: [ProviderDevice] {
        marcas.flatMap { dispositivosPorMarca[$0] ?? [] }
            .sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    public func dispositivos(de marca: ProviderID) -> [ProviderDevice] {
        (dispositivosPorMarca[marca] ?? []).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Importa casas y habitaciones de los proveedores como propuesta
    /// editable, solo para dispositivos aún sin asignar. Lo ya organizado
    /// por la persona no se pisa.
    public func importarPropuestaDeCasas() {
        var copia = organizacion
        copia.importarPropuesta(de: dispositivosTodos)
        if copia != organizacion {
            organizacion = copia
            guardarOrganizacion()
        }
    }

    /// Una casa tal como la devuelve la cuenta de una marca, con sus
    /// habitaciones y dispositivos, para ofrecer enlazarla a un plano.
    public struct CasaDeMarca: Identifiable, Equatable {
        public var marca: ProviderID
        public var nombre: String
        public var habitaciones: [String]
        public var dispositivos: [ProviderDevice]
        public var id: String { "\(marca.rawValue)|\(nombre)" }
    }

    /// Casas que devuelve la cuenta de una marca. Sin casa declarada,
    /// sus dispositivos se agrupan como una sola casa de la marca.
    public func casasDeMarca(_ marca: ProviderID) -> [CasaDeMarca] {
        var orden: [String] = []
        var grupos: [String: [ProviderDevice]] = [:]
        for dispositivo in dispositivos(de: marca) {
            let nombre = dispositivo.homeName.flatMap {
                $0.isEmpty ? nil : $0
            } ?? "Casa de \(marca.displayName)"
            if grupos[nombre] == nil { orden.append(nombre) }
            grupos[nombre, default: []].append(dispositivo)
        }
        return orden.map { nombre in
            let lista = grupos[nombre] ?? []
            let habitaciones = Array(Set(lista.compactMap {
                $0.roomName.flatMap { $0.isEmpty ? nil : $0 }
            })).sorted()
            return CasaDeMarca(
                marca: marca, nombre: nombre,
                habitaciones: habitaciones, dispositivos: lista)
        }
    }

    /// Casa de House Control ya enlazada a esa casa de marca, si la hay.
    public func casaEnlazada(_ casaDeMarca: CasaDeMarca) -> Casa? {
        organizacion.casas.first {
            $0.origenProveedor == casaDeMarca.marca
                && $0.nombreOrigen == casaDeMarca.nombre
        }
    }

    /// Enlaza una casa de marca a un plano, solo cuando la persona lo
    /// pide: crea o reutiliza su casa en House Control, reutiliza o
    /// crea las habitaciones que declara la marca y asigna sus
    /// dispositivos. Con `planoID` nil desenlaza del plano sin borrar
    /// la casa ni las asignaciones. Nada de esto toca la cuenta.
    @discardableResult
    public func enlazarCasaDeMarca(
        _ casaDeMarca: CasaDeMarca, planoID: String?
    ) -> Casa {
        var casa = casaEnlazada(casaDeMarca)
        if casa == nil {
            let nueva = Casa(
                nombre: casaDeMarca.nombre,
                origenProveedor: casaDeMarca.marca,
                nombreOrigen: casaDeMarca.nombre)
            organizacion.casas.append(nueva)
            casa = nueva
        }
        guard let casa else { return Casa(nombre: casaDeMarca.nombre) }
        organizacion.enlazarCasa(id: casa.id, planoID: planoID)
        if planoID != nil {
            for dispositivo in casaDeMarca.dispositivos {
                var habitacionID: String?
                if let roomName = dispositivo.roomName, !roomName.isEmpty {
                    if let existente = organizacion.habitaciones(de: casa.id)
                        .first(where: {
                            $0.nombreOrigen == roomName
                                || $0.nombre == roomName
                        }) {
                        habitacionID = existente.id
                    } else {
                        habitacionID = organizacion.crearHabitacion(
                            casaID: casa.id, nombre: roomName)?.id
                        if let habitacionID,
                           let indice = organizacion.habitaciones
                               .firstIndex(where: { $0.id == habitacionID }) {
                            organizacion.habitaciones[indice]
                                .origenProveedor = casaDeMarca.marca
                            organizacion.habitaciones[indice]
                                .nombreOrigen = roomName
                        }
                    }
                }
                organizacion.asignar(
                    dispositivo, aCasa: casa.id,
                    habitacionID: habitacionID)
            }
        }
        guardarOrganizacion()
        return organizacion.casa(id: casa.id) ?? casa
    }

    /// Adopta el proveedor Tuya inyectado tras un login que no pasó
    /// por `conectarTuya` (el QR de Smart Life): sin esto la cuenta
    /// quedaba conectada en el hub pero Tuya no constaba conectada
    /// aquí y sus casas no se veían en ningún sitio.
    @discardableResult
    public func adoptarTuyaTrasLogin() async -> Bool {
        guard let proveedorTuyaInyectado else { return false }
        do {
            _ = try await adoptar(proveedorTuyaInyectado, marca: .tuya)
            return true
        } catch {
            await marcarEstado(.error(
                CoordinadorAutoconexion.mensajeHumano(error)), marca: .tuya)
            return false
        }
    }

    public func crearCasa(nombre: String) {
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        guard !limpio.isEmpty else { return }
        organizacion.crearCasa(nombre: limpio)
        guardarOrganizacion()
    }

    public func renombrarCasa(id: String, nombre: String) {
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        guard !limpio.isEmpty else { return }
        organizacion.renombrarCasa(id: id, nombre: limpio)
        guardarOrganizacion()
    }

    public func unirCasas(destinoID: String, absorbidaID: String) {
        if organizacion.unirCasas(destinoID: destinoID, absorbidaID: absorbidaID) {
            guardarOrganizacion()
        }
    }

    public func borrarCasa(id: String) {
        organizacion.borrarCasa(id: id)
        guardarOrganizacion()
    }

    public func crearHabitacion(casaID: String, nombre: String) {
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        guard !limpio.isEmpty else { return }
        _ = organizacion.crearHabitacion(casaID: casaID, nombre: limpio)
        guardarOrganizacion()
    }

    public func renombrarHabitacion(id: String, nombre: String) {
        let limpio = nombre.trimmingCharacters(in: .whitespaces)
        guard !limpio.isEmpty else { return }
        organizacion.renombrarHabitacion(id: id, nombre: limpio)
        guardarOrganizacion()
    }

    public func borrarHabitacion(id: String) {
        organizacion.borrarHabitacion(id: id)
        guardarOrganizacion()
    }

    /// Asigna o mueve un dispositivo; casa `nil` lo deja «Sin asignar».
    public func asignar(
        _ dispositivo: ProviderDevice, aCasa casaID: String?,
        habitacionID: String? = nil
    ) {
        if let casaID {
            _ = organizacion.asignar(
                dispositivo, aCasa: casaID, habitacionID: habitacionID)
        } else {
            organizacion.desasignar(ClaveDispositivo(dispositivo))
        }
        guardarOrganizacion()
    }

    private func guardarOrganizacion() {
        guard let datos = try? JSONEncoder().encode(organizacion) else { return }
        try? datos.write(to: organizacionURL, options: .atomic)
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: organizacionURL.path)
    }

    // MARK: - Servicios para el hub (plano, editor, propuesta)

    /// Un servicio por marca (sin Tuya, que ya entra en el hub como Smart
    /// Life) para que sus dispositivos se puedan enlazar en el plano igual
    /// que Home Assistant o Hue. Se crean una sola vez.
    public func serviciosParaHub() -> [ServicioProveedorDirecto] {
        if servicios.isEmpty {
            servicios = FabricaProveedores.marcas
                .filter { marca in fuentes.contains { $0.marca == marca } }
                .map { ServicioProveedorDirecto(marca: $0, gestor: self) }
        }
        return servicios
    }

    // MARK: - Acciones

    /// Ejecuta una acción y refresca la marca. `confirmada` es la
    /// confirmación explícita que exigen encender una caldera 4HEAT o
    /// actuar sobre cerraduras y cámaras de Aqara/SmartThings; sin ella
    /// esos proveedores lanzan su error y no se escribe nada.
    public func accion(
        _ accion: DeviceAction, marca: ProviderID, dispositivoID: String,
        confirmada: Bool = false
    ) async throws {
        if confirmada, let proveedor = await coordinador.proveedor(marca: marca) {
            if let caldera = proveedor as? FourHeatProvider {
                try await caldera.perform(
                    accion, on: dispositivoID, confirmandoEncendido: true)
                try await refrescar(marca: marca)
                return
            }
            if let aqara = proveedor as? AqaraProvider {
                try await aqara.perform(
                    accion, on: dispositivoID, confirmada: true)
                try await refrescar(marca: marca)
                return
            }
            if let smartThings = proveedor as? SmartThingsProvider {
                try await smartThings.perform(
                    accion, on: dispositivoID, confirmada: true)
                try await refrescar(marca: marca)
                return
            }
        }
        try await coordinador.perform(
            accion, marca: marca, deviceID: dispositivoID)
        try await refrescar(marca: marca)
    }

    /// URL temporal de vídeo en directo de una cámara, si su marca
    /// la ofrece (HLS de Xiaomi/Tuya, etc.). Nil o error explícito si
    /// el directo exige una sesión P2P aún no integrada: no se finge.
    public func videoURL(
        marca: ProviderID, dispositivoID: String
    ) async throws -> URL? {
        guard let proveedor = await coordinador.proveedor(marca: marca) else {
            return nil
        }
        return try await proveedor.videoURL(for: dispositivoID)
    }

    /// Instantánea reciente de una cámara/mirilla, si su marca la
    /// ofrece. Nil si la marca no está conectada o no la declara;
    /// el error de la marca sube tal cual para enseñarlo claro.
    public func instantanea(
        marca: ProviderID, dispositivoID: String
    ) async throws -> Data? {
        guard let proveedor = await coordinador.proveedor(marca: marca) else {
            return nil
        }
        return try await proveedor.snapshotImage(deviceID: dispositivoID)
    }

    /// Eventos de visita recientes de una mirilla/timbre en el rango,
    /// si su marca los expone. Vacío si no hay marca conectada.
    public func eventosPuerta(
        marca: ProviderID, dispositivoID: String, consulta: HistoryQuery
    ) async throws -> [DoorEvent] {
        guard let proveedor = await coordinador.proveedor(marca: marca) else {
            return []
        }
        return try await proveedor.doorEvents(
            deviceID: dispositivoID, query: consulta)
    }

    /// Eventos activos ahora mismo en una mirilla/timbre/cámara, si
    /// su marca los expone. Vacío si no hay marca conectada; se
    /// enseña dentro de la app, no es un aviso push.
    public func eventosActivosPuerta(
        marca: ProviderID, dispositivoID: String
    ) async throws -> [DoorEvent] {
        guard let proveedor = await coordinador.proveedor(marca: marca) else {
            return []
        }
        return try await proveedor.activeDoorEvents(deviceID: dispositivoID)
    }

    /// URL temporal de la última grabación, si la cuenta la da.
    /// Nil sin marca conectada o sin grabación reproducible.
    public func ultimaGrabacionURL(
        marca: ProviderID, dispositivoID: String
    ) async throws -> URL? {
        guard let proveedor = await coordinador.proveedor(marca: marca) else {
            return nil
        }
        return try await proveedor.lastRecordingURL(deviceID: dispositivoID)
    }

    /// URL temporal de la grabación de un evento concreto del
    /// historial, si la cuenta la da por evento. Nil sin marca
    /// conectada o sin grabación reproducible de ese evento.
    public func grabacionURL(
        marca: ProviderID, dispositivoID: String, eventoID: String
    ) async throws -> URL? {
        guard let proveedor = await coordinador.proveedor(marca: marca) else {
            return nil
        }
        return try await proveedor.recordingURL(
            deviceID: dispositivoID, eventID: eventoID)
    }

    /// Eventos de presencia/ocupación en el rango, si la marca los
    /// expone. Vacío si no hay marca conectada o no los declara.
    public func eventosPresencia(
        marca: ProviderID, dispositivoID: String, consulta: HistoryQuery
    ) async throws -> [PresenceEvent] {
        guard let proveedor = await coordinador.proveedor(marca: marca) else {
            return []
        }
        return try await proveedor.presenceEvents(
            deviceID: dispositivoID, query: consulta)
    }

    /// Serie histórica si la marca la expone (energía o sensor).
    public func historico(
        marca: ProviderID, dispositivoID: String, codigo: String?,
        consulta: HistoryQuery
    ) async throws -> HistorySeries? {
        guard let proveedor = await coordinador.proveedor(marca: marca) else {
            return nil
        }
        return try await proveedor.history(
            deviceID: dispositivoID, code: codigo, query: consulta)
    }

    /// Escena de una cuenta, en el modelo común: lo que la marca
    /// declara (nombre y casa si la declara) y nada más. Se crea y
    /// se edita en la aplicación oficial de cada marca; aquí solo
    /// se lista y se ejecuta donde la vía constatada lo permite.
    public struct EscenaDeMarca: Identifiable, Equatable, Sendable {
        public var marca: ProviderID
        public var id: String
        public var nombre: String
        public var casa: String?
        public init(marca: ProviderID, id: String, nombre: String,
                    casa: String? = nil) {
            self.marca = marca
            self.id = id
            self.nombre = nombre
            self.casa = casa
        }
    }

    /// Marcas cuyas escenas de cuenta se pueden listar y ejecutar
    /// aquí con vía constatada. SmartThings sí (API oficial de
    /// escenas); Tuya las lee solo por la vía QR secundaria y el
    /// proveedor común no las expone, y en Tapo no consta vía: en
    /// ambas se dice claro en vez de enseñar una lista vacía que
    /// parezca «no tienes escenas».
    public func escenasDisponibles(_ marca: ProviderID) -> Bool {
        marca == .smartThings
    }

    /// Escenas de la cuenta de una marca, por casa y nombre.
    /// Vacío si la marca no está conectada; error claro si su vía
    /// no expone escenas a este cliente.
    public func escenas(
        de marca: ProviderID
    ) async throws -> [EscenaDeMarca] {
        guard escenasDisponibles(marca) else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: marca,
                detalle: "Las escenas de \(marca.displayName) se "
                    + "crean y se ejecutan en su aplicación oficial; "
                    + "su cuenta no las expone a House Control "
                    + "todavía.")
        }
        guard let proveedor = await coordinador.proveedor(marca: marca)
                as? SmartThingsProvider else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: marca,
                detalle: "Conecta tu cuenta de SmartThings para ver "
                    + "sus escenas.")
        }
        return try await proveedor.listarEscenas().map {
            EscenaDeMarca(marca: marca, id: $0.id, nombre: $0.name,
                          casa: $0.locationName)
        }.sorted {
            ($0.casa ?? "", $0.nombre.localizedLowercase)
                < ($1.casa ?? "", $1.nombre.localizedLowercase)
        }
    }

    /// Ejecuta una escena de la cuenta y refresca la marca, para
    /// que el estado que dejó se vea sin esperar al sondeo. Una
    /// ejecución no se reintenta sola.
    public func ejecutarEscena(_ escena: EscenaDeMarca) async throws {
        guard escenasDisponibles(escena.marca),
              let proveedor = await coordinador.proveedor(
                marca: escena.marca) as? SmartThingsProvider else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: escena.marca,
                detalle: "Esa escena se ejecuta en la aplicación "
                    + "oficial de \(escena.marca.displayName).")
        }
        try await proveedor.ejecutarEscena(id: escena.id)
        try await refrescar(marca: escena.marca)
    }

    /// Desconecta una marca y borra sus secretos guardados. La organización
    /// de casas se conserva: al volver a conectar, cada dispositivo
    /// recupera su casa y habitación.
    public func desconectar(marca: ProviderID) async {
        proveedoresEnCurso[marca] = nil
        if marca == .tuya { desconectarTuya?() }
        await coordinador.desconectar(marca: marca)
        await sincronizarPublicado()
    }

    /// «Eliminar todo»: desconecta todas las marcas (borrando sus
    /// credenciales y sesiones guardadas) y olvida la organización de
    /// casas y habitaciones. No toca las cuentas de las marcas ni sus
    /// aplicaciones oficiales: solo lo que esta app guardaba.
    public func eliminarTodo() async {
        for marca in marcas { await desconectar(marca: marca) }
        proveedoresEnCurso = [:]
        nubeMFAEnCurso = nil
        estadoOAuthEnCurso = nil
        aqaraOAuthEnCurso = nil
        organizacion = OrganizacionCasas()
        try? FileManager.default.removeItem(at: organizacionURL)
        dispositivosPorMarca = [:]
        saludPorMarca = [:]
        await sincronizarPublicado()
    }

    // MARK: - Conexión guiada por marca

    private func adoptar(
        _ proveedor: any DeviceProvider, marca: ProviderID
    ) async throws -> PasoConexion {
        let dispositivos = try await proveedor.discoverDevices()
        await coordinador.adoptar(
            marca: marca, proveedor: proveedor, dispositivos: dispositivos)
        proveedoresEnCurso[marca] = nil
        await sincronizarPublicado()
        return .conectado
    }

    private func marcarEstado(_ estado: EstadoMarca, marca: ProviderID) async {
        await coordinador.marcarEstado(estado, marca: marca)
        await sincronizarPublicado()
    }


    /// Al conectar Aqara por la Open API, la sesión de la nube privada
    /// deja de mandar en la autoconexión: se borra para que al
    /// reiniciar se reconecte por la vía elegida la última vez.
    private func borrarSesionCuentaAqara() {
        FabricaProveedores.guardarSesionCuentaAqara(
            nil, cuenta: "", almacen: almacen)
    }

    /// Guarda la identidad de aplicación de la nube privada que la
    /// persona pega en la pantalla, en el almacén seguro. Los
    /// secretos vacíos conservan los guardados. Si la identidad
    /// cambia, la sesión privada anterior se invalida y toca volver
    /// a entrar con usuario y contraseña; la vía Open API y su
    /// sesión no se tocan. Nada de esto pasa por chat ni registros.
    public func guardarIdentidadAqaraCuenta(
        appId: String, appKey: String, area: String, host: String,
        clavePublicaRSA: String
    ) async throws {
        let cambio = try FabricaProveedores.guardarIdentidadCuentaAqara(
            IdentidadAqaraCuentaGuardada(
                appId: appId, appKey: appKey, area: area, host: host,
                clavePublicaRSA: clavePublicaRSA),
            almacen: almacen)
        if cambio { await invalidarSesionCuentaAqara() }
    }

    /// Borra la identidad privada guardada e invalida su sesión. Si
    /// la compilación trae una inyectada, esa vuelve a mandar.
    public func borrarIdentidadAqaraCuenta() async throws {
        try FabricaProveedores.borrarIdentidadCuentaAqara(almacen)
        await invalidarSesionCuentaAqara()
    }

    private func invalidarSesionCuentaAqara() async {
        if proveedoresEnCurso[.aqara] is AqaraCuentaProvider {
            proveedoresEnCurso[.aqara] = nil
        }
        await coordinador.retirar(marca: .aqara, soloSiEsCuentaAqara: true)
        borrarSesionCuentaAqara()
        await sincronizarPublicado()
    }

    /// Aqara nube privada: usuario y contraseña como Aqara Home, con
    /// la identidad guardada en pantalla o inyectada en compilación.
    /// Sin identidad completa no se envía la contraseña.
    public func conectarAqaraCuenta(cuenta: String, contrasena: String) async throws -> PasoConexion {
        guard let identidad = FabricaProveedores.identidadCuentaAqara(almacen) else {
            return .necesitaClaves(detalle: "Falta la identidad de aplicación de Aqara: pégala en «Identidad de aplicación» de esta pantalla. Sin ella no se envía tu contraseña a Aqara.")
        }
        // Si ya hay sesión guardada de esta misma cuenta se reutiliza;
        // la nueva o renovada se guarda para reconectar al reiniciar
        // sin pedir la contraseña otra vez. La contraseña no se guarda.
        let almacen = self.almacen
        let guardada = FabricaProveedores.sesionCuentaAqara(almacen)
        let proveedor = AqaraCuentaProvider(
            cuenta: cuenta, contrasena: contrasena, identidad: identidad,
            sesion: guardada?.cuenta == cuenta ? guardada?.sesion : nil,
            onSesion: { nueva in
                FabricaProveedores.guardarSesionCuentaAqara(
                    nueva, cuenta: cuenta, almacen: almacen)
            })
        proveedoresEnCurso[.aqara] = proveedor
        try await proveedor.connect()
        return try await adoptar(proveedor, marca: .aqara)
    }

    /// Aqara, paso 1: guarda las claves y pide el código a la cuenta.
    /// La clave secreta vacía conserva la ya guardada.
    public func conectarAqara(
        appId: String, keyId: String, appKey: String, cuenta: String,
        urlBase: String = ""
    ) async throws -> PasoConexion {
        let anteriores = try? almacen.leerCodable(
            CredencialesAqara.self, marca: .aqara,
            nombre: GuardadoProveedor.credenciales)
        let credenciales = CredencialesAqara(
            appId: appId.trimmingCharacters(in: .whitespaces),
            keyId: keyId.trimmingCharacters(in: .whitespaces),
            appKey: appKey.isEmpty ? (anteriores?.appKey ?? "") : appKey,
            cuenta: cuenta.trimmingCharacters(in: .whitespaces),
            urlBase: urlBase.trimmingCharacters(in: .whitespaces))
        guard credenciales.estaCompleta else {
            return .necesitaClaves(detalle:
                "Aqara aún no se puede conectar desde House Control: "
                + "falta la identidad de aplicación que Aqara exige a "
                + "terceros y no tienes que conseguir nada.")
        }
        try almacen.guardarCodable(
            credenciales, marca: .aqara, nombre: GuardadoProveedor.credenciales)
        let proveedor = try FabricaProveedores.construirAqaraOpenAPI(almacen)
        proveedoresEnCurso[.aqara] = proveedor
        aqaraOAuthEnCurso = nil
        do {
            try await proveedor.connect()
            let paso = try await adoptar(proveedor, marca: .aqara)
            borrarSesionCuentaAqara()
            return paso
        } catch AqaraError.necesitaCodigo {
            // connect() ya pidió el código al no haber sesión.
            await marcarEstado(.necesitaCodigo, marca: .aqara)
            return .necesitaCodigo(detalle:
                "Aqara ha enviado un código a \(credenciales.cuenta). "
                + "Introdúcelo para autorizar la cuenta; no hace falta "
                + "tu contraseña de Aqara Home.")
        }
    }

    /// Aqara, paso 2: confirma el código recibido. Si lo que hay en curso
    /// es la autorización de cuenta, el código es el de la redirección.
    public func confirmarCodigoAqara(_ codigo: String) async throws -> PasoConexion {
        guard let proveedor = proveedoresEnCurso[.aqara] as? AqaraProvider else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .aqara,
                detalle: "Vuelve a pedir el código de Aqara para continuar.")
        }
        if let oauth = aqaraOAuthEnCurso {
            var valor = codigo.trimmingCharacters(in: .whitespacesAndNewlines)
            if let componentes = URLComponents(string: valor),
               let items = componentes.queryItems,
               let deURL = items.first(where: { $0.name == "code" })?.value {
                if let estado = items.first(where: { $0.name == "state" })?.value,
                   estado != oauth.estado {
                    throw ProveedorNoConfigurado.faltaSesion(
                        marca: .aqara,
                        detalle: "Esa autorización no corresponde a la que se "
                            + "abrió aquí. Vuelve a entrar en Aqara.")
                }
                valor = deURL
            }
            try await proveedor.completarAutorizacionCuenta(
                codigo: valor, redirectURI: oauth.urlRedireccion)
            aqaraOAuthEnCurso = nil
            let paso = try await adoptar(proveedor, marca: .aqara)
            borrarSesionCuentaAqara()
            return paso
        }
        try await proveedor.confirmarCodigo(
            codigo.trimmingCharacters(in: .whitespaces))
        let paso = try await adoptar(proveedor, marca: .aqara)
        borrarSesionCuentaAqara()
        return paso
    }

    /// Aqara entrando con la cuenta: abre la página oficial de Aqara para
    /// entrar con usuario y contraseña y autorizar, sin que la contraseña
    /// pase por House Control. La identidad (appId, keyId, appKey) sigue
    /// haciendo falta porque firma cada petición; hoy es el proyecto propio
    /// de la persona y mañana podría ser la de House Control si hay acuerdo,
    /// inyectada sin tocar esta pantalla. La URI de redirección debe ser la
    /// registrada en ese proyecto.
    public func iniciarAutorizacionAqara(
        appId: String, keyId: String, appKey: String, cuenta: String,
        urlBase: String = "", urlRedireccion: String = "housecontrol://aqara"
    ) async throws -> PasoConexion {
        let anteriores = try? almacen.leerCodable(
            CredencialesAqara.self, marca: .aqara,
            nombre: GuardadoProveedor.credenciales)
        let credenciales = CredencialesAqara(
            appId: appId.trimmingCharacters(in: .whitespaces),
            keyId: keyId.trimmingCharacters(in: .whitespaces),
            appKey: appKey.isEmpty ? (anteriores?.appKey ?? "") : appKey,
            cuenta: cuenta.trimmingCharacters(in: .whitespaces),
            urlBase: urlBase.trimmingCharacters(in: .whitespaces))
        guard !credenciales.appId.isEmpty, !credenciales.keyId.isEmpty,
              !credenciales.appKey.isEmpty else {
            return .necesitaClaves(detalle:
                "Aqara aún no se puede conectar desde House Control: "
                + "falta la identidad de aplicación que Aqara exige a "
                + "terceros y no tienes que conseguir nada. Cuando "
                + "esté, entrarás con tu usuario y contraseña en la "
                + "página oficial de Aqara.")
        }
        try almacen.guardarCodable(
            credenciales, marca: .aqara, nombre: GuardadoProveedor.credenciales)
        let proveedor = try FabricaProveedores.construirAqaraOpenAPI(almacen)
        proveedoresEnCurso[.aqara] = proveedor
        let estado = UUID().uuidString
        aqaraOAuthEnCurso = (estado: estado, urlRedireccion: urlRedireccion)
        await marcarEstado(.necesitaCodigo, marca: .aqara)
        return .necesitaAutorizacion(url: await proveedor.urlAutorizacionCuenta(
            redirectURI: urlRedireccion, state: estado))
    }

    /// Tapo: guarda cuenta e identidad (si se aporta) y conecta. Si
    /// TP-Link exige MFA, devuelve el paso del código por correo. La
    /// contraseña o la identidad vacías conservan las ya guardadas.
    public func conectarTapo(
        correo: String, contrasena: String,
        identidad: IdentidadTapoGuardada? = nil,
        nubeIdentidad: TapoCloud = .tapo
    ) async throws -> PasoConexion {
        let anteriores = try? almacen.leerCodable(
            CredencialesTapo.self, marca: .tapo,
            nombre: GuardadoProveedor.credenciales)
        var identidades = anteriores?.identidades ?? [:]
        if let identidad, identidad.estaCompleta {
            identidades[nubeIdentidad.rawValue] = identidad
        }
        // Correo y contraseña vacíos conservan los guardados, como
        // ya hacía la contraseña: reconectar para aportar solo la
        // identidad no puede borrar la cuenta guardada. Sin correo
        // ni contraseña de ninguna parte no se guarda nada ni se
        // llama a TP-Link, que bloquea por intentos.
        let correoLimpio = correo.trimmingCharacters(in: .whitespaces)
        let credenciales = CredencialesTapo(
            correo: correoLimpio.isEmpty
                ? (anteriores?.correo ?? "") : correoLimpio,
            contrasena: contrasena.isEmpty
                ? (anteriores?.contrasena ?? "") : contrasena,
            identidades: identidades)
        guard !credenciales.correo.isEmpty,
              !credenciales.contrasena.isEmpty else {
            await marcarEstado(.necesitaClaves, marca: .tapo)
            return .necesitaClaves(detalle:
                "Introduce tu correo y contraseña de TP-Link, como "
                + "en la app Tapo. Las altas de dispositivos se "
                + "hacen en la app oficial.")
        }
        try almacen.guardarCodable(
            credenciales, marca: .tapo, nombre: GuardadoProveedor.credenciales)
        let proveedor: TapoProvider
        do {
            proveedor = try FabricaProveedores.construir(
                marca: .tapo, almacen: almacen) as! TapoProvider
        } catch let falta as ProveedorNoConfigurado {
            await marcarEstado(.necesitaClaves, marca: .tapo)
            return .necesitaClaves(detalle: falta.errorDescription ?? "")
        }
        proveedoresEnCurso[.tapo] = proveedor
        do {
            try await proveedor.connect()
            return try await adoptar(proveedor, marca: .tapo)
        } catch TapoError.necesitaCodigoMFA(let nube) {
            nubeMFAEnCurso = nube
            await marcarEstado(.necesitaCodigo, marca: .tapo)
            return .necesitaCodigo(detalle:
                "TP-Link ha enviado un código de verificación a "
                + "\(credenciales.correo) para la nube \(nube.displayName). "
                + "Introdúcelo para terminar de conectar.")
        }
    }

    /// Tapo, paso MFA: confirma el código del correo.
    public func confirmarCodigoTapo(_ codigo: String) async throws -> PasoConexion {
        // Un código vacío no sale a la red: TP-Link bloquea la
        // cuenta por intentos y un envío vacío gastaría uno.
        guard !codigo.trimmingCharacters(in: .whitespaces).isEmpty
        else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .tapo,
                detalle: "Introduce el código de verificación que "
                    + "TP-Link envió a tu correo.")
        }
        guard let proveedor = proveedoresEnCurso[.tapo] as? TapoProvider,
              let nube = nubeMFAEnCurso else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .tapo,
                detalle: "Vuelve a conectar Tapo para que TP-Link envíe "
                    + "un código nuevo.")
        }
        try await proveedor.completeMFA(
            cloud: nube, code: codigo.trimmingCharacters(in: .whitespaces))
        nubeMFAEnCurso = nil
        // La otra nube puede seguir pidiendo su propio MFA.
        do {
            try await proveedor.connect()
        } catch TapoError.necesitaCodigoMFA(let otra) {
            nubeMFAEnCurso = otra
            await marcarEstado(.necesitaCodigo, marca: .tapo)
            return .necesitaCodigo(detalle:
                "La nube \(otra.displayName) también pide su código por "
                + "correo. Introdúcelo para terminar.")
        }
        return try await adoptar(proveedor, marca: .tapo)
    }

    /// Tuya / Smart Life: usuario y contraseña en la propia aplicación,
    /// como vía principal y como en la oficial. La contraseña no se
    /// guarda; solo usuario, país y aplicación para rellenar la pantalla.
    /// El código solo se pide si Tuya exige MFA, y al confirmarlo se
    /// reintenta una vez con ticket nuevo (dentro del cierre inyectado).
    /// Tras entrar, el proveedor inyectado se adopta al momento.
    public func conectarTuya(
        usuario: String, contrasena: String, pais: String,
        app: String, codigo: String? = nil
    ) async throws -> PasoConexion {
        let usuarioLimpio = usuario.trimmingCharacters(in: .whitespaces)
        let paisLimpio = PaisTuya.detectado(usuario: usuarioLimpio, pais: pais)
        guard !usuarioLimpio.isEmpty, !contrasena.isEmpty,
              !paisLimpio.isEmpty else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .tuya,
                detalle: "Introduce tu usuario y contraseña de "
                    + "Smart Life o Tuya Smart.")
        }
        try almacen.guardarCodable(
            CredencialesTuya(usuario: usuarioLimpio, pais: paisLimpio,
                             app: app),
            marca: .tuya, nombre: GuardadoProveedor.credenciales)
        guard let conectarTuyaInyectado else {
            await marcarEstado(.necesitaClaves, marca: .tuya)
            return .necesitaClaves(detalle:
                "Falta la identidad de aplicación de Tuya en esta "
                + "compilación de House Control, así que no se puede "
                + "entrar con usuario y contraseña. No es algo que "
                + "puedas rellenar aquí.")
        }
        let paso = try await conectarTuyaInyectado(
            usuarioLimpio, contrasena, paisLimpio, app,
            codigo?.trimmingCharacters(in: .whitespaces))
        switch paso {
        case .conectado:
            if let proveedorTuyaInyectado {
                return try await adoptar(
                    proveedorTuyaInyectado, marca: .tuya)
            }
            return .conectado
        case .necesitaCodigo:
            await marcarEstado(.necesitaCodigo, marca: .tuya)
            return paso
        case .necesitaClaves:
            await marcarEstado(.necesitaClaves, marca: .tuya)
            return paso
        default:
            return paso
        }
    }

    /// Xiaomi: usuario y contraseña en la propia aplicación, como vía
    /// principal. La contraseña no se guarda; solo el usuario, la región
    /// y la sesión. Si Xiaomi exige captcha o código, se devuelve ese
    /// paso y la pantalla reintenta una vez con la verificación, sin
    /// bucles. El QR queda como alternativa secundaria en Mac, donde
    /// hay otro dispositivo para escanearlo.
    public func conectarXiaomi(
        usuario: String, contrasena: String,
        region: XiaomiRegion, buscarTodasLasRegiones: Bool = false,
        verificacion: String? = nil
    ) async throws -> PasoConexion {
        let anteriores = try? almacen.leerCodable(
            CredencialesXiaomi.self, marca: .xiaomi,
            nombre: GuardadoProveedor.credenciales)
        let usuarioLimpio = XiaomiProvider.normalizarUsuario(usuario)
        // Cuenta española con región Singapur guardada de un intento
        // anterior: Mi Home España vive en Europa; se corrige sola.
        let region = (usuarioLimpio.hasPrefix("+34") && region == .singapur)
            ? XiaomiRegion.europa : region
        try almacen.guardarCodable(
            CredencialesXiaomi(
                usuario: usuarioLimpio.isEmpty
                    ? (anteriores?.usuario ?? "") : usuarioLimpio,
                idCliente: anteriores?.idCliente ?? "",
                regiones: [region],
                buscarTodasLasRegiones: buscarTodasLasRegiones),
            marca: .xiaomi, nombre: GuardadoProveedor.credenciales)
        let proveedor = try FabricaProveedores.construir(
            marca: .xiaomi, almacen: almacen) as! XiaomiProvider
        proveedoresEnCurso[.xiaomi] = proveedor
        if contrasena.isEmpty, await !proveedor.connectedRegions.isEmpty {
            try await proveedor.connect()
            return try await adoptar(proveedor, marca: .xiaomi)
        }
        guard !usuarioLimpio.isEmpty, !contrasena.isEmpty else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .xiaomi,
                detalle: "Introduce tu usuario y contraseña de Xiaomi.")
        }
        do {
            try await proveedor.login(
                username: usuarioLimpio,
                password: contrasena,
                captcha: xiaomiPideCaptcha ? verificacion : nil,
                code: xiaomiPideCaptcha ? nil : verificacion,
                region: region)
        } catch XiaomiError.necesitaCaptcha {
            xiaomiPideCaptcha = true
            await marcarEstado(.necesitaCodigo, marca: .xiaomi)
            return .necesitaCodigo(detalle:
                "Xiaomi pide resolver un captcha para entrar con "
                + "contraseña. Introduce el texto del captcha que "
                + "muestra Xiaomi y confirma; no se reintenta en bucle.")
        } catch XiaomiError.necesitaCodigo {
            xiaomiPideCaptcha = false
            await marcarEstado(.necesitaCodigo, marca: .xiaomi)
            return .necesitaCodigo(detalle:
                "Xiaomi pide un código de verificación para esta "
                + "cuenta. Introdúcelo y confirma; los códigos por "
                + "correo tienen límite diario, así que no se piden "
                + "en bucle.")
        }
        xiaomiPideCaptcha = false
        return try await adoptar(proveedor, marca: .xiaomi)
    }

    /// Xiaomi por QR, alternativa secundaria: solo tiene sentido donde
    /// hay otro dispositivo para escanear, como en Mac. En el iPhone la
    /// vía es usuario y contraseña, sin salir a Mi Home.
    public func conectarXiaomiQR(
        region: XiaomiRegion, buscarTodasLasRegiones: Bool = false
    ) async throws -> PasoConexion {
        let anteriores = try? almacen.leerCodable(
            CredencialesXiaomi.self, marca: .xiaomi,
            nombre: GuardadoProveedor.credenciales)
        try almacen.guardarCodable(
            CredencialesXiaomi(
                usuario: anteriores?.usuario ?? "",
                idCliente: anteriores?.idCliente ?? "",
                regiones: [region],
                buscarTodasLasRegiones: buscarTodasLasRegiones),
            marca: .xiaomi, nombre: GuardadoProveedor.credenciales)
        let proveedor = try FabricaProveedores.construir(
            marca: .xiaomi, almacen: almacen) as! XiaomiProvider
        proveedoresEnCurso[.xiaomi] = proveedor
        if await !proveedor.connectedRegions.isEmpty {
            try await proveedor.connect()
            return try await adoptar(proveedor, marca: .xiaomi)
        }
        let contenido = try await proveedor.beginQRLogin()
        await marcarEstado(.necesitaQR, marca: .xiaomi)
        return .necesitaQR(contenido: contenido)
    }

    /// Xiaomi, paso 2: espera a que Mi Home confirme el QR escaneado.
    public func completarQRXiaomi() async throws -> PasoConexion {
        guard let proveedor = proveedoresEnCurso[.xiaomi] as? XiaomiProvider else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .xiaomi,
                detalle: "Vuelve a pedir el código QR de Xiaomi o entra con usuario y contraseña.")
        }
        try await proveedor.completarLoginQR()
        return try await adoptar(proveedor, marca: .xiaomi)
    }

    /// Ring: correo y contraseña; si Ring exige verificación, devuelve el
    /// paso del código y la pantalla reintenta con él. La contraseña no
    /// se guarda en ningún sitio.
    public func conectarRing(
        correo: String, contrasena: String, codigo: String? = nil
    ) async throws -> PasoConexion {
        let proveedor = try FabricaProveedores.construirRingParaLogin(
            correo: correo.trimmingCharacters(in: .whitespaces),
            almacen: almacen)
        proveedoresEnCurso[.ring] = proveedor
        do {
            try await proveedor.login(
                username: correo.trimmingCharacters(in: .whitespaces),
                password: contrasena,
                code: codigo?.trimmingCharacters(in: .whitespaces))
        } catch RingError.necesitaCodigoVerificacion {
            await marcarEstado(.necesitaCodigo, marca: .ring)
            return .necesitaCodigo(detalle:
                "Ring ha enviado un código de verificación. Introdúcelo "
                + "junto a tu contraseña para terminar de conectar.")
        }
        return try await adoptar(proveedor, marca: .ring)
    }

    /// SmartThings, paso 1: guarda las claves y da la URL de autorización
    /// para abrir en el navegador. El secreto vacío conserva el guardado.
    public func conectarSmartThings(
        idCliente: String, secretoCliente: String, urlRedireccion: String
    ) async throws -> PasoConexion {
        let anteriores = try? almacen.leerCodable(
            CredencialesSmartThings.self, marca: .smartThings,
            nombre: GuardadoProveedor.credenciales)
        let credenciales = CredencialesSmartThings(
            idCliente: idCliente.trimmingCharacters(in: .whitespaces),
            secretoCliente: secretoCliente.isEmpty
                ? (anteriores?.secretoCliente ?? "") : secretoCliente,
            urlRedireccion: urlRedireccion.trimmingCharacters(in: .whitespaces))
        guard credenciales.estaCompleta else {
            return .necesitaClaves(detalle:
                "SmartThings aún no se puede conectar desde House "
                + "Control: falta la identidad de aplicación que "
                + "Samsung exige a terceros y no tienes que conseguir "
                + "nada. Cuando esté, entrarás con tu cuenta Samsung "
                + "en la página oficial, como en su app.")
        }
        try almacen.guardarCodable(
            credenciales, marca: .smartThings,
            nombre: GuardadoProveedor.credenciales)
        let proveedor = try FabricaProveedores.construir(
            marca: .smartThings, almacen: almacen) as! SmartThingsProvider
        proveedoresEnCurso[.smartThings] = proveedor
        do {
            try await proveedor.connect()
            return try await adoptar(proveedor, marca: .smartThings)
        } catch SmartThingsError.necesitaAutorizacion {
            let estado = UUID().uuidString
            estadoOAuthEnCurso = estado
            await marcarEstado(.necesitaCodigo, marca: .smartThings)
            return .necesitaAutorizacion(
                url: await proveedor.authorizationURL(state: estado))
        }
    }

    /// SmartThings, paso 2: código de autorización, o la URL completa a la
    /// que Samsung redirigió (se extrae el código y se comprueba el estado).
    public func confirmarAutorizacionSmartThings(
        _ codigoOURL: String
    ) async throws -> PasoConexion {
        guard let proveedor = proveedoresEnCurso[.smartThings]
                as? SmartThingsProvider else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .smartThings,
                detalle: "Vuelve a abrir la autorización de SmartThings.")
        }
        var codigo = codigoOURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let componentes = URLComponents(string: codigo),
           let items = componentes.queryItems,
           let deURL = items.first(where: { $0.name == "code" })?.value {
            if let estado = items.first(where: { $0.name == "state" })?.value,
               let esperado = estadoOAuthEnCurso, estado != esperado {
                throw ProveedorNoConfigurado.faltaSesion(
                    marca: .smartThings,
                    detalle: "Esa autorización no corresponde a la que se "
                        + "abrió aquí. Vuelve a autorizar SmartThings.")
            }
            codigo = deURL
        }
        try await proveedor.completarAutorizacion(codigo: codigo)
        estadoOAuthEnCurso = nil
        return try await adoptar(proveedor, marca: .smartThings)
    }

    /// Vuelta de la autorización en el navegador: la página oficial de
    /// Aqara o Samsung redirige a `housecontrol://aqara?code=…&state=…`
    /// o `housecontrol://smartthings?code=…&state=…` y el sistema abre
    /// House Control con esa URL. Aquí se completa el paso sin que la
    /// persona tenga que copiar ni pegar el código; pegar la URL en la
    /// pantalla sigue como alternativa si la URI registrada es otra.
    /// Devuelve true si la URL era un retorno OAuth (aunque falle, el
    /// estado de la marca dice qué pasó); false si no es para nosotros.
    @discardableResult
    public func procesarRetornoOAuth(_ url: URL) async -> Bool {
        guard url.scheme == "housecontrol" else { return false }
        switch url.host {
        case "aqara":
            do {
                _ = try await confirmarCodigoAqara(url.absoluteString)
            } catch {
                await marcarEstado(
                    .error(CoordinadorAutoconexion.mensajeHumano(error)),
                    marca: .aqara)
            }
            return true
        case "smartthings":
            do {
                _ = try await confirmarAutorizacionSmartThings(url.absoluteString)
            } catch {
                await marcarEstado(
                    .error(CoordinadorAutoconexion.mensajeHumano(error)),
                    marca: .smartThings)
            }
            return true
        default:
            return false
        }
    }

    /// 4HEAT: usuario y contraseña, como la app oficial. El identificador
    /// de la estufa y su PIN son opcionales, solo si no aparece al conectar.
    /// Contraseña o PIN vacíos conservan los ya guardados.
    public func conectarCuatroHeat(
        usuario: String, contrasena: String,
        idDispositivo: String, pin: String
    ) async throws -> PasoConexion {
        let anteriores = try? almacen.leerCodable(
            CredencialesCuatroHeat.self, marca: .fourHeat,
            nombre: GuardadoProveedor.credenciales)
        var ids = anteriores?.idsDispositivos ?? []
        var pines = anteriores?.pines ?? [:]
        let id = idDispositivo.trimmingCharacters(in: .whitespaces)
        if !id.isEmpty {
            if !ids.contains(id) { ids.append(id) }
            if !pin.isEmpty { pines[id] = pin }
        }
        let credenciales = CredencialesCuatroHeat(
            usuario: usuario.trimmingCharacters(in: .whitespaces),
            contrasena: contrasena.isEmpty
                ? (anteriores?.contrasena ?? "") : contrasena,
            idsDispositivos: ids, pines: pines)
        guard !credenciales.usuario.isEmpty, !credenciales.contrasena.isEmpty else {
            return .necesitaClaves(detalle:
                "4HEAT necesita el usuario y la contraseña de tu cuenta.")
        }
        try almacen.guardarCodable(
            credenciales, marca: .fourHeat,
            nombre: GuardadoProveedor.credenciales)
        let proveedor = try FabricaProveedores.construir(
            marca: .fourHeat, almacen: almacen) as! FourHeatProvider
        proveedoresEnCurso[.fourHeat] = proveedor
        try await proveedor.connect()
        return try await adoptar(proveedor, marca: .fourHeat)
    }

    /// Ariston NET: usuario y contraseña. La contraseña vacía conserva la
    /// ya guardada.
    public func conectarAriston(
        usuario: String, contrasena: String
    ) async throws -> PasoConexion {
        let anteriores = try? almacen.leerCodable(
            CredencialesAriston.self, marca: .aristonNet,
            nombre: GuardadoProveedor.credenciales)
        let credenciales = CredencialesAriston(
            usuario: usuario.trimmingCharacters(in: .whitespaces),
            contrasena: contrasena.isEmpty
                ? (anteriores?.contrasena ?? "") : contrasena)
        guard !credenciales.usuario.isEmpty, !credenciales.contrasena.isEmpty else {
            return .necesitaClaves(detalle:
                "Ariston NET necesita el usuario y la contraseña de tu cuenta.")
        }
        try almacen.guardarCodable(
            credenciales, marca: .aristonNet,
            nombre: GuardadoProveedor.credenciales)
        let proveedor = try FabricaProveedores.construir(
            marca: .aristonNet, almacen: almacen) as! AristonNetProvider
        proveedoresEnCurso[.aristonNet] = proveedor
        try await proveedor.connect()
        return try await adoptar(proveedor, marca: .aristonNet)
    }
}

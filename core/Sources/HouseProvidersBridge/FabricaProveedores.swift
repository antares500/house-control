import Foundation
import HouseProviders

/// Construye el proveedor de cada marca restaurando credenciales y sesión
/// del almacén seguro, y deja los callbacks que guardan cada sesión nueva o
/// renovada en el mismo almacén. Si falta lo que solo la persona puede
/// aportar (claves, identidad, sesión inicial), lanza
/// `ProveedorNoConfigurado` antes de tocar la red: la marca queda en su
/// estado honesto y las demás conectan igual.
///
/// Tuya no se construye aquí: su sesión ya vive en HouseSmartLife y la
/// aplicación inyecta ese proveedor en el gestor.
public enum FabricaProveedores {
    /// Marcas que esta fábrica sabe construir, en el orden de las pantallas.
    public static let marcas: [ProviderID] = [
        .aqara, .tapo, .xiaomi, .ring, .smartThings, .fourHeat, .aristonNet,
    ]

    /// Intervalo de sondeo prudente por marca, en segundos. Aqara y
    /// SmartThings cuentan cuota mensual; Ariston bloquea la cuenta si se
    /// le pide demasiado; Tapo reutiliza su listado media hora.
    public static func intervaloSondeo(_ marca: ProviderID) -> TimeInterval {
        switch marca {
        case .aqara, .smartThings, .aristonNet: return 300
        case .tapo: return 900
        case .tuya: return 120
        case .xiaomi, .ring, .fourHeat: return 60
        }
    }

    /// Fuentes para el coordinador de autoconexión, sin Tuya.
    public static func fuentes() -> [FuenteMarca] {
        marcas.map { marca in
            FuenteMarca(marca: marca, intervaloSondeo: intervaloSondeo(marca)) { almacen in
                try construir(marca: marca, almacen: almacen)
            }
        }
    }

    /// Si hay algo guardado con lo que intentar conectar sin pedir nada.
    public static func estaConfigurada(
        _ marca: ProviderID, almacen: any AlmacenSeguro,
        identidadCuentaAqara: AqaraIdentidadCuenta? =
            AqaraIdentidadCuenta.desdeInfoPlist()
    ) -> Bool {
        switch marca {
        case .aqara:
            // Entrando con la cuenta (OAuth) puede no haber cuenta guardada:
            // basta la identidad que firma, como al construir el proveedor.
            if (try? almacen.leerCodable(
                CredencialesAqara.self, marca: marca,
                nombre: GuardadoProveedor.credenciales))?.identidadCompleta == true {
                return true
            }
            // Nube privada: sesión guardada e identidad (guardada por
            // la persona o inyectada en compilación) bastan para
            // reconectar sin pedir la contraseña otra vez.
            return identidadCuentaAqara(almacen, inyectada: identidadCuentaAqara) != nil
                && sesionCuentaAqara(almacen) != nil
        case .tapo:
            guard let credenciales = try? almacen.leerCodable(
                CredencialesTapo.self, marca: marca,
                nombre: GuardadoProveedor.credenciales) else { return false }
            return credenciales.tieneIdentidad
                && !credenciales.correo.isEmpty
                && !credenciales.contrasena.isEmpty
        case .xiaomi:
            guard let sesiones = try? almacen.leerCodable(
                [XiaomiSession].self, marca: marca,
                nombre: GuardadoProveedor.sesiones) else { return false }
            return !sesiones.isEmpty
        case .ring:
            guard let sesion = try? almacen.leerCodable(
                RingSession.self, marca: marca,
                nombre: GuardadoProveedor.sesion) else { return false }
            return !sesion.refreshToken.isEmpty
        case .smartThings:
            return (try? almacen.leerCodable(
                CredencialesSmartThings.self, marca: marca,
                nombre: GuardadoProveedor.credenciales))?.estaCompleta == true
        case .fourHeat, .aristonNet:
            return (try? almacen.leer(
                clave: almacen.claveDe(
                    marca: marca, nombre: GuardadoProveedor.credenciales))) != nil
        case .tuya:
            // La sesión de Tuya vive en HouseSmartLife, no en este almacén.
            return false
        }
    }

    public static func construir(
        marca: ProviderID, almacen: any AlmacenSeguro
    ) throws -> any DeviceProvider {
        switch marca {
        case .aqara: return try construirAqara(almacen)
        case .tapo: return try construirTapo(almacen)
        case .xiaomi: return construirXiaomi(almacen)
        case .ring: return try construirRing(almacen)
        case .smartThings: return try construirSmartThings(almacen)
        case .fourHeat: return try construirCuatroHeat(almacen)
        case .aristonNet: return try construirAriston(almacen)
        case .tuya:
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .tuya,
                detalle: "Tuya se conecta con usuario y contraseña de Smart Life o Tuya Smart, en su pantalla.")
        }
    }

    // MARK: - Cada marca

    /// Identidad de la nube privada de Aqara que manda: primero la
    /// guardada por la persona en el almacén seguro desde la
    /// pantalla; si no hay o está incompleta, la inyectada en
    /// compilación. Nunca un valor del repositorio.
    static func identidadCuentaAqara(
        _ almacen: any AlmacenSeguro,
        inyectada: AqaraIdentidadCuenta? = AqaraIdentidadCuenta.desdeInfoPlist()
    ) -> AqaraIdentidadCuenta? {
        if let guardada = try? almacen.leerCodable(
            IdentidadAqaraCuentaGuardada.self, marca: .aqara,
            nombre: GuardadoProveedor.identidadCuenta),
           let identidad = guardada.identidad() {
            return identidad
        }
        return inyectada?.completa == true ? inyectada : nil
    }

    /// Si la identidad privada que manda viene de lo guardado por la
    /// persona o de la compilación, sin revelar ningún valor.
    static func fuenteIdentidadCuentaAqara(
        _ almacen: any AlmacenSeguro,
        inyectada: AqaraIdentidadCuenta? = AqaraIdentidadCuenta.desdeInfoPlist()
    ) -> String {
        if let guardada = try? almacen.leerCodable(
            IdentidadAqaraCuentaGuardada.self, marca: .aqara,
            nombre: GuardadoProveedor.identidadCuenta),
           guardada.estaCompleta {
            return "guardada"
        }
        return inyectada?.completa == true ? "compilacion" : "ninguna"
    }

    /// Guarda la identidad privada aportada en pantalla. Los campos
    /// secretos vacíos conservan los ya guardados, para poder cambiar
    /// solo la región sin volver a pegar las claves. Devuelve si la
    /// identidad efectiva cambió: si cambió, la sesión privada
    /// anterior deja de valer y el gestor la invalida.
    @discardableResult
    static func guardarIdentidadCuentaAqara(
        _ nueva: IdentidadAqaraCuentaGuardada,
        almacen: any AlmacenSeguro
    ) throws -> Bool {
        let anterior = try? almacen.leerCodable(
            IdentidadAqaraCuentaGuardada.self, marca: .aqara,
            nombre: GuardadoProveedor.identidadCuenta)
        var fusionada = nueva
        if fusionada.appId.trimmingCharacters(in: .whitespaces).isEmpty {
            fusionada.appId = anterior?.appId ?? ""
        }
        if fusionada.appKey.trimmingCharacters(in: .whitespaces).isEmpty {
            fusionada.appKey = anterior?.appKey ?? ""
        }
        if fusionada.clavePublicaRSA.filter({ !$0.isWhitespace }).isEmpty {
            fusionada.clavePublicaRSA = anterior?.clavePublicaRSA ?? ""
        }
        guard fusionada.estaCompleta else {
            throw ProveedorNoConfigurado.faltaIdentidad(
                marca: .aqara,
                detalle: "La identidad de aplicación de Aqara está "
                    + "incompleta: hacen falta appId, appKey, región, "
                    + "host https y clave pública RSA. Sin ella no se "
                    + "envía tu contraseña a Aqara.")
        }
        let cambio = anterior?.identidad() != fusionada.identidad()
        try almacen.guardarCodable(
            fusionada, marca: .aqara,
            nombre: GuardadoProveedor.identidadCuenta)
        return cambio
    }

    /// Borra la identidad privada guardada. Si la compilación trae
    /// una inyectada, esa vuelve a mandar y la pantalla lo dice.
    static func borrarIdentidadCuentaAqara(_ almacen: any AlmacenSeguro) throws {
        try almacen.borrar(clave: almacen.claveDe(
            marca: .aqara, nombre: GuardadoProveedor.identidadCuenta))
    }

    /// Sesión guardada de la nube privada de Aqara, si la hay.
    static func sesionCuentaAqara(
        _ almacen: any AlmacenSeguro
    ) -> SesionAqaraCuentaGuardada? {
        try? almacen.leerCodable(
            SesionAqaraCuentaGuardada.self, marca: .aqara,
            nombre: GuardadoProveedor.sesionCuenta)
    }

    /// Guarda o borra la sesión de la nube privada según avise su
    /// proveedor, con la cuenta a la que pertenece. La contraseña
    /// nunca se guarda.
    static func guardarSesionCuentaAqara(
        _ sesion: AqaraSesionCuenta?, cuenta: String,
        almacen: any AlmacenSeguro
    ) {
        if let sesion {
            try? almacen.guardarCodable(
                SesionAqaraCuentaGuardada(cuenta: cuenta, sesion: sesion),
                marca: .aqara, nombre: GuardadoProveedor.sesionCuenta)
        } else {
            try? almacen.borrar(clave: almacen.claveDe(
                marca: .aqara, nombre: GuardadoProveedor.sesionCuenta))
        }
    }

    /// Autoconexión Aqara: si hay sesión de la nube privada guardada y
    /// identidad (guardada en pantalla o inyectada), esa vía manda
    /// (fue la última elegida al entrar con usuario y contraseña;
    /// conectar por la Open API la borra). Sin ella, la Open API.
    static func construirAqara(
        _ almacen: any AlmacenSeguro,
        identidadCuenta: AqaraIdentidadCuenta? =
            AqaraIdentidadCuenta.desdeInfoPlist()
    ) throws -> any DeviceProvider {
        if let identidadCuenta = identidadCuentaAqara(
                almacen, inyectada: identidadCuenta),
           let guardada = sesionCuentaAqara(almacen) {
            return AqaraCuentaProvider(
                cuenta: guardada.cuenta, contrasena: "",
                identidad: identidadCuenta, sesion: guardada.sesion,
                onSesion: { nueva in
                    guardarSesionCuentaAqara(
                        nueva, cuenta: guardada.cuenta, almacen: almacen)
                })
        }
        return try construirAqaraOpenAPI(almacen)
    }

    /// Solo la vía Open API, para las pantallas que la conectan: la
    /// autoconexión puede devolver la nube privada y no debe colarse
    /// en un paso guiado de código u OAuth.
    static func construirAqaraOpenAPI(
        _ almacen: any AlmacenSeguro
    ) throws -> AqaraProvider {
        guard let credenciales = try almacen.leerCodable(
            CredencialesAqara.self, marca: .aqara,
            nombre: GuardadoProveedor.credenciales),
              credenciales.identidadCompleta else {
            throw ProveedorNoConfigurado.faltanClaves(
                marca: .aqara,
                detalle: "Aqara necesita las claves de tu proyecto en la "
                    + "plataforma de Aqara (appId, keyId y appKey) y la "
                    + "cuenta que recibirá el código.")
        }
        let sesion = try almacen.leerCodable(
            AqaraSession.self, marca: .aqara, nombre: GuardadoProveedor.sesion)
        var configuracion = AqaraConfiguration(
            appId: credenciales.appId,
            keyId: credenciales.keyId,
            appKey: credenciales.appKey,
            account: credenciales.cuenta)
        if !credenciales.urlBase.isEmpty, let url = URL(string: credenciales.urlBase) {
            configuracion.baseURL = url
        }
        return AqaraProvider(
            configuration: configuracion,
            session: sesion,
            onSessionUpdated: { nueva in
                guardar(nueva, marca: .aqara, almacen: almacen)
            })
    }

    private static func construirTapo(
        _ almacen: any AlmacenSeguro
    ) throws -> TapoProvider {
        guard let credenciales = try almacen.leerCodable(
            CredencialesTapo.self, marca: .tapo,
            nombre: GuardadoProveedor.credenciales),
              !credenciales.correo.isEmpty,
              !credenciales.contrasena.isEmpty else {
            throw ProveedorNoConfigurado.faltanClaves(
                marca: .tapo,
                detalle: "Tapo necesita el correo y la contraseña de tu "
                    + "cuenta TP-Link.")
        }
        var identidades: [TapoCloud: TapoAppIdentity] = [:]
        for nube in TapoCloud.allCases {
            if let guardada = credenciales.identidades[nube.rawValue],
               let identidad = guardada.identidad() {
                identidades[nube] = identidad
            }
        }
        guard !identidades.isEmpty else {
            throw ProveedorNoConfigurado.faltaIdentidad(
                marca: .tapo,
                detalle: "Sin una identidad de aplicación válida, TP-Link "
                    + "rechaza el inicio de sesión. Esa identidad no va en "
                    + "el código de House Control: pégala en la pantalla de "
                    + "Tapo desde tu configuración privada, o la marca "
                    + "queda sin conectar.")
        }
        // El identificador de terminal es estable: cambiarlo en cada
        // arranque dispara MFA y bloqueos de TP-Link.
        var idTerminal = try almacen.leerTexto(
            marca: .tapo, nombre: GuardadoProveedor.idTerminal)
        if idTerminal?.isEmpty ?? true {
            idTerminal = UUID().uuidString.lowercased()
            try almacen.guardarTexto(
                idTerminal!, marca: .tapo, nombre: GuardadoProveedor.idTerminal)
        }
        let sesiones = try almacen.leerCodable(
            [TapoSession].self, marca: .tapo,
            nombre: GuardadoProveedor.sesiones) ?? []
        return TapoProvider(
            email: credenciales.correo,
            password: credenciales.contrasena,
            terminalUUID: idTerminal!,
            identities: identidades,
            initialSessions: sesiones,
            onSessionUpdated: { sesion in
                // Cada nube renueva por su lado: se fusiona con lo guardado
                // sin pisar la sesión de la otra nube.
                candadoSesionesTapo.lock()
                defer { candadoSesionesTapo.unlock() }
                var guardadas: [TapoSession] = []
                if let leidas = try? almacen.leerCodable(
                    [TapoSession].self, marca: .tapo,
                    nombre: GuardadoProveedor.sesiones) {
                    guardadas = leidas
                }
                guardadas.removeAll { $0.cloud == sesion.cloud }
                guardadas.append(sesion)
                try? almacen.guardarCodable(
                    guardadas, marca: .tapo, nombre: GuardadoProveedor.sesiones)
            })
    }

    private static let candadoSesionesTapo = NSLock()

    private static func construirXiaomi(
        _ almacen: any AlmacenSeguro
    ) -> XiaomiProvider {
        var credenciales = CredencialesXiaomi()
        if let leidas = try? almacen.leerCodable(
            CredencialesXiaomi.self, marca: .xiaomi,
            nombre: GuardadoProveedor.credenciales) {
            credenciales = leidas
        }
        var sesiones: [XiaomiSession] = []
        if let leidas = try? almacen.leerCodable(
            [XiaomiSession].self, marca: .xiaomi,
            nombre: GuardadoProveedor.sesiones) {
            sesiones = leidas
        }
        let configuracion = XiaomiConfiguration(
            identity: XiaomiClientIdentity(clientID: credenciales.idCliente),
            regions: credenciales.regiones.isEmpty ? [.europa] : credenciales.regiones,
            searchAllRegions: credenciales.buscarTodasLasRegiones)
        return XiaomiProvider(
            configuration: configuracion,
            sessions: sesiones,
            onSessionsUpdated: { nuevas in
                if nuevas.isEmpty {
                    try? almacen.borrar(clave: almacen.claveDe(
                        marca: .xiaomi, nombre: GuardadoProveedor.sesiones))
                } else {
                    try? almacen.guardarCodable(
                        nuevas, marca: .xiaomi,
                        nombre: GuardadoProveedor.sesiones)
                }
            })
    }

    private static func construirRing(
        _ almacen: any AlmacenSeguro
    ) throws -> RingProvider {
        let sesion = try almacen.leerCodable(
            RingSession.self, marca: .ring, nombre: GuardadoProveedor.sesion)
        let credenciales = try almacen.leerCodable(
            CredencialesRing.self, marca: .ring,
            nombre: GuardadoProveedor.credenciales)
        guard let idHardware = sesion?.hardwareID ?? credenciales?.idHardware,
              !idHardware.isEmpty else {
            throw ProveedorNoConfigurado.faltaSesion(
                marca: .ring,
                detalle: "Ring se conecta con tu correo y contraseña; si "
                    + "la cuenta lo exige, pedirá un código de verificación.")
        }
        return RingProvider(
            refreshToken: sesion?.refreshToken,
            hardwareID: idHardware,
            onSessionUpdated: { nueva in
                guardar(nueva, marca: .ring, almacen: almacen)
            })
    }

    /// Ring para el login guiado: crea y guarda el identificador de
    /// hardware estable la primera vez, antes de pedir la contraseña.
    public static func construirRingParaLogin(
        correo: String, almacen: any AlmacenSeguro
    ) throws -> RingProvider {
        var credenciales = try almacen.leerCodable(
            CredencialesRing.self, marca: .ring,
            nombre: GuardadoProveedor.credenciales)
        if credenciales == nil || credenciales!.idHardware.isEmpty {
            credenciales = CredencialesRing(
                correo: correo, idHardware: UUID().uuidString)
        } else {
            credenciales!.correo = correo
        }
        try almacen.guardarCodable(
            credenciales!, marca: .ring, nombre: GuardadoProveedor.credenciales)
        let sesion = try almacen.leerCodable(
            RingSession.self, marca: .ring, nombre: GuardadoProveedor.sesion)
        return RingProvider(
            refreshToken: sesion?.refreshToken,
            hardwareID: credenciales!.idHardware,
            onSessionUpdated: { nueva in
                guardar(nueva, marca: .ring, almacen: almacen)
            })
    }

    private static func construirSmartThings(
        _ almacen: any AlmacenSeguro
    ) throws -> SmartThingsProvider {
        guard let credenciales = try almacen.leerCodable(
            CredencialesSmartThings.self, marca: .smartThings,
            nombre: GuardadoProveedor.credenciales),
              credenciales.estaCompleta else {
            throw ProveedorNoConfigurado.faltanClaves(
                marca: .smartThings,
                detalle: "SmartThings necesita tu aplicación de acceso "
                    + "propia: pega su clientId, su clientSecret y la URI "
                    + "de redirección registrada en ella.")
        }
        let sesion = try almacen.leerCodable(
            SmartThingsSession.self, marca: .smartThings,
            nombre: GuardadoProveedor.sesion)
        return SmartThingsProvider(
            configuration: SmartThingsConfiguration(
                clientID: credenciales.idCliente,
                clientSecret: credenciales.secretoCliente,
                redirectURI: credenciales.urlRedireccion),
            session: sesion,
            onSessionUpdated: { nueva in
                guardar(nueva, marca: .smartThings, almacen: almacen)
            })
    }

    private static func construirCuatroHeat(
        _ almacen: any AlmacenSeguro
    ) throws -> FourHeatProvider {
        guard let credenciales = try almacen.leerCodable(
            CredencialesCuatroHeat.self, marca: .fourHeat,
            nombre: GuardadoProveedor.credenciales),
              !credenciales.usuario.isEmpty,
              !credenciales.contrasena.isEmpty else {
            throw ProveedorNoConfigurado.faltanClaves(
                marca: .fourHeat,
                detalle: "4HEAT necesita el usuario y la contraseña de tu "
                    + "cuenta, como en la aplicación oficial.")
        }
        let sesion = try almacen.leerCodable(
            FourHeatSession.self, marca: .fourHeat,
            nombre: GuardadoProveedor.sesion)
        return FourHeatProvider(
            configuration: FourHeatConfiguration(
                username: credenciales.usuario,
                password: credenciales.contrasena,
                deviceIDs: credenciales.idsDispositivos,
                pairingPINs: credenciales.pines),
            session: sesion,
            onSessionUpdated: { nueva in
                guardar(nueva, marca: .fourHeat, almacen: almacen)
            })
    }

    private static func construirAriston(
        _ almacen: any AlmacenSeguro
    ) throws -> AristonNetProvider {
        guard let credenciales = try almacen.leerCodable(
            CredencialesAriston.self, marca: .aristonNet,
            nombre: GuardadoProveedor.credenciales),
              !credenciales.usuario.isEmpty,
              !credenciales.contrasena.isEmpty else {
            throw ProveedorNoConfigurado.faltanClaves(
                marca: .aristonNet,
                detalle: "Ariston NET necesita el usuario y la contraseña "
                    + "de tu cuenta.")
        }
        let sesion = try almacen.leerCodable(
            AristonSession.self, marca: .aristonNet,
            nombre: GuardadoProveedor.sesion)
        return AristonNetProvider(
            username: credenciales.usuario,
            password: credenciales.contrasena,
            session: sesion,
            onSessionUpdated: { nueva in
                guardar(nueva, marca: .aristonNet, almacen: almacen)
            })
    }

    /// Guarda o borra la sesión de una marca según avise su proveedor.
    private static func guardar<T: Codable>(
        _ sesion: T?, marca: ProviderID, almacen: any AlmacenSeguro
    ) {
        if let sesion {
            try? almacen.guardarCodable(
                sesion, marca: marca, nombre: GuardadoProveedor.sesion)
        } else {
            try? almacen.borrar(clave: almacen.claveDe(
                marca: marca, nombre: GuardadoProveedor.sesion))
        }
    }
}

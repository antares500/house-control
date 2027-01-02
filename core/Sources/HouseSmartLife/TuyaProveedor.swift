import Foundation
import HouseCore
import HouseProviders

// Tuya generalizado al modelo común de HouseProviders, reutilizando la
// sesión que ya vive en HouseSmartLife: usuario y contraseña (vía
// principal), QR de Smart Life o proyecto Tuya Cloud avanzado, lo que
// esté activo. No hay segundo login, no se duplica
// el servicio del hub (Smart Life ya entra como nube enlazada) y el
// proveedor alimenta el listado unificado, las casas multifabricante y
// las acciones por capacidad.
//
// Canales e hijos: una regleta o un interruptor múltiple declara
// switch_1, switch_2…; el padre conserva todas sus capacidades y cada
// canal nace además como hijo propio («padre#switch_2») cuando hay más
// de un canal. Un enchufe de un solo canal no se duplica. Los hijos de
// pasarela que ya vienen como dispositivos conservan su parentID.
//
// Energía y sensores salen de los descriptores de la especificación
// cuando la ruta los lee (Smart Life) y de la inferencia semántica
// cuando no (proyecto Tuya Cloud): lo desconocido queda en solo lectura
// y nunca se inventa un comando. El histórico es local: muestras de
// energía y sensor registradas en memoria en cada descubrimiento o
// refresco, porque en el código no hay endpoint histórico de Tuya ni
// credenciales MQTT de la sesión QR; no se finge ninguna de las dos
// cosas. Las escenas Tap-to-Run no se presentan como automatizaciones
// del dispositivo.

/// Errores del proveedor Tuya con mensaje listo para la interfaz.
public enum ErrorProveedorTuya: Error, Equatable, LocalizedError, Sendable {
    /// Sin sesión: se entra con usuario y contraseña en su pantalla.
    case necesitaLogin
    /// Nombre anterior, conservado por compatibilidad; ya no se lanza.
    case necesitaQR
    case dispositivoNoEncontrado(String)
    /// La cuenta no devolvió estado para ese dispositivo al
    /// refrescar: el último dato conocido no es una lectura actual.
    case sinLectura(String)
    case accionNoDisponible(String)

    public var errorDescription: String? {
        switch self {
        case .necesitaLogin, .necesitaQR:
            return "Tuya se conecta con tu usuario y contraseña de "
                + "Smart Life o Tuya Smart, en su pantalla."
        case .dispositivoNoEncontrado(let id):
            return "No se encuentra el dispositivo \(id) en tu cuenta Tuya."
        case .sinLectura(let id):
            return "Tuya no ha devuelto el estado de \(id) al "
                + "refrescar; el último dato conocido no se da "
                + "por actual."
        case .accionNoDisponible(let detalle):
            return "Esa acción no está disponible en este dispositivo "
                + "Tuya: \(detalle)."
        }
    }
}

@MainActor
public final class ProveedorTuya: DeviceProvider {
    public var providerID: ProviderID { .tuya }

    private weak var plataforma: SmartLifePlatform?
    private var ultimoListado: [[String: Any]] = []
    private var ultimosDispositivos: [ProviderDevice] = []
    /// Muestras locales de histórico por «dispositivo|código».
    private var muestras: [String: [HistorySample]] = [:]
    private var unidadesHistorico: [String: String] = [:]
    /// Cambios de presencia observados localmente, por dispositivo.
    private var eventosPresencia: [String: [PresenceEvent]] = [:]
    private var presenciaAnterior: [String: Bool] = [:]

    public init(plataforma: SmartLifePlatform) {
        self.plataforma = plataforma
    }

    // MARK: - Conexión y descubrimiento

    public func connect() async throws {
        guard let plataforma, plataforma.nubeActiva != nil else {
            throw ErrorProveedorTuya.necesitaLogin
        }
        // Caducada solo bloquea si no queda otro backend activo (el
        // proyecto cloud avanzado sigue valiendo aunque la sesión muera).
        if plataforma.isSmartLifeExpired, plataforma.nubeActiva == nil {
            throw ErrorProveedorTuya.necesitaLogin
        }
    }

    public func discoverDevices() async throws -> [ProviderDevice] {
        guard let plataforma, let nube = plataforma.nubeActiva else {
            throw ErrorProveedorTuya.necesitaLogin
        }
        let listado = try await nube.listDevices()
        ultimoListado = listado
        let ids = listado.compactMap { $0["id"] as? String }
        let estados = ids.isEmpty ? [:] : try await nube.status(of: ids)
        let dispositivos = Self.dispositivos(
            desde: listado, estados: estados,
            descriptores: nube.descriptoresConocidos,
            rangos: nube.knownRanges, enums: nube.knownEnums)
        ultimosDispositivos = dispositivos
        registrarMuestras(dispositivos)
        return dispositivos
    }

    public func refresh(deviceIDs: [String]) async throws -> [ProviderDevice] {
        if deviceIDs.isEmpty || ultimoListado.isEmpty {
            return try await discoverDevices()
        }
        guard let plataforma, let nube = plataforma.nubeActiva else {
            throw ErrorProveedorTuya.necesitaLogin
        }
        // Los hijos de canal se refrescan desde su padre.
        let padres = Array(Set(deviceIDs.map { Self.padreDeCanal($0).padre }))
        let estados = try await nube.status(of: padres)
        // `status` omite en silencio los ids que la cuenta no
        // devuelve: sin esta comprobación el refresco reconstruía
        // el dispositivo desde el listado guardado y lo daba por
        // leído ahora, con su valor viejo como actual. Sin lectura
        // no hay refresco que dar por bueno, y el listado guardado
        // no se toca.
        if let sinLeer = Self.padresSinLectura(
            pedidos: padres, estados: estados).first {
            throw ErrorProveedorTuya.sinLectura(sinLeer)
        }
        var listado = ultimoListado
        for indice in listado.indices {
            guard let id = listado[indice]["id"] as? String,
                  let estado = estados[id] else { continue }
            listado[indice]["status"] = estado
            listado[indice]["codes"] = estado.compactMap {
                $0["code"] as? String
            }
        }
        ultimoListado = listado
        let todos = Self.dispositivos(
            desde: listado, estados: estados,
            descriptores: nube.descriptoresConocidos,
            rangos: nube.knownRanges, enums: nube.knownEnums)
        ultimosDispositivos = todos
        // Solo se registra histórico de lo leído en esta petición:
        // el resto se reconstruye desde el listado guardado y
        // registrarlo con la hora actual fingiría una muestra que
        // la cuenta no ha dado ahora (también en presencia).
        registrarMuestras(Self.soloLeidos(todos, estados: estados))
        // Lo pedido que ya no está en el listado (o un hijo de
        // canal que ya no existe) no vuelve como éxito vacío.
        let presentes = Set(todos.map(\.id))
        if let ausente = deviceIDs.first(
            where: { !presentes.contains($0) }) {
            throw ErrorProveedorTuya.dispositivoNoEncontrado(ausente)
        }
        let pedidos = Set(deviceIDs)
        return todos.filter { pedidos.contains($0.id) }
    }

    public func disconnect() async {
        // Solo memoria: cerrar la sesión de verdad es signOut de Smart
        // Life, que el gestor invoca por su cierre inyectado.
        ultimoListado = []
        ultimosDispositivos = []
    }

    public func videoURL(for deviceID: String) async throws -> URL? {
        guard let plataforma, let nube = plataforma.nubeActiva else {
            return nil
        }
        let padre = Self.padreDeCanal(deviceID).padre
        guard let texto = try await nube.streamURL(padre, type: "hls"),
              !texto.isEmpty else { return nil }
        // URL temporal: no se guarda ni se registra.
        return URL(string: texto)
    }

    // MARK: - Acciones

    public func perform(_ action: DeviceAction, on deviceID: String) async throws {
        guard let plataforma, let nube = plataforma.nubeActiva else {
            throw ErrorProveedorTuya.necesitaLogin
        }
        let (padre, codigoCanal) = Self.padreDeCanal(deviceID)
        await nube.prepare(padre)
        let codigos = nube.knownCodes[padre] ?? Set(
            ultimosDispositivos.first { $0.id == padre }?
                .capabilities.compactMap(\.code) ?? [])
        let descriptores = nube.descriptoresConocidos[padre] ?? []
        let comandos = try Self.comandos(
            accion: action, codigoCanal: codigoCanal,
            codigos: codigos, descriptores: descriptores)
        guard !comandos.isEmpty else {
            throw ErrorProveedorTuya.accionNoDisponible(
                "el dispositivo no declara esa función")
        }
        // Una escritura no se reintenta sola.
        try await nube.send(comandos, to: padre)
    }

    // MARK: - Histórico y presencia locales

    public func history(
        deviceID: String, code: String?, query: HistoryQuery
    ) async throws -> HistorySeries? {
        // El histórico local es del dispositivo entero (la energía
        // de una regleta es el total, no la de cada salida): pedirlo
        // desde un hijo de canal no atribuye el total a ese canal.
        guard Self.padreDeCanal(deviceID).codigoCanal == nil
        else { return nil }
        let padre = deviceID
        let codigo = code ?? codigoHistoricoPredeterminado(padre)
        guard let codigo else { return nil }
        let clave = "\(padre)|\(codigo)"
        let dentro = (muestras[clave] ?? []).filter {
            $0.date >= query.from && $0.date <= query.to
        }
        // Sin muestras en el periodo no hay serie que enseñar:
        // nil es «sin dato», no una gráfica vacía con la resolución
        // pedida como si la cuenta la hubiera dado.
        guard !dentro.isEmpty else { return nil }
        return HistorySeries(
            code: codigo, unit: unidadesHistorico[clave],
            resolution: query.resolution, samples: dentro)
    }

    public func presenceEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [PresenceEvent] {
        let padre = Self.padreDeCanal(deviceID).padre
        return (eventosPresencia[padre] ?? []).filter {
            $0.date >= query.from && $0.date <= query.to
        }
    }

    public func doorEvents(
        deviceID: String, query: HistoryQuery
    ) async throws -> [DoorEvent] { [] }

    public func deviceAutomations(
        deviceID: String
    ) async throws -> [DeviceAutomation] {
        // Las escenas Tap-to-Run no son automatizaciones del dispositivo.
        []
    }

    private func codigoHistoricoPredeterminado(_ id: String) -> String? {
        let prefijo = "\(id)|"
        let codigos = muestras.keys
            .filter { $0.hasPrefix(prefijo) }
            .map { String($0.dropFirst(prefijo.count)) }
        for preferido in ["add_ele", "cur_power", "temp_current",
                          "va_temperature", "humidity_value", "va_humidity"] {
            if codigos.contains(preferido) { return preferido }
        }
        return codigos.sorted().first
    }

    /// Dispositivos cuyo estado vino en esta respuesta (los hijos
    /// de canal cuentan por su padre). Lo no leído no entra: su
    /// valor es el guardado, no una lectura de ahora.
    static func soloLeidos(
        _ dispositivos: [ProviderDevice],
        estados: [String: [[String: Any]]]
    ) -> [ProviderDevice] {
        dispositivos.filter {
            estados[padreDeCanal($0.id).padre] != nil
        }
    }

    /// Padres pedidos cuyo estado no vino en la respuesta, o vino
    /// sin ningún punto: no hubo lectura de ese dispositivo.
    static func padresSinLectura(
        pedidos: [String],
        estados: [String: [[String: Any]]]
    ) -> [String] {
        pedidos.filter { estados[$0]?.isEmpty != false }
    }

    /// Registra en memoria las muestras de energía y sensor de este
    /// descubrimiento o refresco, con tope por serie.
    private func registrarMuestras(_ dispositivos: [ProviderDevice]) {
        let ahora = Date()
        for dispositivo in dispositivos where dispositivo.parentID == nil
            || !dispositivo.id.contains("#") {
            for capacidad in dispositivo.capabilities {
                let codigo: String?
                let valor: Double?
                let unidad: String?
                switch capacidad {
                case .energy(let c, _, let v, let u):
                    codigo = c; valor = v; unidad = u
                case .temperature(let c, let v, let u):
                    codigo = c; valor = v; unidad = u
                case .humidity(let c, let v):
                    codigo = c; valor = v; unidad = nil
                case .sensor(let c, let v, let u):
                    codigo = c; valor = v; unidad = u
                case .presence(let estado):
                    if let ocupado = estado.occupied,
                       presenciaAnterior[dispositivo.id] != ocupado {
                        presenciaAnterior[dispositivo.id] = ocupado
                        eventosPresencia[dispositivo.id, default: []]
                            .append(PresenceEvent(
                                date: ahora, occupied: ocupado))
                        if eventosPresencia[dispositivo.id]!.count > 1000 {
                            eventosPresencia[dispositivo.id]!
                                .removeFirst(
                                    eventosPresencia[dispositivo.id]!.count
                                        - 1000)
                        }
                    }
                    continue
                default:
                    continue
                }
                guard let codigo, let valor else { continue }
                let clave = "\(dispositivo.id)|\(codigo)"
                // La unidad guardada es la declarada ahora; si el
                // punto deja de declararla, no se conserva la vieja.
                if let unidad, !unidad.isEmpty {
                    unidadesHistorico[clave] = unidad
                } else {
                    unidadesHistorico.removeValue(forKey: clave)
                }
                var serie = muestras[clave] ?? []
                // Sin duplicar la misma muestra en refrescos seguidos.
                if let ultima = serie.last,
                   ahora.timeIntervalSince(ultima.date) < 30,
                   ultima.value == valor {
                    continue
                }
                serie.append(HistorySample(date: ahora, value: valor))
                if serie.count > 10_000 {
                    serie.removeFirst(serie.count - 10_000)
                }
                muestras[clave] = serie
            }
        }
    }

    // MARK: - Construcción de dispositivos (pura, testeable)

    /// Listado y estado de Tuya a dispositivos del modelo común, con
    /// hijos de canal cuando hay más de un canal de encendido.
    static func dispositivos(
        desde listado: [[String: Any]],
        estados: [String: [[String: Any]]],
        descriptores: [String: [ProviderFunctionDescriptor]] = [:],
        rangos: [String: TuyaMapper.Ranges] = [:],
        enums: [String: TuyaMapper.Enums] = [:]
    ) -> [ProviderDevice] {
        var salida: [ProviderDevice] = []
        for entrada in listado {
            guard let id = entrada["id"] as? String else { continue }
            let estado = estados[id]
                ?? entrada["status"] as? [[String: Any]] ?? []
            let descriptoresDispositivo = descriptoresConValor(
                estado: estado,
                especificacion: descriptores[id] ?? [],
                rangos: rangos[id] ?? [:],
                enums: enums[id] ?? [:])
            var capacidades = ProviderCapabilityMapper.capabilities(
                from: descriptoresDispositivo)
            capacidades += capacidadesExtra(
                estado: estado, yaMapeadas: capacidades,
                descriptores: descriptoresDispositivo)
            capacidades += capacidadesHistoricoLocal(capacidades)
            let categoria = entrada["category"] as? String
            let nombre = entrada["name"] as? String ?? id
            let casa = textoNoVacio(entrada["home"] as? String)
            let habitacion = textoNoVacio(entrada["room"] as? String)
            let padrePasarela = textoNoVacio(entrada["parentId"] as? String)
            let enLinea = booleanoReal(entrada["online"])
            var crudo: [String: HouseProviders.JSONValue] = [
                "tipoPropio": .string(tipoPropio(
                    categoria: categoria,
                    codigos: Set(descriptoresDispositivo.map(\.code)))),
            ]
            if capacidades.contains(where: {
                if case .energyHistory = $0 { return true }
                if case .sensorHistory = $0 { return true }
                return false
            }) {
                crudo["historico"] = .string(
                    "local, desde que se abrió la aplicación")
            }
            if let sub = booleanoReal(entrada["sub"]) {
                crudo["sub"] = .bool(sub)
            }
            let padre = ProviderDevice(
                provider: .tuya, id: id, parentID: padrePasarela,
                name: nombre, homeName: casa, roomName: habitacion,
                category: textoNoVacio(categoria),
                productName: textoNoVacio(entrada["product"] as? String),
                isOnline: enLinea, capabilities: capacidades, raw: crudo)
            salida.append(padre)

            // Hijos de canal: solo si hay más de un canal, para no
            // duplicar el enchufe o interruptor simple.
            let canales = capacidades.compactMap { capacidad -> (String, Int, Bool?)? in
                if case .power(let codigo, let canal, let encendido)
                    = capacidad, let canal {
                    return (codigo, canal, encendido)
                }
                return nil
            }.sorted { $0.1 < $1.1 }
            if canales.count > 1 {
                for (codigo, canal, encendido) in canales {
                    // La cuenta atrás del canal (`countdown_n`) viaja
                    // con su hijo, con el rango y la unidad que el
                    // descriptor declare; sin declaración no aparece.
                    var capacidadesHijo: [Capability] = [
                        .power(code: codigo, channel: canal,
                               isOn: encendido),
                    ]
                    if let cuentaAtras = capacidades.first(where: {
                        $0.code == "countdown_\(canal)"
                    }) {
                        capacidadesHijo.append(cuentaAtras)
                    }
                    salida.append(ProviderDevice(
                        provider: .tuya,
                        id: "\(id)#\(codigo)",
                        parentID: id,
                        name: "\(nombre) · canal \(canal)",
                        homeName: casa, roomName: habitacion,
                        category: textoNoVacio(categoria),
                        productName: textoNoVacio(
                            entrada["product"] as? String),
                        isOnline: enLinea,
                        capabilities: capacidadesHijo,
                        raw: [
                            "tipoPropio": .string("canal"),
                            "codigo": .string(codigo),
                        ]))
                }
            }
        }
        return salida
    }

    /// Tipo propio seguro por categoría Tuya; si se duda, la categoría.
    static func tipoPropio(categoria: String?, codigos: Set<String>) -> String {
        switch categoria {
        case "cz": return "enchufe"
        case "kg": return "interruptor"
        case "pc": return "regleta"
        case "dj", "dd", "fwd", "xdd": return "luz"
        case "sp", "dghsxj", "sp_wnq", "spxj", "ipc": return "cámara"
        case "sd": return "aspiradora"
        case "wsdcg": return "sensor de temperatura y humedad"
        case "kt", "ktkzq", "infrared_ac": return "aire acondicionado"
        case "cl": return "cortina"
        case "ms": return "cerradura"
        case "mcs": return "contacto de puerta"
        case "pir": return "sensor de movimiento"
        case "ywbj": return "detector de humo"
        case "rqbj": return "detector de gas"
        case "sj": return "detector de agua"
        default:
            if codigos.contains("cur_power") || codigos.contains("add_ele") {
                return "enchufe con energía"
            }
            return categoria ?? "dispositivo"
        }
    }

    /// Sensores que el mapeador común no nombra: contacto, humo, gas,
    /// agua y movimiento con códigos propios de Tuya. Solo lectura.
    /// Además, grabación y patrulla de cámara: el mapeador común los
    /// resume en la capacidad de cámara/PTZ sin interruptor propio, así
    /// que aquí se ofrecen como controles genéricos escribibles solo si
    /// el descriptor los declara escribibles (o no hay descriptor y el
    /// código es semántico conocido, como ya acepta `comandos`).
    private static func capacidadesExtra(
        estado: [[String: Any]], yaMapeadas: [Capability],
        descriptores: [ProviderFunctionDescriptor] = []
    ) -> [Capability] {
        let yaCodigos = Set(yaMapeadas.compactMap(\.code))
        // Seguimiento por alias: si un alias consta escribible, el
        // interruptor agregado manda y un alias de solo lectura del
        // mismo seguimiento no lo tapa como dato; solo se rescata
        // cuando ninguno consta escribible.
        let codigosSeguimiento: Set<String> = [
            "motion_tracking", "human_tracking", "tracking_switch",
            "auto_tracking",
        ]
        let haySeguimientoEscribible = descriptores.contains {
            codigosSeguimiento.contains($0.code) && $0.writable
                && $0.type == .boolean
        }
        var salida: [Capability] = []
        for punto in estado {
            guard let codigo = punto["code"] as? String else { continue }
            // Grabación y patrulla pueden constar como código de la
            // capacidad agregada de cámara sin tener interruptor: no se
            // descartan por «ya mapeados». Tampoco los interruptores
            // de cámara agregados (privacidad, nocturna, movimiento y
            // seguimiento): si la especificación los declara de solo
            // lectura hay que rescatarlos como dato, porque el
            // mapeador común conserva solo el valor y pierde el
            // `writable` declarado.
            if yaCodigos.contains(codigo),
               codigo != "record_switch", codigo != "cruise_switch",
               codigo != "basic_private",
               codigo != "basic_nightvision",
               codigo != "motion_switch",
               codigo != "motion_tracking",
               codigo != "human_tracking",
               codigo != "tracking_switch",
               codigo != "auto_tracking" {
                continue
            }
            let valor = punto["value"]
            switch codigo {
            case "basic_nightvision":
                // Automática (0) o valor no conocido: el modelo
                // común solo sabe encendida/apagada y lo dejaba en
                // «sin dato» perdiendo el modo declarado. Se
                // conserva como dato de solo lectura con su valor
                // tal cual (la vista lo nombra); 1/2 ya van como
                // interruptor y no se duplican, salvo que la
                // especificación declare el punto de solo lectura:
                // entonces también 1/2 quedan como dato nombrado
                // («Apagada»/«Encendida»), no como interruptor que
                // al tocarlo escribiría contra lo declarado.
                let texto = (valor as? String)
                    ?? (valor as? NSNumber)?.stringValue
                let descriptorNocturna = descriptores.first {
                    $0.code == codigo
                }
                let soloLecturaDeclarada =
                    descriptorNocturna?.writable == false
                // Declarada entera/fault/raw ya va como genérica
                // del mapeador común: no duplicarla como enumerado.
                let tipoNoEnumerado = descriptorNocturna.map {
                    $0.type == .integer || $0.type == .fault
                        || $0.type == .raw
                } ?? false
                if let texto, !tipoNoEnumerado,
                   (texto != "1" && texto != "2")
                       || soloLecturaDeclarada {
                    salida.append(.genericEnum(
                        code: codigo, value: texto,
                        values: [], writable: false))
                }
            case "basic_private", "motion_switch":
                // Interruptor agregado en la capacidad de cámara:
                // solo se rescata si la especificación lo declara
                // de solo lectura, como dato legible con su papel.
                // Escribible o sin especificación (descriptor
                // inferido de código semántico conocido) sigue
                // como interruptor, sin duplicar. Declarado no
                // booleano ya va como genérico del mapeador común
                // con su tipo y valores: no rescatarlo encima
                // como booleano de solo lectura.
                if let descriptor = descriptores.first(where: {
                    $0.code == codigo
                }), descriptor.writable == false,
                   descriptor.type == .boolean {
                    salida.append(.genericBool(
                        code: codigo,
                        value: booleanoReal(valor),
                        writable: false))
                }
            case "motion_tracking", "human_tracking",
                 "tracking_switch", "auto_tracking":
                // Seguimiento agregado, con el código que declare
                // cada cámara: los alias de solo lectura se
                // rescatan igual que `motion_tracking`, como dato
                // con papel «Seguimiento», no como interruptor que
                // `comandos` rechazaría siempre. Si otro alias del
                // mismo seguimiento consta escribible, manda el
                // interruptor y no se rescata ninguno.
                if !haySeguimientoEscribible,
                   let descriptor = descriptores.first(where: {
                       $0.code == codigo
                   }), descriptor.writable == false,
                   descriptor.type == .boolean {
                    salida.append(.genericBool(
                        code: codigo,
                        value: booleanoReal(valor),
                        writable: false))
                }
            case "record_switch", "cruise_switch":
                let descriptor = descriptores.first {
                    $0.code == codigo
                }
                if codigo == "record_switch",
                   yaCodigos.contains(codigo),
                   let descriptor, descriptor.type != .boolean {
                    // El mapeador común ya lo emitió genérico con
                    // su tipo y valores declarados: no duplicarlo.
                    break
                }
                if let descriptor, descriptor.type != .boolean {
                    // Declarados como enumerado (modos de grabación
                    // o de patrulla) no son un sí/no: forzarlos a
                    // interruptor enseñaba «sin dato» y al tocarlo
                    // se enviaba un booleano a un punto enumerado.
                    // Como enumerado se ofrecen con los valores que
                    // la especificación declara (selector en la
                    // sección Cámara por su papel); sin valores
                    // declarados, o con otro tipo no booleano,
                    // quedan como dato de solo lectura tal cual.
                    let texto = (valor as? String)
                        ?? (valor as? NSNumber)?.stringValue
                    if descriptor.type == .enumeration {
                        salida.append(.genericEnum(
                            code: codigo, value: texto,
                            values: descriptor.values,
                            writable: descriptor.writable
                                && !descriptor.values.isEmpty))
                    } else {
                        salida.append(.genericEnum(
                            code: codigo, value: texto,
                            values: [], writable: false))
                    }
                } else {
                    salida.append(.genericBool(
                        code: codigo,
                        value: booleanoReal(valor),
                        writable: descriptor?.writable
                            ?? codigosEscribiblesConocidos
                                .contains(codigo)))
                }
            case "doorcontact_state", "door_state", "contact_state":
                salida.append(.sensor(
                    code: codigo,
                    value: valorSensor(
                        valor,
                        verdaderos: ["true", "open", "opened", "1"],
                        falsos: ["false", "closed", "close", "0"]),
                    unit: "contacto"))
            case "smoke_sensor_state", "smoke_state":
                salida.append(.sensor(
                    code: codigo,
                    value: valorSensor(
                        valor,
                        verdaderos: ["alarm", "smoke", "true", "1"],
                        falsos: ["false", "normal", "none",
                                 "no_alarm", "clear", "0"]),
                    unit: "humo"))
            case "gas_sensor_state", "gas_state":
                salida.append(.sensor(
                    code: codigo,
                    value: valorSensor(
                        valor,
                        verdaderos: ["alarm", "gas", "true", "1"],
                        falsos: ["false", "normal", "none",
                                 "no_alarm", "clear", "0"]),
                    unit: "gas"))
            case "water_sensor_state", "watersensor_state", "water_state":
                salida.append(.sensor(
                    code: codigo,
                    value: valorSensor(
                        valor,
                        verdaderos: ["alarm", "water", "true", "1"],
                        falsos: ["false", "normal", "none",
                                 "no_alarm", "clear", "0"]),
                    unit: "agua"))
            case "motion_state", "pir_state", "human_state":
                // pir/pir_state ya los mapea el común como presencia;
                // aquí solo llegan los códigos que él no conoce.
                if codigo != "pir_state" {
                    salida.append(.presence(PresenceState(
                        code: codigo,
                        occupied: valorSensor(
                            valor,
                            verdaderos: ["pir", "motion", "present",
                                         "true", "1"],
                            falsos: ["false", "none", "normal",
                                     "absent", "absence", "0"])
                            .map { $0 > 0 },
                        hasHistory: true)))
                }
            default:
                break
            }
        }
        return salida
    }

    /// Booleano de verdad, no un NSNumber 0/1 disfrazado por el puente
    /// de Foundation: en JSON de Tuya un 1 es un número, no un sí.
    private static func booleanoReal(_ valor: Any?) -> Bool? {
        guard let objeto = valor as? NSObject,
              CFGetTypeID(objeto) == CFBooleanGetTypeID() else {
            return nil
        }
        return objeto as? Bool
    }

    /// Solo los valores conocidos dicen algo: un texto no
    /// reconocido («unknown», un error, un enum nuevo) o un número
    /// fuera de 0/1 no es «cerrada/sin alarma/sin nadie», es sin
    /// dato. Antes todo lo no verdadero caía a 0 y fingía el
    /// estado seguro.
    private static func valorSensor(
        _ valor: Any?, verdaderos: [String], falsos: [String]
    ) -> Double? {
        if let booleano = booleanoReal(valor) { return booleano ? 1 : 0 }
        if let numero = valor as? NSNumber {
            if numero.doubleValue == 1 { return 1 }
            if numero.doubleValue == 0 { return 0 }
            return nil
        }
        if let texto = valor as? String {
            let clave = texto.lowercased()
            if verdaderos.contains(clave) { return 1 }
            if falsos.contains(clave) { return 0 }
        }
        return nil
    }

    /// Histórico local declarado solo donde hay magnitud que registrar.
    private static func capacidadesHistoricoLocal(
        _ capacidades: [Capability]
    ) -> [Capability] {
        var salida: [Capability] = []
        for capacidad in capacidades {
            switch capacidad {
            case .energy(let codigo, let magnitud, _, let unidad):
                // Histórico por periodo solo si el punto declara
                // unidad: sin ella una serie sería un número sin
                // significado y no se ofrece.
                if let unidad, !unidad.isEmpty {
                    salida.append(.energyHistory(EnergyHistoryState(
                        code: codigo, kinds: [magnitud],
                        resolutions: [])))
                }
            case .temperature(let codigo, _, let unidad):
                salida.append(.sensorHistory(SensorHistoryState(
                    code: codigo, kind: "temperatura",
                    unit: unidad, resolutions: [])))
            case .humidity(let codigo, _):
                salida.append(.sensorHistory(SensorHistoryState(
                    code: codigo, kind: "humedad", unit: nil,
                    resolutions: [])))
            case .sensor(let codigo, _, _)
                where ContactoPuertaVentana.esCodigo(codigo):
                // Contacto de puerta/ventana: sus muestras locales
                // (registradas al descubrir/sondear, con la hora de
                // observación) ya se guardan como las demás; sin
                // declarar el histórico no había gráfico del día
                // con intervalos apertura-cierre. 1 = abierta, que
                // es como lo mapea `capacidadesExtra`.
                salida.append(.sensorHistory(SensorHistoryState(
                    code: codigo, kind: "contacto", unit: nil,
                    resolutions: [])))
            default:
                break
            }
        }
        return salida
    }

    // MARK: - Descriptores con valor

    /// Descriptores de la especificación con el valor actual, o inferidos
    /// del estado cuando la ruta no lee especificación. Lo inferido solo
    /// es escribible en códigos semánticos conocidos.
    static func descriptoresConValor(
        estado: [[String: Any]],
        especificacion: [ProviderFunctionDescriptor],
        rangos: TuyaMapper.Ranges,
        enums: TuyaMapper.Enums
    ) -> [ProviderFunctionDescriptor] {
        var valores: [String: Any] = [:]
        for punto in estado {
            if let codigo = punto["code"] as? String {
                valores[codigo] = punto["value"]
            }
        }
        var porCodigo: [String: ProviderFunctionDescriptor] = [:]
        for var descriptor in especificacion {
            if descriptor.range == nil, let rango = rangos[descriptor.code] {
                descriptor.range = rango.0...rango.1
            }
            if descriptor.values.isEmpty,
               let valoresEnum = enums[descriptor.code] {
                descriptor.values = valoresEnum
            }
            descriptor.currentValue = valorJSON(
                codigo: descriptor.code, valor: valores[descriptor.code])
            porCodigo[descriptor.code] = descriptor
        }
        for punto in estado {
            guard let codigo = punto["code"] as? String,
                  porCodigo[codigo] == nil else { continue }
            porCodigo[codigo] = descriptorInferido(
                codigo: codigo, valor: punto["value"],
                rangos: rangos, enums: enums)
        }
        return porCodigo.values.sorted { $0.code < $1.code }
    }

    /// Códigos semánticos estándar escribibles sin especificación
    /// (proyecto cloud): solo booleanos y códigos cuyo valor no hay
    /// que inventar. Las sensibilidades de cámara
    /// (`motion_sensitivity`, `decibel_sensitivity`) no entran: son
    /// enumerados y sin valores declarados quedan en solo lectura
    /// legible, sin ofrecer un rango supuesto.
    private static let codigosEscribiblesConocidos: Set<String> = [
        "switch", "switch_led", "switch_power", "bright_value",
        "bright_value_v2", "temp_value", "temp_value_v2", "colour_data",
        "colour_data_v2", "work_mode", "temp_set", "mode",
        "fan_speed_enum", "windspeed", "switch_fan", "basic_private",
        "basic_nightvision", "motion_switch", "record_switch",
        "basic_flip", "basic_indicator", "decibel_switch",
        "ptz_control", "ptz_stop",
        "ptz_calibration", "cruise_switch", "motion_tracking",
        "human_tracking", "tracking_switch", "auto_tracking",
        "zoom_control", "zoom_stop", "ptz_preset",
        "percent_control", "position", "switch_lock", "power_go",
        "suction", "seek", "switch_charge", "sleep", "eco",
    ]

    private static func descriptorInferido(
        codigo: String, valor: Any?,
        rangos: TuyaMapper.Ranges, enums: TuyaMapper.Enums
    ) -> ProviderFunctionDescriptor {
        let escribible = codigosEscribiblesConocidos.contains(codigo)
            || canalDeCodigo(codigo) != nil
        var descriptor: ProviderFunctionDescriptor
        if let valoresEnum = enums[codigo] {
            descriptor = ProviderFunctionDescriptor(
                code: codigo, type: .enumeration, writable: escribible,
                values: valoresEnum)
        } else if booleanoReal(valor) != nil {
            descriptor = ProviderFunctionDescriptor(
                code: codigo, type: .boolean, writable: escribible)
        } else if valor is NSNumber {
            descriptor = ProviderFunctionDescriptor(
                code: codigo, type: .integer, writable: escribible)
        } else if valor is String {
            descriptor = ProviderFunctionDescriptor(
                code: codigo, type: .string, writable: escribible)
        } else {
            descriptor = ProviderFunctionDescriptor(
                code: codigo, type: .raw, writable: false)
        }
        if let rango = rangos[codigo] {
            descriptor.range = rango.0...rango.1
        }
        // Escalas y rangos habituales de Tuya solo donde el mapeo
        // existente ya los apoya; la especificación, si llega, manda.
        switch codigo {
        // Energía y clima sin especificación (proyecto cloud): ni
        // escala ni unidad se inventan. El valor crudo se enseña tal
        // cual y sin unidad; con especificación/schema mandan la
        // escala y la unidad que el punto declare.
        case "cur_power", "cur_voltage", "cur_current", "add_ele",
             "temp_current", "va_temperature", "humidity_value",
             "va_humidity", "humidity":
            break
        case "bright_value_v2":
            if descriptor.range == nil { descriptor.range = 10...1000 }
        case "bright_value":
            if descriptor.range == nil { descriptor.range = 10...255 }
        case "temp_value_v2":
            if descriptor.range == nil { descriptor.range = 0...1000 }
        case "temp_value":
            if descriptor.range == nil { descriptor.range = 0...255 }
        case "temp_set":
            if descriptor.range == nil { descriptor.range = 16...30 }
        default:
            break
        }
        descriptor.currentValue = valorJSON(codigo: codigo, valor: valor)
        return descriptor
    }

    /// Valor actual en JSON del modelo común, con dos traducciones de
    /// Tuya: el color llega como JSON h/s/v y pasa a «#rrggbb», y la
    /// visión nocturna llega como enum 0/1/2 y pasa a booleano.
    private static func valorJSON(
        codigo: String, valor: Any?
    ) -> HouseProviders.JSONValue? {
        guard let valor else { return nil }
        if ["colour_data", "colour_data_v2", "color_data"].contains(codigo),
           let texto = valor as? String,
           let hex = hexDesdeColorTuya(texto) {
            return .string(hex)
        }
        if codigo == "basic_nightvision" {
            let texto = (valor as? String)
                ?? (valor as? NSNumber)?.stringValue ?? ""
            // 0 automática, 1 apagada, 2 encendida. El modelo común
            // solo sabe encendida/apagada: la automática no se
            // enseña como encendida, queda sin valor («sin dato»)
            // y el modo se cambia en la app oficial; un valor no
            // conocido tampoco se traduce a un estado supuesto.
            switch texto {
            case "2": return .bool(true)
            case "1": return .bool(false)
            default: return nil
            }
        }
        if let booleano = booleanoReal(valor) { return .bool(booleano) }
        if let numero = valor as? NSNumber {
            return .number(numero.doubleValue)
        }
        if let texto = valor as? String { return .string(texto) }
        return nil
    }

    private static func hexDesdeColorTuya(_ texto: String) -> String? {
        guard let datos = texto.data(using: .utf8),
              let objeto = try? JSONSerialization.jsonObject(with: datos)
                as? [String: Any],
              let h = (objeto["h"] as? NSNumber)?.doubleValue,
              let s = (objeto["s"] as? NSNumber)?.doubleValue,
              let v = (objeto["v"] as? NSNumber)?.doubleValue else {
            return nil
        }
        let escala = max(s, v) > 255 ? 1000.0 : 255.0
        return hexHSV(
            h: h, s: max(0, min(1, s / escala)),
            v: max(0, min(1, v / escala)))
    }

    private static func hexHSV(h: Double, s: Double, v: Double) -> String {
        let c = v * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let rgb: (Double, Double, Double)
        switch h {
        case ..<60: rgb = (c, x, 0)
        case ..<120: rgb = (x, c, 0)
        case ..<180: rgb = (0, c, x)
        case ..<240: rgb = (0, x, c)
        case ..<300: rgb = (x, 0, c)
        default: rgb = (c, 0, x)
        }
        return String(
            format: "#%02x%02x%02x",
            Int(((rgb.0 + m) * 255).rounded()),
            Int(((rgb.1 + m) * 255).rounded()),
            Int(((rgb.2 + m) * 255).rounded()))
    }

    // MARK: - Comandos (puro, testeable)

    /// Padre y código de canal de un id hijo «padre#switch_2».
    static func padreDeCanal(
        _ id: String
    ) -> (padre: String, codigoCanal: String?) {
        guard let corte = id.lastIndex(of: "#") else { return (id, nil) }
        let codigo = String(id[id.index(after: corte)...])
        guard canalDeCodigo(codigo) != nil else { return (id, nil) }
        return (String(id[..<corte]), codigo)
    }

    private static func canalDeCodigo(_ codigo: String) -> Int? {
        guard codigo.hasPrefix("switch_") else { return nil }
        let sufijo = codigo.dropFirst("switch_".count)
        guard !sufijo.isEmpty, sufijo.allSatisfy(\.isNumber) else {
            return nil
        }
        return Int(sufijo)
    }

    /// Acción del modelo común a comandos Tuya. Solo se escribe lo que el
    /// dispositivo declara o un código semántico conocido; lo demás
    /// lanza error claro y no se envía nada.
    static func comandos(
        accion: DeviceAction, codigoCanal: String?,
        codigos: Set<String>,
        descriptores: [ProviderFunctionDescriptor] = []
    ) throws -> [[String: Any]] {
        func primero(_ candidatos: [String]) -> String? {
            candidatos.first { codigos.contains($0) }
        }
        func descriptor(_ codigo: String) -> ProviderFunctionDescriptor? {
            descriptores.first { $0.code == codigo }
        }
        // Solo bloquea lo que la especificación declara de solo
        // lectura: sin descriptor (proyecto cloud) el código
        // semántico conocido se sigue escribiendo como hasta ahora.
        func declaradoSoloLectura(_ codigo: String) -> Bool {
            descriptor(codigo)?.writable == false
        }
        // Declarado con otro tipo que booleano (enumerado de
        // modos, entero…): un booleano ahí es un payload contra
        // lo que la especificación declara, aunque el código se
        // llame interruptor. Sin descriptor no bloquea.
        func declaradoNoBooleano(_ codigo: String) -> Bool {
            if let tipo = descriptor(codigo)?.type {
                return tipo != .boolean
            }
            return false
        }
        func numeroCrudo(_ codigo: String, _ valor: Double) -> Int {
            let escala = descriptor(codigo)?.scale ?? 0
            return Int((valor * pow(10.0, Double(escala))).rounded())
        }
        func comando(_ codigo: String, _ valor: Any) -> [String: Any] {
            ["code": codigo, "value": valor]
        }

        switch accion {
        case .setPower(let canal, let encendido):
            let codigo: String?
            if let codigoCanal {
                // El canal del hijo («padre#switch_9») solo se
                // escribe si el padre lo declara: un hijo caducado
                // o de otra regleta no manda comandos a un punto
                // que este dispositivo no tiene.
                codigo = codigos.contains(codigoCanal)
                    ? codigoCanal : nil
            } else if let canal {
                codigo = primero(["switch_\(canal)"])
            } else {
                // Primer alias presente escribible y booleano: un
                // alias que solo informa o que declara otro tipo
                // no tapa a otro escribible del mismo dispositivo.
                let candidatos = [
                    "switch_led", "switch", "switch_power", "switch_1",
                    "power",
                ]
                codigo = candidatos.first {
                    codigos.contains($0) && !declaradoSoloLectura($0)
                        && !declaradoNoBooleano($0)
                } ?? primero(candidatos)
            }
            guard let codigo else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara interruptor")
            }
            // Declarado de solo lectura en la especificación no se
            // escribe, aunque el código sea semántico conocido; sin
            // especificación se sigue escribiendo como hasta ahora.
            guard !declaradoSoloLectura(codigo) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara interruptor escribible")
            }
            guard !declaradoNoBooleano(codigo) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara interruptor booleano")
            }
            return [comando(codigo, encendido)]
        case .setBrightness(let valor):
            guard let codigo = primero([
                "bright_value_v2", "bright_value",
            ]) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara brillo")
            }
            // El valor ya viene en el rango declarado de la capacidad.
            return [comando(codigo, numeroCrudo(codigo, valor))]
        case .setColorTemperature(let valor):
            guard let codigo = primero([
                "temp_value_v2", "temp_value",
            ]) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara temperatura de color")
            }
            var salida: [[String: Any]] = []
            if codigos.contains("work_mode") {
                salida.append(comando("work_mode", "white"))
            }
            salida.append(comando(codigo, numeroCrudo(codigo, valor)))
            return salida
        case .setColor(let hex):
            guard let codigo = primero([
                "colour_data_v2", "colour_data",
            ]) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara color")
            }
            guard let hsv = hsvDesdeHex(hex) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "color no válido")
            }
            let escala = codigo.hasSuffix("_v2") ? 1000.0 : 255.0
            var salida: [[String: Any]] = []
            if codigos.contains("work_mode") {
                salida.append(comando("work_mode", "colour"))
            }
            salida.append(comando(
                codigo,
                "{\"h\":\(Int(hsv.h.rounded())),"
                    + "\"s\":\(Int((hsv.s * escala).rounded())),"
                    + "\"v\":\(Int((hsv.v * escala).rounded()))}"))
            return salida
        case .setThermostatTarget(let valor):
            guard let codigo = primero([
                "temp_set", "target_temp", "target_temperature",
            ]) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara consigna")
            }
            return [comando(codigo, numeroCrudo(codigo, valor))]
        case .setThermostatMode(let modo):
            guard codigos.contains("mode") else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara modo")
            }
            let valores = descriptor("mode")?.values ?? []
            let traduccion = [
                "cool": "cold", "heat": "hot", "dry": "wet",
                "fan": "wind", "auto": "auto",
            ]
            let valor = valores.contains(modo)
                ? modo : (traduccion[modo] ?? modo)
            if !valores.isEmpty, !valores.contains(valor) {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "modo \(modo) no declarado")
            }
            return [comando("mode", valor)]
        case .setFanPower(let encendido):
            guard let codigo = primero(["switch_fan", "fan_power"]) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara ventilador")
            }
            return [comando(codigo, encendido)]
        case .setFanSpeed(let valor):
            if let codigo = primero(["fan_speed_enum", "windspeed"]) {
                let valores = descriptor(codigo)?.values ?? []
                let nombres = ["auto", "low", "mid", "high", "strong"]
                let indice = max(0, min(
                    nombres.count - 1, Int(valor.rounded())))
                let candidato = nombres[indice]
                let valorEnum = valores.contains(candidato)
                    ? candidato
                    : (valores.isEmpty ? candidato : valores[min(
                        indice, valores.count - 1)])
                return [comando(codigo, valorEnum)]
            }
            guard let codigo = primero(["fan_speed", "fan_speed_value"])
            else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara velocidad de ventilador")
            }
            return [comando(codigo, numeroCrudo(codigo, valor))]
        case .setCameraPrivacy(let privacidad):
            guard codigos.contains("basic_private"),
                  !declaradoSoloLectura("basic_private"),
                  !declaradoNoBooleano("basic_private") else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara privacidad de cámara booleana escribible")
            }
            return [comando("basic_private", privacidad)]
        case .setCameraNightVision(let encendida):
            guard codigos.contains("basic_nightvision"),
                  !declaradoSoloLectura("basic_nightvision") else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara visión nocturna escribible")
            }
            // Declarada booleana se escribe booleano; enumerada,
            // solo si el valor destino consta entre los
            // declarados (una nocturna solo automática/apagada
            // no recibe un «2» inventado); otro tipo declarado
            // no recibe ni booleano ni enumerado supuestos. Sin
            // descriptor manda el enumerado conocido 1/2.
            if let descriptor = descriptor("basic_nightvision") {
                switch descriptor.type {
                case .boolean:
                    return [comando("basic_nightvision", encendida)]
                case .enumeration, .string:
                    let destino = encendida ? "2" : "1"
                    if !descriptor.values.isEmpty,
                       !descriptor.values.contains(destino) {
                        throw ErrorProveedorTuya.accionNoDisponible(
                            "visión nocturna \(destino) no declarada")
                    }
                    return [comando("basic_nightvision", destino)]
                case .integer, .fault, .raw:
                    throw ErrorProveedorTuya.accionNoDisponible(
                        "no declara visión nocturna booleana ni enumerada")
                }
            }
            return [comando("basic_nightvision", encendida ? "2" : "1")]
        case .setCameraMotionDetection(let activa):
            guard codigos.contains("motion_switch"),
                  !declaradoSoloLectura("motion_switch"),
                  !declaradoNoBooleano("motion_switch") else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara detección de movimiento booleana escribible")
            }
            return [comando("motion_switch", activa)]
        case .ptzMove(let pan, let tilt, let zoom):
            // Zoom óptico si lo declara escribible; si no, giro en
            // 8 direcciones Tuya: 0 arriba, 1 arriba-derecha,
            // 2 derecha, 3 abajo-derecha, 4 abajo, 5 abajo-
            // izquierda, 6 izquierda, 7 arriba-izquierda. Lo
            // declarado de solo lectura no se escribe aunque el
            // código sea semántico conocido.
            if zoom != 0 {
                guard codigos.contains("zoom_control"),
                      !declaradoSoloLectura("zoom_control") else {
                    throw ErrorProveedorTuya.accionNoDisponible(
                        "no declara zoom escribible")
                }
                return [comando("zoom_control", zoom > 0 ? "1" : "0")]
            }
            guard pan != 0 || tilt != 0 else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "sin dirección PTZ")
            }
            guard codigos.contains("ptz_control"),
                  !declaradoSoloLectura("ptz_control") else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara PTZ escribible")
            }
            let direccion: String
            if pan != 0 && tilt != 0 {
                direccion = tilt > 0 ? (pan > 0 ? "1" : "7")
                                     : (pan > 0 ? "3" : "5")
            } else if abs(pan) >= abs(tilt) {
                direccion = pan >= 0 ? "2" : "6"
            } else {
                direccion = tilt >= 0 ? "0" : "4"
            }
            // Dirección fuera del enumerado declarado (p. ej.
            // inclinación en una cámara solo horizontal) no se
            // envía: la especificación manda sobre el código.
            if let valores = descriptor("ptz_control")?.values,
               !valores.isEmpty, !valores.contains(direccion) {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "dirección PTZ no declarada")
            }
            return [comando("ptz_control", direccion)]
        case .ptzGoToPreset(let id):
            if id == "calibrar" {
                guard codigos.contains("ptz_calibration"),
                      !declaradoSoloLectura("ptz_calibration"),
                      !declaradoNoBooleano("ptz_calibration") else {
                    throw ErrorProveedorTuya.accionNoDisponible(
                        "no declara calibración PTZ escribible")
                }
                return [comando("ptz_calibration", true)]
            }
            guard let codigo = [
                "ptz_preset", "preset_position", "cruise_point",
            ].first(where: {
                codigos.contains($0) && !declaradoSoloLectura($0)
            }) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara posiciones PTZ escribibles")
            }
            if let valores = descriptor(codigo)?.values,
               !valores.isEmpty, !valores.contains(id) {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "posición PTZ no declarada")
            }
            return [comando(codigo, id)]
        case .setCameraTracking(let activa):
            // El primer código de seguimiento presente que no esté
            // declarado de solo lectura: si el primero lo está y
            // otro alias consta escribible, se escribe ese.
            guard let codigo = [
                "motion_tracking", "human_tracking", "tracking_switch",
                "auto_tracking",
            ].first(where: {
                codigos.contains($0) && !declaradoSoloLectura($0)
                    && !declaradoNoBooleano($0)
            }) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara seguimiento booleano escribible")
            }
            return [comando(codigo, activa)]
        case .ptzStop:
            // Parada de giro y de zoom, cada una solo si consta y
            // no está declarada de solo lectura; una cámara solo
            // con zoom para con `zoom_stop` a secas.
            var comandos: [[String: Any]] = []
            if codigos.contains("ptz_stop"),
               !declaradoSoloLectura("ptz_stop"),
               !declaradoNoBooleano("ptz_stop") {
                comandos.append(comando("ptz_stop", true))
            }
            if codigos.contains("zoom_stop"),
               !declaradoSoloLectura("zoom_stop"),
               !declaradoNoBooleano("zoom_stop") {
                comandos.append(comando("zoom_stop", true))
            }
            guard !comandos.isEmpty else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara parada PTZ escribible")
            }
            return comandos
        case .setCoverPosition(let valor):
            guard let codigo = primero([
                "percent_control", "position", "curtain_position",
                "cover_position",
            ]) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara posición de persiana")
            }
            return [comando(codigo, numeroCrudo(codigo, valor))]
        case .setLock(let bloqueada):
            guard let codigo = primero([
                "switch_lock", "door_lock", "lock",
            ]), descriptor(codigo)?.writable == true
                || codigosEscribiblesConocidos.contains(codigo) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "no declara cerradura escribible")
            }
            return [comando(codigo, bloqueada)]
        case .genericBool(let codigo, let valor):
            guard escribible(codigo, codigos: codigos,
                       descriptores: descriptores) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "\(codigo) no es escribible")
            }
            // Un punto declarado con otro tipo (enumerado, entero…)
            // no recibe un booleano: sería un payload inventado
            // contra lo que la especificación declara.
            if let tipo = descriptor(codigo)?.type,
               tipo != .boolean {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "\(codigo) no es un interruptor declarado")
            }
            return [comando(codigo, valor)]
        case .genericNumber(let codigo, let valor):
            guard escribible(codigo, codigos: codigos,
                       descriptores: descriptores) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "\(codigo) no es escribible")
            }
            // Fuera del rango declarado no se escribe: la cuenta
            // atrás de un enchufe o una luz solo acepta los segundos
            // que su descriptor declara, ni uno más.
            if let rango = descriptor(codigo)?.scaledRange,
               !rango.contains(valor) {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "\(codigo) fuera de su rango declarado")
            }
            return [comando(codigo, numeroCrudo(codigo, valor))]
        case .genericEnum(let codigo, let valor):
            guard escribible(codigo, codigos: codigos,
                       descriptores: descriptores) else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "\(codigo) no es escribible")
            }
            if let valores = descriptor(codigo)?.values,
               !valores.isEmpty, !valores.contains(valor) {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "\(valor) no está entre los valores de \(codigo)")
            }
            return [comando(codigo, valor)]
        case .genericText(let codigo, let valor):
            // Texto desconocido nunca se escribe sin declaración expresa.
            guard descriptor(codigo)?.writable == true,
                  descriptor(codigo)?.type == .string else {
                throw ErrorProveedorTuya.accionNoDisponible(
                    "\(codigo) no es texto escribible")
            }
            return [comando(codigo, valor)]
        default:
            throw ErrorProveedorTuya.accionNoDisponible(
                "sin correspondencia segura en Tuya")
        }
    }

    private static func escribible(
        _ codigo: String,
        codigos: Set<String>,
        descriptores: [ProviderFunctionDescriptor]
    ) -> Bool {
        if let descriptor = descriptores.first(where: {
            $0.code == codigo
        }) {
            return descriptor.writable
                && descriptor.type != .fault
                && descriptor.type != .raw
        }
        // Sin descriptor, el código semántico conocido o el canal
        // solo se escribe si el dispositivo lo declara: un
        // «switch_9» que no consta no recibe comando alguno.
        return codigos.contains(codigo)
            && (codigosEscribiblesConocidos.contains(codigo)
                || canalDeCodigo(codigo) != nil)
    }

    private static func hsvDesdeHex(
        _ hex: String
    ) -> (h: Double, s: Double, v: Double)? {
        var texto = hex.trimmingCharacters(in: .whitespaces)
        if texto.hasPrefix("#") { texto.removeFirst() }
        guard texto.count == 6, let numero = UInt32(texto, radix: 16)
        else { return nil }
        let r = Double((numero >> 16) & 0xff) / 255
        let g = Double((numero >> 8) & 0xff) / 255
        let b = Double(numero & 0xff) / 255
        let maximo = max(r, g, b), minimo = min(r, g, b)
        var h = 0.0
        if maximo != minimo {
            if maximo == r {
                h = 60 * ((g - b) / (maximo - minimo))
                    .truncatingRemainder(dividingBy: 6)
            } else if maximo == g {
                h = 60 * ((b - r) / (maximo - minimo) + 2)
            } else {
                h = 60 * ((r - g) / (maximo - minimo) + 4)
            }
        }
        if h < 0 { h += 360 }
        return (h, maximo == 0 ? 0 : (maximo - minimo) / maximo, maximo)
    }

    private static func textoNoVacio(_ texto: String?) -> String? {
        guard let texto, !texto.isEmpty else { return nil }
        return texto
    }
}

import Foundation

// Panel de salud de conexiones y diagnóstico exportable saneado.
//
// Qué entra aquí: estado por marca, si hay cuenta guardada, cuántos
// dispositivos se conocen y cuántos responden, cuándo fue la última
// sincronización con éxito, fallos seguidos y el mensaje de error ya
// saneado. Qué no entra nunca: credenciales, sesiones, tokens, correos,
// URLs, direcciones IP/MAC ni identificadores largos de dispositivo o de
// cuenta. El informe está pensado para copiarlo y pegarlo en un mensaje de
// soporte sin tener que revisarlo a mano antes.

/// Foto de salud que el coordinador de autoconexión guarda por marca.
public struct FotoSaludMarca: Equatable, Sendable {
    /// Última vez que la marca respondió bien (conectar, sondear o refrescar).
    public var ultimaSincronizacion: Date?
    /// Sondeos o refrescos fallidos seguidos desde el último éxito.
    public var fallosSeguidos: Int

    public init(ultimaSincronizacion: Date? = nil, fallosSeguidos: Int = 0) {
        self.ultimaSincronizacion = ultimaSincronizacion
        self.fallosSeguidos = fallosSeguidos
    }
}

/// Semáforo de una marca para el panel: un vistazo basta.
public enum NivelSaludMarca: Equatable, Sendable {
    case bien
    case atencion
    case error
    case sinConectar
}

/// Salud de una marca, lista para pintar y para el informe de soporte.
public struct SaludMarca: Identifiable, Equatable, Sendable {
    public var marca: ProviderID
    public var estado: EstadoMarca
    /// Hay credenciales o sesión guardadas con las que conectar solo.
    public var configurada: Bool
    public var dispositivos: Int
    public var enLinea: Int
    public var sinConexion: Int
    /// El proveedor no dice si están en línea; no equivale a apagados.
    public var sinDatoConexion: Int
    public var ultimaSincronizacion: Date?
    public var fallosSeguidos: Int

    public var id: ProviderID { marca }

    public init(
        marca: ProviderID,
        estado: EstadoMarca,
        configurada: Bool,
        dispositivos lista: [ProviderDevice] = [],
        foto: FotoSaludMarca = FotoSaludMarca()
    ) {
        self.marca = marca
        self.estado = estado
        self.configurada = configurada
        self.dispositivos = lista.count
        self.enLinea = lista.filter { $0.isOnline == true }.count
        self.sinConexion = lista.filter { $0.isOnline == false }.count
        self.sinDatoConexion = lista.filter { $0.isOnline == nil }.count
        self.ultimaSincronizacion = foto.ultimaSincronizacion
        self.fallosSeguidos = foto.fallosSeguidos
    }

    public var nivel: NivelSaludMarca {
        switch estado {
        case .conectado:
            return fallosSeguidos > 0 ? .atencion : .bien
        case .necesitaCodigo, .necesitaQR, .necesitaClaves, .bloqueadoHasta:
            return configurada ? .atencion : .sinConectar
        case .error:
            return configurada ? .error : .sinConectar
        case .desconectado, .reconectando:
            return configurada ? .atencion : .sinConectar
        }
    }

    /// Estado en una frase corta, sin datos de la cuenta.
    public var textoEstado: String {
        switch estado {
        case .conectado: return "Conectado"
        case .necesitaCodigo: return "Falta el código de verificación"
        case .necesitaQR: return "Falta escanear el código QR"
        case .necesitaClaves: return "Faltan las claves de conexión"
        case .bloqueadoHasta(let fecha):
            return "En espera hasta las "
                + fecha.formatted(date: .omitted, time: .shortened)
        case .error(let mensaje):
            return configurada
                ? "Error: " + SaneadorDiagnostico.sanear(mensaje)
                : "Sin conectar"
        case .reconectando:
            return "Reconectando…"
        case .desconectado:
            return configurada ? "Desconectado" : "Sin conectar"
        }
    }

    /// Detalle de una fila del panel: estado, dispositivos, última
    /// sincronización y fallos. Vive aquí, no en cada vista, para que
    /// iPhone y Mac enseñen exactamente la misma frase.
    public var textoDetalle: String {
        var partes = [textoEstado]
        if dispositivos > 0 {
            partes.append("\(dispositivos) "
                + (dispositivos == 1 ? "dispositivo" : "dispositivos")
                + " (\(enLinea) en línea, \(sinConexion) sin conexión)")
        }
        if let fecha = ultimaSincronizacion {
            partes.append("última sincronización "
                + InformeSaludConexiones.textoAntiguedad(desde: fecha))
        } else if configurada {
            partes.append("sin sincronizar en esta sesión")
        }
        if fallosSeguidos > 0 {
            partes.append("\(fallosSeguidos) "
                + (fallosSeguidos == 1 ? "fallo seguido" : "fallos seguidos"))
        }
        return partes.joined(separator: " · ")
    }

    /// Error ya saneado, si el estado es de error y hay cuenta guardada.
    public var errorSaneado: String? {
        guard case .error(let mensaje) = estado, configurada else { return nil }
        let limpio = SaneadorDiagnostico.sanear(mensaje)
        return limpio.isEmpty ? nil : limpio
    }
}

/// Informe completo: lo que se pinta en el panel y lo que se copia.
public struct InformeSaludConexiones: Equatable, Sendable {
    public var generado: Date
    /// «iPhone», «iPad» o «Mac», tal como lo nombra la aplicación.
    public var plataforma: String
    public var versionApp: String
    public var marcas: [SaludMarca]
    public var casas: Int
    public var habitaciones: Int
    public var dispositivosSinAsignar: Int

    public init(
        generado: Date = Date(),
        plataforma: String,
        versionApp: String,
        marcas: [SaludMarca],
        casas: Int = 0,
        habitaciones: Int = 0,
        dispositivosSinAsignar: Int = 0
    ) {
        self.generado = generado
        self.plataforma = plataforma
        self.versionApp = versionApp
        self.marcas = marcas
        self.casas = casas
        self.habitaciones = habitaciones
        self.dispositivosSinAsignar = dispositivosSinAsignar
    }

    public var conectadas: Int { marcas.filter { $0.estado == .conectado }.count }
    public var conProblemas: Int {
        marcas.filter { $0.nivel == .error || $0.nivel == .atencion }.count
    }
    public var totalDispositivos: Int { marcas.reduce(0) { $0 + $1.dispositivos } }

    /// Resumen de una línea para la cabecera del panel.
    public var resumen: String {
        if marcas.isEmpty { return "Sin marcas directas en esta edición" }
        if conProblemas == 0 {
            return conectadas == 0
                ? "Ninguna marca conectada todavía"
                : "Todo conectado · \(totalDispositivos) "
                    + (totalDispositivos == 1
                        ? "dispositivo" : "dispositivos")
        }
        return "\(conectadas) de \(marcas.count) "
            + (marcas.count == 1 ? "marca conectada" : "marcas conectadas")
            + " · \(conProblemas) con algo pendiente"
    }

    /// Texto para copiar y pegar en soporte. Sin secretos: ver la cabecera
    /// del archivo. Las fechas van en ISO 8601 para que no dependan del
    /// idioma ni de la zona de quien lo lea.
    public func texto() -> String {
        let iso = ISO8601DateFormatter()
        var lineas: [String] = [
            "House Control — diagnóstico de conexiones",
            "Generado: \(iso.string(from: generado))",
            "Plataforma: \(plataforma) · Versión: \(versionApp)",
            "Resumen: \(resumen)",
            "Casas: \(casas) · Habitaciones: \(habitaciones) · "
                + "Dispositivos sin asignar: \(dispositivosSinAsignar)",
            "",
        ]
        for salud in marcas {
            lineas.append("- \(salud.marca.displayName) (\(salud.marca.rawValue)): "
                + salud.textoEstado)
            lineas.append("  Cuenta guardada: \(salud.configurada ? "sí" : "no")"
                + " · Dispositivos: \(salud.dispositivos)"
                + " (en línea \(salud.enLinea), sin conexión \(salud.sinConexion), "
                + "sin dato \(salud.sinDatoConexion))")
            if let fecha = salud.ultimaSincronizacion {
                lineas.append("  Última sincronización: \(iso.string(from: fecha))"
                    + " (\(Self.textoAntiguedad(desde: fecha, ahora: generado)))")
            } else {
                lineas.append("  Última sincronización: nunca en esta sesión")
            }
            if salud.fallosSeguidos > 0 {
                lineas.append("  Fallos seguidos: \(salud.fallosSeguidos)")
            }
        }
        lineas.append("")
        lineas.append("Sin credenciales, correos, URLs ni identificadores: "
            + "solo estados y cuentas.")
        return lineas.joined(separator: "\n")
    }

    /// «hace 3 min», «hace 2 h», «hace 5 días», para el panel y el informe.
    public static func textoAntiguedad(desde fecha: Date, ahora: Date = Date()) -> String {
        let segundos = max(0, Int(ahora.timeIntervalSince(fecha)))
        switch segundos {
        case ..<45: return "ahora mismo"
        case ..<3600: return "hace \(max(1, segundos / 60)) min"
        case ..<86_400: return "hace \(segundos / 3600) h"
        default:
            let dias = segundos / 86_400
            return dias == 1 ? "hace 1 día" : "hace \(dias) días"
        }
    }
}

/// Saneado de mensajes de error antes de enseñarlos o copiarlos.
///
/// Los errores de proveedor a veces arrastran la URL pedida, el correo de la
/// cuenta o un token en el texto. Aquí se tapa todo eso y se acota el largo;
/// lo que queda es la parte útil para soporte («401», «timeout», el texto de
/// la marca sin sus datos).
public enum SaneadorDiagnostico {
    private static let patrones: [(String, String)] = [
        // URLs enteras: pueden llevar claves en la consulta.
        (#"https?://\S+"#, "[url]"),
        // Correos.
        (#"[\w.+-]+@[\w-]+\.[\w.]+"#, "[correo]"),
        // Cabeceras y pares clave=valor con nombre sensible.
        (#"(?i)\b(bearer)\s+\S+"#, "$1 [oculto]"),
        (#"(?i)\b(token|access[_-]?token|refresh[_-]?token|password|contrasena|contraseña|secret|secreto|api[_-]?key|clave|authorization|cookie|session|sesion|sesión|sid|uid|hardwareid|terminaluuid|deviceid|accountid|userid)\b\s*[:=]\s*\S+"#,
         "$1=[oculto]"),
        // JWT y cadenas largas tipo token o identificador.
        (#"eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#, "[oculto]"),
        (#"\b[0-9a-fA-F]{24,}\b"#, "[oculto]"),
        (#"\b[A-Za-z0-9+/=_-]{32,}\b"#, "[oculto]"),
        // Direcciones IP y MAC de la red local.
        (#"\b\d{1,3}(\.\d{1,3}){3}(:\d+)?\b"#, "[ip]"),
        (#"\b([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}\b"#, "[mac]"),
    ]

    public static func sanear(_ mensaje: String, maximo: Int = 300) -> String {
        var texto = mensaje
        for (patron, sustitucion) in patrones {
            guard let regex = try? NSRegularExpression(pattern: patron) else { continue }
            texto = regex.stringByReplacingMatches(
                in: texto,
                range: NSRange(texto.startIndex..., in: texto),
                withTemplate: sustitucion)
        }
        // Una sola línea, sin espacios repetidos.
        texto = texto
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if texto.count > maximo {
            texto = String(texto.prefix(maximo)) + "…"
        }
        return texto
    }
}

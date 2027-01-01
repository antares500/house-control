import Foundation

/// Formato de transmisión de vídeo tras la interfaz única: la pantalla
/// de cámara pide «vídeo» y cada marca entrega lo suyo (HLS, WebRTC,
/// P2P, MPEG-TS por relay o RTSP). El formato se declara, no se finge:
/// si la cuenta no expone directo, es `sinDirecto` y la interfaz lo
/// dice en vez de enseñar un reproductor vacío.
public enum FormatoVideo: String, Codable, Equatable, Sendable {
    case hls
    case webRTC
    case p2p
    case mpegTS
    case rtsp
    case sinDirecto
    case desconocido

    public var nombre: String {
        switch self {
        case .hls: return "HLS"
        case .webRTC: return "WebRTC"
        case .p2p: return "P2P"
        case .mpegTS: return "MPEG-TS"
        case .rtsp: return "RTSP"
        case .sinDirecto: return "sin directo en la cuenta"
        case .desconocido: return "formato por declarar"
        }
    }

    /// Formato que cada marca usa en su app oficial según la
    /// documentación y las integraciones abiertas revisadas
    /// (docs/matriz-paridad-familias.md). Es la expectativa de la
    /// interfaz; la fuente real manda cuando exista.
    public static func esperado(marca: ProviderID) -> FormatoVideo {
        switch marca {
        case .ring: return .webRTC
        case .tapo: return .mpegTS
        case .tuya: return .hls
        case .xiaomi: return .p2p
        case .smartThings: return .hls
        case .aqara: return .sinDirecto
        case .fourHeat, .aristonNet: return .sinDirecto
        }
    }
}

/// Fuente de vídeo ya resuelta por un proveedor para la interfaz única.
public struct FuenteVideo: Equatable, Sendable {
    public var url: URL?
    public var formato: FormatoVideo
    /// Directo (true) o grabación/evento (false).
    public var esDirecto: Bool

    public init(url: URL?, formato: FormatoVideo, esDirecto: Bool = true) {
        self.url = url
        self.formato = formato
        self.esDirecto = esDirecto
    }
}

/// Modo de visión nocturna tal como lo ofrecen las apps oficiales:
/// no es un interruptor a secas, hay automático y, en algunos
/// modelos, no hay nocturno.
public enum ModoNocturno: String, Codable, Equatable, Sendable {
    case automatico
    case encendido
    case apagado
    case sinNocturno
    case desconocido
}

/// Dónde graba la cámara, si graba.
public enum AlmacenamientoCamara: String, Codable, Equatable, Sendable {
    case tarjetaSD
    case nube
    case ambos
    case sinGrabacion
    case desconocido
}

/// Intercomunicación: escuchar solo, hablar y escuchar, o nada.
public enum Intercomunicacion: String, Codable, Equatable, Sendable {
    case bidireccional
    case soloEscuchar
    case sinIntercomunicacion
    case desconocida
}

/// Variantes de una cámara concreta dentro de su familia: la misma
/// pantalla, con los botones que este dispositivo sí tiene. Todo sale
/// de lo declarado por la cuenta; lo no declarado es `desconocido` y
/// la interfaz no inventa el botón.
public struct VariantesCamara: Equatable, Sendable {
    public var ptz: PTZState?
    public var nocturno: ModoNocturno
    public var almacenamiento: AlmacenamientoCamara
    public var intercomunicacion: Intercomunicacion
    public var detecciones: [String]
    public var seguimiento: Bool?
    public var sirena: Bool?
    public var luzIntegrada: Bool?
    public var formatoVideo: FormatoVideo

    public init(dispositivo: ProviderDevice) {
        let perfil = dispositivo.perfil
        ptz = perfil.controlCamara?.ptz
            ?? (perfil.camara?.ptz == true ? PTZState() : nil)
        detecciones = perfil.controlCamara?.detections ?? []
        seguimiento = perfil.controlCamara?.tracking
        // El formato es solo el que el proveedor declare para este
        // dispositivo; el esperado por marca no es un dato suyo
        // (en Tuya, la vía móvil no da directo aunque QR/cloud den
        // HLS) y no se enseña como si lo fuera.
        formatoVideo = dispositivo.raw["formatoVideo"]?.stringValue
            .flatMap { FormatoVideo(rawValue: $0) } ?? .desconocido

        // Nocturno: modo declarado por código genérico si existe;
        // si no, el interruptor agregado; si tampoco, desconocido.
        var nocturno: ModoNocturno = .desconocido
        var almacenamiento: AlmacenamientoCamara = .desconocido
        var sirena: Bool?
        var luz: Bool?
        for capacidad in dispositivo.capabilities {
            guard let codigo = capacidad.code?.lowercased() else { continue }
            switch capacidad {
            case .genericEnum(_, let valor, _, _)
                where codigo.contains("night") || codigo.contains("nocturn"):
                switch valor?.lowercased() {
                case "auto", "automatic", "automatico": nocturno = .automatico
                case "on", "encendido", "1", "true": nocturno = .encendido
                case "off", "apagado", "0", "false": nocturno = .apagado
                default: break
                }
            case .genericEnum(_, let valor, _, _)
                where codigo.contains("record") || codigo.contains("storage"):
                let texto = (valor ?? "").lowercased()
                if texto.contains("sd") && texto.contains("cloud") {
                    almacenamiento = .ambos
                } else if texto.contains("sd") {
                    almacenamiento = .tarjetaSD
                } else if texto.contains("cloud") || texto.contains("nube") {
                    almacenamiento = .nube
                } else if texto.contains("none") || texto.contains("off") {
                    almacenamiento = .sinGrabacion
                }
            case .genericBool(_, let valor, _)
                where codigo.contains("siren") || codigo.contains("sirena"):
                sirena = valor
            case .siren(let estado):
                // Sirena tipada (p. ej. la de Ring): la variante se lee
                // de la capacidad común, no solo del genérico.
                sirena = estado.encendida
            case .genericBool(_, let valor, _)
                where codigo.contains("floodlight")
                    || codigo.contains("spotlight")
                    || codigo.contains("light"):
                luz = valor
            case .power(_, _, let encendido)
                where codigo.contains("floodlight")
                    || codigo.contains("spotlight")
                    || codigo.contains("light"):
                // Foco integrado declarado como encendido (p. ej.
                // `ring_light` de Floodlight/Spotlight): también es
                // luz de la cámara, no solo el genérico booleano.
                luz = encendido
            default:
                break
            }
        }
        if nocturno == .desconocido, let interruptor = perfil.camara?.visionNocturna {
            nocturno = interruptor ? .encendido : .apagado
        }
        // `record_switch` apagado dice que ahora no graba, no que
        // no tenga dónde grabar: sin declaración de almacenamiento
        // queda desconocido, no «sin grabación».
        self.nocturno = nocturno
        self.almacenamiento = almacenamiento
        self.sirena = sirena
        self.luzIntegrada = luz

        if let intercom = perfil.controlCamara?.intercom
            ?? perfil.mirilla?.intercom {
            intercomunicacion = intercom.canTalk
                ? .bidireccional : .soloEscuchar
        } else if perfil.camara != nil || perfil.mirilla != nil {
            intercomunicacion = .desconocida
        } else {
            intercomunicacion = .sinIntercomunicacion
        }
    }
}

extension ProviderDevice {
    /// Variantes de cámara/mirilla para la pantalla de familia.
    public var variantesCamara: VariantesCamara {
        VariantesCamara(dispositivo: self)
    }
}

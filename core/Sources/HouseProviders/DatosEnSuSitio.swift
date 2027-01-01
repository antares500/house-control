import Foundation

// Datos en su sitio del modelo 3D (idea de Andres): al acercarse a la
// puerta, la hora de apertura/cierre y el gráfico del día como
// intervalos de una línea; al acercarse al termómetro o sensor, su
// valor actual y su histórico sobre su objeto o habitación.
//
// Solo datos reales con fecha de la API: este modelo no crea fechas.
// El estado actual puede venir sin fecha (así lo dan hoy las vías
// Aqara) y se enseña como actual, sin hora. Las horas, los intervalos
// y el histórico solo existen si el proveedor entrega eventos o
// muestras fechados; sin ellos quedan vacíos y la vista no enseña
// gráfico ni horas inventadas. Cuándo se considera «cerca» lo decide
// la vista 3D; aquí solo vive el dato ya emparejado.

/// Evento de contacto de puerta con fecha real de la API.
public struct EventoContactoPuerta: Codable, Equatable, Sendable {
    public var fecha: Date
    public var abierta: Bool
    public init(fecha: Date, abierta: Bool) {
        self.fecha = fecha
        self.abierta = abierta
    }
}

/// Intervalo apertura→cierre ya emparejado. Un extremo `nil` es un
/// extremo que la API no ha dado (apertura sin cierre registrado, o
/// cierre sin apertura registrada): no se rellena con medianoche ni
/// con la hora actual.
public struct IntervaloPuerta: Codable, Equatable, Sendable {
    public var apertura: Date?
    public var cierre: Date?
    public init(apertura: Date?, cierre: Date?) {
        self.apertura = apertura
        self.cierre = cierre
    }

    /// Duración solo si constan los dos extremos.
    public var duracion: TimeInterval? {
        guard let apertura, let cierre, cierre >= apertura else { return nil }
        return cierre.timeIntervalSince(apertura)
    }
}

/// Tramo de un intervalo dentro de un día, listo para dibujar como
/// segmento de la línea del gráfico diario. Si el intervalo venía de
/// antes o sigue después, el tramo se recorta al día y se marca
/// recortado: el borde del gráfico no afirma que se abriera o
/// cerrara a medianoche.
public struct SegmentoDiaPuerta: Codable, Equatable, Sendable {
    public var inicio: Date
    public var fin: Date
    public var inicioRecortado: Bool
    public var finRecortado: Bool
    public init(inicio: Date, fin: Date,
                inicioRecortado: Bool, finRecortado: Bool) {
        self.inicio = inicio
        self.fin = fin
        self.inicioRecortado = inicioRecortado
        self.finRecortado = finRecortado
    }
}

/// Lo que la vista 3D enseña junto a la puerta al acercarse.
public struct DatosPuertaEnSuSitio: Equatable, Sendable {
    public var dispositivoID: String
    /// Estado actual tal como lo da la cuenta, sin fecha si la API
    /// no la da. `nil` es «sin dato», nunca cerrada por defecto.
    public var abiertaAhora: Bool?
    /// Últimas horas reales de apertura y cierre; `nil` si la API
    /// no ha dado eventos fechados de ese tipo.
    public var ultimaApertura: Date?
    public var ultimoCierre: Date?
    public var intervalos: [IntervaloPuerta]

    public init(dispositivoID: String, abiertaAhora: Bool?,
                eventos: [EventoContactoPuerta]) {
        self.dispositivoID = dispositivoID
        self.abiertaAhora = abiertaAhora
        self.ultimaApertura = eventos.filter(\.abierta).map(\.fecha).max()
        self.ultimoCierre = eventos.filter { !$0.abierta }.map(\.fecha).max()
        self.intervalos = Self.emparejar(eventos)
    }

    /// Empareja apertura con el siguiente cierre. Aperturas
    /// repetidas sin cierre intermedio cuentan desde la primera;
    /// un cierre sin apertura previa y una apertura sin cierre
    /// quedan como intervalos con un extremo desconocido.
    public static func emparejar(
        _ eventos: [EventoContactoPuerta]
    ) -> [IntervaloPuerta] {
        var intervalos: [IntervaloPuerta] = []
        var aperturaPendiente: Date?
        for evento in eventos.sorted(by: { $0.fecha < $1.fecha }) {
            if evento.abierta {
                if aperturaPendiente == nil {
                    aperturaPendiente = evento.fecha
                }
            } else if let apertura = aperturaPendiente {
                intervalos.append(IntervaloPuerta(
                    apertura: apertura, cierre: evento.fecha))
                aperturaPendiente = nil
            } else {
                intervalos.append(IntervaloPuerta(
                    apertura: nil, cierre: evento.fecha))
            }
        }
        if let apertura = aperturaPendiente {
            intervalos.append(IntervaloPuerta(apertura: apertura, cierre: nil))
        }
        return intervalos
    }

    /// Segmentos del gráfico de un día. Sin intervalos fechados no
    /// hay segmentos: el gráfico simplemente no se enseña.
    public func segmentos(
        delDia dia: Date, calendario: Calendar = .current
    ) -> [SegmentoDiaPuerta] {
        let inicioDia = calendario.startOfDay(for: dia)
        guard let finDia = calendario.date(
            byAdding: .day, value: 1, to: inicioDia)
        else { return [] }
        return intervalos.compactMap { intervalo in
            if let cierre = intervalo.cierre, cierre <= inicioDia {
                return nil
            }
            if let apertura = intervalo.apertura, apertura >= finDia {
                return nil
            }
            let inicio = max(intervalo.apertura ?? inicioDia, inicioDia)
            let fin = min(intervalo.cierre ?? finDia, finDia)
            guard fin > inicio else { return nil }
            return SegmentoDiaPuerta(
                inicio: inicio, fin: fin,
                inicioRecortado: intervalo.apertura.map { $0 < inicioDia }
                    ?? true,
                finRecortado: intervalo.cierre.map { $0 > finDia } ?? true)
        }
    }
}

/// Lo que la vista 3D enseña junto al termómetro o sensor al
/// acercarse: valor actual sobre su objeto/habitación e histórico
/// solo si la API da muestras fechadas.
public struct DatosSensorEnSuSitio: Equatable, Sendable {
    public var dispositivoID: String
    /// Valor actual sin fecha si la API no la da; `nil` es «sin dato».
    public var valorActual: Double?
    /// Unidad solo si la declara la cuenta; sin ella, número a secas.
    public var unidadActual: String?
    /// Muestras fechadas del histórico, en orden. Vacío si la API
    /// no da histórico: no se fabrica una serie desde el actual.
    public var historico: [HistorySample]
    public var unidadHistorico: String?

    public init(dispositivoID: String, valorActual: Double?,
                unidadActual: String?,
                historico: [HistorySample] = [],
                unidadHistorico: String? = nil) {
        self.dispositivoID = dispositivoID
        self.valorActual = valorActual
        self.unidadActual = unidadActual
        self.historico = historico.sorted { $0.date < $1.date }
        self.unidadHistorico = unidadHistorico
    }

    /// Termómetro tal como lo deja hoy la cuenta: actual con su
    /// unidad declarada y sin histórico, porque ninguna vía Aqara
    /// constatada en el código devuelve serie fechada.
    public init(termometro dispositivo: ProviderDevice) {
        let temperatura = dispositivo.perfil.temperatura
        self.init(dispositivoID: dispositivo.id,
                  valorActual: temperatura?.valor,
                  unidadActual: temperatura?.unidad)
    }

    public var minimoHistorico: Double? { historico.map(\.value).min() }
    public var maximoHistorico: Double? { historico.map(\.value).max() }
}

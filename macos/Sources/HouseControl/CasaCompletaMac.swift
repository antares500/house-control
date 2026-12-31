import SwiftUI
import HouseCore

/// «Casa completa» en el Mac: la misma búsqueda que en el iPhone, con el
/// núcleo compartido. Dirección por CartoCiudad o referencia catastral;
/// parcela y edificio del Catastro y entorno de OpenStreetMap, sin claves.
struct CasaCompletaMac: View {
    /// Aplica el contorno al plano sin pisar lo dibujado; lo hace el delegado.
    var aplicar: (Catastro.CasaCompleta) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var texto = ""
    @State private var candidatos: [Catastro.Candidato] = []
    @State private var casa: Catastro.CasaCompleta?
    @State private var buscando = false
    @State private var problema: String?
    @State private var aplicado = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconoMac(simbolo: "map.fill", lado: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Casa completa")
                        .font(.title2.weight(.semibold))
                    Text(verbatim: "Parcela y edificio del Catastro, con su entorno")
                        .foregroundStyle(AspectoMac.textoSecundario)
                }
                Spacer(minLength: 8)
            }
            Text(verbatim: "Escribe tu dirección o tu referencia catastral. Traemos el contorno de la parcela y el edificio del Catastro y el entorno de OpenStreetMap, sin claves ni cuenta.")
                .foregroundStyle(AspectoMac.textoSecundario)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                TextField("Calle, número, municipio… o referencia", text: $texto)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(AspectoMac.cristalAlto,
                                in: RoundedRectangle(
                                    cornerRadius: AspectoMac.radioControl,
                                    style: .continuous))
                    .onSubmit { buscar() }
                Button("Buscar") { buscar() }
                    .buttonStyle(BotonPrincipalMac())
                    .fontWeight(.semibold)
                    .keyboardShortcut(.defaultAction)
                    .disabled(buscando || texto.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if buscando {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(verbatim: "Buscando en la cartografía pública…")
                        .foregroundStyle(AspectoMac.textoSecundario)
                }
            }
            if let problema {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(AspectoMac.rojo)
                    Text(problema)
                        .foregroundStyle(AspectoMac.textoSecundario)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !candidatos.isEmpty {
                TituloSeccionMac("Resultados")
                TarjetaMac {
                    ForEach(Array(candidatos.enumerated()),
                            id: \.element.id) { indice, candidato in
                        if indice > 0 { SeparadorMac() }
                        FilaCandidatoMac(candidato: candidato) {
                            elegir(candidato)
                        }
                    }
                }
            }
            if let casa {
                MapaCasaCompletaMac(casa: casa)
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(
                        cornerRadius: AspectoMac.radioTarjeta,
                        style: .continuous))

                TarjetaMac {
                    if let direccion = casa.direccion {
                        Text(direccion).font(.title3.weight(.semibold))
                    }
                    filaDato("Referencia", casa.referencia)
                    if let uso = casa.uso { filaDato("Uso", uso) }
                    if let superficie = casa.superficie {
                        filaDato("Superficie construida",
                                 "\(Int(superficie)) m²")
                    }
                    if let ano = casa.ano, ano > 0 {
                        filaDato("Año de construcción", "\(ano)")
                    }
                    ForEach(casa.edificios.indices, id: \.self) { indice in
                        let edificio = casa.edificios[indice]
                        if let plantas = edificio.plantas {
                            filaDato("Edificio", textoCantidad(plantas, singular: "planta", plural: "plantas"))
                        }
                    }
                    if !casa.calles.isEmpty || !casa.arboles.isEmpty {
                        filaDato("Entorno",
                                 textoCantidad(casa.calles.count,
                                               singular: "calle",
                                               plural: "calles") + " · "
                                 + textoCantidad(casa.vecinos.count,
                                                 singular: "edificio vecino",
                                                 plural: "edificios vecinos")
                                 + " · "
                                 + textoCantidad(casa.arboles.count,
                                                 singular: "árbol",
                                                 plural: "árboles"))
                    }
                    ForEach(casa.avisos, id: \.self) { aviso in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AspectoMac.calido)
                            Text(aviso).font(.callout)
                                .foregroundStyle(AspectoMac.textoSecundario)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Button(aplicado ? "Contorno añadido al plano"
                       : "Usar el contorno como base del plano") {
                    aplicado = aplicar(casa)
                    if !aplicado {
                        problema = "El contorno es demasiado pequeño o no se pudo guardar en el plano."
                    }
                }
                .buttonStyle(BotonPrincipalMac())
                .fontWeight(.semibold)
                .disabled(aplicado)
                Text(verbatim: "Entra como una estancia más, al lado de lo que ya tengas dibujado. Nada se borra ni se mueve.")
                    .font(.callout)
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                Text(verbatim: Catastro.CasaCompleta.atribucion)
                    .font(.caption)
                    .foregroundStyle(AspectoMac.textoTerciario)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Cerrar") { dismiss() }
                    .buttonStyle(BotonTranquiloMac())
                    .fontWeight(.semibold)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 560, height: 680)
        .fondoCristalMac()
    }

    private func filaDato(_ etiqueta: String, _ valor: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: etiqueta)
                .foregroundStyle(AspectoMac.textoSecundario)
            Spacer(minLength: 8)
            Text(verbatim: valor).fontWeight(.semibold)
                .multilineTextAlignment(.trailing)
        }
    }

    private func buscar() {
        let consulta = texto.trimmingCharacters(in: .whitespaces)
        guard !consulta.isEmpty else { return }
        buscando = true
        problema = nil
        candidatos = []
        casa = nil
        aplicado = false
        Task {
            do {
                if Catastro.pareceReferencia(consulta) {
                    casa = try await Catastro.casaCompleta(referencia: consulta)
                } else {
                    candidatos = try await Catastro.buscarDireccion(consulta)
                    if candidatos.isEmpty {
                        problema = "No se ha encontrado esa dirección. Revisa la calle, el número y el municipio, o pega la referencia catastral."
                    }
                }
            } catch {
                problema = error.localizedDescription
            }
            buscando = false
        }
    }

    private func elegir(_ candidato: Catastro.Candidato) {
        buscando = true
        problema = nil
        aplicado = false
        Task {
            do {
                if let referencia = candidato.referencia {
                    casa = try await Catastro.casaCompleta(
                        referencia: referencia, direccion: candidato.direccion,
                        centro: candidato.punto)
                } else if let punto = candidato.punto {
                    let referencia = try await Catastro.referenciaEn(punto)
                    casa = try await Catastro.casaCompleta(
                        referencia: referencia, direccion: candidato.direccion, centro: punto)
                } else {
                    problema = "Ese candidato no trae referencia catastral ni coordenadas."
                }
                if casa != nil { candidatos = [] }
            } catch {
                problema = error.localizedDescription
            }
            buscando = false
        }
    }
}

/// Un resultado de la búsqueda: toda la fila elige, sin chevron.
private struct FilaCandidatoMac: View {
    let candidato: Catastro.Candidato
    let accion: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                IconoMac(simbolo: "mappin.and.ellipse")
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidato.direccion).fontWeight(.semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    Text([candidato.codigoPostal, candidato.municipio,
                          candidato.referencia].compactMap { $0 }
                        .joined(separator: " · "))
                        .font(.callout)
                        .foregroundStyle(AspectoMac.textoSecundario)
                }
                Spacer(minLength: 8)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(encima ? AspectoMac.cristalAlto : Color.clear,
                        in: RoundedRectangle(
                            cornerRadius: AspectoMac.radioControl,
                            style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
    }
}

/// El mismo dibujo que en el iPhone, con la paleta del sistema visual.
struct MapaCasaCompletaMac: View {
    let casa: Catastro.CasaCompleta

    var body: some View {
        Canvas { contexto, tamano in
            let todos = casa.parcela + casa.edificios.flatMap(\.contorno)
                + casa.vecinos.flatMap(\.contorno) + casa.calles.flatMap(\.linea)
                + casa.arboles
            guard let centro = casa.centro ?? todos.first else { return }
            let metrosLat = 111_320.0
            let metrosLon = 111_320.0 * cos(centro.lat * .pi / 180)
            func enMetros(_ punto: Catastro.Punto) -> CGPoint {
                CGPoint(x: (punto.lon - centro.lon) * metrosLon,
                        y: (centro.lat - punto.lat) * metrosLat)
            }
            let puntos = todos.map(enMetros)
            let minX = puntos.map(\.x).min() ?? -50
            let maxX = puntos.map(\.x).max() ?? 50
            let minY = puntos.map(\.y).min() ?? -50
            let maxY = puntos.map(\.y).max() ?? 50
            let escala = min(tamano.width / max(20, maxX - minX + 16),
                             tamano.height / max(20, maxY - minY + 16))
            func enPantalla(_ punto: Catastro.Punto) -> CGPoint {
                let metros = enMetros(punto)
                return CGPoint(x: tamano.width / 2 + (metros.x - (minX + maxX) / 2) * escala,
                               y: tamano.height / 2 + (metros.y - (minY + maxY) / 2) * escala)
            }
            func camino(_ linea: [Catastro.Punto], cerrar: Bool) -> Path {
                var camino = Path()
                for (indice, punto) in linea.enumerated() {
                    if indice == 0 { camino.move(to: enPantalla(punto)) }
                    else { camino.addLine(to: enPantalla(punto)) }
                }
                if cerrar { camino.closeSubpath() }
                return camino
            }

            contexto.fill(Path(CGRect(origin: .zero, size: tamano)),
                          with: .color(Color.white.opacity(0.04)))
            for vecino in casa.vecinos {
                let forma = camino(vecino.contorno, cerrar: true)
                let plantas = vecino.plantas ?? vecino.altura.map { Int($0 / 3) } ?? 1
                contexto.fill(forma, with: .color(
                    Color.white.opacity(min(0.28, 0.07 + Double(plantas) * 0.03))))
                contexto.stroke(forma, with: .color(Color.white.opacity(0.25)),
                                lineWidth: 1)
            }
            for calle in casa.calles {
                contexto.stroke(camino(calle.linea, cerrar: false),
                                with: .color(Color.white.opacity(0.30)),
                                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            for arbol in casa.arboles {
                let centroArbol = enPantalla(arbol)
                contexto.fill(Path(ellipseIn: CGRect(
                    x: centroArbol.x - 4, y: centroArbol.y - 4, width: 8, height: 8)),
                    with: .color(AspectoMac.verde.opacity(0.85)))
            }
            if casa.parcela.count >= 3 {
                let forma = camino(casa.parcela, cerrar: true)
                contexto.fill(forma, with: .color(AspectoMac.calido.opacity(0.16)))
                contexto.stroke(forma, with: .color(AspectoMac.calido), lineWidth: 2)
            }
            for edificio in casa.edificios {
                let forma = camino(edificio.contorno, cerrar: true)
                contexto.fill(forma, with: .color(AspectoMac.acento.opacity(0.38)))
                contexto.stroke(forma, with: .color(AspectoMac.acento), lineWidth: 2)
            }
            for calle in casa.calles.prefix(6) {
                if let nombre = calle.nombre, let medio = calle.linea.dropFirst().first {
                    contexto.draw(Text(nombre)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55)),
                        at: enPantalla(medio))
                }
            }
        }
        .accessibilityLabel("Mapa de la parcela, el edificio y su entorno")
    }
}

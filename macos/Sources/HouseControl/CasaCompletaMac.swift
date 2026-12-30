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
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "Casa completa").font(.title2.weight(.semibold))
            Text(verbatim: "Escribe tu dirección o tu referencia catastral. Traemos el contorno de la parcela y el edificio del Catastro y el entorno de OpenStreetMap, sin claves ni cuenta.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Calle, número, municipio… o referencia", text: $texto)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { buscar() }
                Button("Buscar") { buscar() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(buscando || texto.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if buscando { ProgressView("Buscando en la cartografía pública…") }
            if let problema {
                Text(problema).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(candidatos) { candidato in
                Button { elegir(candidato) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(candidato.direccion).fontWeight(.semibold)
                        Text([candidato.codigoPostal, candidato.municipio,
                              candidato.referencia].compactMap { $0 }
                            .joined(separator: " · "))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let casa {
                MapaCasaCompletaMac(casa: casa)
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    if let direccion = casa.direccion {
                        Text(direccion).fontWeight(.semibold)
                    }
                    Text("Referencia \(casa.referencia)")
                        .font(.callout).foregroundStyle(.secondary)
                    if let uso = casa.uso { Text("Uso: \(uso)") }
                    if let superficie = casa.superficie {
                        Text("Superficie construida: \(Int(superficie)) m²")
                    }
                    if let ano = casa.ano, ano > 0 {
                        Text("Año de construcción: \(ano)")
                    }
                    ForEach(casa.edificios.indices, id: \.self) { indice in
                        let edificio = casa.edificios[indice]
                        if let plantas = edificio.plantas {
                            Text("Edificio: \(plantas) plantas")
                        }
                    }
                    if !casa.calles.isEmpty || !casa.arboles.isEmpty {
                        Text("Entorno: \(casa.calles.count) calles, \(casa.vecinos.count) edificios vecinos, \(casa.arboles.count) árboles")
                    }
                    ForEach(casa.avisos, id: \.self) { aviso in
                        Text(aviso).font(.callout).foregroundStyle(.orange)
                    }
                }
                Button(aplicado ? "Contorno añadido al plano"
                       : "Usar el contorno como base del plano") {
                    aplicado = aplicar(casa)
                    if !aplicado {
                        problema = "El contorno es demasiado pequeño o no se pudo guardar en el plano."
                    }
                }
                .disabled(aplicado)
                Text(verbatim: "Entra como una estancia más, al lado de lo que ya tengas dibujado. Nada se borra ni se mueve.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                Text(verbatim: Catastro.CasaCompleta.atribucion)
                    .font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button("Cerrar") { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 560, height: 640)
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

/// El mismo dibujo que en el iPhone, con colores del sistema del Mac.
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
                          with: .color(Color.secondary.opacity(0.12)))
            for vecino in casa.vecinos {
                let forma = camino(vecino.contorno, cerrar: true)
                let plantas = vecino.plantas ?? vecino.altura.map { Int($0 / 3) } ?? 1
                contexto.fill(forma, with: .color(
                    Color.secondary.opacity(min(0.5, 0.12 + Double(plantas) * 0.05))))
                contexto.stroke(forma, with: .color(.secondary), lineWidth: 1)
            }
            for calle in casa.calles {
                contexto.stroke(camino(calle.linea, cerrar: false),
                                with: .color(.primary.opacity(0.5)),
                                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            for arbol in casa.arboles {
                let centroArbol = enPantalla(arbol)
                contexto.fill(Path(ellipseIn: CGRect(
                    x: centroArbol.x - 4, y: centroArbol.y - 4, width: 8, height: 8)),
                    with: .color(.green.opacity(0.8)))
            }
            if casa.parcela.count >= 3 {
                let forma = camino(casa.parcela, cerrar: true)
                contexto.fill(forma, with: .color(.orange.opacity(0.18)))
                contexto.stroke(forma, with: .color(.orange), lineWidth: 2)
            }
            for edificio in casa.edificios {
                let forma = camino(edificio.contorno, cerrar: true)
                contexto.fill(forma, with: .color(.blue.opacity(0.4)))
                contexto.stroke(forma, with: .color(.blue), lineWidth: 2)
            }
            for calle in casa.calles.prefix(6) {
                if let nombre = calle.nombre, let medio = calle.linea.dropFirst().first {
                    contexto.draw(Text(nombre).font(.system(size: 10))
                        .foregroundStyle(.secondary), at: enPantalla(medio))
                }
            }
        }
        .accessibilityLabel("Mapa de la parcela, el edificio y su entorno")
    }
}

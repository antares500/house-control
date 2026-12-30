import SwiftUI
import HouseCore

/// «Casa completa»: busca la dirección (CartoCiudad) o pega la referencia
/// catastral y enseña la parcela, el edificio y su entorno —calles,
/// vecinos con altura y árboles de OpenStreetMap— sin claves. El contorno
/// puede entrar como base del plano sin pisar lo dibujado.
struct CasaCompletaView: View {
    @Environment(AppModel.self) private var model
    @State private var texto = ""
    @State private var candidatos: [Catastro.Candidato] = []
    @State private var casa: Catastro.CasaCompleta?
    @State private var buscando = false
    @State private var problema: String?
    @State private var aplicado = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                buscador
                if buscando { ProgressView("Buscando en la cartografía pública…") }
                if let problema {
                    Text(problema).font(.system(size: 14)).foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !candidatos.isEmpty { listaCandidatos }
                if let casa { resultado(casa) }
                Text(Catastro.CasaCompleta.atribucion)
                    .font(.system(size: 11)).foregroundStyle(Theme.faint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18)
            .readableWidth()
        }
        .background(Theme.background)
        .navigationTitle("Casa completa")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var buscador: some View {
        VStack(spacing: 10) {
            Text("Escribe tu dirección o tu referencia catastral. Traemos el contorno de la parcela y el edificio del Catastro y el entorno de OpenStreetMap, sin claves ni cuenta.")
                .font(.system(size: 14)).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                TextField("Calle, número, municipio… o referencia", text: $texto)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .onSubmit { buscar() }
                Button("Buscar") { buscar() }
                    .buttonStyle(.borderedProminent)
                    .disabled(buscando || texto.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var listaCandidatos: some View {
        Card {
            ForEach(Array(candidatos.enumerated()), id: \.element.id) { indice, candidato in
                if indice > 0 { RowDivider() }
                Button { elegir(candidato) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(candidato.direccion)
                            .font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Theme.text)
                        Text([candidato.codigoPostal, candidato.municipio,
                              candidato.referencia].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 13)).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
            }
        }
    }

    private func resultado(_ casa: Catastro.CasaCompleta) -> some View {
        VStack(spacing: 14) {
            MapaCasaCompleta(casa: casa)
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Theme.line))
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    if let direccion = casa.direccion {
                        Text(direccion).font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.text)
                    }
                    Text("Referencia \(casa.referencia)")
                        .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                    ForEach(filas(casa), id: \.self) { fila in
                        Text(fila).font(.system(size: 14)).foregroundStyle(Theme.text)
                    }
                    ForEach(casa.avisos, id: \.self) { aviso in
                        Text(aviso).font(.system(size: 13)).foregroundStyle(Theme.warm)
                    }
                }
            }
            Button {
                aplicado = model.aplicarContornoCatastral(casa)
                if !aplicado {
                    problema = "El contorno es demasiado pequeño o no se pudo guardar en el plano."
                }
            } label: {
                Label(aplicado ? "Contorno añadido al plano" : "Usar el contorno como base del plano",
                      systemImage: aplicado ? "checkmark.circle.fill" : "square.dashed")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(aplicado)
            Text("Entra como una estancia más, al lado de lo que ya tengas dibujado. Nada se borra ni se mueve.")
                .font(.system(size: 13)).foregroundStyle(Theme.faint)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func filas(_ casa: Catastro.CasaCompleta) -> [String] {
        var filas: [String] = []
        if let uso = casa.uso { filas.append("Uso: \(uso)") }
        if let superficie = casa.superficie {
            filas.append("Superficie construida: \(Int(superficie)) m²")
        }
        if let ano = casa.ano, ano > 0 { filas.append("Año de construcción: \(ano)") }
        for edificio in casa.edificios {
            var partes: [String] = []
            if let plantas = edificio.plantas { partes.append("\(plantas) plantas") }
            if let superficie = edificio.superficie { partes.append("\(Int(superficie)) m²") }
            if let uso = edificio.uso { partes.append(uso) }
            if !partes.isEmpty { filas.append("Edificio: " + partes.joined(separator: " · ")) }
        }
        if !casa.calles.isEmpty || !casa.arboles.isEmpty {
            filas.append("Entorno: \(casa.calles.count) calles, \(casa.vecinos.count) edificios vecinos, \(casa.arboles.count) árboles")
        }
        return filas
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

/// El dibujo: parcela, edificio, calles, vecinos y árboles en un lienzo,
/// norte arriba y escala común para todo.
struct MapaCasaCompleta: View {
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
                          with: .color(Theme.raised))
            for vecino in casa.vecinos {
                let forma = camino(vecino.contorno, cerrar: true)
                // Más alto, más opaco: la altura se lee de un vistazo.
                let plantas = vecino.plantas ?? vecino.altura.map { Int($0 / 3) } ?? 1
                contexto.fill(forma, with: .color(
                    Theme.muted.opacity(min(0.5, 0.12 + Double(plantas) * 0.05))))
                contexto.stroke(forma, with: .color(Theme.faint), lineWidth: 1)
            }
            for calle in casa.calles {
                contexto.stroke(camino(calle.linea, cerrar: false),
                                with: .color(Theme.text.opacity(0.55)),
                                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            for arbol in casa.arboles {
                let centroArbol = enPantalla(arbol)
                contexto.fill(Path(ellipseIn: CGRect(
                    x: centroArbol.x - 4, y: centroArbol.y - 4, width: 8, height: 8)),
                    with: .color(Theme.green.opacity(0.8)))
            }
            if casa.parcela.count >= 3 {
                let forma = camino(casa.parcela, cerrar: true)
                contexto.fill(forma, with: .color(Theme.warm.opacity(0.18)))
                contexto.stroke(forma, with: .color(Theme.warm), lineWidth: 2)
            }
            for edificio in casa.edificios {
                let forma = camino(edificio.contorno, cerrar: true)
                contexto.fill(forma, with: .color(Theme.accent.opacity(0.45)))
                contexto.stroke(forma, with: .color(Theme.accent), lineWidth: 2)
            }
            let nombres = casa.calles.compactMap { calle -> (String, Catastro.Punto)? in
                guard let nombre = calle.nombre, let medio = calle.linea.dropFirst().first
                else { return nil }
                return (nombre, medio)
            }
            for (nombre, punto) in nombres.prefix(6) {
                contexto.draw(Text(nombre).font(.system(size: 10))
                    .foregroundStyle(Theme.muted), at: enPantalla(punto))
            }
        }
        .accessibilityLabel("Mapa de la parcela, el edificio y su entorno")
    }
}

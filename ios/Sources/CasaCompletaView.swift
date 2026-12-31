import SwiftUI
import MapKit
import CoreLocation
import HouseCore

/// «Casa completa»: toca tu inmueble en el mapa y resolvemos la parcela
/// y el edificio en el Catastro (CartoCiudad para la dirección). Si en
/// la parcela hay varias viviendas, se pregunta piso y puerta; si es
/// una casa única, se confirma. El resultado se ve como volumen 3D con
/// tu planta señalada y el entorno (calles, vecinos, árboles de OSM).
/// La referencia catastral a mano queda como vía secundaria.
struct CasaCompletaView: View {
    @Environment(AppModel.self) private var model
    @State private var texto = ""
    @State private var candidatos: [Catastro.Candidato] = []
    @State private var casa: Catastro.CasaCompleta?
    @State private var viviendaElegida: Catastro.Vivienda?
    @State private var vistaCatastro = "edificio"
    @State private var modeloDescargado = false
    @State private var buscando = false
    @State private var problema: String?
    @State private var aplicado = false
    @State private var camara = MapCameraPosition.region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 40.4168, longitude: -3.7038),
        span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))
    @State private var puntoTocado: CLLocationCoordinate2D?
    @State private var mostrarReferencia = false
    @State private var habitaciones: [String] = []
    /// Nombre propio de la casa, editable. Nunca la dirección ni
    /// la referencia por defecto: esas se enseñan debajo, como
    /// dato secundario, y se guardan así en el plano.
    @State private var nombreCasa = ""
    @State private var propuestaAplicada = false
    @State private var formaPasillo: Catastro.FormaPasillo = .automatica
    @StateObject private var ubicacion = UbicacionCasa()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Toca tu inmueble en el mapa. Resolvemos la parcela y el edificio en el Catastro; si hay varias viviendas te preguntamos piso y puerta.")
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                mapa
                buscadorDireccion
                if buscando { ProgressView("Buscando en la cartografía pública…") }
                if let problema {
                    Text(problema).font(.system(size: 14)).foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !candidatos.isEmpty { listaCandidatos }
                if let casa { nombreEditable(casa) }
                if let casa { viviendas(casa) }
                if let casa, viviendaElegida != nil || casa.viviendas.isEmpty {
                    propuestaPlano(casa)
                }
                if let casa { resultado(casa) }
                referenciaManual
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
        .onChange(of: viviendaElegida?.id) { _, _ in
            habitaciones = Catastro.habitacionesPropuestas(
                superficie: viviendaElegida?.superficie ?? casa?.superficie)
            propuestaAplicada = false
        }
        .onChange(of: casa?.referencia) { _, _ in
            if viviendaElegida == nil {
                habitaciones = Catastro.habitacionesPropuestas(
                    superficie: casa?.superficie)
            }
            propuestaAplicada = false
        }
        .onAppear {
            if nombreCasa.isEmpty {
                nombreCasa = model.customPlanName ?? "Mi casa"
            }
        }
        .onChange(of: ubicacion.coordenada) { _, nueva in
            if let nueva {
                camara = .region(MKCoordinateRegion(
                    center: CLLocationCoordinate2D(
                        latitude: nueva.lat, longitude: nueva.lon),
                    span: MKCoordinateSpan(latitudeDelta: 0.004,
                                           longitudeDelta: 0.004)))
            }
        }
    }

    // MARK: - Mapa tocable

    private var mapa: some View {
        MapReader { lector in
            Map(position: $camara) {
                if let puntoTocado {
                    Marker("Tu inmueble", coordinate: puntoTocado)
                        .tint(Theme.accent)
                }
                if let casa, casa.parcela.count >= 3 {
                    MapPolygon(coordinates: casa.parcela.map {
                        CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)
                    })
                    .foregroundStyle(Theme.warm.opacity(0.25))
                    .stroke(Theme.warm, lineWidth: 2)
                }
                if let casa {
                    ForEach(Array(casa.edificios.enumerated()),
                            id: \.offset) { _, edificio in
                        MapPolygon(coordinates: edificio.contorno.map {
                            CLLocationCoordinate2D(latitude: $0.lat,
                                                   longitude: $0.lon)
                        })
                        .foregroundStyle(Theme.accent.opacity(0.45))
                        .stroke(Theme.accent, lineWidth: 2)
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .frame(height: 340)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Theme.line))
            .overlay(alignment: .bottomTrailing) {
                Button {
                    ubicacion.pedir()
                } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .padding(10)
                        .background(Theme.raised, in: Circle())
                }
                .padding(12)
                .accessibilityLabel("Ir a mi ubicación")
            }
            .onTapGesture { posicion in
                guard let coordenada = lector.convert(posicion, from: .local)
                else { return }
                puntoTocado = coordenada
                resolver(punto: Catastro.Punto(
                    lat: coordenada.latitude, lon: coordenada.longitude))
            }
        }
    }

    private var buscadorDireccion: some View {
        HStack(spacing: 10) {
            TextField("Calle, número, municipio…", text: $texto)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .onSubmit { buscarDireccion() }
            Button("Buscar") { buscarDireccion() }
                .buttonStyle(.borderedProminent)
                .disabled(buscando
                    || texto.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var referenciaManual: some View {
        SeccionDesplegable(titulo: "Tengo la referencia catastral (opcional)",
                           expandido: $mostrarReferencia) {
            HStack(spacing: 10) {
                TextField("Referencia catastral", text: $texto)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                Button("Usar") { buscarReferencia() }
                    .buttonStyle(.bordered)
                    .disabled(buscando
                        || !Catastro.pareceReferencia(
                            texto.trimmingCharacters(in: .whitespaces)))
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
                        Text([candidato.codigoPostal, candidato.municipio]
                            .compactMap { $0 }.joined(separator: " · "))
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

    /// Nombre de la casa (editable) con la dirección debajo, en
    /// secundario. Al crear el plano se guarda así: nombre propio
    /// en `name`, dirección y entorno aparte.
    private func nombreEditable(_ casa: Catastro.CasaCompleta) -> some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "Nombre de tu casa")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                TextField("Mi casa", text: $nombreCasa)
                    .autocorrectionDisabled()
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .textFieldStyle(.roundedBorder)
                if let direccion = casa.direccion {
                    Text(verbatim: direccion)
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.muted)
                }
                Text(verbatim: "La dirección es solo un dato más; tu casa se llama como tú quieras.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.faint)
            }
        }
    }


    // MARK: - El inmueble por plantas (Catastro + CartoCiudad)

    /// Como el visor del Catastro: PB, 1, 2… con sus locales
    /// (1º A, 1º B, patio de luces, escalera). Orienta dentro del
    /// edificio y, cruzado con el mapa de Roborock, ayuda a decir
    /// qué vivienda es la del robot. Nada inventado: solo locales
    /// que el Catastro publica; el portal y la calle, CartoCiudad.
    @ViewBuilder
    private func inmueblePorPlantas(_ casa: Catastro.CasaCompleta) -> some View {
        let locales = casa.locales.isEmpty ? casa.viviendas : casa.locales
        let plantas = Catastro.plantasDelInmueble(locales)
        if plantas.count > 1 || locales.count > 1 {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(verbatim: "El inmueble por plantas")
                Card {
                    ForEach(Array(plantas.enumerated()), id: \.element.id) { indice, planta in
                        if indice > 0 { RowDivider() }
                        HStack(alignment: .top, spacing: 12) {
                            Text(planta.planta == "00" ? "PB" : planta.planta)
                                .font(.system(size: 13, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(planta.locales.contains {
                                    $0.referencia == viviendaElegida?.referencia
                                } ? Theme.accent : Theme.surfaceHigh)
                                .foregroundStyle(planta.locales.contains {
                                    $0.referencia == viviendaElegida?.referencia
                                } ? Color.white : Theme.text)
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(planta.locales.map { local in
                                    var texto = local.etiquetaCorta
                                    if let superficie = local.superficie {
                                        texto += " · \(Int(superficie.rounded())) m²"
                                    }
                                    if local.esComun { texto += " (común)" }
                                    return texto
                                }.joined(separator: "   "))
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.text)
                                if let total = planta.superficieTotal {
                                    Text("\(planta.etiqueta) · \(Int(total.rounded())) m² construidos")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.muted)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                }
                if let orientacion = Catastro.orientacionPortal(casa) {
                    Footnote(text: orientacion.explicacion
                        + " Las zonas comunes de tu planta (escalera, patio de luces) quedan fuera del mapa de Roborock: si el robot recorre casi toda la superficie de tu vivienda, el cruce lo propone al importar su plano.")
                } else {
                    Footnote(text: "Locales publicados por el Catastro. Las zonas comunes (escalera, patio de luces) quedan fuera del mapa de Roborock y orientan la entrada.")
                }
            }
        }
    }

    // MARK: - Viviendas: piso/puerta o casa única

    @ViewBuilder
    private func viviendas(_ casa: Catastro.CasaCompleta) -> some View {
        if casa.viviendas.count > 1 {
            VStack(spacing: 10) {
                SectionTitle(verbatim: "¿Cuál es tu vivienda?")
                Card {
                    ForEach(Array(casa.viviendas.enumerated()),
                            id: \.element.id) { indice, vivienda in
                        if indice > 0 { RowDivider() }
                        Button { viviendaElegida = vivienda } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(vivienda.etiqueta)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundStyle(Theme.text)
                                    if let superficie = vivienda.superficie {
                                        Text("\(Int(superficie)) m²")
                                            .font(.system(size: 13))
                                            .foregroundStyle(Theme.muted)
                                    }
                                }
                                Spacer()
                                if viviendaElegida?.id == vivienda.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowButtonStyle())
                    }
                }
                Footnote(text: "En esta parcela hay \(casa.viviendas.count) viviendas. Elige la tuya y su planta quedará señalada en el volumen 3D.")
            }
        } else if casa.viviendas.count == 1 {
            Card(padding: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "house.fill").foregroundStyle(Theme.accent)
                    Text("Es una casa única: una sola vivienda en la parcela.")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    if viviendaElegida == nil {
                        Button("Confirmar") {
                            viviendaElegida = casa.viviendas.first
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
        }
    }

    // MARK: - Propuesta de plano: corregir, no dibujar

    /// Hacer el mapa es un coñazo y a nadie le gusta: preguntamos qué
    /// habitaciones hay (con propuesta según la superficie pública) y
    /// generamos el plano repartido dentro del contorno. Solo quedan
    /// los detalles por corregir en el editor.
    private func propuestaPlano(_ casa: Catastro.CasaCompleta) -> some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "¿Qué habitaciones hay?")
            Footnote(text: "Te proponemos estas según los \(Int(viviendaElegida?.superficie ?? casa.superficie ?? 0)) m² públicos de tu vivienda. Añade, quita o renombra: el plano se genera solo dentro del contorno y luego solo corriges detalles.")
            Card {
                ForEach(Array(habitaciones.enumerated()),
                        id: \.offset) { indice, _ in
                    if indice > 0 { RowDivider() }
                    HStack(spacing: 10) {
                        Image(systemName: "door.left.hand.open")
                            .foregroundStyle(Theme.accent)
                        TextField("Habitación", text: $habitaciones[indice])
                            .autocorrectionDisabled()
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Button {
                            habitaciones.remove(at: indice)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(Theme.red)
                        }
                        .accessibilityLabel("Quitar \(habitaciones[indice])")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["Dormitorio", "Baño", "Cocina", "Estudio",
                             "Terraza", "Pasillo", "Trastero"],
                            id: \.self) { extra in
                        Button {
                            let repetidas = habitaciones.filter {
                                $0.hasPrefix(extra)
                            }.count
                            habitaciones.append(repetidas == 0
                                ? extra : "\(extra) \(repetidas + 1)")
                        } label: {
                            Label(extra, systemImage: "plus")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            SectionTitle(verbatim: "¿Cómo es tu pasillo?")
            Footnote(text: "La mayoría no es recto: gira, se bifurca o rodea. Elige su forma y las habitaciones se reparten alrededor, cada una con su puerta al pasillo.")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Catastro.FormaPasillo.allCases, id: \.self) { forma in
                        Button {
                            formaPasillo = forma
                        } label: {
                            Text(verbatim: forma.etiqueta)
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(formaPasillo == forma ? Theme.accent : Theme.muted)
                        .accessibilityLabel("Pasillo \(forma.etiqueta)")
                    }
                }
            }
            vistaPreviaPropuesta(casa)
            Button {
                propuestaAplicada = model.aplicarPropuestaCatastral(
                    casa, habitaciones: habitaciones,
                    superficieVivienda: viviendaElegida?.superficie,
                    nombre: nombreCasa, vivienda: viviendaElegida,
                    forma: formaPasillo)
                if !propuestaAplicada {
                    problema = "No se pudo generar el plano: falta el contorno público o alguna habitación."
                }
            } label: {
                Label(propuestaAplicada
                        ? "Plano creado: corrige los detalles"
                        : "Crear el plano con esta propuesta",
                      systemImage: propuestaAplicada
                        ? "checkmark.circle.fill" : "wand.and.stars")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(propuestaAplicada
                || habitaciones.allSatisfy {
                    $0.trimmingCharacters(in: .whitespaces).isEmpty
                })
            Footnote(text: "Se abre el editor encima para mover, renombrar o ajustar cada habitación. Nada de lo que ya tengas dibujado se borra.")
        }
    }

    /// Vista previa del reparto automático, con la proporción real
    /// del contorno público.
    private func vistaPreviaPropuesta(
        _ casa: Catastro.CasaCompleta) -> some View {
        let contorno = casa.edificios.first?.contorno ?? casa.parcela
        let metros = Catastro.contornoEnMetros(contorno)
        let ancho = max(4, metros.map { $0[0] }.max() ?? 10)
        let fondo = max(4, metros.map { $0[1] }.max() ?? 8)
        let reparto = Catastro.repartoPropuesta(
            habitaciones: habitaciones, ancho: ancho, fondo: fondo,
            forma: formaPasillo)
        return Canvas { contexto, tamano in
            let escala = min(tamano.width / ancho, tamano.height / fondo)
            let origenX = (tamano.width - ancho * escala) / 2
            let origenY = (tamano.height - fondo * escala) / 2
            for pieza in reparto {
                // Cada estancia por su contorno: pasillo en L/T/U/Z/Y,
                // trapecios y medio hexágono se ven como son.
                var camino = Path()
                for (indice, punto) in pieza.poligono.enumerated() {
                    let destino = CGPoint(
                        x: origenX + punto[0] * escala,
                        y: origenY + punto[1] * escala)
                    if indice == 0 { camino.move(to: destino) }
                    else { camino.addLine(to: destino) }
                }
                camino.closeSubpath()
                let esPasillo = pieza.nombre.lowercased()
                    .contains("pasillo")
                    || pieza.nombre.lowercased().contains("recibidor")
                contexto.fill(camino, with: .color(
                    (esPasillo ? Theme.warm : Theme.accent)
                        .opacity(esPasillo ? 0.30 : 0.16)))
                contexto.stroke(camino, with: .color(
                    esPasillo ? Theme.warm : Theme.accent),
                                lineWidth: 1.4)
                let rect = CGRect(
                    x: origenX + pieza.rect[0] * escala,
                    y: origenY + pieza.rect[1] * escala,
                    width: pieza.rect[2] * escala,
                    height: pieza.rect[3] * escala)
                if rect.width > 52, rect.height > 26 {
                    let centro = pieza.poligono.reduce(
                        CGPoint.zero) {
                        CGPoint(x: $0.x + $1[0], y: $0.y + $1[1])
                    }
                    let n = CGFloat(max(1, pieza.poligono.count))
                    contexto.draw(
                        Text(pieza.nombre)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.text),
                        at: CGPoint(
                            x: origenX + centro.x / n * escala,
                            y: origenY + centro.y / n * escala))
                }
            }
        }
        .frame(height: 230)
        .background(Theme.raised)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(Theme.line))
        .accessibilityLabel("Vista previa del plano propuesto")
    }

    // MARK: - Resultado 3D

    private func resultado(_ casa: Catastro.CasaCompleta) -> some View {
        VStack(spacing: 14) {
            Picker("Vista del Catastro", selection: $vistaCatastro) {
                Text("Edificio 3D").tag("edificio")
                Text("Parcela 3D").tag("parcela")
                Text("Croquis").tag("croquis")
                Text("Fachada").tag("fachada")
                Text("Locales").tag("locales")
            }
            .pickerStyle(.segmented)
            Group {
                switch vistaCatastro {
                case "parcela":
                    VolumenCasaCompleta(
                        casa: casa,
                        plantaSenalada: viviendaElegida?.numeroPlanta,
                        soloParcela: true)
                case "croquis":
                    CroquisCatastro(casa: casa)
                case "fachada":
                    fotoFachada(casa)
                case "locales":
                    inmueblePorPlantas(casa)
                default:
                    VolumenCasaCompleta(
                        casa: casa,
                        plantaSenalada: viviendaElegida?.numeroPlanta)
                }
            }
            .frame(minHeight: vistaCatastro == "locales" ? 0 : 360)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Theme.line))
            datosDeUnVistazo(casa)
            Footnote(text: "Arrastra para girar el volumen. Tu edificio va en color, tu planta señalada si la elegiste, los vecinos en gris según su altura y las calles con su nombre.")
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: Catastro.nombrePropio(
                        nombreCasa, direccion: casa.direccion,
                        referencia: casa.referencia))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    if let direccion = casa.direccion {
                        Text(direccion).font(.system(size: 13.5))
                            .foregroundStyle(Theme.muted)
                    }
                    if let viviendaElegida {
                        Text(viviendaElegida.etiqueta)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    Text("Referencia \(viviendaElegida?.referencia ?? casa.referencia)")
                        .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                    ForEach(filas(casa), id: \.self) { fila in
                        Text(fila).font(.system(size: 14)).foregroundStyle(Theme.text)
                    }
                    ForEach(casa.avisos, id: \.self) { aviso in
                        Text(aviso).font(.system(size: 13)).foregroundStyle(Theme.warm)
                    }
                }
            }
            if let visor = Catastro.urlVisor3D(
                referencia: viviendaElegida?.referencia
                    ?? casa.referencia) {
                Link(destination: visor) {
                    Label("Abrir el Visor 3D del Catastro",
                          systemImage: "building.2.crop.circle")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            Button {
                modeloDescargado = model.descargarModeloCatastro(casa)
            } label: {
                Label(modeloDescargado
                        || model.modeloCatastroDescargado?.referencia
                            == casa.referencia
                      ? "Modelo del Catastro descargado"
                      : "Descargar modelo del Catastro",
                      systemImage: "arrow.down.circle")
            }
            .buttonStyle(SecondaryButtonStyle())
            Footnote(text: Catastro.ModeloDescargado(casa: casa)
                .situacion(vivienda: viviendaElegida)
                + " El modelo se guarda en tu plano y se reutiliza sin red para situar la propiedad y cruzarla con Roborock.")
            Button {
                aplicado = model.aplicarContornoCatastral(
                    casa, nombre: nombreCasa, vivienda: viviendaElegida)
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


    /// Foto de fachada publicada por el Catastro para esta parcela.
    @ViewBuilder
    private func fotoFachada(_ casa: Catastro.CasaCompleta) -> some View {
        if let url = Catastro.urlFotoFachada(referencia: casa.referencia) {
            AsyncImage(url: url) { fase in
                switch fase {
                case .success(let imagen):
                    imagen.resizable().scaledToFill()
                case .failure:
                    VStack(spacing: 8) {
                        Image(systemName: "building.2")
                            .font(.system(size: 34))
                            .foregroundStyle(Theme.muted)
                        Text("El Catastro no publica foto de fachada de este inmueble.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.raised)
                default:
                    ProgressView("Pidiendo la foto al Catastro…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.raised)
                }
            }
            .accessibilityLabel("Foto de fachada del Catastro")
        }
    }

    /// Todo lo público, junto y de un vistazo: parcela, edificio,
    /// plantas, superficie, uso, año y entorno. Con atribución abajo.
    private func datosDeUnVistazo(_ casa: Catastro.CasaCompleta) -> some View {
        var datos: [(String, String, String)] = []
        if casa.parcela.count >= 3 {
            datos.append(("square.dashed", "Parcela",
                          "\(Int(superficiePoligono(casa.parcela))) m²"))
        }
        if let edificio = casa.edificios.first {
            if let plantas = edificio.plantas {
                datos.append(("building.2.fill", "Plantas", "\(plantas)"))
            }
            if let superficie = edificio.superficie {
                datos.append(("ruler.fill", "Edificio",
                              "\(Int(superficie)) m²"))
            }
        }
        if let superficie = casa.superficie {
            datos.append(("house.fill", "Tu vivienda",
                          "\(Int(superficie)) m²"))
        }
        if casa.viviendas.count > 1 {
            datos.append(("person.2.fill", "Viviendas",
                          "\(casa.viviendas.count)"))
        }
        if let uso = casa.uso {
            datos.append(("tag.fill", "Uso", uso))
        }
        if let ano = casa.ano, ano > 0 {
            datos.append(("calendar", "Construido", "\(ano)"))
        }
        if !casa.calles.isEmpty {
            datos.append(("road.lanes", "Calles", "\(casa.calles.count)"))
        }
        if !casa.vecinos.isEmpty {
            let maxima = casa.vecinos.compactMap {
                $0.plantas ?? $0.altura.map { Int($0 / 3) }
            }.max()
            datos.append(("building.fill", "Vecinos",
                          maxima.map { "\(casa.vecinos.count) · hasta " + textoCantidad($0, singular: "planta", plural: "plantas") }
                              ?? "\(casa.vecinos.count)"))
        }
        if !casa.arboles.isEmpty {
            datos.append(("tree.fill", "Árboles", "\(casa.arboles.count)"))
        }
        return VStack(spacing: 10) {
            SectionTitle(verbatim: "Todo esto es información pública")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104),
                                         spacing: 10)],
                      spacing: 10) {
                ForEach(Array(datos.enumerated()), id: \.offset) { _, dato in
                    Card(padding: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Image(systemName: dato.0)
                                .foregroundStyle(Theme.accent)
                            Text(dato.2)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(2)
                            Text(dato.1)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Footnote(text: "Parcela y edificio del Catastro, dirección de CartoCiudad y calles, vecinos y árboles de OpenStreetMap. Sin cuenta y sin claves: es cartografía pública, con su atribución al final de la pantalla.")
        }
    }

    private func superficiePoligono(_ puntos: [Catastro.Punto]) -> Double {
        guard let primero = puntos.first, puntos.count >= 3 else { return 0 }
        let metrosLat = 111_320.0
        let metrosLon = 111_320.0 * cos(primero.lat * .pi / 180)
        let xy = puntos.map {
            (x: ($0.lon - primero.lon) * metrosLon,
             y: ($0.lat - primero.lat) * metrosLat)
        }
        var suma = 0.0
        for i in xy.indices {
            let a = xy[i], b = xy[(i + 1) % xy.count]
            suma += a.x * b.y - b.x * a.y
        }
        return abs(suma) / 2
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
            if let plantas = edificio.plantas { partes.append(textoCantidad(plantas, singular: "planta", plural: "plantas")) }
            if let superficie = edificio.superficie { partes.append("\(Int(superficie)) m²") }
            if let uso = edificio.uso { partes.append(uso) }
            if !partes.isEmpty { filas.append("Edificio: " + partes.joined(separator: " · ")) }
        }
        if !casa.calles.isEmpty || !casa.arboles.isEmpty {
            filas.append("Entorno: "
                + textoCantidad(casa.calles.count, singular: "calle",
                                plural: "calles") + ", "
                + textoCantidad(casa.vecinos.count,
                                singular: "edificio vecino",
                                plural: "edificios vecinos") + ", "
                + textoCantidad(casa.arboles.count, singular: "árbol",
                                plural: "árboles"))
        }
        return filas
    }

    // MARK: - Acciones

    private func resolver(punto: Catastro.Punto) {
        buscando = true
        problema = nil
        aplicado = false
        viviendaElegida = nil
        Task {
            do {
                let referencia = try await Catastro.referenciaEn(punto)
                casa = try await Catastro.casaCompleta(
                    referencia: referencia, centro: punto)
                candidatos = []
            } catch {
                problema = "Ahí no hay parcela catastral (o el Catastro no respondió). Toca justo sobre tu edificio o busca tu dirección."
            }
            buscando = false
        }
    }

    private func buscarDireccion() {
        let consulta = texto.trimmingCharacters(in: .whitespaces)
        guard !consulta.isEmpty else { return }
        buscando = true
        problema = nil
        candidatos = []
        Task {
            do {
                candidatos = try await Catastro.buscarDireccion(consulta)
                if let primero = candidatos.first?.punto {
                    camara = .region(MKCoordinateRegion(
                        center: CLLocationCoordinate2D(
                            latitude: primero.lat, longitude: primero.lon),
                        span: MKCoordinateSpan(latitudeDelta: 0.003,
                                               longitudeDelta: 0.003)))
                }
                if candidatos.isEmpty {
                    problema = "No se ha encontrado esa dirección. Revisa la calle, el número y el municipio, o toca tu inmueble en el mapa."
                }
            } catch {
                problema = error.localizedDescription
            }
            buscando = false
        }
    }

    private func buscarReferencia() {
        let consulta = texto.trimmingCharacters(in: .whitespaces)
        buscando = true
        problema = nil
        viviendaElegida = nil
        Task {
            do {
                casa = try await Catastro.casaCompleta(referencia: consulta)
                centrarEnCasa()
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
        viviendaElegida = nil
        Task {
            do {
                if let punto = candidato.punto {
                    puntoTocado = CLLocationCoordinate2D(
                        latitude: punto.lat, longitude: punto.lon)
                    let referencia = try await Catastro.referenciaEn(punto)
                    casa = try await Catastro.casaCompleta(
                        referencia: referencia,
                        direccion: candidato.direccion, centro: punto)
                } else if let referencia = candidato.referencia {
                    casa = try await Catastro.casaCompleta(
                        referencia: referencia,
                        direccion: candidato.direccion)
                } else {
                    problema = "Ese candidato no trae coordenadas."
                }
                if casa != nil { candidatos = []; centrarEnCasa() }
            } catch {
                problema = error.localizedDescription
            }
            buscando = false
        }
    }

    private func centrarEnCasa() {
        guard let centro = casa?.centro else { return }
        camara = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: centro.lat, longitude: centro.lon),
            span: MKCoordinateSpan(latitudeDelta: 0.0025,
                                   longitudeDelta: 0.0025)))
    }
}

/// Ubicación solo cuando la persona pulsa el botón del mapa.
final class UbicacionCasa: NSObject, ObservableObject,
    CLLocationManagerDelegate {
    @Published var coordenada: Catastro.Punto?
    private let gestor = CLLocationManager()

    override init() {
        super.init()
        gestor.delegate = self
        gestor.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func pedir() {
        gestor.requestWhenInUseAuthorization()
        gestor.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        if let c = locations.last?.coordinate {
            coordenada = Catastro.Punto(lat: c.latitude, lon: c.longitude)
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {}
}

/// Volumen 3D del edificio y su entorno: extrusión isométrica del
/// contorno catastral por plantas, vecinos según altura, calles y
/// árboles, con la planta elegida señalada. Arrastra para girar.
struct VolumenCasaCompleta: View {
    let casa: Catastro.CasaCompleta
    var plantaSenalada: Int?
    var soloParcela = false
    @State private var azimut = 35.0
    @State private var azimutBase = 35.0

    var body: some View {
        Canvas { contexto, tamano in
            dibujar(contexto, tamano)
        }
        .background(Theme.raised)
        .gesture(DragGesture()
            .onChanged { gesto in
                azimut = azimutBase + Double(gesto.translation.width) * 0.4
            }
            .onEnded { _ in azimutBase = azimut })
        .accessibilityLabel("Volumen 3D de tu edificio y su entorno")
    }

    private func dibujar(_ contexto: GraphicsContext, _ tamano: CGSize) {
        let todos = casa.parcela + casa.edificios.flatMap(\.contorno)
            + casa.vecinos.flatMap(\.contorno) + casa.calles.flatMap(\.linea)
            + casa.arboles
        guard let centro = casa.centro ?? todos.first else { return }
        let metrosLat = 111_320.0
        let metrosLon = 111_320.0 * cos(centro.lat * .pi / 180)
        func enMetros(_ punto: Catastro.Punto) -> (x: Double, z: Double) {
            ((punto.lon - centro.lon) * metrosLon,
             (centro.lat - punto.lat) * metrosLat)
        }
        let puntos = todos.map(enMetros)
        let radio = max(25, (puntos.map { max(abs($0.x), abs($0.z)) }.max() ?? 50))
        let escala = min(tamano.width, tamano.height) / (radio * 2.6)
        let rad = azimut * .pi / 180
        let cosA = cos(rad), sinA = sin(rad)
        let inclinacion = 0.55
        func proyectar(_ p: (x: Double, z: Double), altura: Double) -> CGPoint {
            let x = p.x * cosA - p.z * sinA
            let z = p.x * sinA + p.z * cosA
            return CGPoint(
                x: tamano.width / 2 + x * escala,
                y: tamano.height * 0.62 + z * escala * inclinacion
                    - altura * escala)
        }
        func camino(_ linea: [Catastro.Punto], altura: Double,
                    cerrar: Bool) -> Path {
            var camino = Path()
            for (indice, punto) in linea.enumerated() {
                let destino = proyectar(enMetros(punto), altura: altura)
                if indice == 0 { camino.move(to: destino) }
                else { camino.addLine(to: destino) }
            }
            if cerrar { camino.closeSubpath() }
            return camino
        }
        func extruir(_ contorno: [Catastro.Punto], altura: Double,
                     color: Color, opacidad: Double) {
            guard contorno.count >= 3, altura > 0 else { return }
            // Paredes: cada arista como cara, ordenadas por profundidad.
            let aristas = zip(contorno, contorno.dropFirst() + contorno.prefix(1))
            let ordenadas = aristas.sorted { a, b in
                let pa = enMetros(a.0), pb = enMetros(b.0)
                return (pa.x * sinA + pa.z * cosA)
                    < (pb.x * sinA + pb.z * cosA)
            }
            for (a, b) in ordenadas {
                var cara = Path()
                cara.move(to: proyectar(enMetros(a), altura: 0))
                cara.addLine(to: proyectar(enMetros(b), altura: 0))
                cara.addLine(to: proyectar(enMetros(b), altura: altura))
                cara.addLine(to: proyectar(enMetros(a), altura: altura))
                cara.closeSubpath()
                contexto.fill(cara, with: .color(color.opacity(opacidad)))
                contexto.stroke(cara, with: .color(color.opacity(0.7)),
                                lineWidth: 0.7)
            }
            let techo = camino(contorno, altura: altura, cerrar: true)
            contexto.fill(techo, with: .color(color.opacity(min(1, opacidad + 0.25))))
            contexto.stroke(techo, with: .color(color), lineWidth: 1.2)
        }

        // Suelo: parcela y calles.
        if casa.parcela.count >= 3 {
            let forma = camino(casa.parcela, altura: 0, cerrar: true)
            contexto.fill(forma, with: .color(Theme.warm.opacity(0.20)))
            contexto.stroke(forma, with: .color(Theme.warm), lineWidth: 1.6)
        }
        for calle in casa.calles {
            contexto.stroke(camino(calle.linea, altura: 0, cerrar: false),
                            with: .color(Theme.text.opacity(0.5)),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round,
                                               lineJoin: .round))
        }
        if soloParcela, casa.parcela.count >= 3 {
            // La parcela como maqueta baja: su contorno extruido y
            // los edificios solo como huella, sin altura inventada.
            extruir(casa.parcela, altura: 1.2,
                    color: Theme.warm, opacidad: 0.45)
            for edificio in casa.edificios {
                let huella = camino(edificio.contorno, altura: 1.25,
                                    cerrar: true)
                contexto.fill(huella,
                              with: .color(Theme.accent.opacity(0.5)))
                contexto.stroke(huella, with: .color(Theme.accent),
                                lineWidth: 1.6)
            }
            return
        }
        // Vecinos primero, tu edificio encima.
        for vecino in casa.vecinos {
            let plantas = vecino.plantas
                ?? vecino.altura.map { max(1, Int($0 / 3)) } ?? 2
            extruir(vecino.contorno, altura: Double(plantas) * 3,
                    color: Theme.muted, opacidad: 0.35)
        }
        for arbol in casa.arboles {
            let base = proyectar(enMetros(arbol), altura: 0)
            let copa = proyectar(enMetros(arbol), altura: 5)
            var tronco = Path()
            tronco.move(to: base); tronco.addLine(to: copa)
            contexto.stroke(tronco, with: .color(Theme.green.opacity(0.7)),
                            lineWidth: 1.6)
            contexto.fill(Path(ellipseIn: CGRect(
                x: copa.x - 5, y: copa.y - 5, width: 10, height: 10)),
                with: .color(Theme.green.opacity(0.85)))
        }
        for edificio in casa.edificios {
            let plantas = max(1, edificio.plantas ?? 2)
            extruir(edificio.contorno, altura: Double(plantas) * 3,
                    color: Theme.accent, opacidad: 0.55)
            // Banda de tu planta, señalada sobre el volumen.
            if let plantaSenalada, plantaSenalada >= 0,
               plantaSenalada < plantas {
                let base = Double(plantaSenalada) * 3
                extruir(edificio.contorno, altura: base + 3,
                        color: Theme.warm, opacidad: 0.0)
                let banda = camino(edificio.contorno, altura: base + 3,
                                   cerrar: true)
                contexto.stroke(banda, with: .color(Theme.warm),
                                lineWidth: 3)
                let bandaBase = camino(edificio.contorno, altura: base,
                                       cerrar: true)
                contexto.stroke(bandaBase, with: .color(Theme.warm),
                                lineWidth: 3)
            }
        }
        let nombres = casa.calles.compactMap { calle -> (String, Catastro.Punto)? in
            guard let nombre = calle.nombre, let medio = calle.linea.dropFirst().first
            else { return nil }
            return (nombre, medio)
        }
        for (nombre, punto) in nombres.prefix(6) {
            contexto.draw(Text(nombre).font(.system(size: 10))
                .foregroundStyle(Theme.muted),
                at: proyectar(enMetros(punto), altura: 0))
        }
    }
}


/// Croquis en planta del inmueble: parcela, edificios, calles y
/// portal (CartoCiudad) en 2D norte arriba, como el croquis del
/// Catastro. Solo contornos publicados; nada dibujado a ojo.
struct CroquisCatastro: View {
    let casa: Catastro.CasaCompleta

    var body: some View {
        Canvas { contexto, tamano in
            let todos = casa.parcela + casa.edificios.flatMap(\.contorno)
                + casa.calles.flatMap(\.linea)
            guard let centro = casa.centro ?? todos.first else { return }
            let metrosLon = 111_320.0 * cos(centro.lat * .pi / 180)
            func enMetros(_ p: Catastro.Punto) -> (x: Double, z: Double) {
                ((p.lon - centro.lon) * metrosLon,
                 (centro.lat - p.lat) * 111_320.0)
            }
            let puntos = todos.map(enMetros)
            let radio = max(20, puntos.map {
                max(abs($0.x), abs($0.z))
            }.max() ?? 40)
            let escala = min(tamano.width, tamano.height) / (radio * 2.3)
            func proyectar(_ p: Catastro.Punto) -> CGPoint {
                let m = enMetros(p)
                return CGPoint(x: tamano.width / 2 + m.x * escala,
                               y: tamano.height / 2 + m.z * escala)
            }
            func camino(_ linea: [Catastro.Punto],
                        cerrar: Bool) -> Path {
                var camino = Path()
                for (i, punto) in linea.enumerated() {
                    if i == 0 { camino.move(to: proyectar(punto)) }
                    else { camino.addLine(to: proyectar(punto)) }
                }
                if cerrar { camino.closeSubpath() }
                return camino
            }
            for calle in casa.calles {
                contexto.stroke(
                    camino(calle.linea, cerrar: false),
                    with: .color(Theme.text.opacity(0.45)),
                    style: StrokeStyle(lineWidth: 5, lineCap: .round))
                if let nombre = calle.nombre,
                   let medio = calle.linea.dropFirst().first {
                    contexto.draw(
                        Text(nombre).font(.system(size: 11))
                            .foregroundStyle(Theme.muted),
                        at: proyectar(medio))
                }
            }
            if casa.parcela.count >= 3 {
                let parcela = camino(casa.parcela, cerrar: true)
                contexto.fill(parcela,
                              with: .color(Theme.warm.opacity(0.16)))
                contexto.stroke(parcela, with: .color(Theme.warm),
                                style: StrokeStyle(lineWidth: 1.8,
                                                   dash: [6, 4]))
            }
            for edificio in casa.edificios {
                let forma = camino(edificio.contorno, cerrar: true)
                contexto.fill(forma,
                              with: .color(Theme.accent.opacity(0.35)))
                contexto.stroke(forma, with: .color(Theme.accent),
                                lineWidth: 1.8)
                if let plantas = edificio.plantas,
                   let primero = edificio.contorno.first {
                    contexto.draw(
                        Text(verbatim: textoCantidad(plantas, singular: "planta", plural: "plantas"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.accent),
                        at: proyectar(primero))
                }
            }
            if let portal = casa.centro {
                let punto = proyectar(portal)
                contexto.fill(
                    Path(ellipseIn: CGRect(x: punto.x - 5,
                                           y: punto.y - 5,
                                           width: 10, height: 10)),
                    with: .color(Theme.red))
                contexto.draw(
                    Text("Portal").font(.system(size: 11,
                                                weight: .semibold))
                        .foregroundStyle(Theme.red),
                    at: CGPoint(x: punto.x + 26, y: punto.y))
            }
            contexto.draw(
                Text("N ↑").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted),
                at: CGPoint(x: tamano.width - 28, y: 20))
        }
        .background(Theme.raised)
        .accessibilityLabel("Croquis en planta de la parcela y el edificio")
    }
}

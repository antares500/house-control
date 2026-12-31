import SwiftUI

/// Empieza la casa propia del usuario en este teléfono: un nombre y una
/// tarjeta desde la que empezar (una habitación, un ejemplo o el escaneo
/// LiDAR). Dentro de «nueva casa» va empujada en su pila (`incrustada`),
/// sin pila propia ni botón de cancelar: atrás vuelve a las tarjetas.
/// `plantillaInicial` preselecciona el ejemplo cuando se llega desde la
/// tarjeta «Desde un ejemplo»; `nil` es dibujar desde una habitación.
struct NewHomeView: View {
    var incrustada = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno")
    @State private var template: String?
    @State private var confirmReplace = false
    /// Escanear con LiDAR elegido en vez de una distribución.
    @State private var scan = false
    @FocusState private var typing: Bool

    init(incrustada: Bool = false, plantillaInicial: String? = nil) {
        self.incrustada = incrustada
        _template = State(initialValue: plantillaInicial)
    }

    private let templates: [(id: String?, title: String, detail: String, symbol: String)] = [
        (nil, String(localized: "One room", comment: "Casa nueva: empezar desde una sola habitación vacía"),
         String(localized: "Draw the rest yourself, or add your devices to it", comment: "Casa nueva: bajo Una habitación"), "square.dashed"),
        ("studio", String(localized: "Studio layout", comment: "Casa nueva: empezar desde el estudio de demostración"),
         String(localized: "3 rooms with furniture, to adapt", comment: "Casa nueva: bajo una distribución desde la que empezar"), "square.split.bottomrightquarter.fill"),
        ("home", String(localized: "Apartment layout", comment: "Casa nueva: empezar desde el piso de demostración"),
         String(localized: "5 rooms with furniture, to adapt", comment: "Casa nueva: bajo una distribución desde la que empezar"), "building.2.fill"),
        ("house", String(localized: "House on two floors", comment: "Casa nueva: empezar desde la casa de demostración"),
         String(localized: "10 rooms and stairs, to adapt", comment: "Casa nueva: bajo una distribución desde la que empezar"), "stairs"),
    ]

    var body: some View {
        Group {
            if incrustada {
                contenido
            } else {
                NavigationStack { contenido }
                    .presentationBackground(Theme.background)
                    .presentationDragIndicator(.visible)
            }
        }
        .preferredColorScheme(Theme.esquema)
    }

    private var contenido: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    SectionTitle("Name")
                    Card(padding: 16) {
                        InputField(title: String(localized: "What do you call it?", comment: "Casa nueva: etiqueta del campo del nombre"), text: $name,
                                   prompt: String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno"), focused: typing) {
                            TextField("", text: $name)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.words)
                                .focused($typing)
                                .submitLabel(.done)
                        }
                    }
                }
                VStack(spacing: 10) {
                    SectionTitle("Start from")
                    #if ROOM_SCAN
                    // La tarjeta se ve siempre: sin LiDAR dice qué hace falta en
                    // vez de esconder que el escaneo existe.
                    Button { scan = true } label: {
                        ContenidoTarjetaDescriptiva(
                            symbol: "cube.transparent.fill", tint: Theme.green,
                            title: String(localized: "Scan with LiDAR"),
                            detail: model.canScan
                                ? String(localized: "Walk through it with the camera; lamps and ACs pinned on the way")
                                : Device.isPad ? String(localized: "Needs an iPad with a LiDAR camera")
                                : String(localized: "Needs an iPhone with a LiDAR camera"),
                            badge: "Beta", seleccionado: scan)
                    }
                    .buttonStyle(TarjetaBotonStyle())
                    .disabled(!model.canScan)
                    .opacity(model.canScan ? 1 : 0.55)
                    #endif
                    // Ejemplos y habitación vacía como tarjetas en rejilla,
                    // no como lista: cada una dice qué trae antes de elegirla.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 10)],
                              spacing: 10) {
                        ForEach(Array(templates.enumerated()), id: \.offset) { _, option in
                            Button { template = option.id; scan = false } label: {
                                ContenidoTarjetaDescriptiva(
                                    symbol: option.symbol,
                                    tint: option.id == nil ? Theme.warm : Theme.accent,
                                    title: option.title, detail: option.detail,
                                    badge: option.id == nil ? nil : "Ejemplo",
                                    seleccionado: !scan && template == option.id,
                                    horizontal: false,
                                    alturaMinima: 118)
                            }
                            .buttonStyle(TarjetaBotonStyle())
                        }
                    }
                    Footnote(text: scan ? String(localized: "The camera opens next. Nothing here changes until you save the scan.")
                             : String(localized: "The editor opens next: drag rooms and lamps with a finger, pinch to zoom. Lamps and air conditioners stay simulated until you link them to your real devices."))
                }
                Button {
                    if scan { startScan() } else if model.hasCustomPlan { confirmReplace = true } else { create() }
                } label: {
                    if scan { Label("Start scanning", systemImage: "viewfinder") }
                    else { Label("Create and edit", systemImage: "pencil.and.ruler.fill") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                .confirmationDialog(model.customPlanName.map { String(localized: "Replace \($0)?", comment: "Casa nueva: sustituir la casa propia del usuario; el marcador es su nombre") }
                                    ?? String(localized: "Replace your home?"), isPresented: $confirmReplace, titleVisibility: .visible) {
                    Button("Replace", role: .destructive) { create() }
                } message: {
                    Text(replaceMessage)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle("New home")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .toolbar {
            // Incrustada manda el botón atrás de la pila; suelta, cancelar cierra la hoja.
            if !incrustada {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private var replaceMessage: String {
        guard let mac = model.macName else {
            return Device.isPad
                ? String(localized: "This iPad keeps one home of your own. Export the current one from the editor first if you want to keep it.")
                : String(localized: "This iPhone keeps one home of your own. Export the current one from the editor first if you want to keep it.")
        }
        return Device.isPad
            ? String(localized: "This iPad keeps one home of your own, and \(mac) gets the new one too.", comment: "El marcador es el nombre del ordenador enlazado")
            : String(localized: "This iPhone keeps one home of your own, and \(mac) gets the new one too.", comment: "El marcador es el nombre del ordenador enlazado")
    }

    /// El escaneo pregunta antes de sustituir nada, una vez que hay algo que guardar.
    private func startScan() {
        #if ROOM_SCAN
        model.openScan(name: name.trimmingCharacters(in: .whitespaces))
        dismiss()
        #endif
    }

    private func create() {
        model.createHome(name: name.trimmingCharacters(in: .whitespaces), template: template)
        dismiss()
    }
}

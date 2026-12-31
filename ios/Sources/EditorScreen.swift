import SwiftUI
import UniformTypeIdentifiers

/// El editor de la casa, a pantalla completa: el mismo editor web que el del Mac, adaptado a un teléfono.
/// Las conexiones se abren como hojas nativas encima; los archivos van por los selectores del sistema.
struct EditorScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ZStack {
            Theme.background.ignoresSafeArea()
            if let web = model.editorWeb {
                HomeWebView(web: web).ignoresSafeArea()
            }
        }
        .sheet(item: $model.editorSheet, onDismiss: { model.editorSheetClosed() }) { route in
            NavigationStack {
                Group {
                    switch route {
                    #if SMART_LIFE
                    case .smartLife: SmartLifeView()
                    #endif
                    case .homeAssistant: HomeAssistantView()
                    case .hue: HueView()
                    case .homebridge: HomebridgeView()
                    case .roborock: RoborockView()
                    case .proveedor(let marca):
                        // Proveedores directos también desde el editor.
                        VistaMarcaProveedora(
                            marca: marca, gestor: model.gestorProveedores)
                    case .casasProveedores:
                        VistaCasasProveedores(gestor: model.gestorProveedores)
                    case .saludConexiones:
                        SaludConexionesView(gestor: model.gestorProveedores)
                    default: EmptyView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { model.editorSheet = nil }.fontWeight(.semibold)
                    }
                }
            }
            .environment(\.insideEditor, true)
            .environment(model)
            .presentationBackground(Theme.background)
            .presentationDragIndicator(.visible)
            .preferredColorScheme(Theme.esquema)
        }
        .fileImporter(isPresented: $model.editorImporting, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            model.editorImported(result.map { $0.first }.flatMap { url in url.map { .success($0) } ?? .failure(CocoaError(.userCancelled)) })
        } onCancellation: {
            model.editorImported(nil)
        }
        .fileExporter(isPresented: Binding(get: { model.editorExport != nil }, set: { if !$0 { model.editorExported(false) } }),
                      document: model.editorExport, contentType: .json,
                      defaultFilename: model.editorExport?.filename) { result in
            model.editorExported((try? result.get()) != nil)
        }
        .preferredColorScheme(Theme.esquema)
        .statusBarHidden(false)
    }
}

/// Un archivo de plano para el «Guardar en Archivos» del sistema.
struct PlanFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    let name: String

    var filename: String {
        let safe = name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        return safe.split(separator: "-").joined(separator: "-").isEmpty ? "home.json" : "\(safe.split(separator: "-").joined(separator: "-")).json"
    }

    init(data: Data, name: String) {
        self.data = data
        self.name = name
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        name = "Home"
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

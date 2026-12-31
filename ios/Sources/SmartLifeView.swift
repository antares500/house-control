#if SMART_LIFE
import SwiftUI
import HouseCore
import HouseProviders
import HouseProvidersBridge

/// Inicia sesión en Smart Life / Tuya Smart en este iPhone con usuario y
/// contraseña, como en la aplicación oficial: es la vía principal y no se
/// sale de House Control. Sin QR en el iPhone (no se puede abrir Smart
/// Life y apuntar a la propia pantalla); el código solo aparece si Tuya
/// exige verificación MFA. La contraseña no se guarda.
struct SmartLifeView: View {
    @Environment(AppModel.self) private var model
    @State private var usuario = ""
    @State private var contrasena = ""
    @State private var pais = ""
    @State private var app = "smartLife"
    @State private var codigo = ""
    @State private var pideCodigo = false
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var foco: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if model.smartLifeConnected && !model.smartLifeExpired {
                    connected
                } else {
                    formulario
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
            .animation(.spring(response: 0.5, dampingFraction: 0.85),
                       value: model.smartLifeConnected)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle("Smart Life")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .onAppear {
            let guardado = model.smartLifeLoginGuardado
            if usuario.isEmpty { usuario = guardado["usuario"] ?? "" }
            if pais.isEmpty { pais = guardado["pais"] ?? "" }
            if let guardada = guardado["app"], !guardada.isEmpty {
                app = guardada
            }
        }
    }

    private var formulario: some View {
        VStack(spacing: 16) {
            if model.smartLifeExpired {
                Label {
                    Text(verbatim: "La sesión caducó. Vuelve a entrar "
                        + "con usuario y contraseña.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
            }
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    campo("usuario", titulo: "Usuario (correo o teléfono)",
                          prompt: "tu@correo.es", teclado: .emailAddress,
                          texto: $usuario)
                    InputField(title: "Contraseña", text: $contrasena,
                               prompt: "No se guarda",
                               focused: foco == "contrasena") {
                        SecureField("", text: $contrasena)
                            .focused($foco, equals: "contrasena")
                            .submitLabel(.go)
                            .onSubmit { conectar() }
                    }
                    if problem != nil && !pideCodigo {
                        campo("pais", titulo: "País de tu cuenta (prefijo)",
                              prompt: "34", teclado: .numberPad, texto: $pais)
                    }
                    if problem != nil && !pideCodigo {
                        Picker("¿Con qué app creaste la cuenta?", selection: $app) {
                            Text(verbatim: "Smart Life").tag("smartLife")
                            Text(verbatim: "Tuya Smart").tag("tuyaSmart")
                        }
                        .pickerStyle(.segmented)
                    }
                    if pideCodigo {
                        InputField(title: "Código de verificación",
                                   text: $codigo, prompt: "123456",
                                   focused: foco == "codigo") {
                            TextField("", text: $codigo)
                                .keyboardType(.numberPad)
                                .textContentType(.oneTimeCode)
                                .autocorrectionDisabled()
                                .focused($foco, equals: "codigo")
                                .onChange(of: codigo) { _, nuevo in
                                    let digitos = nuevo.filter(\.isNumber)
                                    if digitos != nuevo { codigo = digitos }
                                    if digitos.count >= 6, !busy {
                                        conectar()
                                    }
                                }
                        }
                    }
                }
            }
            if let problem { ProblemLabel(text: problem) }
            Button(action: conectar) {
                if busy { ProgressView().tint(.white) }
                else {
                    Label {
                        Text(verbatim: pideCodigo
                            ? "Confirmar código" : "Entrar")
                    } icon: {
                        Image(systemName:
                            "person.crop.circle.badge.checkmark")
                    }
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy
                || usuario.trimmingCharacters(in: .whitespaces).isEmpty
                || contrasena.isEmpty
                || (pideCodigo && codigo.isEmpty))
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Label {
                        Text(verbatim: "Como en la aplicación oficial")
                    } icon: {
                        Image(systemName: "questionmark.circle")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    Text(verbatim: "Entra con la misma cuenta que usas "
                        + "en Smart Life o Tuya Smart; elige arriba cuál "
                        + "es. No hace falta cuenta de desarrollador ni "
                        + "escanear ningún código. El código de "
                        + "verificación solo se pide si Tuya lo exige. "
                        + "Entrar aquí puede cerrar la sesión en la "
                        + "aplicación oficial por el límite de sesiones "
                        + "de Tuya.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Footnote(text: "La contraseña no se guarda: solo quedan el "
                + "usuario, el país, la aplicación y la sesión en el "
                + "llavero de este iPhone.")
        }
    }

    @ViewBuilder
    private func campo(
        _ clave: String, titulo: String, prompt: String,
        teclado: UIKeyboardType, texto: Binding<String>
    ) -> some View {
        InputField(title: titulo, text: texto, prompt: prompt,
                   focused: foco == clave) {
            TextField("", text: texto)
                .keyboardType(teclado)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($foco, equals: clave)
        }
    }

    private func conectar() {
        foco = nil
        busy = true
        problem = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let paso = try await model.conectarSmartLife(
                    usuario: usuario, contrasena: contrasena,
                    pais: pais, app: app,
                    codigo: pideCodigo && !codigo.isEmpty ? codigo : nil)
                switch paso {
                case .conectado:
                    contrasena = ""
                    codigo = ""
                    pideCodigo = false
                case .necesitaCodigo(let detalle):
                    pideCodigo = true
                    problem = detalle
                case .necesitaClaves(let detalle):
                    problem = detalle
                default:
                    problem = "No se pudo entrar. Vuelve a intentarlo."
                }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private var connected: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72, weight: .medium))
                .foregroundStyle(Theme.green)
                .symbolEffect(.bounce, value: model.smartLifeConnected)
                .padding(.top, 50)
            Text(verbatim: "Smart Life está conectado")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text(verbatim: model.linkedDevices == 0
                 ? "Ahora enlaza las lámparas y aires acondicionados de "
                    + "tu plano con tus dispositivos: Ajustes › "
                    + "Dispositivos, o en el editor."
                 : model.linkedDevices == 1
                    ? "1 dispositivo de tu plano ya es el de verdad."
                    : textoCantidadDispositivos(model.linkedDevices)
                        + " de tu plano ya son los de verdad.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Button {
                model.showSettings = false
                model.editorSheet = nil
            } label: {
                Text(verbatim: "Hecho")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 14)
        }
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }
}
#endif

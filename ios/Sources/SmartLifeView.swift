#if SMART_LIFE
import SwiftUI
import Photos
import HouseCore

/// Inicia sesión en Smart Life en este iPhone. El inicio se confirma escaneando un código QR con
/// la app Smart Life, que vive en este mismo teléfono. Así que el código va a Fotos, donde
/// el escáner de Smart Life puede abrirlo, o a otra pantalla: un Mac enlazado lo muestra solo.
struct SmartLifeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var userCode = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var login: Login?
    @State private var onMac = false
    @State private var saved: Bool?
    @FocusState private var typing: Bool

    private struct Login: Equatable {
        let token: String
        let content: String
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if model.smartLifeConnected && !model.smartLifeExpired {
                    connected
                } else if let login {
                    code(login)
                } else {
                    entry
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: login)
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: model.smartLifeConnected)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle("Smart Life")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .onAppear {
            if userCode.isEmpty { userCode = model.suggestedUserCode }
            // Reconectando una sesión caducada: el User Code propio de la cuenta ya se conoce.
            if userCode.isEmpty { userCode = model.smartLifeUserCode }
            // HOUSE_SMARTLIFE_QR=<texto> muestra el paso del código con ese contenido (capturas, comprobaciones de interfaz);
            // no se envía nada a Tuya por ello.
            if login == nil, let demo = ProcessInfo.processInfo.environment["HOUSE_SMARTLIFE_QR"] {
                login = Login(token: "", content: demo)
            }
        }
        .onChange(of: model.suggestedUserCode) { _, code in if userCode.isEmpty { userCode = code } }
        .onDisappear { _ = model.showOnMac(nil) }
        // De vuelta de la app Smart Life: no esperar a la siguiente consulta para enterarse.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let login, !login.token.isEmpty, !model.smartLifeConnected || model.smartLifeExpired else { return }
            Task { _ = await model.finishLogin(token: login.token, userCode: userCode) }
        }
        // Preguntar cada dos segundos si el inicio se confirmó, mientras el código esté en pantalla.
        .task(id: login) {
            guard let login, !login.token.isEmpty else { return }
            for _ in 0..<150 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { return }
                if await model.finishLogin(token: login.token, userCode: userCode) { return }
            }
            self.login = nil
            problem = String(localized: "The code expired before it was scanned. Show a new one.", comment: "Smart Life: el código QR de inicio agotó el tiempo")
        }
    }

    // MARK: - Paso 1: el User Code

    private var entry: some View {
        VStack(spacing: 16) {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("User Code", comment: "Smart Life: el User Code de la cuenta, como lo llama la app Smart Life")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                    TextField("", text: $userCode, prompt: Text("From the Smart Life app", comment: "Smart Life: marcador del campo User Code").foregroundStyle(Theme.faint))
                        .font(.system(size: 20, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($typing)
                        .onSubmit { begin() }
                        .padding(.horizontal, 14)
                        .frame(height: 52)
                        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(typing ? Theme.accent : Theme.line))
                    if !model.suggestedUserCode.isEmpty, userCode == model.suggestedUserCode {
                        Label("Filled in from your computer", systemImage: "laptopcomputer")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
            }
            Button(action: begin) {
                if busy { ProgressView().tint(.white) } else { Label("Show sign-in code", systemImage: "qrcode") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy || userCode.trimmingCharacters(in: .whitespaces).isEmpty)

            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Where is the User Code?", systemImage: "questionmark.circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text("In the Smart Life (or Tuya Smart) app: **Me → Settings → Account and Security**, at the bottom of the list. No Tuya developer account is needed.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func begin() {
        typing = false
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do {
                let ticket = try await model.beginLogin(userCode: userCode)
                login = Login(token: ticket.token, content: ticket.qrContent)
                onMac = model.showOnMac(ticket.qrContent)
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    // MARK: - Paso 2: el código

    private func code(_ login: Login) -> some View {
        VStack(spacing: 18) {
            if onMac, let mac = model.macName {
                Card(padding: 16) {
                    HStack(alignment: .top, spacing: 14) {
                        IconBadge(symbol: "laptopcomputer", tint: Theme.green)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("The code is on \(mac)").font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                            Text(Device.isPad
                                 ? String(localized: "Switch to Smart Life on this iPad, tap the scanner on its Home tab and point it at the computer's screen. The code stays there while you are away; come back here when you have confirmed.")
                                 : String(localized: "Switch to Smart Life on this iPhone, tap the scanner on its Home tab and point it at the computer's screen. The code stays there while you are away; come back here when you have confirmed."))
                                .font(.system(size: 14)).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else {
                Card(padding: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(Device.isPad ? String(localized: "Scan it with Smart Life on this iPad", comment: "Smart Life: «eso» es el código QR de inicio")
                             : String(localized: "Scan it with Smart Life on this iPhone", comment: "Smart Life: «eso» es el código QR de inicio"))
                            .font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                        step(1, "Save the code to Photos (below).")
                        step(2, "In Smart Life tap **+** → **Scan**, then the **photo** icon, and pick the code.")
                        step(3, "Confirm the login and come back here.")
                        Text("Or show it on another screen: share it to a computer or tablet, or pair a Mac or PC and it appears there.")
                            .font(.system(size: 13.5)).foregroundStyle(Theme.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let image = QRCode.image(for: login.content, scale: 12) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(18)
                    .frame(width: 250, height: 250)
                    .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .accessibilityLabel("Smart Life sign-in code")
            }

            HStack(spacing: 8) {
                ProgressView().tint(Theme.muted).controlSize(.small)
                Text("Waiting for you to confirm in Smart Life…")
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
            }

            if !onMac, let png = QRCode.png(for: login.content, scale: 16) {
                Button { save(png) } label: {
                    Label(saved == true ? String(localized: "Saved to Photos") : String(localized: "Save code to Photos", comment: "Smart Life: guarda el código QR de inicio en Fotos"),
                          systemImage: saved == true ? "checkmark.circle.fill" : "photo.badge.arrow.down")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PrimaryButtonStyle())
                if saved == false {
                    ProblemLabel(text: String(localized: "House Control may not add to Photos. Allow it in Settings → Privacy & Security → Photos, or share the code instead.", comment: "Smart Life; la ruta está en Ajustes de iOS"))
                }
            }

            HStack(spacing: 10) {
                if let png = QRCode.png(for: login.content, scale: 16) {
                    ShareLink(item: QRImage(png: png), preview: SharePreview("Smart Life sign-in code")) {
                        Label("Share code", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                if !onMac, model.macName != nil {
                    Button { onMac = model.showOnMac(login.content) } label: { Label("Show on computer", systemImage: "laptopcomputer") }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            Button("Cancel") {
                _ = model.showOnMac(nil)
                self.login = nil
                saved = nil
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Theme.muted)
            .padding(.top, 4)
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: "\(number)")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.warm)
                .frame(width: 24, height: 24)
                .background(Theme.warm.opacity(0.16), in: Circle())
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Añade el código a Fotos (pidiendo solo permiso para añadir, no para leer).
    private func save(_ png: Data) {
        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                saved = false
                Haptics.shared.play("error")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
                }
                saved = true
                Haptics.shared.play("success")
            } catch {
                saved = false
                Haptics.shared.play("error")
            }
        }
    }

    // MARK: - Hecho

    private var connected: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72, weight: .medium))
                .foregroundStyle(Theme.green)
                .symbolEffect(.bounce, value: model.smartLifeConnected)
                .padding(.top, 50)
            Text("Smart Life is connected")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(model.linkedDevices == 0
                 ? String(localized: "Now link the lamps and air conditioners of your plan to your devices: Settings → Devices, or in the editor.")
                 : String(localized: "\(model.linkedDevices) devices in your floor plan are now the real thing.", comment: "Smart Life conectado: el número de lámparas y aires acondicionados del plano que ahora conmutan dispositivos reales"))
                .font(.system(size: 15))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Button("Done") {
                model.showSettings = false
                model.editorSheet = nil
            }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 14)
        }
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }
}

/// El código de inicio de sesión como PNG, para la hoja de compartir.
private struct QRImage: Transferable {
    let png: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
            .suggestedFileName(String(localized: "Smart Life sign-in code", comment: "Nombre de archivo del código QR compartido (sin .png)") + ".png")
    }
}
#endif

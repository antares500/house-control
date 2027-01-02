import SwiftUI
import HouseCore
import HouseProviders
import HouseProvidersBridge

// Pantallas de conexión de los proveedores directos (Aqara, Tapo, Xiaomi,
// Ring, SmartThings, 4HEAT, Ariston NET y Tuya con usuario y contraseña,
// como en su app oficial; sin QR en el iPhone). Reutilizan las piezas de
// Ajustes y «conectar primero»:
// misma fila, mismas tarjetas, mismos campos. Textos nuevos en español;
// la traducción completa va en un commit aparte y no se pisa aquí.

/// Aspecto de cada marca en filas y cabeceras.
enum AspectoMarca {
    static func simbolo(_ marca: ProviderID) -> String {
        switch marca {
        case .tuya: return "powerplug.fill"
        case .aqara: return "sensor.fill"
        case .tapo: return "powerplug.portrait.fill"
        case .xiaomi: return "house.and.flag.fill"
        case .ring: return "bell.fill"
        case .smartThings: return "square.grid.2x2.fill"
        case .fourHeat: return "flame.fill"
        case .aristonNet: return "thermometer.medium"
        }
    }

    static func tinte(_ marca: ProviderID) -> Color {
        switch marca {
        case .tuya: return ConnectionLook.smartLife
        case .aqara: return Color(red: 0.35, green: 0.75, blue: 1)
        case .tapo: return Color(red: 1, green: 0.62, blue: 0.25)
        case .xiaomi: return Color(red: 1, green: 0.45, blue: 0.3)
        case .ring: return Color(red: 0.3, green: 0.65, blue: 1)
        case .smartThings: return Color(red: 0.45, green: 0.55, blue: 1)
        case .fourHeat: return Color(red: 1, green: 0.5, blue: 0.35)
        case .aristonNet: return Color(red: 0.9, green: 0.35, blue: 0.4)
        }
    }
}

/// Tarjeta de una marca directa para la rejilla de todas las marcas
/// (`MarcasUnificadas`): nombre y estado, sin agrupar por vía. La vía
/// fácil o segura se elige dentro de la marca, en su pantalla.
struct TarjetaMarcaProveedora: View {
    let marca: ProviderID
    @ObservedObject var gestor: GestorProveedoresDirectos

    var body: some View {
        ContenidoTarjetaDescriptiva(
            symbol: AspectoMarca.simbolo(marca),
            tint: AspectoMarca.tinte(marca),
            title: marca.displayName,
            detail: gestor.textoEstado(marca),
            on: gestor.estaConectada(marca),
            horizontal: false, alturaMinima: 138)
    }
}

/// Pantalla de conexión de una marca: estado, paso guiado que toque
/// (código, QR, autorización, claves), dispositivos y desconexión.
struct VistaMarcaProveedora: View {
    let marca: ProviderID
    @ObservedObject var gestor: GestorProveedoresDirectos
    /// En la ventana de «Añadir conexión», al conectar con éxito se
    /// pasa al modal del dispositivo añadido; en el listado de
    /// conexiones es `nil` y la pantalla se queda como está.
    var alConectar: (() -> Void)? = nil
    @Environment(\.insideEditor) private var dentroDelEditor

    @State private var campos: [String: String] = [:]
    @State private var secretos: [String: String] = [:]
    @State private var codigo = ""
    @State private var paso: PasoConexion?
    @State private var problema: String?
    @State private var ocupado = false
    @State private var confirmarDesconexion = false
    @State private var mostrarIdentidadTapo = false
    @State private var mostrarIdentidadAqara = false
    @State private var avisoIdentidadAqara: String?
    // Campos que la app oficial no pide: plegados y opcionales.
    /// Vía fácil o segura elegida en esta marca (ver `SelectorVia`).
    @State private var via: ViaConexion = .facil
    @State private var mostrarAvanzado = false
    // Claves de proyecto que la app oficial no pide: plegadas, pero necesarias.
    @State private var mostrarClaves = false
    @State private var nubeIdentidadTapo = TapoCloud.tapo
    @State private var regionXiaomi = XiaomiRegion.europa
    @State private var appTuya = "smartLife"
    @State private var buscarTodasXiaomi = true
    @State private var encendidoPorConfirmar: ProviderDevice?
    @State private var dispositivoAbierto: ProviderDevice?
    @State private var escenas: [GestorProveedoresDirectos.EscenaDeMarca]?
    @State private var problemaEscenas: String?
    @State private var escenaEnCurso: String?
    @FocusState private var foco: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                estado
                if let paso { pasoGuiado(paso) }
                if gestor.estaConectada(marca) {
                    // Pulsar una conexión enseña primero sus casas y
                    // sus dispositivos, no el formulario de acceso.
                    SeccionEnlazarCasasMarca(gestor: gestor, marca: marca)
                    dispositivos
                    seccionEscenas
                    DisclosureGroup {
                        formulario
                    } label: {
                        Text(verbatim: "Volver a conectar")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                    }
                } else {
                    formulario
                }
                notaHonesta
                if gestor.estaConectada(marca) || gestor.estaConfigurada(marca) {
                    botonDesconectar
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle(marca.displayName)
        .sheet(item: $dispositivoAbierto) { dispositivo in
            VistaFamiliaDispositivo(dispositivo: dispositivo, gestor: gestor)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .task {
            if campos.isEmpty {
                campos = gestor.resumenConfiguracion(marca)
                if let region = campos["region"].flatMap(XiaomiRegion.init(rawValue:)) {
                    regionXiaomi = region
                }
                buscarTodasXiaomi = campos["buscarTodas"] != "no"
                if let app = campos["app"], !app.isEmpty { appTuya = app }
            }
        }
        .confirmationDialog(
            "¿Encender la caldera?",
            isPresented: Binding(
                get: { encendidoPorConfirmar != nil },
                set: { if !$0 { encendidoPorConfirmar = nil } }),
            titleVisibility: .visible
        ) {
            Button("Encender", role: .destructive) {
                if let dispositivo = encendidoPorConfirmar {
                    encender(dispositivo, confirmada: true)
                }
                encendidoPorConfirmar = nil
            }
        } message: {
            Text(verbatim: "Es un aparato de combustión: solo se enciende "
                + "con tu confirmación explícita y dentro de los límites "
                + "que declara su mapa de parámetros.")
        }
    }

    // MARK: - Estado y dispositivos

    private var estado: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: "Cuenta")
            Card {
                HStack(spacing: 14) {
                    IconBadge(symbol: AspectoMarca.simbolo(marca),
                              tint: AspectoMarca.tinte(marca))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: marca.displayName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        HStack(spacing: 7) {
                            if gestor.estaConectada(marca) {
                                StatusDot(color: Theme.green, pulsing: false)
                            }
                            Text(verbatim: gestor.textoEstado(marca))
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.muted)
                                .lineLimit(3)
                        }
                    }
                    Spacer(minLength: 0)
                    if ocupado { ProgressView().tint(Theme.muted) }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 64)
            }
            if let problema {
                ProblemLabel(text: problema)
            }
            if gestor.estaConectada(marca) {
                HStack(spacing: 10) {
                    if !dentroDelEditor {
                        NavigationLink(value: SettingsRoute.devices) {
                            Label { Text(verbatim: "Enlazar con el plano") }
                                icon: { Image(systemName: "link") }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    Button { refrescar() } label: {
                        Label { Text(verbatim: "Actualizar") }
                            icon: { Image(systemName: "arrow.clockwise") }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(ocupado)
                }
            }
        }
    }

    private var dispositivos: some View {
        VStack(spacing: 18) {
            SectionTitle(verbatim: "Dispositivos")
            if gestor.dispositivos(de: marca).isEmpty {
                Card {
                    Text(verbatim: "La cuenta no ha devuelto dispositivos.")
                        .font(.system(size: 15)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
            // Agrupados por la casa de la cuenta y, dentro, por
            // habitación: tocar uno abre su detalle de familia
            // (cámara, enchufe, lámpara, tele…) con sus datos.
            ForEach(gestor.casasDeMarca(marca)) { casa in
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "house.fill")
                            .foregroundStyle(Theme.warm)
                        Text(verbatim: casa.nombre)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text(verbatim: "\(casa.dispositivos.count)")
                            .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 6)
                    Card {
                        ForEach(Array(casa.dispositivos.enumerated()),
                                id: \.element.id) { indice, dispositivo in
                            if indice > 0 { RowDivider() }
                            FilaDispositivoProveedor(
                                dispositivo: dispositivo,
                                alCambiarEncendido: { encendido in
                                    cambiarEncendido(dispositivo, encendido: encendido)
                                })
                                .contentShape(Rectangle())
                                .onTapGesture { dispositivoAbierto = dispositivo }
                        }
                    }
                }
            }
            Footnote(text: "Toca un dispositivo para ver qué es y sus "
                + "datos. Los canales de una regleta y los hijos de una "
                + "pasarela aparecen como dispositivos propios.")
        }
    }

    /// Escenas de la cuenta, solo donde la vía constatada las
    /// expone (hoy SmartThings): se crean y se editan en la app
    /// oficial y aquí se ejecutan con un toque. Si la cuenta no
    /// devuelve ninguna, se dice; si falla, el error de la marca.
    @ViewBuilder private var seccionEscenas: some View {
        if gestor.escenasDisponibles(marca) {
            VStack(spacing: 18) {
                SectionTitle(verbatim: "Escenas de tu cuenta")
                if let problemaEscenas {
                    ProblemLabel(text: problemaEscenas)
                } else if let escenas {
                    if escenas.isEmpty {
                        Card {
                            Text(verbatim: "Tu cuenta no ha devuelto "
                                + "escenas. Se crean en la app oficial "
                                + "de SmartThings, como rutinas "
                                + "manuales, y aparecerán aquí.")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity,
                                       alignment: .leading)
                                .padding(16)
                        }
                    } else {
                        Card {
                            ForEach(Array(escenas.enumerated()),
                                    id: \.element.id) { indice, escena in
                                if indice > 0 { RowDivider() }
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading,
                                           spacing: 2) {
                                        Text(verbatim: escena.nombre)
                                            .font(.system(
                                                size: 15,
                                                weight: .semibold))
                                            .foregroundStyle(Theme.text)
                                        if let casa = escena.casa,
                                           !casa.isEmpty {
                                            Text(verbatim: casa)
                                                .font(.system(size: 13))
                                                .foregroundStyle(Theme.muted)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    if escenaEnCurso == escena.id {
                                        ProgressView()
                                    } else {
                                        Button("Ejecutar") {
                                            ejecutarEscena(escena)
                                        }
                                        .buttonStyle(.bordered)
                                        .disabled(escenaEnCurso != nil)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }
                    }
                } else {
                    Card {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(verbatim: "Preguntando a tu cuenta…")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.muted)
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                    }
                }
                Footnote(text: "Las escenas se crean y se editan en "
                    + "la app oficial de SmartThings; aquí solo se "
                    + "ejecutan.")
            }
            .task { await cargarEscenas() }
        }
    }

    private func cargarEscenas() async {
        guard escenas == nil, problemaEscenas == nil else { return }
        do {
            escenas = try await gestor.escenas(de: marca)
        } catch {
            problemaEscenas = error.localizedDescription
        }
    }

    private func ejecutarEscena(
        _ escena: GestorProveedoresDirectos.EscenaDeMarca
    ) {
        escenaEnCurso = escena.id
        problemaEscenas = nil
        Task { @MainActor in
            defer { escenaEnCurso = nil }
            do {
                try await gestor.ejecutarEscena(escena)
            } catch {
                problemaEscenas = error.localizedDescription
            }
        }
    }

    private var botonDesconectar: some View {
        Button { confirmarDesconexion = true } label: {
            Text(verbatim: "Desconectar \(marca.displayName)")
        }
        .buttonStyle(SecondaryButtonStyle(tint: Theme.red))
        .confirmationDialog(
            "¿Desconectar \(marca.displayName)?",
            isPresented: $confirmarDesconexion, titleVisibility: .visible
        ) {
            Button("Desconectar", role: .destructive) {
                Task { @MainActor in
                    await gestor.desconectar(marca: marca)
                    paso = nil
                    secretos = [:]
                    codigo = ""
                }
            }
        } message: {
            Text(verbatim: "Se borran las credenciales y la sesión "
                + "guardadas de esta marca en este dispositivo. Tus casas "
                + "y asignaciones se conservan para cuando vuelvas a conectar.")
        }
    }

    // MARK: - Paso guiado

    @ViewBuilder
    private func pasoGuiado(_ paso: PasoConexion) -> some View {
        switch paso {
        case .conectado:
            EmptyView()
        case .necesitaCodigo(let detalle), .necesitaClaves(let detalle):
            VStack(spacing: 10) {
                SectionTitle(verbatim: "Falta un paso")
                Card(padding: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(verbatim: detalle)
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        if case .necesitaCodigo = paso {
                            campoCodigoVerificacion
                        }
                    }
                }
                if case .necesitaCodigo = paso {
                    Button { confirmarCodigo() } label: {
                        if ocupado { ProgressView().tint(.white) }
                        else { Text(verbatim: "Confirmar código") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(ocupado || codigo.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        case .necesitaQR:
            // En el iPhone no se ofrece QR: no se puede abrir Mi Home y
            // apuntar a la propia pantalla. Se entra con usuario y
            // contraseña en el formulario de abajo.
            EmptyView()
        case .necesitaAutorizacion(let url):
            VStack(spacing: 10) {
                SectionTitle(verbatim: marca == .aqara ? "Entra en tu cuenta Aqara" : "Autoriza en Samsung")
                Card(padding: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(verbatim: marca == .aqara
                            ? "Abre la página oficial de Aqara, entra con tu "
                                + "usuario y contraseña y autoriza. Aqara "
                                + "volverá sola a House Control para "
                                + "terminar; si tu URI registrada es "
                                + "otra, pega aquí el código o la URL "
                                + "completa de redirección. Tu contraseña "
                                + "no pasa por House Control."
                            : "Abre la autorización, entra en tu "
                                + "cuenta SmartThings y acepta. Samsung "
                                + "volverá sola a House Control para "
                                + "terminar; si tu URI registrada es "
                                + "otra, pega aquí el código o la URL "
                                + "completa de redirección.")
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        Link(destination: url) {
                            Label { Text(verbatim: "Abrir autorización") }
                                icon: { Image(systemName: "arrow.up.right.square") }
                        }
                        .font(.system(size: 15, weight: .semibold))
                        Button {
                            UIPasteboard.general.string = url.absoluteString
                        } label: {
                            Label { Text(verbatim: "Copiar URL de autorización") }
                                icon: { Image(systemName: "doc.on.doc") }
                        }
                        .font(.system(size: 15, weight: .semibold))
                        campo("codigo", titulo: "Código o URL de redirección",
                              prompt: "Pégalo aquí", secreto: false, enlace: $codigo)
                    }
                }
                Button { confirmarCodigo() } label: {
                    if ocupado { ProgressView().tint(.white) }
                    else { Text(verbatim: "Confirmar autorización") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(ocupado || codigo.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    // MARK: - Formulario por marca

    @ViewBuilder
    private var formulario: some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: gestor.estaConectada(marca)
                ? "Volver a conectar" : "Conectar")
            SelectorVia(via: $via,
                        detalleFacil: detalleViaFacil,
                        detalleSegura: detalleViaSegura)
                .onChange(of: via) { _, nueva in aplicarVia(nueva) }
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    switch marca {
                    case .aqara:
                        // Vía principal y única a la vista: entrar con
                        // la cuenta. Sin identidad inyectada, frase
                        // clara y nada que conseguir por su parte.
                        campo("cuenta", titulo: "Cuenta Aqara (correo o teléfono)", prompt: "tu@correo.es", secreto: false, teclado: .emailAddress)
                        campoSecreto("contrasena", titulo: "Contraseña Aqara", prompt: "No se guarda")
                        Button { conectar() } label: {
                            Text(verbatim: "Entrar con usuario y contraseña")
                        }
                        .disabled(ocupado)
                        seccionIdentidadAqara
                        SeccionDesplegable(titulo: "Avanzado (opcional)", expandido: $mostrarClaves) {
                            VStack(alignment: .leading, spacing: 14) {
                                campo("cuenta", titulo: "Cuenta Aqara (correo o teléfono)",
                                      prompt: "tu@correo.es", secreto: false,
                                      teclado: .emailAddress)
                                campo("appId", titulo: "appId (avanzado)",
                                      prompt: "appId", secreto: false)
                                campo("keyId", titulo: "keyId", prompt: "keyId",
                                      secreto: false)
                                campoSecreto("appKey", titulo: "appKey",
                                             prompt: secretoGuardado)
                                campo("urlBase", titulo: "Base de la API (vacía: Europa)",
                                      prompt: "https://open-ger.aqara.com/v3.0/open/api",
                                      secreto: false, teclado: .URL)
                                Button { conectarCodigoAqara() } label: {
                                    Text(verbatim: "Pedir código a Aqara (avanzado)")
                                }
                                .disabled(ocupado)
                            }
                        }
                    case .tapo:
                        campo("correo", titulo: "Correo de tu cuenta TP-Link",
                              prompt: "tu@correo.es", secreto: false,
                              teclado: .emailAddress)
                        campoSecreto("contrasena", titulo: "Contraseña TP-Link",
                                     prompt: secretoGuardado)
                        SeccionDesplegable(titulo: "Identidad de aplicación (avanzado)", expandido: $mostrarIdentidadTapo) {
                            VStack(alignment: .leading, spacing: 14) {
                                Picker("Nube de la identidad",
                                       selection: $nubeIdentidadTapo) {
                                    Text(verbatim: "Tapo").tag(TapoCloud.tapo)
                                    Text(verbatim: "Kasa").tag(TapoCloud.kasa)
                                }
                                .pickerStyle(.segmented)
                                campo("claveAcceso", titulo: "Clave de acceso",
                                      prompt: "AccessKey", secreto: false)
                                campoSecreto("claveSecreta", titulo: "Clave secreta",
                                             prompt: secretoGuardado)
                                campo("tipoApp", titulo: "Tipo de aplicación (appType)",
                                      prompt: "appType", secreto: false)
                                campo("versionApp", titulo: "Versión de la aplicación",
                                      prompt: "1.0", secreto: false)
                                campo("plataforma", titulo: "Plataforma",
                                      prompt: "iOS", secreto: false)
                                campo("urlBase", titulo: "URL base de la nube",
                                      prompt: "https://…", secreto: false,
                                      teclado: .URL)
                                campo("urlNBU",
                                      titulo: "URL NBU de casas y habitaciones (opcional)",
                                      prompt: "https://…", secreto: false,
                                      teclado: .URL)
                                Text(verbatim: "Solo si tu identidad trae la base NBU de TP-Link: con ella, cámaras, enchufes y demás aparecen en la casa y la habitación de tu cuenta Tapo. Vacía, se conecta igual y la organización es la de House Control. La app oficial no la pide.")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    case .xiaomi:
                        campo("usuario", titulo: "Usuario Xiaomi (correo, teléfono o ID)",
                              prompt: "tu@correo.es", secreto: false,
                              teclado: .emailAddress)
                        campoSecreto("contrasena", titulo: "Contraseña Xiaomi",
                                     prompt: "No se guarda")
                        SeccionDesplegable(titulo: "Región de tu cuenta: \(nombreRegion(regionXiaomi))", expandido: $mostrarAvanzado) {
                            VStack(alignment: .leading, spacing: 14) {
                                Picker("Región de tu cuenta Mi Home",
                                       selection: $regionXiaomi) {
                                    ForEach(XiaomiRegion.allCases, id: \.self) { region in
                                        Text(verbatim: nombreRegion(region)).tag(region)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(Theme.accent)
                                Toggle(isOn: $buscarTodasXiaomi) {
                                    Text(verbatim: "Buscar también en las demás regiones")
                                        .font(.system(size: 15)).foregroundStyle(Theme.text)
                                }
                                .tint(Theme.accent)
                            }
                        }
                    case .ring:
                        campo("correo", titulo: "Correo de tu cuenta Ring",
                              prompt: "tu@correo.es", secreto: false,
                              teclado: .emailAddress)
                        campoSecreto("contrasena", titulo: "Contraseña Ring",
                                     prompt: "No se guarda")
                    case .smartThings:
                        Text(verbatim: "SmartThings aún no se puede conectar desde House Control: falta la identidad de aplicación que Samsung exige a terceros y no tienes que conseguir nada. Cuando esté, entrarás con tu cuenta Samsung en la página oficial, como en su app. Mientras, tus dispositivos siguen en SmartThings.")
                            .font(.system(size: 14)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        SeccionDesplegable(titulo: "Avanzado (opcional)", expandido: $mostrarClaves) {
                            VStack(alignment: .leading, spacing: 14) {
                                campo("idCliente", titulo: "clientId de tu aplicación de acceso",
                                      prompt: "clientId", secreto: false)
                                campoSecreto("secretoCliente", titulo: "clientSecret",
                                             prompt: secretoGuardado)
                            }
                        }
                        SeccionDesplegable(titulo: "Avanzado (opcional)", expandido: $mostrarAvanzado) {
                            campo("urlRedireccion", titulo: "URI de redirección registrada",
                                  prompt: "housecontrol://smartthings",
                                  secreto: false, teclado: .URL)
                        }
                    case .fourHeat:
                        campo("usuario", titulo: "Usuario 4HEAT",
                              prompt: "tu@correo.es", secreto: false,
                              teclado: .emailAddress)
                        campoSecreto("contrasena", titulo: "Contraseña 4HEAT",
                                     prompt: secretoGuardado)
                        // Como en la app oficial: usuario y contraseña.
                        // El ID y el PIN solo hacen falta si tu estufa no
                        // aparece al conectar.
                        SeccionDesplegable(titulo: "Si no aparece tu estufa (opcional)", expandido: $mostrarAvanzado) {
                            VStack(alignment: .leading, spacing: 14) {
                                campo("idDispositivo",
                                      titulo: "Identificador de la estufa (opcional)",
                                      prompt: "Solo si no aparece tu estufa",
                                      secreto: false)
                                campoSecreto("pin",
                                             titulo: "PIN de emparejamiento (opcional)",
                                             prompt: secretoGuardado,
                                             teclado: .numberPad)
                            }
                        }
                    case .aristonNet:
                        campo("usuario", titulo: "Usuario Ariston NET",
                              prompt: "tu@correo.es", secreto: false,
                              teclado: .emailAddress)
                        campoSecreto("contrasena", titulo: "Contraseña Ariston NET",
                                     prompt: secretoGuardado)
                    case .tuya:
                        // Como en la app oficial: usuario y contraseña,
                        // país y qué aplicación usa la cuenta. Sin QR en
                        // el iPhone y sin pedir nada más.
                        campo("usuario",
                              titulo: "Usuario (correo o teléfono)",
                              prompt: "tu@correo.es", secreto: false,
                              teclado: .emailAddress)
                        campoSecreto("contrasena",
                                     titulo: "Contraseña",
                                     prompt: "No se guarda")
                        if problema != nil {
                            campo("pais", titulo: "País de tu cuenta (prefijo)",
                                  prompt: "34", secreto: false,
                                  teclado: .numberPad)
                        }
                        if problema != nil {
                            Picker("¿Con qué app creaste la cuenta?",
                                   selection: $appTuya) {
                                Text(verbatim: "Smart Life").tag("smartLife")
                                Text(verbatim: "Tuya Smart").tag("tuyaSmart")
                            }
                            .pickerStyle(.segmented)
                        }
                        Text(verbatim: "Entrar aquí puede cerrar la "
                            + "sesión en la aplicación oficial por el "
                            + "límite de sesiones de Tuya.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Group {
                Button { marca == .aqara ? entrarCuentaAqara() : conectar() } label: {
                    if ocupado { ProgressView().tint(.white) }
                    else {
                        Label { Text(verbatim: tituloBotonConectar) }
                            icon: { Image(systemName: iconoBotonConectar) }
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(ocupado)
                .padding(.top, 4)
            }
        }
    }

    /// Qué promete cada vía en esta marca, sin inventar flujos: si la
    /// marca solo ofrece una entrada real, la segura lo dice y solo
    /// cambia qué se guarda o qué campos extra se piden.
    private var detalleViaFacil: String {
        switch marca {
        case .aqara:
            return "Entrar con tu cuenta en la página oficial de Aqara, como en su app. Tu contraseña no pasa por House Control."
        case .tapo:
            return "Correo y contraseña de TP-Link, como en la app Tapo."
        case .xiaomi:
            return "Usuario y contraseña Mi Home aquí mismo, sin salir a Mi Home. La contraseña no se guarda."
        case .ring:
            return "Correo y contraseña Ring, como en su app; el código de verificación se pide aquí si Ring lo exige."
        case .smartThings:
            return "Entrar con tu cuenta Samsung en la página oficial, como en su app."
        case .fourHeat:
            return "Usuario y contraseña 4HEAT, como en su app."
        case .aristonNet:
            return "Usuario y contraseña Ariston NET, como en su app."
        case .tuya:
            return "Usuario y contraseña de Smart Life o Tuya Smart, como en su app."
        }
    }

    private var detalleViaSegura: String {
        switch marca {
        case .aqara:
            return "Tus propias claves de proyecto (appId, keyId y appKey), guardadas solo en el llavero de este dispositivo."
        case .tapo:
            return "Aporta tu identidad de aplicación TP-Link: sin una válida, TP-Link rechaza el inicio de sesión."
        case .xiaomi:
            return "Solo la región de tu cuenta, sin buscar en las demás. La contraseña tampoco se guarda."
        case .ring:
            return "La misma entrada sin guardar tu contraseña: solo queda la sesión en el llavero, y puedes desconectarla cuando quieras."
        case .smartThings:
            return "Tus propias claves de aplicación (clientId y clientSecret), guardadas solo en el llavero de este dispositivo."
        case .fourHeat:
            return "Añade el identificador y el PIN de tu estufa, para emparejar solo con ella."
        case .aristonNet:
            return "La misma entrada, con las credenciales solo en el llavero de este dispositivo y desconexión cuando quieras."
        case .tuya:
            return "La misma entrada sin guardar tu contraseña. Ojo: puede cerrar la sesión en la app oficial por el límite de sesiones de Tuya."
        }
    }

    /// La vía segura despliega los campos que la hacen segura (claves
    /// propias, identidad, región exacta, PIN); la fácil los repliega.
    /// Nunca borra lo escrito: cambiar de vía no pierde datos.
    private func aplicarVia(_ nueva: ViaConexion) {
        let segura = nueva == .segura
        withAnimation(.snappy) {
            switch marca {
            case .aqara, .smartThings:
                mostrarClaves = segura
                if marca == .smartThings { mostrarAvanzado = segura }
            case .tapo:
                mostrarIdentidadTapo = segura
            case .xiaomi:
                mostrarAvanzado = segura
                if segura { buscarTodasXiaomi = false }
            case .fourHeat:
                mostrarAvanzado = segura
            case .ring, .aristonNet, .tuya:
                break // Una sola entrada real; la diferencia es qué se guarda.
            }
        }
    }

    private var secretoGuardado: String {
        gestor.estaConfigurada(marca)
            ? "Guardado: déjalo vacío para conservarlo" : "Pégalo aquí"
    }

    private var tituloBotonConectar: String {
        switch marca {
        case .aqara: return "Entrar con mi cuenta Aqara"
        case .smartThings: return "Entrar con mi cuenta Samsung"
        default: return "Conectar \(marca.displayName)"
        }
    }

    private var iconoBotonConectar: String {
        switch marca {
        case .aqara: return "person.crop.circle"
        case .ring, .tapo: return "envelope"
        default: return "link"
        }
    }

    private func nombreRegion(_ region: XiaomiRegion) -> String {
        switch region {
        case .china: return "China"
        case .europa: return "Europa (España)"
        case .eeuu: return "Estados Unidos"
        case .rusia: return "Rusia"
        case .taiwan: return "Taiwán"
        case .singapur: return "Singapur"
        case .india: return "India"
        case .internacional: return "Internacional"
        }
    }

    /// Lo que hay que saber antes de conectar, sin fingir: identidad,
    /// compatibilidad no oficial, cuotas y límites de cada marca.
    private var notaHonesta: some View {
        let texto: String
        switch marca {
        case .aqara:
            texto = "Compatibilidad no oficial con la nube privada de Aqara: entrar con usuario y contraseña exige una identidad de aplicación que se pega en «Identidad de aplicación» y se guarda solo en el llavero; sin ella no se envía tu contraseña. La vía oficial con código u OAuth usa tus claves de proyecto, distintas de esa identidad. La API oficial no ofrece vídeo en directo."
        case .tapo:
            texto = "Compatibilidad no oficial con la nube de TP-Link. Sin "
                + "una identidad de aplicación válida, TP-Link rechaza el "
                + "inicio de sesión, y esa identidad no va en el código de "
                + "House Control: si no la aportas, Tapo queda sin conectar "
                + "y así se muestra. El MFA por correo se pide aquí cuando "
                + "TP-Link lo exige. Las casas y habitaciones de tu cuenta "
                + "Tapo solo llegan si la identidad avanzada trae su base "
                + "NBU opcional; sin ella, la organización es la de House "
                + "Control."
        case .xiaomi:
            texto = "Compatibilidad no oficial con la nube de Xiaomi Mi "
                + "Home: puede cambiar sin aviso. Se entra con tu usuario "
                + "y contraseña aquí mismo, sin salir a Mi Home; la "
                + "contraseña no se guarda y cada región guarda su "
                + "sesión. Si Xiaomi exige captcha o código, se pide en "
                + "esta pantalla. El vídeo de cámaras usa P2P cifrado y "
                + "aún no se reproduce."
        case .ring:
            texto = "Ring no ofrece API pública para cuentas de usuario: "
                + "esto usa su nube privada y puede cambiar sin aviso. La "
                + "contraseña no se guarda; solo la sesión renovable. Hay "
                + "estado, instantánea e historial, pero no vídeo en directo."
        case .smartThings:
            texto = "Samsung exige a terceros una identidad de "
                + "aplicación registrada para abrir su página oficial "
                + "de acceso; esa identidad aún no está en House "
                + "Control y no tienes que conseguir nada. Cuando "
                + "esté, entrarás con tu cuenta Samsung como en su app."
        case .fourHeat:
            texto = "Nube 4HEAT/TiEmme de marcas blancas. Sin el mapa de "
                + "parámetros confirmado de tu placa (ID y PIN), la estufa "
                + "queda en solo lectura. Encender exige confirmación "
                + "explícita y solo se ofrecen acciones ordinarias dentro "
                + "de los límites declarados."
        case .aristonNet:
            texto = "Nube Ariston NET. La nube bloquea la cuenta si se le "
                + "pide demasiado: las peticiones se serializan y el "
                + "sondeo es cada cinco minutos. La contraseña se guarda "
                + "en el llavero para renovar la sesión sin molestarte."
        case .tuya:
            texto = "Compatibilidad no oficial con la nube móvil de "
                + "Tuya: se entra con tu usuario y contraseña aquí "
                + "mismo, como en Smart Life o Tuya Smart, sin cuenta "
                + "de desarrollador y sin guardar la contraseña. El "
                + "código solo se pide si Tuya exige verificación. "
                + "Entrar aquí puede cerrar la sesión en la aplicación "
                + "oficial. Sus canales, enchufes, regletas, energía y "
                + "sensores aparecen también en el listado unificado "
                + "de casas."
        }
        return VStack(spacing: 10) {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Label { Text(verbatim: "Antes de conectar") }
                        icon: { Image(systemName: "questionmark.circle") }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: texto)
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Footnote(text: "Las credenciales y sesiones quedan en el "
                + "llavero de este dispositivo; no viajan al ordenador "
                + "emparejado. Cada aplicación conecta sus marcas.")
        }
    }

    // MARK: - Campos

    private func enlaceCampo(_ clave: String) -> Binding<String> {
        Binding(get: { campos[clave] ?? "" },
                set: { campos[clave] = $0 })
    }

    private func enlaceSecreto(_ clave: String) -> Binding<String> {
        Binding(get: { secretos[clave] ?? "" },
                set: { secretos[clave] = $0 })
    }

    @ViewBuilder
    private func campo(
        _ clave: String, titulo: String, prompt: String, secreto: Bool,
        teclado: UIKeyboardType = .default, enlace: Binding<String>? = nil
    ) -> some View {
        let vinculo = enlace ?? enlaceCampo(clave)
        InputField(title: titulo, text: vinculo, prompt: prompt,
                   focused: foco == clave) {
            TextField("", text: vinculo)
                .autocorrectionDisabled()
                .keyboardType(teclado)
                .focused($foco, equals: clave)
        }
    }

    /// Un solo campo para el código: sugerencia de iOS desde SMS,
    /// pegado completo y envío automático al completar los 6 dígitos.
    /// iOS no deja leer el correo ni las notificaciones de otra app;
    /// el código que llega por correo se pega aquí de una vez.
    private var campoCodigoVerificacion: some View {
        InputField(title: "Código de verificación", text: $codigo,
                   prompt: "123456", focused: foco == "codigo") {
            TextField("", text: $codigo)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .autocorrectionDisabled()
                .focused($foco, equals: "codigo")
                .onChange(of: codigo) { _, nuevo in
                    let digitos = nuevo.filter(\.isNumber)
                    if digitos != nuevo { codigo = digitos }
                    if digitos.count >= 6, !ocupado { confirmarCodigo() }
                }
        }
    }

    @ViewBuilder
    /// Identidad de aplicación de la nube privada: se pega aquí, se
    /// guarda en el llavero y no se vuelve a enseñar. Distinta de las
    /// claves de proyecto de la Open API de abajo.
    @ViewBuilder
    private var seccionIdentidadAqara: some View {
        SeccionDesplegable(titulo: "Identidad de aplicación", expandido: $mostrarIdentidadAqara) {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: textoEstadoIdentidadAqara)
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                campoSecreto("identidadAppId", titulo: "appId de la identidad",
                             prompt: promptIdentidadAqara)
                campoSecreto("identidadAppKey", titulo: "appKey de la identidad",
                             prompt: promptIdentidadAqara)
                campo("identidadCuentaArea", titulo: "Región (área)",
                      prompt: "EU", secreto: false)
                campo("identidadCuentaHost", titulo: "Host de la región",
                      prompt: "https://rpc-ger.aqara.com", secreto: false,
                      teclado: .URL)
                campoSecreto("identidadClaveRSA",
                             titulo: "Clave pública RSA (base64)",
                             prompt: promptIdentidadAqara)
                Text(verbatim: "Se guarda solo en el llavero de este dispositivo y no se enseña tras guardarla; deja un campo secreto vacío para conservarlo. Cambiarla cierra la sesión privada y toca volver a entrar. Sin identidad completa no se envía tu contraseña a Aqara.")
                    .font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let avisoIdentidadAqara {
                    Text(verbatim: avisoIdentidadAqara)
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Button { guardarIdentidadAqara() } label: {
                        Text(verbatim: "Guardar identidad")
                    }
                    .disabled(ocupado)
                    if campos["identidadCuentaFuente"] == "guardada" {
                        Button(role: .destructive) { borrarIdentidadAqara() } label: {
                            Text(verbatim: "Borrar identidad")
                        }
                        .disabled(ocupado)
                    }
                }
            }
        }
    }

    private var textoEstadoIdentidadAqara: String {
        switch campos["identidadCuentaFuente"] {
        case "guardada":
            return "Identidad configurada en este dispositivo (\(campos["identidadCuentaArea"] ?? "EU")). Pega valores nuevos solo si quieres cambiarla."
        case "compilacion":
            return "Identidad configurada en esta compilación (\(campos["identidadCuentaArea"] ?? "EU")). Si guardas otra aquí, mandará la tuya."
        default:
            return "Identidad no configurada: sin ella, entrar con usuario y contraseña no envía tu contraseña a Aqara."
        }
    }

    private var promptIdentidadAqara: String {
        campos["identidadCuentaConfigurada"] == "si"
            ? "Guardado: déjalo vacío para conservarlo" : "Pégalo aquí"
    }

    private func guardarIdentidadAqara() {
        ocupado = true; problema = nil; avisoIdentidadAqara = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                try await gestor.guardarIdentidadAqaraCuenta(
                    appId: secretos["identidadAppId"] ?? "",
                    appKey: secretos["identidadAppKey"] ?? "",
                    area: campos["identidadCuentaArea"] ?? "EU",
                    host: campos["identidadCuentaHost"] ?? "",
                    clavePublicaRSA: secretos["identidadClaveRSA"] ?? "")
                secretos["identidadAppId"] = nil
                secretos["identidadAppKey"] = nil
                secretos["identidadClaveRSA"] = nil
                campos = gestor.resumenConfiguracion(marca)
                avisoIdentidadAqara = "Identidad guardada. Vuelve a entrar con tu usuario y contraseña."
            } catch {
                problema = error.localizedDescription
            }
        }
    }

    private func borrarIdentidadAqara() {
        ocupado = true; problema = nil; avisoIdentidadAqara = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                try await gestor.borrarIdentidadAqaraCuenta()
                secretos["identidadAppId"] = nil
                secretos["identidadAppKey"] = nil
                secretos["identidadClaveRSA"] = nil
                campos = gestor.resumenConfiguracion(marca)
                avisoIdentidadAqara = "Identidad borrada de este dispositivo."
            } catch {
                problema = error.localizedDescription
            }
        }
    }

    private func conectarCodigoAqara() {
        ejecutar {
            try await gestor.conectarAqara(
                appId: campos["appId"] ?? "", keyId: campos["keyId"] ?? "",
                appKey: secretos["appKey"] ?? "",
                cuenta: campos["cuenta"] ?? "",
                urlBase: campos["urlBase"] ?? "")
        }
    }

    private func campoSecreto(
        _ clave: String, titulo: String, prompt: String,
        teclado: UIKeyboardType = .default
    ) -> some View {
        let vinculo = enlaceSecreto(clave)
        InputField(title: titulo, text: vinculo, prompt: prompt,
                   focused: foco == clave) {
            SecureField("", text: vinculo)
                .keyboardType(teclado)
                .focused($foco, equals: clave)
        }
    }

    // MARK: - Acciones

    private func ejecutar(
        _ trabajo: @escaping @MainActor () async throws -> PasoConexion
    ) {
        foco = nil
        ocupado = true
        problema = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                paso = try await trabajo()
                if paso == .conectado {
                    secretos = [:]
                    codigo = ""
                    Haptics.shared.play("success")
                    alConectar?()
                }
            } catch {
                problema = error.localizedDescription
                Haptics.shared.play("error")
            }
        }
    }

    private func conectar() {
        switch marca {
        case .aqara:
            ejecutar {
                try await gestor.conectarAqaraCuenta(
                    cuenta: campos["cuenta"] ?? "",
                    contrasena: secretos["contrasena"] ?? "")
            }
        case .tapo:
            let identidad = IdentidadTapoGuardada(
                claveAcceso: campos["claveAcceso"] ?? "",
                claveSecreta: secretos["claveSecreta"] ?? "",
                tipoApp: campos["tipoApp"] ?? "",
                versionApp: campos["versionApp"] ?? "",
                plataforma: campos["plataforma"] ?? "",
                urlBase: campos["urlBase"] ?? "",
                urlNBU: (campos["urlNBU"] ?? "")
                    .trimmingCharacters(in: .whitespaces))
            ejecutar {
                try await gestor.conectarTapo(
                    correo: campos["correo"] ?? "",
                    contrasena: secretos["contrasena"] ?? "",
                    identidad: identidad.estaCompleta ? identidad : nil,
                    nubeIdentidad: nubeIdentidadTapo)
            }
        case .xiaomi:
            ejecutar {
                try await gestor.conectarXiaomi(
                    usuario: campos["usuario"] ?? "",
                    contrasena: secretos["contrasena"] ?? "",
                    region: regionXiaomi,
                    buscarTodasLasRegiones: buscarTodasXiaomi,
                    verificacion: codigo.isEmpty ? nil : codigo)
            }
        case .ring:
            ejecutar {
                try await gestor.conectarRing(
                    correo: campos["correo"] ?? "",
                    contrasena: secretos["contrasena"] ?? "",
                    codigo: codigo.isEmpty ? nil : codigo)
            }
        case .smartThings:
            ejecutar {
                try await gestor.conectarSmartThings(
                    idCliente: campos["idCliente"] ?? "",
                    secretoCliente: secretos["secretoCliente"] ?? "",
                    urlRedireccion: campos["urlRedireccion"] ?? "")
            }
        case .fourHeat:
            ejecutar {
                try await gestor.conectarCuatroHeat(
                    usuario: campos["usuario"] ?? "",
                    contrasena: secretos["contrasena"] ?? "",
                    idDispositivo: campos["idDispositivo"] ?? "",
                    pin: secretos["pin"] ?? "")
            }
        case .aristonNet:
            ejecutar {
                try await gestor.conectarAriston(
                    usuario: campos["usuario"] ?? "",
                    contrasena: secretos["contrasena"] ?? "")
            }
        case .tuya:
            ejecutar {
                try await gestor.conectarTuya(
                    usuario: campos["usuario"] ?? "",
                    contrasena: secretos["contrasena"] ?? "",
                    pais: campos["pais"] ?? "", app: appTuya,
                    codigo: codigo.isEmpty ? nil : codigo)
            }
        }
    }

    private func entrarCuentaAqara() {
        ejecutar {
            try await gestor.iniciarAutorizacionAqara(
                appId: campos["appId"] ?? "", keyId: campos["keyId"] ?? "",
                appKey: secretos["appKey"] ?? "",
                cuenta: campos["cuenta"] ?? "",
                urlBase: campos["urlBase"] ?? "")
        }
    }

    private func confirmarCodigo() {
        switch marca {
        case .aqara:
            ejecutar { try await gestor.confirmarCodigoAqara(codigo) }
        case .tapo:
            ejecutar { try await gestor.confirmarCodigoTapo(codigo) }
        case .ring, .xiaomi, .tuya:
            // Ring, Xiaomi y Tuya reintentan el login con contraseña y
            // la verificación (código o captcha) a la vez, una sola vez.
            conectar()
        case .smartThings:
            ejecutar {
                try await gestor.confirmarAutorizacionSmartThings(codigo)
            }
        default:
            break
        }
    }

    private func refrescar() {
        ocupado = true
        problema = nil
        Task { @MainActor in
            defer { ocupado = false }
            do { try await gestor.refrescar(marca: marca) }
            catch { problema = error.localizedDescription }
        }
    }

    private func cambiarEncendido(
        _ dispositivo: ProviderDevice, encendido: Bool
    ) {
        if dispositivo.familia == .caldera, encendido {
            encendidoPorConfirmar = dispositivo
            return
        }
        encender(dispositivo, encendido: encendido, confirmada: false)
    }

    private func encender(
        _ dispositivo: ProviderDevice, encendido: Bool = true,
        confirmada: Bool
    ) {
        guard let canal = FilaDispositivoProveedor.canal(dispositivo) else {
            return
        }
        ocupado = true
        problema = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                try await gestor.accion(
                    .setPower(channel: canal, isOn: encendido),
                    marca: marca, dispositivoID: dispositivo.id,
                    confirmada: confirmada)
            } catch {
                problema = error.localizedDescription
                Haptics.shared.play("error")
            }
        }
    }
}

/// Fila de un dispositivo de proveedor: nombre, origen, estado resumido y
/// interruptor si declara encendido.
struct FilaDispositivoProveedor: View {
    let dispositivo: ProviderDevice
    var alCambiarEncendido: ((Bool) -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            IconBadge(symbol: simbolo, tint: AspectoMarca.tinte(dispositivo.provider))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: dispositivo.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text).lineLimit(1)
                Text(verbatim: detalle)
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .lineLimit(2)
                // Alarma de caldera sin abrir el detalle: el sondeo
                // ya actualiza el listado y una combustión bloqueada
                // no puede esperar a que se toque la fila. Solo si la
                // cuenta declara la alarma afirmativa; no es un aviso
                // push ni promete desbloquear nada.
                if let caldera = dispositivo.perfil.caldera,
                   caldera.enAlarma,
                   let textoAlarma = caldera.textoAlarma {
                    Label {
                        Text(verbatim: textoAlarma)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.red)
                    .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let encendido = encendido, let alCambiarEncendido {
                Toggle("", isOn: Binding(
                    get: { encendido },
                    set: { alCambiarEncendido($0) }))
                    .labelsHidden()
                    .tint(Theme.green)
            } else if dispositivo.isOnline == false {
                Text(verbatim: "Sin conexión")
                    .font(.system(size: 13)).foregroundStyle(Theme.red)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
    }

    private var simbolo: String {
        // Icono de la familia canónica: el mismo tipo se ve igual
        // venga de la marca que venga.
        dispositivo.familia.simbolo
    }

    private var encendido: Bool? {
        for capacidad in dispositivo.capabilities {
            if case .power(_, _, let encendido) = capacidad {
                return encendido
            }
        }
        return nil
    }

    static func canal(_ dispositivo: ProviderDevice) -> Int?? {
        for capacidad in dispositivo.capabilities {
            if case .power(_, let canal, _) = capacidad {
                return .some(canal)
            }
        }
        return nil
    }

    private var detalle: String {
        var partes: [String] = []
        partes.append(dispositivo.familia.nombre)
        partes.append(dispositivo.provider.displayName)
        if let casa = dispositivo.homeName, !casa.isEmpty { partes.append(casa) }
        if let habitacion = dispositivo.roomName, !habitacion.isEmpty {
            partes.append(habitacion)
        }
        if dispositivo.parentID != nil { partes.append("canal/hijo") }
        partes += Self.resumenCapacidades(dispositivo)
        if dispositivo.isOnline == false { partes.append("sin conexión") }
        return partes.joined(separator: " · ")
    }

    /// Energía, temperatura, humedad, batería y consigna, si se declaran.
    /// Una caldera resume por su perfil propio (estado, temperatura y
    /// consigna con unidad solo declarada y potencia): el resumen
    /// genérico le impondría «°C» y duplicaría temperatura y consigna.
    static func resumenCapacidades(_ dispositivo: ProviderDevice) -> [String] {
        // Enchufe/regleta resume por su perfil propio (canales,
        // potencia ahora, consumo y cuenta atrás activa, solo con
        // datos declarados): el resumen genérico no conoce la
        // cuenta atrás ni distingue hoy de total.
        if let enchufe = dispositivo.perfil.enchufe {
            return enchufe.resumenListado
        }
        if dispositivo.familia == .caldera,
           let caldera = dispositivo.perfil.caldera {
            var partes = caldera.resumenListado
            // Alarma sin sí/no declarado: se enseña tal cual en el
            // resumen; la afirmativa va aparte, en rojo, en la fila.
            if !caldera.enAlarma, caldera.alarma == nil,
               let textoAlarma = caldera.textoAlarma {
                partes.insert(textoAlarma, at: 0)
            }
            return partes
        }
        // Cámara/mirilla resume por su tipo (actual narrativo,
        // batería y último evento con fecha): el resumen genérico
        // solo enseñaría batería/presencia sueltas.
        if let camara = dispositivo.perfil.estadoCamara {
            return camara.resumenListado
        }
        // TV, altavoz, luz, persiana, clima y electrodoméstico
        // resumen por su tipo completo en el núcleo (fuente/canal,
        // brillo, posición, consigna/modo, programa), con energía
        // y batería declaradas; el resumen genérico duplicaría
        // temperatura y consigna y no diría lo propio del tipo.
        if [.television, .altavoz, .luz, .persiana, .clima,
            .electrodomestico].contains(dispositivo.familia) {
            let resumen = dispositivo.perfil.resumenListado
            if !resumen.isEmpty { return resumen }
        }
        var partes: [String] = []
        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .energy(_, let magnitud, let valor, let unidad):
                if let valor {
                    let nombre: String
                    switch magnitud {
                    case .power: nombre = "potencia"
                    case .voltage: nombre = "tensión"
                    case .current: nombre = "corriente"
                    case .totalConsumption: nombre = "consumo"
                    case .todayConsumption: nombre = "consumo de hoy"
                    case .monthConsumption: nombre = "consumo del mes"
                    }
                    partes.append("\(nombre) \(formato(valor)) \(unidad ?? "")")
                }
            case .temperature(_, let valor, let unidad):
                if let valor { partes.append("\(formato(valor)) \(unidad ?? "°C")") }
            case .humidity(_, let valor):
                if let valor { partes.append("humedad \(formato(valor)) %") }
            case .battery(_, let porcentaje):
                if let porcentaje { partes.append("batería \(formato(porcentaje)) %") }
            case .thermostat(let actual, let objetivo, _, let modo, _):
                if let actual { partes.append("\(formato(actual)) °C") }
                if let objetivo { partes.append("consigna \(formato(objetivo)) °C") }
                if let modo { partes.append(modo) }
            case .presence(let estado):
                if let ocupado = estado.occupied {
                    partes.append(ocupado ? "presencia" : "sin presencia")
                }
            default:
                break
            }
        }
        return partes
    }

    private static func formato(_ valor: Double) -> String {
        valor.formatted(.number.precision(.fractionLength(0...1)))
    }
}

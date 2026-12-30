import AppKit
import SwiftUI
import HouseCore
import HouseProviders
import HouseProvidersBridge

// Proveedores directos en Mac: hojas nativas de conexión por marca y de
// casas multifabricante. El editor web no lista aún estas marcas en sus
// conexiones; sus servicios sí entran en el hub, en el listado de
// dispositivos y en el plano. Textos nuevos en español; la traducción
// completa va en un commit aparte y no se pisa aquí.

/// Aspecto de cada marca en Ajustes y en su hoja.
enum AspectoMarcaMac {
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
        case .tuya: return .orange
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

/// Fila de dispositivo en Mac, compartida por la hoja de marca y la de casas.
struct FilaDispositivoProveedorMac: View {
    let dispositivo: ProviderDevice
    var alCambiarEncendido: ((Bool) -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: simbolo)
                .foregroundStyle(AspectoMarcaMac.tinte(dispositivo.provider))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: dispositivo.name).lineLimit(1)
                Text(verbatim: detalle)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if let encendido, let alCambiarEncendido {
                Toggle("", isOn: Binding(
                    get: { encendido },
                    set: { alCambiarEncendido($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
            } else if dispositivo.isOnline == false {
                Text(verbatim: "Sin conexión")
                    .font(.callout).foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }

    private var simbolo: String {
        // Icono de la familia canónica, igual que en el iPhone.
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
        var partes = [dispositivo.provider.displayName]
        if let casa = dispositivo.homeName, !casa.isEmpty { partes.append(casa) }
        if let habitacion = dispositivo.roomName, !habitacion.isEmpty {
            partes.append(habitacion)
        }
        if dispositivo.parentID != nil { partes.append("canal/hijo") }
        partes += Self.resumenCapacidades(dispositivo)
        if dispositivo.isOnline == false { partes.append("sin conexión") }
        return partes.joined(separator: " · ")
    }

    static func resumenCapacidades(_ dispositivo: ProviderDevice) -> [String] {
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

/// Hoja de conexión de una marca en Mac: estado, paso guiado, formulario,
/// dispositivos y desconexión, igual que en iPhone pero en estilo Mac.
struct VistaMarcaProveedoraMac: View {
    let marca: ProviderID
    @ObservedObject var gestor: GestorProveedoresDirectos
    var alCambiar: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var campos: [String: String] = [:]
    @State private var secretos: [String: String] = [:]
    @State private var codigo = ""
    @State private var paso: PasoConexion?
    @State private var problema: String?
    @State private var ocupado = false
    @State private var confirmarDesconexion = false
    @State private var mostrarIdentidadTapo = false
    // Campos que la app oficial no pide: plegados y opcionales.
    @State private var mostrarAvanzado = false
    // Claves de proyecto que la app oficial no pide: plegadas, pero necesarias.
    @State private var mostrarClaves = false
    @State private var nubeIdentidadTapo = TapoCloud.tapo
    @State private var regionXiaomi = XiaomiRegion.europa
    @State private var appTuya = "smartLife"
    @State private var buscarTodasXiaomi = false
    @State private var encendidoPorConfirmar: ProviderDevice?
    @State private var dispositivoAbierto: ProviderDevice?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    estado
                    if let paso { pasoGuiado(paso) }
                    if gestor.estaConectada(marca) { dispositivos; hojaDispositivo }
                    formulario
                    notaHonesta
                    if gestor.estaConectada(marca) || gestor.estaConfigurada(marca) {
                        botonDesconectar
                    }
                }
                .padding(20)
            }
            Divider()
            HStack {
                if ocupado { ProgressView().controlSize(.small) }
                Spacer()
                Button { dismiss() } label: { Text(verbatim: "Cerrar") }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 580, height: 680)
        .task {
            if campos.isEmpty {
                campos = gestor.resumenConfiguracion(marca)
                if let region = campos["region"].flatMap(XiaomiRegion.init(rawValue:)) {
                    regionXiaomi = region
                }
                buscarTodasXiaomi = campos["buscarTodas"] == "si"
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
            Button("Cancelar", role: .cancel) { encendidoPorConfirmar = nil }
        } message: {
            Text(verbatim: "Es un aparato de combustión: solo se enciende "
                + "con tu confirmación explícita y dentro de los límites "
                + "que declara su mapa de parámetros.")
        }
    }

    private var estado: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: AspectoMarcaMac.simbolo(marca))
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(AspectoMarcaMac.tinte(marca).gradient,
                                in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: marca.displayName)
                        .font(.title3.weight(.semibold))
                    Text(verbatim: gestor.textoEstado(marca))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if gestor.estaConectada(marca) {
                    Button { refrescar() } label: {
                        Label { Text(verbatim: "Actualizar") }
                            icon: { Image(systemName: "arrow.clockwise") }
                    }
                    .disabled(ocupado)
                }
            }
            if let problema {
                Label {
                    Text(verbatim: problema)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private var dispositivos: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Dispositivos").font(.headline)
            let lista = gestor.dispositivos(de: marca)
            if lista.isEmpty {
                Text(verbatim: "La cuenta no ha devuelto dispositivos.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(lista.enumerated()), id: \.offset) { _, dispositivo in
                    FilaDispositivoProveedorMac(
                        dispositivo: dispositivo,
                        alCambiarEncendido: { encendido in
                            cambiarEncendido(dispositivo, encendido: encendido)
                        })
                        .contentShape(Rectangle())
                        .onTapGesture { dispositivoAbierto = dispositivo }
                    Divider()
                }
            }
            Text(verbatim: "Los canales de una regleta y los hijos de una "
                + "pasarela aparecen como dispositivos propios, con su padre "
                + "indicado. En «Casas y dispositivos» se asignan a tus "
                + "casas y habitaciones, mezclando marcas.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hojaDispositivo: some View {
        EmptyView()
            .sheet(item: $dispositivoAbierto) { dispositivo in
                VistaFamiliaDispositivoMac(
                    dispositivo: dispositivo, gestor: gestor)
            }
    }

    private var botonDesconectar: some View {
        Button(role: .destructive) { confirmarDesconexion = true } label: {
            Text(verbatim: "Desconectar \(marca.displayName)")
        }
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
                    alCambiar?()
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(verbatim: "Se borran las credenciales y la sesión guardadas "
                + "de esta marca en este Mac. Tus casas y asignaciones se "
                + "conservan para cuando vuelvas a conectar.")
        }
    }

    @ViewBuilder
    private func pasoGuiado(_ paso: PasoConexion) -> some View {
        switch paso {
        case .conectado:
            EmptyView()
        case .necesitaCodigo(let detalle), .necesitaClaves(let detalle):
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "Falta un paso").font(.headline)
                Text(verbatim: detalle).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if case .necesitaCodigo = paso {
                    campoCodigo(titulo: "Código de verificación", prompt: "123456")
                    Button { confirmarCodigo() } label: {
                        Text(verbatim: "Confirmar código")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(ocupado
                        || codigo.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        case .necesitaQR(let contenido):
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "Escanea con Mi Home").font(.headline)
                if let datos = QRCode.png(for: contenido, scale: 12),
                   let imagen = NSImage(data: datos) {
                    Image(nsImage: imagen)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 260, height: 260)
                        .padding(14)
                        .background(.white,
                                    in: RoundedRectangle(cornerRadius: 14))
                }
                Text(verbatim: "Abre Mi Home, toca el escáner y apunta a este "
                    + "código. Después pulsa «Ya lo he escaneado» y espera a "
                    + "que Xiaomi confirme; no se guarda ninguna contraseña.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button { completarQR() } label: {
                    Label { Text(verbatim: "Ya lo he escaneado") }
                        icon: { Image(systemName: "checkmark.circle") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(ocupado)
            }
        case .necesitaAutorizacion(let url):
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: marca == .aqara ? "Entra en tu cuenta Aqara" : "Autoriza en Samsung").font(.headline)
                Text(verbatim: marca == .aqara
                    ? "Abre la página oficial de Aqara, entra con tu usuario "
                        + "y contraseña y autoriza. Aqara volverá sola "
                        + "a House Control para terminar; si tu URI "
                        + "registrada es otra, pega aquí el código o la "
                        + "URL completa de redirección. Tu "
                        + "contraseña no pasa por House Control."
                    : "Abre la autorización, entra en tu cuenta "
                        + "SmartThings y acepta. Samsung volverá sola "
                        + "a House Control para terminar; si tu URI "
                        + "registrada es otra, pega aquí el código o la "
                        + "URL completa de redirección.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Link(destination: url) {
                        Label { Text(verbatim: "Abrir autorización") }
                            icon: { Image(systemName: "arrow.up.right.square") }
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(
                            url.absoluteString, forType: .string)
                    } label: {
                        Label { Text(verbatim: "Copiar URL de autorización") }
                            icon: { Image(systemName: "doc.on.doc") }
                    }
                }
                campoCodigo(titulo: "Código o URL de redirección",
                            prompt: "Pégalo aquí")
                Button { confirmarCodigo() } label: {
                    Text(verbatim: "Confirmar autorización")
                }
                .buttonStyle(.borderedProminent)
                .disabled(ocupado
                    || codigo.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder
    private var formulario: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: gestor.estaConectada(marca)
                ? "Volver a conectar" : "Conectar")
                .font(.headline)
            switch marca {
            case .aqara:
                Text(verbatim: "Aqara aún no se puede conectar desde House Control: falta la identidad de aplicación que Aqara exige a terceros y no tienes que conseguir nada. Cuando esté, entrarás con tu usuario y contraseña en la página oficial de Aqara, como en su app. Mientras, tus dispositivos siguen en Aqara Home.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                DisclosureGroup(isExpanded: $mostrarClaves) {
                    VStack(alignment: .leading, spacing: 12) {
                        campo("cuenta", titulo: "Cuenta Aqara (correo o teléfono)",
                              prompt: "tu@correo.es")
                        campo("appId", titulo: "appId (avanzado)", prompt: "appId")
                        campo("keyId", titulo: "keyId", prompt: "keyId")
                        campoSecreto("appKey", titulo: "appKey", prompt: secretoGuardado)
                        campo("urlBase", titulo: "Base de la API (vacía: Europa)",
                              prompt: "https://open-ger.aqara.com/v3.0/open/api")
                        Button { conectar() } label: {
                            Text(verbatim: "Pedir código a Aqara (avanzado)")
                        }
                        .disabled(ocupado)
                    }
                    .padding(.top, 8)
                } label: {
                    Text(verbatim: "Avanzado (opcional)")
                }
            case .tapo:
                campo("correo", titulo: "Correo de tu cuenta TP-Link",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña TP-Link",
                             prompt: secretoGuardado)
                DisclosureGroup(isExpanded: $mostrarIdentidadTapo) {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Nube de la identidad", selection: $nubeIdentidadTapo) {
                            Text(verbatim: "Tapo").tag(TapoCloud.tapo)
                            Text(verbatim: "Kasa").tag(TapoCloud.kasa)
                        }
                        .pickerStyle(.segmented)
                        campo("claveAcceso", titulo: "Clave de acceso",
                              prompt: "AccessKey")
                        campoSecreto("claveSecreta", titulo: "Clave secreta",
                                     prompt: secretoGuardado)
                        campo("tipoApp", titulo: "Tipo de aplicación (appType)",
                              prompt: "appType")
                        campo("versionApp", titulo: "Versión de la aplicación",
                              prompt: "1.0")
                        campo("plataforma", titulo: "Plataforma", prompt: "macOS")
                        campo("urlBase", titulo: "URL base de la nube",
                              prompt: "https://…")
                    }
                    .padding(.top, 8)
                } label: {
                    Text(verbatim: "Identidad de aplicación (avanzado)")
                }
            case .xiaomi:
                campo("usuario", titulo: "Usuario Xiaomi (correo, teléfono o ID)",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña Xiaomi",
                             prompt: "No se guarda")
                DisclosureGroup(isExpanded: $mostrarAvanzado) {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Región de tu cuenta Mi Home", selection: $regionXiaomi) {
                            ForEach(XiaomiRegion.allCases, id: \.self) { region in
                                Text(verbatim: nombreRegion(region)).tag(region)
                            }
                        }
                        Toggle(isOn: $buscarTodasXiaomi) {
                            Text(verbatim: "Buscar también en las demás regiones")
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text(verbatim: "Región de tu cuenta: \(nombreRegion(regionXiaomi))")
                }
            case .ring:
                campo("correo", titulo: "Correo de tu cuenta Ring",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña Ring",
                             prompt: "No se guarda")
            case .smartThings:
                Text(verbatim: "SmartThings aún no se puede conectar desde House Control: falta la identidad de aplicación que Samsung exige a terceros y no tienes que conseguir nada. Cuando esté, entrarás con tu cuenta Samsung en la página oficial, como en su app. Mientras, tus dispositivos siguen en SmartThings.")
                    .foregroundStyle(.secondary)
                DisclosureGroup(isExpanded: $mostrarClaves) {
                    VStack(alignment: .leading, spacing: 12) {
                        campo("idCliente", titulo: "clientId de tu aplicación de acceso",
                              prompt: "clientId")
                        campoSecreto("secretoCliente", titulo: "clientSecret",
                                     prompt: secretoGuardado)
                    }
                    .padding(.top, 8)
                } label: {
                    Text(verbatim: "Avanzado (opcional)")
                }
                DisclosureGroup(isExpanded: $mostrarAvanzado) {
                    campo("urlRedireccion", titulo: "URI de redirección registrada",
                          prompt: "housecontrol://smartthings")
                        .padding(.top, 8)
                } label: {
                    Text(verbatim: "Avanzado (opcional)")
                }
            case .fourHeat:
                campo("usuario", titulo: "Usuario 4HEAT", prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña 4HEAT",
                             prompt: secretoGuardado)
                // Como en la app oficial: usuario y contraseña. El ID y
                // el PIN solo hacen falta si tu estufa no aparece.
                DisclosureGroup(isExpanded: $mostrarAvanzado) {
                    VStack(alignment: .leading, spacing: 12) {
                        campo("idDispositivo",
                              titulo: "Identificador de la estufa (opcional)",
                              prompt: "Solo si no aparece tu estufa")
                        campoSecreto("pin",
                                     titulo: "PIN de emparejamiento (opcional)",
                                     prompt: secretoGuardado)
                    }
                    .padding(.top, 8)
                } label: {
                    Text(verbatim: "Si no aparece tu estufa (opcional)")
                }
            case .aristonNet:
                campo("usuario", titulo: "Usuario Ariston NET",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña Ariston NET",
                             prompt: secretoGuardado)
            case .tuya:
                // Como en la app oficial: usuario y contraseña, país y
                // qué aplicación usa la cuenta. El QR queda como
                // alternativa secundaria en el editor, escaneándolo con
                // el móvil; aquí no se pide nada más.
                campo("usuario", titulo: "Usuario (correo o teléfono)",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña",
                             prompt: "No se guarda")
                campo("pais", titulo: "Prefijo de país", prompt: "34")
                Picker("Aplicación de tu cuenta", selection: $appTuya) {
                    Text(verbatim: "Smart Life").tag("smartLife")
                    Text(verbatim: "Tuya Smart").tag("tuyaSmart")
                }
                .pickerStyle(.segmented)
                Text(verbatim: "Entrar aquí puede cerrar la sesión en "
                    + "la aplicación oficial por el límite de sesiones "
                    + "de Tuya. Si prefieres el código QR, sigue en el "
                    + "editor como alternativa secundaria.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Group {
                Button { marca == .aqara ? entrarCuentaAqara() : conectar() } label: {
                    Label { Text(verbatim: tituloBotonConectar) }
                        icon: { Image(systemName: iconoBotonConectar) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(ocupado)
            }
            if marca == .xiaomi {
                // Alternativa secundaria: en Mac sí hay otro dispositivo
                // (el móvil) para escanear el QR con Mi Home.
                Button { conectarQRXiaomi() } label: {
                    Label { Text(verbatim: "Entrar con código QR desde Mi Home") }
                        icon: { Image(systemName: "qrcode") }
                }
                .disabled(ocupado)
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

    private var notaHonesta: some View {
        let texto: String
        switch marca {
        case .aqara:
            texto = "Aqara no deja entrar a terceros solo con usuario y contraseña: su puerta oficial exige una identidad de aplicación que House Control aún no tiene, y la privada de su app firma con una identidad secreta de Aqara. No tienes que conseguir claves: cuando haya identidad, entrarás con tu cuenta en la página oficial de Aqara. La API oficial no ofrece vídeo en directo."
        case .tapo:
            texto = "Compatibilidad no oficial con la nube de TP-Link. Sin "
                + "una identidad de aplicación válida, TP-Link rechaza el "
                + "inicio de sesión, y esa identidad no va en el código de "
                + "House Control: si no la aportas, Tapo queda sin conectar "
                + "y así se muestra. El MFA por correo se pide aquí cuando "
                + "TP-Link lo exige."
        case .xiaomi:
            texto = "Compatibilidad no oficial con la nube de Xiaomi Mi "
                + "Home: puede cambiar sin aviso. Se entra con tu usuario "
                + "y contraseña aquí mismo; la contraseña no se guarda y "
                + "cada región guarda su sesión. Si Xiaomi exige captcha "
                + "o código, se pide en esta pantalla. El QR queda como "
                + "alternativa escaneándolo con el móvil. El vídeo de "
                + "cámaras usa P2P cifrado y aún no se reproduce."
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
                + "pide demasiado: las peticiones se serializan y el sondeo "
                + "es cada cinco minutos. La contraseña se guarda en el "
                + "archivo privado de conexiones para renovar la sesión sin "
                + "molestarte."
        case .tuya:
            texto = "Compatibilidad no oficial con la nube móvil de "
                + "Tuya: se entra con tu usuario y contraseña aquí "
                + "mismo, como en Smart Life o Tuya Smart, sin cuenta de "
                + "desarrollador y sin guardar la contraseña. El código "
                + "solo se pide si Tuya exige verificación, y el QR "
                + "queda como alternativa secundaria en el editor. "
                + "Entrar aquí puede cerrar la sesión en la aplicación "
                + "oficial. Sus canales, enchufes, regletas, energía y "
                + "sensores aparecen también en el listado unificado de "
                + "casas."
        }
        return VStack(alignment: .leading, spacing: 8) {
            Label { Text(verbatim: "Antes de conectar") }
                icon: { Image(systemName: "questionmark.circle") }
                .font(.headline)
            Text(verbatim: texto).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "Las credenciales y sesiones quedan en el archivo "
                + "privado de conexiones de este Mac; no viajan al teléfono "
                + "emparejado. Cada aplicación conecta sus marcas.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func enlaceCampo(_ clave: String) -> Binding<String> {
        Binding(get: { campos[clave] ?? "" }, set: { campos[clave] = $0 })
    }

    private func enlaceSecreto(_ clave: String) -> Binding<String> {
        Binding(get: { secretos[clave] ?? "" }, set: { secretos[clave] = $0 })
    }

    private func campo(_ clave: String, titulo: String, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: titulo).font(.callout).foregroundStyle(.secondary)
            TextField(prompt, text: enlaceCampo(clave))
                .textFieldStyle(.roundedBorder)
        }
    }

    private func campoSecreto(
        _ clave: String, titulo: String, prompt: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: titulo).font(.callout).foregroundStyle(.secondary)
            SecureField(prompt, text: enlaceSecreto(clave))
                .textFieldStyle(.roundedBorder)
        }
    }

    private func campoCodigo(titulo: String, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: titulo).font(.callout).foregroundStyle(.secondary)
            TextField(prompt, text: $codigo)
                .textFieldStyle(.roundedBorder)
                .textContentType(.oneTimeCode)
                .autocorrectionDisabled()
                .onChange(of: codigo) { _, nuevo in
                    // Solo el código de verificación (6 dígitos) se
                    // envía solo; la URL de redirección no.
                    guard prompt == "123456" else { return }
                    let digitos = nuevo.filter(\.isNumber)
                    if digitos != nuevo { codigo = digitos }
                    if digitos.count >= 6, !ocupado { confirmarCodigo() }
                }
        }
    }

    private func ejecutar(
        _ trabajo: @escaping @MainActor () async throws -> PasoConexion
    ) {
        ocupado = true
        problema = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                paso = try await trabajo()
                if paso == .conectado {
                    secretos = [:]
                    codigo = ""
                }
                alCambiar?()
            } catch {
                problema = error.localizedDescription
            }
        }
    }

    private func conectar() {
        switch marca {
        case .aqara:
            ejecutar {
                try await gestor.conectarAqara(
                    appId: campos["appId"] ?? "", keyId: campos["keyId"] ?? "",
                    appKey: secretos["appKey"] ?? "",
                    cuenta: campos["cuenta"] ?? "",
                    urlBase: campos["urlBase"] ?? "")
            }
        case .tapo:
            let identidad = IdentidadTapoGuardada(
                claveAcceso: campos["claveAcceso"] ?? "",
                claveSecreta: secretos["claveSecreta"] ?? "",
                tipoApp: campos["tipoApp"] ?? "",
                versionApp: campos["versionApp"] ?? "",
                plataforma: campos["plataforma"] ?? "",
                urlBase: campos["urlBase"] ?? "")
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
            conectar()
        case .smartThings:
            ejecutar { try await gestor.confirmarAutorizacionSmartThings(codigo) }
        default:
            break
        }
    }

    private func conectarQRXiaomi() {
        ejecutar {
            try await gestor.conectarXiaomiQR(
                region: regionXiaomi,
                buscarTodasLasRegiones: buscarTodasXiaomi)
        }
    }

    private func completarQR() {
        ejecutar { try await gestor.completarQRXiaomi() }
    }

    private func refrescar() {
        ocupado = true
        problema = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                try await gestor.refrescar(marca: marca)
                alCambiar?()
            } catch {
                problema = error.localizedDescription
            }
        }
    }

    private func cambiarEncendido(
        _ dispositivo: ProviderDevice, encendido: Bool
    ) {
        if marca == .fourHeat, encendido {
            encendidoPorConfirmar = dispositivo
            return
        }
        encender(dispositivo, encendido: encendido, confirmada: false)
    }

    private func encender(
        _ dispositivo: ProviderDevice, encendido: Bool = true,
        confirmada: Bool
    ) {
        guard let canal = FilaDispositivoProveedorMac.canal(dispositivo) else {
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
                alCambiar?()
            } catch {
                problema = error.localizedDescription
            }
        }
    }
}

/// Casas, habitaciones y listado unificado en Mac, con asignación por
/// dispositivo e histórico cuando la marca lo expone.
struct VistaCasasProveedoresMac: View {
    @ObservedObject var gestor: GestorProveedoresDirectos
    var alCambiar: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var problema: String?
    @State private var ocupado = false
    @State private var textoAlerta = ""
    @State private var alerta: AlertaCasaMac?
    @State private var dispositivoHistorico: ProviderDevice?
    @State private var encendidoPorConfirmar: ProviderDevice?

    private enum AlertaCasaMac: Identifiable {
        case nuevaCasa
        case renombrarCasa(Casa)
        case nuevaHabitacion(Casa)
        case renombrarHabitacion(Habitacion)

        var id: String {
            switch self {
            case .nuevaCasa: return "nuevaCasa"
            case .renombrarCasa(let casa): return "renombrarCasa-\(casa.id)"
            case .nuevaHabitacion(let casa): return "nuevaHabitacion-\(casa.id)"
            case .renombrarHabitacion(let habitacion):
                return "renombrarHabitacion-\(habitacion.id)"
            }
        }

        var titulo: String {
            switch self {
            case .nuevaCasa: return "Nueva casa"
            case .renombrarCasa: return "Renombrar casa"
            case .nuevaHabitacion: return "Nueva habitación"
            case .renombrarHabitacion: return "Renombrar habitación"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(verbatim: "Casas y dispositivos")
                        .font(.title2.weight(.semibold))
                    if let problema {
                        Label {
                            Text(verbatim: problema)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                        .foregroundStyle(.secondary)
                    }
                    if gestor.dispositivosTodos.isEmpty {
                        Text(verbatim: "Aún no hay dispositivos directos. "
                            + "Conecta Aqara, Tapo, Xiaomi, Ring, SmartThings, "
                            + "4HEAT, Ariston NET o Smart Life y aparecerán "
                            + "aquí, juntos y asignables a tus casas.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(gestor.organizacion.casas) { casa in
                        seccionCasa(casa)
                    }
                    seccionSinAsignar
                    accionesCasas
                }
                .padding(20)
            }
            Divider()
            HStack {
                if ocupado { ProgressView().controlSize(.small) }
                Spacer()
                Button { dismiss() } label: { Text(verbatim: "Cerrar") }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 640, height: 700)
        .alert(
            alerta?.titulo ?? "",
            isPresented: Binding(
                get: { alerta != nil },
                set: { if !$0 { alerta = nil } })
        ) {
            TextField("Nombre", text: $textoAlerta)
            Button("Guardar") { guardarAlerta() }
            Button("Cancelar", role: .cancel) { alerta = nil }
        }
        .sheet(item: $dispositivoHistorico) { dispositivo in
            VistaHistoricoProveedorMac(dispositivo: dispositivo, gestor: gestor)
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
                    cambiarEncendido(dispositivo, encendido: true,
                                     confirmada: true)
                }
                encendidoPorConfirmar = nil
            }
            Button("Cancelar", role: .cancel) { encendidoPorConfirmar = nil }
        } message: {
            Text(verbatim: "Es un aparato de combustión: solo se enciende "
                + "con tu confirmación explícita.")
        }
    }

    private func seccionCasa(_ casa: Casa) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: casa.nombre).font(.headline)
                Spacer()
                Menu {
                    Button { abrirAlerta(.renombrarCasa(casa), texto: casa.nombre) } label: {
                        Label { Text(verbatim: "Renombrar casa") }
                            icon: { Image(systemName: "pencil") }
                    }
                    Button { abrirAlerta(.nuevaHabitacion(casa), texto: "") } label: {
                        Label { Text(verbatim: "Añadir habitación") }
                            icon: { Image(systemName: "plus") }
                    }
                    let otras = gestor.organizacion.casas.filter { $0.id != casa.id }
                    if !otras.isEmpty {
                        Menu {
                            ForEach(otras) { otra in
                                Button(otra.nombre) {
                                    gestor.unirCasas(
                                        destinoID: otra.id, absorbidaID: casa.id)
                                }
                            }
                        } label: {
                            Label { Text(verbatim: "Unir con otra casa") }
                                icon: { Image(systemName: "arrow.triangle.merge") }
                        }
                    }
                    Button(role: .destructive) {
                        gestor.borrarCasa(id: casa.id)
                    } label: {
                        Label { Text(verbatim: "Borrar casa") }
                            icon: { Image(systemName: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            let habitaciones = gestor.organizacion.habitaciones(de: casa.id)
            let sinHabitacion = gestor.organizacion
                .dispositivos(enCasa: casa.id, de: gestor.dispositivosTodos)
                .filter {
                    gestor.organizacion.asignacion(de: $0)?.habitacionID == nil
                }
            if habitaciones.isEmpty && sinHabitacion.isEmpty {
                Text(verbatim: "Sin dispositivos asignados todavía.")
                    .foregroundStyle(.secondary)
            }
            ForEach(habitaciones) { habitacion in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(verbatim: habitacion.nombre)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Menu {
                            Button {
                                abrirAlerta(.renombrarHabitacion(habitacion),
                                            texto: habitacion.nombre)
                            } label: {
                                Label { Text(verbatim: "Renombrar habitación") }
                                    icon: { Image(systemName: "pencil") }
                            }
                            Button(role: .destructive) {
                                gestor.borrarHabitacion(id: habitacion.id)
                            } label: {
                                Label { Text(verbatim: "Borrar habitación") }
                                    icon: { Image(systemName: "trash") }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    listaDispositivos(
                        gestor.organizacion.dispositivos(
                            enHabitacion: habitacion.id,
                            de: gestor.dispositivosTodos),
                        vacio: "Sin dispositivos en esta habitación.")
                }
            }
            if !sinHabitacion.isEmpty {
                listaDispositivos(sinHabitacion, vacio: "")
            }
        }
    }

    private var seccionSinAsignar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: OrganizacionCasas.sinAsignar).font(.headline)
            listaDispositivos(
                gestor.organizacion.sinAsignar(de: gestor.dispositivosTodos),
                vacio: "Todo está asignado a una casa.")
            Text(verbatim: "La casa y la habitación son tuyas, no del "
                + "fabricante: en una misma casa conviven marcas distintas "
                + "y mover un dispositivo no cambia nada en su cuenta.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var accionesCasas: some View {
        HStack(spacing: 10) {
            Button { abrirAlerta(.nuevaCasa, texto: "") } label: {
                Label { Text(verbatim: "Nueva casa") }
                    icon: { Image(systemName: "plus") }
            }
            Button {
                gestor.importarPropuestaDeCasas()
            } label: {
                Label { Text(verbatim: "Importar casas de los proveedores") }
                    icon: { Image(systemName: "square.and.arrow.down") }
            }
        }
    }

    @ViewBuilder
    private func listaDispositivos(
        _ lista: [ProviderDevice], vacio: String
    ) -> some View {
        if lista.isEmpty {
            Text(verbatim: vacio).foregroundStyle(.secondary)
        } else {
            ForEach(Array(lista.enumerated()), id: \.offset) { _, dispositivo in
                HStack(spacing: 6) {
                    FilaDispositivoProveedorMac(
                        dispositivo: dispositivo,
                        alCambiarEncendido: { encendido in
                            pedirEncendido(dispositivo, encendido: encendido)
                        })
                    Menu {
                        menuAsignacion(dispositivo)
                        if tieneHistorico(dispositivo) {
                            Divider()
                            Button {
                                dispositivoHistorico = dispositivo
                            } label: {
                                Label { Text(verbatim: "Ver histórico") }
                                    icon: { Image(systemName: "chart.xyaxis.line") }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                Divider()
            }
        }
    }

    @ViewBuilder
    private func menuAsignacion(_ dispositivo: ProviderDevice) -> some View {
        ForEach(gestor.organizacion.casas) { casa in
            Menu {
                Button {
                    gestor.asignar(dispositivo, aCasa: casa.id)
                } label: {
                    Label { Text(verbatim: "Sin habitación") }
                        icon: { Image(systemName: "house") }
                }
                ForEach(gestor.organizacion.habitaciones(de: casa.id)) { habitacion in
                    Button(habitacion.nombre) {
                        gestor.asignar(
                            dispositivo, aCasa: casa.id,
                            habitacionID: habitacion.id)
                    }
                }
            } label: {
                Label { Text(verbatim: casa.nombre) }
                    icon: { Image(systemName: "house.fill") }
            }
        }
        Divider()
        Button {
            gestor.asignar(dispositivo, aCasa: nil)
        } label: {
            Label { Text(verbatim: OrganizacionCasas.sinAsignar) }
                icon: { Image(systemName: "tray") }
        }
    }

    private func tieneHistorico(_ dispositivo: ProviderDevice) -> Bool {
        dispositivo.capabilities.contains { capacidad in
            switch capacidad {
            case .energy, .energyHistory, .sensorHistory,
                 .temperature, .humidity, .presence:
                return true
            default:
                return false
            }
        }
    }

    private func abrirAlerta(_ nueva: AlertaCasaMac, texto: String) {
        textoAlerta = texto
        alerta = nueva
    }

    private func guardarAlerta() {
        guard let alerta else { return }
        switch alerta {
        case .nuevaCasa:
            gestor.crearCasa(nombre: textoAlerta)
        case .renombrarCasa(let casa):
            gestor.renombrarCasa(id: casa.id, nombre: textoAlerta)
        case .nuevaHabitacion(let casa):
            gestor.crearHabitacion(casaID: casa.id, nombre: textoAlerta)
        case .renombrarHabitacion(let habitacion):
            gestor.renombrarHabitacion(id: habitacion.id, nombre: textoAlerta)
        }
        self.alerta = nil
        textoAlerta = ""
    }

    private func pedirEncendido(
        _ dispositivo: ProviderDevice, encendido: Bool
    ) {
        if dispositivo.provider == .fourHeat, encendido {
            encendidoPorConfirmar = dispositivo
            return
        }
        cambiarEncendido(dispositivo, encendido: encendido, confirmada: false)
    }

    private func cambiarEncendido(
        _ dispositivo: ProviderDevice, encendido: Bool, confirmada: Bool
    ) {
        guard let canal = FilaDispositivoProveedorMac.canal(dispositivo) else {
            return
        }
        ocupado = true
        problema = nil
        Task { @MainActor in
            defer { ocupado = false }
            do {
                try await gestor.accion(
                    .setPower(channel: canal, isOn: encendido),
                    marca: dispositivo.provider,
                    dispositivoID: dispositivo.id,
                    confirmada: confirmada)
                alCambiar?()
            } catch {
                problema = error.localizedDescription
            }
        }
    }
}

/// Histórico de energía o sensor en Mac; sin serie se dice, no se inventa.
struct VistaHistoricoProveedorMac: View {
    let dispositivo: ProviderDevice
    @ObservedObject var gestor: GestorProveedoresDirectos
    @Environment(\.dismiss) private var dismiss

    @State private var serie: HistorySeries?
    @State private var problema: String?
    @State private var cargando = true
    @State private var dias = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: dispositivo.name).font(.title3.weight(.semibold))
            Picker("Rango", selection: $dias) {
                Text(verbatim: "24 horas").tag(1)
                Text(verbatim: "7 días").tag(7)
                Text(verbatim: "30 días").tag(30)
            }
            .pickerStyle(.segmented)
            if cargando {
                ProgressView()
            } else if let problema {
                Text(verbatim: problema).foregroundStyle(.secondary)
            } else if let serie, !serie.samples.isEmpty {
                Text(verbatim: resumen(serie)).font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(
                            Array(serie.samples.suffix(48).enumerated()),
                            id: \.offset
                        ) { _, muestra in
                            HStack {
                                Text(verbatim: muestra.date.formatted(
                                    date: .abbreviated, time: .shortened))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(verbatim: "\(muestra.value.formatted(.number.precision(.fractionLength(0...2)))) \(serie.unit ?? "")")
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                }
            } else {
                Text(verbatim: "Esta marca no ha devuelto histórico para "
                    + "este dispositivo en el rango elegido. El valor actual "
                    + "sí se ve en su fila; no se inventa ninguna serie.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            HStack {
                Spacer()
                Button { dismiss() } label: { Text(verbatim: "Cerrar") }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 560)
        .task(id: dias) { await cargar() }
    }

    private func resumen(_ serie: HistorySeries) -> String {
        let valores = serie.samples.map(\.value)
        let unidad = serie.unit ?? ""
        return "\(serie.samples.count) muestras · mínimo "
            + "\((valores.min() ?? 0).formatted(.number.precision(.fractionLength(0...2)))) \(unidad)"
            + " · máximo "
            + "\((valores.max() ?? 0).formatted(.number.precision(.fractionLength(0...2)))) \(unidad)"
    }

    private func cargar() async {
        cargando = true
        problema = nil
        let hasta = Date()
        let desde = hasta.addingTimeInterval(-Double(dias) * 86_400)
        do {
            serie = try await gestor.historico(
                marca: dispositivo.provider,
                dispositivoID: dispositivo.id,
                codigo: codigoHistorico,
                consulta: HistoryQuery(
                    from: desde, to: hasta,
                    resolution: dias == 1 ? .hour : .day))
        } catch {
            problema = error.localizedDescription
        }
        cargando = false
    }

    private var codigoHistorico: String? {
        for capacidad in dispositivo.capabilities {
            switch capacidad {
            case .energyHistory(let estado): return estado.code
            case .sensorHistory(let estado): return estado.code
            case .energy(let codigo, .totalConsumption, _, _): return codigo
            case .energy(let codigo, .power, _, _): return codigo
            case .temperature(let codigo, _, _): return codigo
            default: continue
            }
        }
        return nil
    }
}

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
        HStack(spacing: 12) {
            IconoMac(simbolo: simbolo,
                     tinte: AspectoMarcaMac.tinte(dispositivo.provider))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: dispositivo.name).fontWeight(.semibold).lineLimit(1)
                Text(verbatim: detalle)
                    .font(.callout)
                    .foregroundStyle(AspectoMac.textoSecundario).lineLimit(2)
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
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(AspectoMac.rojo)
                    .lineLimit(2)
                }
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
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(AspectoMac.rojo)
            }
        }
        .padding(.vertical, 2)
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
    @State private var mostrarIdentidadAqara = false
    @State private var avisoIdentidadAqara: String?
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
    @State private var escenas: [GestorProveedoresDirectos.EscenaDeMarca]?
    @State private var problemaEscenas: String?
    @State private var escenaEnCurso: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    estado
                    if let paso { pasoGuiado(paso) }
                    if gestor.estaConectada(marca) { dispositivos; seccionEscenas; hojaDispositivo }
                    formulario
                    notaHonesta
                    if gestor.estaConectada(marca) || gestor.estaConfigurada(marca) {
                        botonDesconectar
                    }
                }
                .padding(22)
            }
            SeparadorMac()
            HStack {
                if ocupado { ProgressView().controlSize(.small) }
                Spacer()
                Button { dismiss() } label: { Text(verbatim: "Cerrar") }
                    .buttonStyle(BotonTranquiloMac())
                    .fontWeight(.semibold)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
        }
        .frame(width: 580, height: 680)
        .fondoCristalMac()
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
        TarjetaMac {
            HStack(spacing: 12) {
                IconoMac(simbolo: AspectoMarcaMac.simbolo(marca),
                         tinte: AspectoMarcaMac.tinte(marca), lado: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: marca.displayName)
                        .font(.title3.weight(.semibold))
                    HStack(spacing: 6) {
                        Circle()
                            .fill(gestor.estaConectada(marca)
                                  ? AspectoMac.verde : AspectoMac.textoTerciario)
                            .frame(width: 6, height: 6)
                        Text(verbatim: gestor.textoEstado(marca))
                            .foregroundStyle(AspectoMac.textoSecundario)
                    }
                }
                Spacer()
                if gestor.estaConectada(marca) {
                    Button { refrescar() } label: {
                        Label { Text(verbatim: "Actualizar") }
                            icon: { Image(systemName: "arrow.clockwise") }
                    }
                    .buttonStyle(BotonTranquiloMac())
                    .fontWeight(.semibold)
                    .disabled(ocupado)
                }
            }
            if let problema {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(AspectoMac.calido)
                    Text(verbatim: problema)
                        .foregroundStyle(AspectoMac.textoSecundario)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var dispositivos: some View {
        VStack(alignment: .leading, spacing: 8) {
            TituloSeccionMac("Dispositivos")
            TarjetaMac {
                let lista = gestor.dispositivos(de: marca)
                if lista.isEmpty {
                    Text(verbatim: "La cuenta no ha devuelto dispositivos.")
                        .foregroundStyle(AspectoMac.textoSecundario)
                } else {
                    ForEach(Array(lista.enumerated()), id: \.offset) { indice, dispositivo in
                        if indice > 0 { SeparadorMac() }
                        FilaDispositivoProveedorMac(
                            dispositivo: dispositivo,
                            alCambiarEncendido: { encendido in
                                cambiarEncendido(dispositivo, encendido: encendido)
                            })
                            .contentShape(Rectangle())
                            .onTapGesture { dispositivoAbierto = dispositivo }
                    }
                }
            }
            Text(verbatim: "Los canales de una regleta y los hijos de una "
                + "pasarela aparecen como dispositivos propios, con su padre "
                + "indicado. En «Casas y dispositivos» se asignan a tus "
                + "casas y habitaciones, mezclando marcas.")
                .font(.callout).foregroundStyle(AspectoMac.textoSecundario)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    /// Escenas de la cuenta, solo donde la vía constatada las
    /// expone (hoy SmartThings): se crean y se editan en la app
    /// oficial y aquí se ejecutan con un toque.
    @ViewBuilder private var seccionEscenas: some View {
        if gestor.escenasDisponibles(marca) {
            VStack(alignment: .leading, spacing: 8) {
                TituloSeccionMac("Escenas de tu cuenta")
                TarjetaMac {
                    if let problemaEscenas {
                        Text(verbatim: problemaEscenas)
                            .foregroundStyle(AspectoMac.rojo)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let escenas {
                        if escenas.isEmpty {
                            Text(verbatim: "Tu cuenta no ha devuelto "
                                + "escenas. Se crean en la app oficial "
                                + "de SmartThings, como rutinas "
                                + "manuales, y aparecerán aquí.")
                                .foregroundStyle(
                                    AspectoMac.textoSecundario)
                                .fixedSize(horizontal: false,
                                           vertical: true)
                        } else {
                            ForEach(Array(escenas.enumerated()),
                                    id: \.element.id) { indice, escena in
                                if indice > 0 { SeparadorMac() }
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading,
                                           spacing: 2) {
                                        Text(verbatim: escena.nombre)
                                            .fontWeight(.semibold)
                                        if let casa = escena.casa,
                                           !casa.isEmpty {
                                            Text(verbatim: casa)
                                                .font(.callout)
                                                .foregroundStyle(
                                                    AspectoMac
                                                        .textoSecundario)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    if escenaEnCurso == escena.id {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Button("Ejecutar") {
                                            ejecutarEscena(escena)
                                        }
                                        .buttonStyle(BotonTranquiloMac())
                                        .disabled(escenaEnCurso != nil)
                                    }
                                }
                            }
                        }
                    } else {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(verbatim: "Preguntando a tu cuenta…")
                                .foregroundStyle(
                                    AspectoMac.textoSecundario)
                            Spacer(minLength: 0)
                        }
                    }
                }
                Text(verbatim: "Las escenas se crean y se editan en "
                    + "la app oficial de SmartThings; aquí solo se "
                    + "ejecutan.")
                    .font(.callout)
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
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
                .fontWeight(.semibold)
                .foregroundStyle(AspectoMac.rojo)
        }
        .buttonStyle(BotonTranquiloMac(destructivo: true))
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
            TarjetaMac {
                Text(verbatim: "Falta un paso").font(.title3.weight(.semibold))
                Text(verbatim: detalle).foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
                if case .necesitaCodigo = paso {
                    campoCodigo(titulo: "Código de verificación", prompt: "123456")
                    Button { confirmarCodigo() } label: {
                        Text(verbatim: "Confirmar código")
                    }
                    .buttonStyle(BotonPrincipalMac())
                    .disabled(ocupado
                        || codigo.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        case .necesitaQR(let contenido):
            TarjetaMac {
                Text(verbatim: "Escanea con Mi Home").font(.title3.weight(.semibold))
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
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
                Button { completarQR() } label: {
                    Label { Text(verbatim: "Ya lo he escaneado") }
                        icon: { Image(systemName: "checkmark.circle") }
                }
                .buttonStyle(BotonPrincipalMac())
                .disabled(ocupado)
            }
        case .necesitaAutorizacion(let url):
            TarjetaMac {
                Text(verbatim: marca == .aqara ? "Entra en tu cuenta Aqara" : "Autoriza en Samsung").font(.title3.weight(.semibold))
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
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Link(destination: url) {
                        Label { Text(verbatim: "Abrir autorización") }
                            icon: { Image(systemName: "arrow.up.right.square") }
                    }
                    .buttonStyle(BotonPrincipalMac())
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(
                            url.absoluteString, forType: .string)
                    } label: {
                        Label { Text(verbatim: "Copiar URL de autorización") }
                            icon: { Image(systemName: "doc.on.doc") }
                    }
                    .buttonStyle(BotonTranquiloMac())
                    .fontWeight(.semibold)
                }
                campoCodigo(titulo: "Código o URL de redirección",
                            prompt: "Pégalo aquí")
                Button { confirmarCodigo() } label: {
                    Text(verbatim: "Confirmar autorización")
                }
                .buttonStyle(BotonPrincipalMac())
                .disabled(ocupado
                    || codigo.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder
    private var formulario: some View {
        VStack(alignment: .leading, spacing: 8) {
            TituloSeccionMac(gestor.estaConectada(marca)
                ? "Volver a conectar" : "Conectar")
            TarjetaMac { contenidoFormulario }
        }
    }

    @ViewBuilder
    private var contenidoFormulario: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch marca {
            case .aqara:
                campo("cuenta", titulo: "Cuenta Aqara (correo o teléfono)",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña Aqara",
                             prompt: "No se guarda")
                Button { conectarCuentaAqara() } label: {
                    Text(verbatim: "Entrar con usuario y contraseña")
                }
                .disabled(ocupado)
                seccionIdentidadAqara
                DesplegableMac(titulo: "Avanzado (opcional)", abierto: $mostrarClaves) {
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
                }
            case .tapo:
                campo("correo", titulo: "Correo de tu cuenta TP-Link",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña TP-Link",
                             prompt: secretoGuardado)
                DesplegableMac(titulo: "Identidad de aplicación (avanzado)", abierto: $mostrarIdentidadTapo) {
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
                        campo("urlNBU",
                              titulo: "URL NBU de casas y habitaciones (opcional)",
                              prompt: "https://…")
                        Text(verbatim: "Solo si tu identidad trae la base NBU de TP-Link: con ella, cámaras, enchufes y demás aparecen en la casa y la habitación de tu cuenta Tapo. Vacía, se conecta igual y la organización es la de House Control. La app oficial no la pide.")
                            .font(.callout)
                            .foregroundStyle(AspectoMac.textoSecundario)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 8)
                }
            case .xiaomi:
                campo("usuario", titulo: "Usuario Xiaomi (correo, teléfono o ID)",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña Xiaomi",
                             prompt: "No se guarda")
                DesplegableMac(titulo: "Región de tu cuenta: \(nombreRegion(regionXiaomi))", abierto: $mostrarAvanzado) {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Región de tu cuenta Mi Home", selection: $regionXiaomi) {
                            ForEach(XiaomiRegion.allCases, id: \.self) { region in
                                Text(verbatim: nombreRegion(region)).tag(region)
                            }
                        }
                        Toggle(isOn: $buscarTodasXiaomi) {
                            Text(verbatim: "Buscar también en las demás regiones")
                                .fontWeight(.semibold)
                        }
                        .toggleStyle(.switch)
                    }
                    .padding(.top, 8)
                }
            case .ring:
                campo("correo", titulo: "Correo de tu cuenta Ring",
                      prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña Ring",
                             prompt: "No se guarda")
            case .smartThings:
                Text(verbatim: "SmartThings aún no se puede conectar desde House Control: falta la identidad de aplicación que Samsung exige a terceros y no tienes que conseguir nada. Cuando esté, entrarás con tu cuenta Samsung en la página oficial, como en su app. Mientras, tus dispositivos siguen en SmartThings.")
                    .foregroundStyle(AspectoMac.textoSecundario)
                DesplegableMac(titulo: "Avanzado (opcional)", abierto: $mostrarClaves) {
                    VStack(alignment: .leading, spacing: 12) {
                        campo("idCliente", titulo: "clientId de tu aplicación de acceso",
                              prompt: "clientId")
                        campoSecreto("secretoCliente", titulo: "clientSecret",
                                     prompt: secretoGuardado)
                    }
                    .padding(.top, 8)
                }
                DesplegableMac(titulo: "Avanzado (opcional)", abierto: $mostrarAvanzado) {
                    campo("urlRedireccion", titulo: "URI de redirección registrada",
                          prompt: "housecontrol://smartthings")
                        .padding(.top, 8)
                }
            case .fourHeat:
                campo("usuario", titulo: "Usuario 4HEAT", prompt: "tu@correo.es")
                campoSecreto("contrasena", titulo: "Contraseña 4HEAT",
                             prompt: secretoGuardado)
                // Como en la app oficial: usuario y contraseña. El ID y
                // el PIN solo hacen falta si tu estufa no aparece.
                DesplegableMac(titulo: "Si no aparece tu estufa (opcional)", abierto: $mostrarAvanzado) {
                    VStack(alignment: .leading, spacing: 12) {
                        campo("idDispositivo",
                              titulo: "Identificador de la estufa (opcional)",
                              prompt: "Solo si no aparece tu estufa")
                        campoSecreto("pin",
                                     titulo: "PIN de emparejamiento (opcional)",
                                     prompt: secretoGuardado)
                    }
                    .padding(.top, 8)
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
                if problema != nil {
                    campo("pais", titulo: "País de tu cuenta (prefijo)", prompt: "34")
                }
                if problema != nil {
                    Picker("¿Con qué app creaste la cuenta?", selection: $appTuya) {
                        Text(verbatim: "Smart Life").tag("smartLife")
                        Text(verbatim: "Tuya Smart").tag("tuyaSmart")
                    }
                    .pickerStyle(.segmented)
                }
                Text(verbatim: "Entrar aquí puede cerrar la sesión en "
                    + "la aplicación oficial por el límite de sesiones "
                    + "de Tuya. Si prefieres el código QR, sigue en el "
                    + "editor como alternativa secundaria.")
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Group {
                Button { marca == .aqara ? entrarCuentaAqara() : conectar() } label: {
                    Label { Text(verbatim: tituloBotonConectar) }
                        icon: { Image(systemName: iconoBotonConectar) }
                }
                .buttonStyle(BotonPrincipalMac())
                .disabled(ocupado)
            }
            if marca == .xiaomi {
                // Alternativa secundaria: en Mac sí hay otro dispositivo
                // (el móvil) para escanear el QR con Mi Home.
                Button { conectarQRXiaomi() } label: {
                    Label { Text(verbatim: "Entrar con código QR desde Mi Home") }
                        icon: { Image(systemName: "qrcode") }
                }
                .buttonStyle(BotonTranquiloMac())
                .fontWeight(.semibold)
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
            texto = "Compatibilidad no oficial con la nube privada de Aqara: entrar con usuario y contraseña exige una identidad de aplicación que se pega en «Identidad de aplicación» y se guarda solo en el archivo privado de secretos; sin ella no se envía tu contraseña. La vía oficial con código u OAuth usa tus claves de proyecto, distintas de esa identidad. La API oficial no ofrece vídeo en directo."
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
        return TarjetaMac {
            HStack(spacing: 8) {
                Image(systemName: "questionmark.circle.fill")
                    .foregroundStyle(AspectoMac.calido)
                Text(verbatim: "Antes de conectar").fontWeight(.semibold)
            }
            Text(verbatim: texto).foregroundStyle(AspectoMac.textoSecundario)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "Las credenciales y sesiones quedan en el archivo "
                + "privado de conexiones de este Mac; no viajan al teléfono "
                + "emparejado. Cada aplicación conecta sus marcas.")
                .font(.callout).foregroundStyle(AspectoMac.textoSecundario)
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
        CampoMac(titulo: titulo, prompt: prompt, texto: enlaceCampo(clave))
    }

    /// Identidad de aplicación de la nube privada: se pega aquí, se
    /// guarda en el archivo privado de secretos y no se vuelve a
    /// enseñar. Distinta de las claves de proyecto de la Open API.
    @ViewBuilder
    private var seccionIdentidadAqara: some View {
        DesplegableMac(titulo: "Identidad de aplicación", abierto: $mostrarIdentidadAqara) {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: textoEstadoIdentidadAqara)
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
                campoSecreto("identidadAppId", titulo: "appId de la identidad",
                             prompt: promptIdentidadAqara)
                campoSecreto("identidadAppKey", titulo: "appKey de la identidad",
                             prompt: promptIdentidadAqara)
                campo("identidadCuentaArea", titulo: "Región (área)", prompt: "EU")
                campo("identidadCuentaHost", titulo: "Host de la región",
                      prompt: "https://rpc-ger.aqara.com")
                campoSecreto("identidadClaveRSA",
                             titulo: "Clave pública RSA (base64)",
                             prompt: promptIdentidadAqara)
                Text(verbatim: "Se guarda solo en el archivo privado de secretos de este Mac y no se enseña tras guardarla; deja un campo secreto vacío para conservarlo. Cambiarla cierra la sesión privada y toca volver a entrar. Sin identidad completa no se envía tu contraseña a Aqara.")
                    .font(.callout)
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
                if let avisoIdentidadAqara {
                    Text(verbatim: avisoIdentidadAqara)
                        .font(.callout)
                        .foregroundStyle(AspectoMac.textoSecundario)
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
            .padding(.top, 8)
        }
    }

    private var textoEstadoIdentidadAqara: String {
        switch campos["identidadCuentaFuente"] {
        case "guardada":
            return "Identidad configurada en este Mac (\(campos["identidadCuentaArea"] ?? "EU")). Pega valores nuevos solo si quieres cambiarla."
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
                alCambiar?()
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
                avisoIdentidadAqara = "Identidad borrada de este Mac."
                alCambiar?()
            } catch {
                problema = error.localizedDescription
            }
        }
    }

    private func conectarCuentaAqara() {
        ejecutar {
            try await gestor.conectarAqaraCuenta(
                cuenta: campos["cuenta"] ?? "",
                contrasena: secretos["contrasena"] ?? "")
        }
    }

    private func campoSecreto(
        _ clave: String, titulo: String, prompt: String
    ) -> some View {
        CampoMac(titulo: titulo, prompt: prompt,
                 texto: enlaceSecreto(clave), secreto: true)
    }

    private func campoCodigo(titulo: String, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: titulo).font(.callout.weight(.semibold))
                .foregroundStyle(AspectoMac.textoSecundario)
            TextField(prompt, text: $codigo)
                .textFieldStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AspectoMac.cristalAlto,
                            in: RoundedRectangle(
                                cornerRadius: AspectoMac.radioControl,
                                style: .continuous))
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

/// Casas y dispositivos en Mac, igual que en iPhone: lista de casas
/// de cada cuenta → habitaciones → dispositivos, con el mismo menú
/// «Asignar» en los tres niveles. Esas casas no son el plano.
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
    /// Borrar nunca es de un clic: primero se confirma qué pasa con
    /// los dispositivos asignados.
    @State private var casaPorBorrar: Casa?
    @State private var habitacionPorBorrar: Habitacion?

    private enum AlertaCasaMac: Identifiable {
        case nuevaCasa
        case nuevaCasaPara([ProviderDevice])
        case renombrarCasa(Casa)
        case nuevaHabitacion(Casa)
        case nuevaHabitacionPara(Casa, [ProviderDevice])
        case renombrarHabitacion(Habitacion)

        var id: String {
            switch self {
            case .nuevaCasa: return "nuevaCasa"
            case .nuevaCasaPara: return "nuevaCasaPara"
            case .renombrarCasa(let casa): return "renombrarCasa-\(casa.id)"
            case .nuevaHabitacion(let casa):
                return "nuevaHabitacion-\(casa.id)"
            case .nuevaHabitacionPara(let casa, _):
                return "nuevaHabitacionPara-\(casa.id)"
            case .renombrarHabitacion(let habitacion):
                return "renombrarHabitacion-\(habitacion.id)"
            }
        }

        var titulo: String {
            switch self {
            case .nuevaCasa, .nuevaCasaPara: return "Nueva casa"
            case .renombrarCasa: return "Renombrar casa"
            case .nuevaHabitacion, .nuevaHabitacionPara:
                return "Nueva habitación"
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
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AspectoMac.calido)
                            Text(verbatim: problema)
                                .foregroundStyle(AspectoMac.textoSecundario)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !gestor.algunaConectada {
                        Text(verbatim: "Aún no hay dispositivos directos. "
                            + "Conecta Aqara, Tapo, Xiaomi, Ring, "
                            + "SmartThings, 4HEAT, Ariston NET o Smart "
                            + "Life y sus casas aparecerán aquí, con sus "
                            + "habitaciones y dispositivos.")
                            .foregroundStyle(AspectoMac.textoSecundario)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(verbatim: "Estas son las casas de cada "
                            + "cuenta, no tu plano. Asigna una casa "
                            + "entera, una habitación o un dispositivo "
                            + "a tu casa con su botón «Asignar».")
                            .font(.callout)
                            .foregroundStyle(AspectoMac.textoSecundario)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(
                            gestor.marcas.filter {
                                gestor.estaConectada($0)
                            },
                            id: \.self
                        ) { marca in
                            ForEach(gestor.casasDeMarca(marca)) { casa in
                                seccionCasaDeMarca(casa)
                            }
                        }
                    }
                    seccionMisCasas
                }
                .padding(22)
            }
            SeparadorMac()
            HStack {
                if ocupado { ProgressView().controlSize(.small) }
                Spacer()
                Button { dismiss() } label: { Text(verbatim: "Cerrar") }
                    .buttonStyle(BotonTranquiloMac())
                    .fontWeight(.semibold)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
        }
        .frame(width: 640, height: 700)
        .fondoCristalMac()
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
        .confirmationDialog(
            "¿Borrar \(casaPorBorrar?.nombre ?? "esta casa")?",
            isPresented: Binding(
                get: { casaPorBorrar != nil },
                set: { if !$0 { casaPorBorrar = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar casa", role: .destructive) {
                if let casa = casaPorBorrar {
                    gestor.borrarCasa(id: casa.id)
                    alCambiar?()
                }
                casaPorBorrar = nil
            }
            Button("Cancelar", role: .cancel) { casaPorBorrar = nil }
        } message: {
            Text(verbatim: "Se borran la casa y sus habitaciones de tu "
                + "organización. Los dispositivos no se borran de "
                + "ninguna cuenta: quedan sin asignar.")
        }
        .confirmationDialog(
            "¿Borrar \(habitacionPorBorrar?.nombre ?? "esta habitación")?",
            isPresented: Binding(
                get: { habitacionPorBorrar != nil },
                set: { if !$0 { habitacionPorBorrar = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar habitación", role: .destructive) {
                if let habitacion = habitacionPorBorrar {
                    gestor.borrarHabitacion(id: habitacion.id)
                    alCambiar?()
                }
                habitacionPorBorrar = nil
            }
            Button("Cancelar", role: .cancel) {
                habitacionPorBorrar = nil
            }
        } message: {
            Text(verbatim: "Sus dispositivos quedan en la casa, sin "
                + "habitación. No se borra nada de ninguna cuenta.")
        }
    }

    // MARK: - Casa de marca → habitaciones → dispositivos

    private func seccionCasaDeMarca(
        _ casa: GestorProveedoresDirectos.CasaDeMarca
    ) -> some View {
        TarjetaMac {
            HStack(spacing: 10) {
                IconoMac(simbolo: "house.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: casa.nombre)
                        .font(.title3.weight(.semibold))
                    Text(verbatim: detalleCasaDeMarca(casa))
                        .font(.callout)
                        .foregroundStyle(AspectoMac.textoSecundario)
                }
                Spacer()
                botonAsignar(casa.dispositivos)
            }
            ForEach(
                habitacionesDeMarca(casa.dispositivos), id: \.nombre
            ) { habitacion in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        TituloSeccionMac(habitacion.nombre)
                        if let resumen = resumenAsignacion(
                            habitacion.dispositivos) {
                            Text(verbatim: resumen)
                                .font(.callout)
                                .foregroundStyle(AspectoMac.textoTerciario)
                        }
                        Spacer()
                        botonAsignar(habitacion.dispositivos)
                    }
                    listaDispositivos(habitacion.dispositivos)
                }
            }
        }
    }

    private func detalleCasaDeMarca(
        _ casa: GestorProveedoresDirectos.CasaDeMarca
    ) -> String {
        var partes = [
            casa.marca.displayName,
            textoCantidadDispositivos(casa.dispositivos.count),
        ]
        if let resumen = resumenAsignacion(casa.dispositivos) {
            partes.append(resumen)
        }
        return partes.joined(separator: " · ")
    }

    private func habitacionesDeMarca(
        _ dispositivos: [ProviderDevice]
    ) -> [(nombre: String, dispositivos: [ProviderDevice])] {
        var orden: [String] = []
        var grupos: [String: [ProviderDevice]] = [:]
        for dispositivo in dispositivos {
            let nombre = dispositivo.roomName.flatMap {
                $0.isEmpty ? nil : $0
            } ?? "Sin habitación"
            if grupos[nombre] == nil { orden.append(nombre) }
            grupos[nombre, default: []].append(dispositivo)
        }
        return orden
            .sorted {
                if $0 == "Sin habitación" { return false }
                if $1 == "Sin habitación" { return true }
                return $0.localizedStandardCompare($1) == .orderedAscending
            }
            .map { (nombre: $0, dispositivos: grupos[$0] ?? []) }
    }

    private func resumenAsignacion(
        _ dispositivos: [ProviderDevice]
    ) -> String? {
        let destinos = Set(dispositivos.compactMap { dispositivo in
            gestor.organizacion.asignacion(de: dispositivo).map {
                "\($0.casaID)|\($0.habitacionID ?? "")"
            }
        })
        let asignados = dispositivos.filter {
            gestor.organizacion.asignacion(de: $0) != nil
        }.count
        guard asignados > 0 else { return nil }
        if destinos.count > 1 || asignados < dispositivos.count {
            return "→ varias casas"
        }
        guard let asignacion = dispositivos.first.flatMap({
            gestor.organizacion.asignacion(de: $0)
        }), let casa = gestor.organizacion.casa(id: asignacion.casaID)
        else { return nil }
        if let habitacionID = asignacion.habitacionID,
           let habitacion = gestor.organizacion.habitacion(
               id: habitacionID) {
            return "→ \(casa.nombre) · \(habitacion.nombre)"
        }
        return "→ \(casa.nombre)"
    }

    private func listaDispositivos(
        _ lista: [ProviderDevice]
    ) -> some View {
        ForEach(Array(lista.enumerated()), id: \.offset) {
            indice, dispositivo in
            if indice > 0 { SeparadorMac() }
            HStack(spacing: 6) {
                FilaDispositivoProveedorMac(
                    dispositivo: dispositivo,
                    alCambiarEncendido: { encendido in
                        pedirEncendido(dispositivo, encendido: encendido)
                    })
                Menu {
                    menuAsignar([dispositivo])
                    if tieneHistorico(dispositivo) {
                        Divider()
                        Button {
                            dispositivoHistorico = dispositivo
                        } label: {
                            Label { Text(verbatim: "Ver histórico") }
                                icon: {
                                    Image(systemName: "chart.xyaxis.line")
                                }
                        }
                    }
                } label: {
                    Text(verbatim: "Asignar")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(AspectoMac.acento)
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(AspectoMac.cristalAlto, in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
    }

    // MARK: - Asignar (el mismo menú en los tres niveles)

    private func botonAsignar(
        _ dispositivos: [ProviderDevice]
    ) -> some View {
        Menu {
            menuAsignar(dispositivos)
        } label: {
            Text(verbatim: "Asignar")
                .font(.callout.weight(.semibold))
                .foregroundStyle(AspectoMac.acento)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(AspectoMac.cristalAlto, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder
    private func menuAsignar(_ dispositivos: [ProviderDevice]) -> some View {
        ForEach(gestor.organizacion.casas) { casa in
            Menu {
                Button {
                    asignarTodos(dispositivos, aCasa: casa.id)
                } label: {
                    Label { Text(verbatim: "Sin habitación") }
                        icon: { Image(systemName: "house") }
                }
                ForEach(gestor.organizacion.habitaciones(de: casa.id)) {
                    habitacion in
                    Button(habitacion.nombre) {
                        asignarTodos(
                            dispositivos, aCasa: casa.id,
                            habitacionID: habitacion.id)
                    }
                }
                Button {
                    abrirAlerta(
                        .nuevaHabitacionPara(casa, dispositivos), texto: "")
                } label: {
                    Label { Text(verbatim: "Nueva habitación…") }
                        icon: { Image(systemName: "plus") }
                }
            } label: {
                Label { Text(verbatim: casa.nombre) }
                    icon: { Image(systemName: "house.fill") }
            }
        }
        Button {
            abrirAlerta(.nuevaCasaPara(dispositivos), texto: "")
        } label: {
            Label { Text(verbatim: "Nueva casa…") }
                icon: { Image(systemName: "plus") }
        }
        Divider()
        Button {
            asignarTodos(dispositivos, aCasa: nil)
        } label: {
            Label { Text(verbatim: OrganizacionCasas.sinAsignar) }
                icon: { Image(systemName: "tray") }
        }
    }

    private func asignarTodos(
        _ dispositivos: [ProviderDevice], aCasa casaID: String?,
        habitacionID: String? = nil
    ) {
        for dispositivo in dispositivos {
            gestor.asignar(
                dispositivo, aCasa: casaID, habitacionID: habitacionID)
        }
        alCambiar?()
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

    // MARK: - Tus casas (destino de las asignaciones)

    private var seccionMisCasas: some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloSeccionMac("Tus casas")
            if gestor.organizacion.casas.isEmpty {
                Text(verbatim: "Aún no tienes ninguna casa aquí. Crea "
                    + "una o asígnala al vuelo desde el botón "
                    + "«Asignar» de cualquier casa, habitación o "
                    + "dispositivo.")
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(gestor.organizacion.casas) { casa in
                tarjetaMiCasa(casa)
            }
            Button { abrirAlerta(.nuevaCasa, texto: "") } label: {
                Label { Text(verbatim: "Nueva casa") }
                    icon: { Image(systemName: "plus") }
            }
            .buttonStyle(BotonPrincipalMac())
            .fontWeight(.semibold)
        }
    }

    private func tarjetaMiCasa(_ casa: Casa) -> some View {
        let habitaciones = gestor.organizacion.habitaciones(de: casa.id)
        let asignados = gestor.organizacion.dispositivos(
            enCasa: casa.id, de: gestor.dispositivosTodos).count
        return TarjetaMac {
            HStack(spacing: 10) {
                IconoMac(simbolo: "house.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: casa.nombre)
                        .font(.title3.weight(.semibold))
                    Text(verbatim: textoCantidadDispositivos(
                        asignados, asignados: true))
                        .font(.callout)
                        .foregroundStyle(AspectoMac.textoSecundario)
                }
                Spacer()
                Menu {
                    Button {
                        abrirAlerta(
                            .renombrarCasa(casa), texto: casa.nombre)
                    } label: {
                        Label { Text(verbatim: "Renombrar casa") }
                            icon: { Image(systemName: "pencil") }
                    }
                    Button {
                        abrirAlerta(.nuevaHabitacion(casa), texto: "")
                    } label: {
                        Label { Text(verbatim: "Añadir habitación") }
                            icon: { Image(systemName: "plus") }
                    }
                    Button(role: .destructive) {
                        casaPorBorrar = casa
                    } label: {
                        Label { Text(verbatim: "Borrar casa") }
                            icon: { Image(systemName: "trash") }
                    }
                } label: {
                    Text(verbatim: "Editar casa")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(AspectoMac.textoSecundario)
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(AspectoMac.cristalAlto, in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            ForEach(habitaciones) { habitacion in
                HStack(spacing: 8) {
                    Text(verbatim: habitacion.nombre)
                    Text(verbatim: "\(gestor.organizacion.dispositivos(enHabitacion: habitacion.id, de: gestor.dispositivosTodos).count)")
                        .foregroundStyle(AspectoMac.textoTerciario)
                    Spacer()
                    Menu {
                        Button {
                            abrirAlerta(
                                .renombrarHabitacion(habitacion),
                                texto: habitacion.nombre)
                        } label: {
                            Label {
                                Text(verbatim: "Renombrar habitación")
                            } icon: { Image(systemName: "pencil") }
                        }
                        Button(role: .destructive) {
                            habitacionPorBorrar = habitacion
                        } label: {
                            Label {
                                Text(verbatim: "Borrar habitación")
                            } icon: { Image(systemName: "trash") }
                        }
                    } label: {
                        Text(verbatim: "Editar")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(AspectoMac.textoSecundario)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                .padding(.leading, 42)
            }
        }
    }

    // MARK: - Acciones

    private func abrirAlerta(_ nueva: AlertaCasaMac, texto: String) {
        textoAlerta = texto
        alerta = nueva
    }

    private func guardarAlerta() {
        guard let alerta else { return }
        let nombre = textoAlerta.trimmingCharacters(in: .whitespaces)
        switch alerta {
        case .nuevaCasa:
            gestor.crearCasa(nombre: nombre)
        case .nuevaCasaPara(let dispositivos):
            gestor.crearCasa(nombre: nombre)
            if let casa = gestor.organizacion.casas.last(
                where: { $0.nombre == nombre }) {
                asignarTodos(dispositivos, aCasa: casa.id)
            }
        case .renombrarCasa(let casa):
            gestor.renombrarCasa(id: casa.id, nombre: nombre)
        case .nuevaHabitacion(let casa):
            gestor.crearHabitacion(casaID: casa.id, nombre: nombre)
        case .nuevaHabitacionPara(let casa, let dispositivos):
            gestor.crearHabitacion(casaID: casa.id, nombre: nombre)
            if let habitacion = gestor.organizacion
                .habitaciones(de: casa.id)
                .last(where: { $0.nombre == nombre }) {
                asignarTodos(
                    dispositivos, aCasa: casa.id,
                    habitacionID: habitacion.id)
            }
        case .renombrarHabitacion(let habitacion):
            gestor.renombrarHabitacion(id: habitacion.id, nombre: nombre)
        }
        alCambiar?()
        self.alerta = nil
        textoAlerta = ""
    }

    private func pedirEncendido(
        _ dispositivo: ProviderDevice, encendido: Bool
    ) {
        if dispositivo.familia == .caldera, encendido {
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
                Text(verbatim: problema).foregroundStyle(AspectoMac.textoSecundario)
            } else if let serie, !serie.samples.isEmpty {
                Text(verbatim: serie.textoResumen).fontWeight(.semibold)
                ScrollView {
                    TarjetaMac {
                        ForEach(
                            Array(serie.samples.suffix(48).enumerated()),
                            id: \.offset
                        ) { indice, muestra in
                            if indice > 0 { SeparadorMac() }
                            HStack {
                                Text(verbatim: muestra.date.formatted(
                                    date: .abbreviated, time: .shortened))
                                    .foregroundStyle(AspectoMac.textoSecundario)
                                Spacer()
                                Text(verbatim: "\(muestra.value.formatted(.number.precision(.fractionLength(0...2)))) \(serie.unit ?? "")")
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            } else {
                Text(verbatim: "Esta marca no ha devuelto histórico para "
                    + "este dispositivo en el rango elegido. El valor actual "
                    + "sí se ve en su fila; no se inventa ninguna serie.")
                    .foregroundStyle(AspectoMac.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            HStack {
                Spacer()
                Button { dismiss() } label: { Text(verbatim: "Cerrar") }
                    .buttonStyle(BotonTranquiloMac())
                    .fontWeight(.semibold)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 520, height: 560)
        .fondoCristalMac()
        .task(id: dias) { await cargar() }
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

/// Campo de texto o secreto: etiqueta semibold sobre cristal suave, sin
/// borde; al enfocar, el filo azul suave del input de la web.
struct CampoMac: View {
    let titulo: String
    let prompt: String
    @Binding var texto: String
    var secreto = false
    @FocusState private var enfocado = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: titulo).font(.callout.weight(.semibold))
                .foregroundStyle(AspectoMac.textoSecundario)
            Group {
                if secreto {
                    SecureField(prompt, text: $texto)
                } else {
                    TextField(prompt, text: $texto)
                }
            }
            .textFieldStyle(.plain)
            .focused($enfocado)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(AspectoMac.cristalAlto,
                        in: RoundedRectangle(
                            cornerRadius: AspectoMac.radioControl,
                            style: .continuous))
            .overlay(RoundedRectangle(
                cornerRadius: AspectoMac.radioControl, style: .continuous)
                .strokeBorder(enfocado
                              ? Color(red: 0.471, green: 0.686, blue: 1.0).opacity(0.55)
                              : Color.clear,
                              lineWidth: 1))
        }
    }
}

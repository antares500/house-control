import SwiftUI

/// Se muestra una vez, sobre la casa de demostración que ya funciona detrás.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Una pantalla baja (iPhone Duo cerrado) quita el icono y aprieta el diseño; una aún más baja
        // (iPhone Duo abierto en horizontal) desplaza lo que no cabe.
        ViewThatFits(in: .vertical) {
            content(compact: false)
            content(compact: true)
            ScrollView { content(compact: true) }
        }
        .presentationDetents([.large])
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(Theme.esquema)
        .interactiveDismissDisabled(false)
        .onDisappear { UserDefaults.standard.set(true, forKey: "welcomed") }
    }

    private func content(compact: Bool) -> some View {
        VStack(spacing: 0) {
            if !compact {
                Image(systemName: "house.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Theme.warm)
                    .frame(width: 72, height: 72)
                    .background(Theme.surface,
                                in: RoundedRectangle(cornerRadius: Theme.radiusCard,
                                                     style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radiusCard,
                                              style: .continuous)
                        .strokeBorder(Theme.line))
                    .shadow(color: Color.black.opacity(0.35), radius: 14, y: 6)
                    .padding(.top, 44)
                    .accessibilityHidden(true)
            }

            Text("Welcome to House Control")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .padding(.top, compact ? 34 : 20)
            Text(Device.isPad ? String(localized: "Your home as a live 3D model, on your iPad.", comment: "Pantalla de bienvenida: bajo el título")
                 : String(localized: "Your home as a live 3D model, in your pocket.", comment: "Pantalla de bienvenida: bajo el título"))
                .font(.system(size: 16))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: compact ? 20 : 26) {
                feature("hand.tap.fill", Theme.warm, String(localized: "Tap a lamp, drag to dim", comment: "Pantalla de bienvenida: título de una función"),
                        String(localized: "Lights, colours, air conditioners and scenes, right on the floor plan.", comment: "Pantalla de bienvenida"))
                feature("pencil.and.ruler.fill", Theme.accent, String(localized: "Draw it here or on your computer", comment: "Pantalla de bienvenida: título de una función; «eso» es la casa"),
                        Device.isPad
                            ? String(localized: "Rooms, lamps and ACs, on this iPad. Pair a Mac or PC any time: both stay in sync.", comment: "Pantalla de bienvenida")
                            : String(localized: "Rooms, lamps and ACs, on this iPhone. Pair a Mac or PC any time: both stay in sync.", comment: "Pantalla de bienvenida"))
                feature("lightbulb.2.fill", Theme.green, String(localized: "Your real devices", comment: "Pantalla de bienvenida: título de una función"),
                        AppModel.includesSmartLife
                            ? String(localized: "Smart Life, Home Assistant, Philips Hue, Homebridge and Apple Home. Until you connect one, everything is simulated.", comment: "Pantalla de bienvenida")
                            : String(localized: "Home Assistant, Philips Hue, Homebridge and Apple Home. Until you connect one, everything is simulated.", comment: "Pantalla de bienvenida"))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, compact ? 20 : 28)
            .frame(maxHeight: .infinity)

            Button { model.finishWelcome(.setUpHere) } label: { Label("Set up my home", systemImage: "house.fill") }
                .buttonStyle(PrimaryButtonStyle())
            Button { model.finishWelcome(.pair) } label: { Label("Pair with Mac or PC", systemImage: "laptopcomputer.and.iphone") }
                .buttonStyle(SecondaryButtonStyle())
                .padding(.top, 10)
            Button("Explore the demo home") { model.finishWelcome(.demo) }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .frame(minHeight: 50)
                .padding(.top, 4)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
        .readableWidth(520)
    }

    private func feature(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            IconBadge(symbol: symbol, tint: tint, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.text)
                Text(detail)
                    .font(.system(size: 14.5))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

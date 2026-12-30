import AppKit
import HouseCore
import HouseSmartLife

MainActor.assumeIsolated {
    // `--selftest-mapper`, `--selftest-infrared`, `--selftest-transport` y
    // `--diagnose <id>…` imprimen su resultado y salen sin arrancar la app.
    SelfTest.runIfRequested()

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // Solo barra de menús: sin icono en el Dock (HOUSE_DOCK=1 muestra uno, útil para automatizar la interfaz).
    app.setActivationPolicy(ProcessInfo.processInfo.environment["HOUSE_DOCK"] != nil ? .regular : .accessory)
    app.run()
}

#if ROOM_SCAN
import SwiftUI
import HouseCore

extension AppModel {
    /// True en un iPhone que tiene cámara LiDAR.
    var canScan: Bool { ScanController.isSupported }

    /// Dónde se guarda el último escaneo tal como lo midió RoomPlan, junto al plano.
    var scanSaveURL: URL { plans.directory.appendingPathComponent("last-scan.json") }

    /// Abre el escáner para una casa llamada `name`, una vez que se haya ido cualquier hoja que estorbe.
    func openScan(name: String? = nil) {
        scanReplay = nil
        if let name, !name.isEmpty { scanName = name } else { scanName = customPlanName ?? String(localized: "My home", comment: "Nombre de la casa propia del usuario mientras no tiene ninguno") }
        let covered = showSettings || showNewHome || showWelcome
        showSettings = false
        showNewHome = false
        showWelcome = false
        Task { @MainActor in
            if covered { try? await Task.sleep(nanoseconds: 450_000_000) }
            showScan = true
        }
    }

    /// Qué dice el aviso una vez guardado un escaneo: una planta añadida, o la casa lista.
    private func scannedBanner(floor: String?) -> String {
        switch (floor, customPlanName) {
        case let (floor?, home?): String(localized: "\(floor) added to \(home)", comment: "Aviso tras un escaneo: una planta añadida a la casa; los marcadores son los nombres de la planta y de la casa")
        case let (floor?, nil): String(localized: "\(floor) added to your home", comment: "Aviso tras un escaneo; el marcador es el nombre de la planta")
        case let (nil, home?): String(localized: "\(home) is ready", comment: "Aviso tras un escaneo; el marcador es el nombre de la casa")
        case (nil, nil): String(localized: "Your home is ready", comment: "Aviso tras un escaneo")
        }
    }

    /// Guarda una casa escaneada como casa de este teléfono, o como planta nueva de la casa que ya está aquí.
    func saveScan(_ scanned: [String: Any], asFloor floor: String?, edit: Bool) {
        var plan = scanned
        if let floor, let home = plans.customPlan() {
            plan = ScanLayout.adding(scanned, asFloor: floor, to: home)
        }
        do {
            try savePlan(plan)
        } catch {
            show(Banner(symbol: "exclamationmark.triangle.fill", text: String(localized: "Could not save the scanned home", comment: "Aviso"), tint: Theme.red))
            return
        }
        UserDefaults.standard.set(true, forKey: "welcomed")
        Haptics.shared.play("success")
        showScan = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            if edit {
                openEditor()
            } else {
                show(Banner(symbol: "cube.transparent.fill", text: scannedBanner(floor: floor), tint: Theme.green))
            }
        }
    }
}
#endif

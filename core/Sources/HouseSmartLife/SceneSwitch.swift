import Foundation

/// Un par explícito de acciones Tap-to-Run para un interruptor de luz IR aprendido.
enum SceneSwitch {
    struct Command { let homeId: String; let sceneId: String; let on: Bool }

    static func command(link: [String: Any], patch: [String: Any]) throws -> Command {
        guard let pair = link["sceneSwitch"] as? [String: Any],
              let home = pair["homeId"] as? String, !home.isEmpty,
              let onScene = pair["on"] as? String, !onScene.isEmpty,
              let offScene = pair["off"] as? String, !offScene.isEmpty,
              onScene != offScene, let on = patch["on"] as? Bool else {
            throw SmartLifeService.Failure(message: "Enlaza comandos ON y OFF de Smart Life separados para esta luz IR")
        }
        guard Set(patch.keys).isSubset(of: ["on"]) else {
            throw SmartLifeService.Failure(message: "Esta luz IR solo admite encendido/apagado")
        }
        return Command(homeId: home, sceneId: on ? onScene : offScene, on: on)
    }
}

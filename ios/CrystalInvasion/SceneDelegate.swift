import UIKit

/// The game's one window.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var game: GameViewController?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let game = GameViewController()
        let window = TouchWatchingWindow(windowScene: windowScene)
        window.onTouch = { [weak game] in game?.noteTouch() }
        window.backgroundColor = .black
        window.rootViewController = game
        window.makeKeyAndVisible()
        self.window = window
        self.game = game
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        game?.appBecameActive()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        game?.appWillResignActive()
    }
}

/// Sees every touch on its way to the game, without changing it, so the screen stays awake while someone plays.
final class TouchWatchingWindow: UIWindow {
    var onTouch: (() -> Void)?

    override func sendEvent(_ event: UIEvent) {
        if event.type == .touches { onTouch?() }
        super.sendEvent(event)
    }
}

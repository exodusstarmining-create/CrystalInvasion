import AVFoundation
import UIKit

/// Crystal Invasion for iPhone, a game by Stephen Seachord.
///
/// The whole game is one web page with its art and music (Game/, the same files as the Android app's). This app shows it
/// below a banner ad and gives it what a web page can't have on its own: vibration, Game Center's score boards, Google's
/// ads with the player's privacy choices, and protection from swiping home by accident. The shell is Finger Walker's.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // The game's sound follows the ring/silent switch and plays along with other apps' music, as games do.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [])
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

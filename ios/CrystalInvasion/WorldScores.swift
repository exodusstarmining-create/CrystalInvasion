import GameKit
import UIKit

/// World scores: Game Center keeps one board per difficulty. A new best made while signed out waits on the phone and is
/// sent the next time the player is signed in. Signing in is only ever brought up by the World scores buttons: someone
/// already signed in to Game Center on the phone is signed in here by the phone itself.
@MainActor
final class WorldScores {
    /// The boards as they are named in App Store Connect (Game Center, Leaderboards, Leaderboard ID).
    private static let boards = ["easy": "crystal_invasion_easy", "medium": "crystal_invasion_medium",
                                 "hard": "crystal_invasion_hard", "insane": "crystal_invasion_insane"]

    private unowned let screen: UIViewController
    private let toast: (String) -> Void
    private let note: (String) -> Void
    private var signIn: UIViewController?               // Game Center's own sign-in screen, kept until it is asked for
    private var waitingFor: String?                     // the board to open once signed in
    private var sending: Set<String> = []

    init(screen: UIViewController, toast: @escaping (String) -> Void, note: @escaping (String) -> Void) {
        self.screen = screen
        self.toast = toast
        self.note = note
    }

    func start() {
        GKAccessPoint.shared.isActive = false           // no floating Game Center button over the game
        GKLocalPlayer.local.authenticateHandler = { [weak self] signIn, error in
            DispatchQueue.main.async { self?.answered(signIn, error) }
        }
    }

    private func answered(_ screen: UIViewController?, _ error: Error?) {
        signIn = screen
        let isIn = GKLocalPlayer.local.isAuthenticated
        note("Game Center: " + (isIn ? "signed in" : screen != nil ? "signed out" : "not available (\(error?.localizedDescription ?? "no reason given"))"))
        if isIn {
            sendWaiting()
            if let mode = waitingFor { open(mode) }
        } else if waitingFor != nil && screen == nil {
            sayHow()
        }
        if isIn || screen == nil { waitingFor = nil }
    }

    /// The game made a new best: remember it, and send it if the player is signed in.
    func submit(_ mode: String, _ score: Int) {
        guard score > 0, Self.boards[mode] != nil else { return }
        let store = UserDefaults.standard
        if score > store.integer(forKey: "best_" + mode) { store.set(score, forKey: "best_" + mode) }
        note("new best on \(mode): \(score)")
        sendWaiting()
    }

    /// Sends every best that has not been sent yet. Quietly does nothing when signed out or offline.
    func sendWaiting() {
        guard GKLocalPlayer.local.isAuthenticated else { return }
        let store = UserDefaults.standard
        for (mode, board) in Self.boards {
            let best = store.integer(forKey: "best_" + mode)
            guard best > store.integer(forKey: "sent_" + mode), !sending.contains(mode) else { continue }
            sending.insert(mode)
            GKLeaderboard.submitScore(best, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [board]) { [weak self] error in
                let problem = error?.localizedDescription
                DispatchQueue.main.async {
                    self?.sending.remove(mode)
                    if let problem = problem { self?.note("score for \(mode) will be sent later: \(problem)") }
                    else { UserDefaults.standard.set(best, forKey: "sent_" + mode) }
                }
            }
        }
    }

    /// A World scores button: signs in first if needed, then shows that difficulty's board.
    func show(_ mode: String) {
        guard Self.boards[mode] != nil else { return }
        if GKLocalPlayer.local.isAuthenticated { open(mode); return }
        guard let signIn = signIn else { sayHow(); return }
        waitingFor = mode
        self.signIn = nil                               // Game Center gives a new one if this one is closed
        if screen.presentedViewController == nil { screen.present(signIn, animated: true) }
    }

    private func open(_ mode: String) {
        guard let board = Self.boards[mode] else { return }
        sendWaiting()
        if let window = screen.view.window { GKAccessPoint.shared.parentWindow = window }
        GKAccessPoint.shared.trigger(leaderboardID: board, playerScope: .global, timeScope: .allTime, handler: {})
    }

    private func sayHow() {
        toast("Sign in to Game Center in the iPhone's Settings to see world scores")
    }
}

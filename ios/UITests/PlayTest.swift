import XCTest

/// Plays the game on a simulated iPhone with real touches, answers the questions it asks at the start, and writes what it
/// saw and pictures of each step to the folder named in CI_OUT. It reports; .github/ios-test.sh and people judge.
final class PlayTest: XCTestCase {
    private let out = ProcessInfo.processInfo.environment["CI_OUT"] ?? NSTemporaryDirectory()
    private let app = XCUIApplication()
    private var lines = ""

    private func note(_ text: String) {
        lines += text + "\n"
        try? lines.write(toFile: out + "/ui.txt", atomically: true, encoding: .utf8)
    }

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }

    private func press(_ name: String, wait: TimeInterval = 5) -> Bool {
        let button = app.webViews.buttons[name].firstMatch
        guard button.waitForExistence(timeout: wait) else { note("no button: " + name); return false }
        button.tap()
        return true
    }

    private func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    private func drag(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
        at(x0, y0).press(forDuration: 0.02, thenDragTo: at(x1, y1), withVelocity: .fast, thenHoldForDuration: 0)
    }

    override func setUp() { continueAfterFailure = true }

    func testPlay() {
        let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchEnvironment = ["CI_TEST": "1", "CI_LOG": out + "/page.txt"]
        if ProcessInfo.processInfo.environment["CI_PLAIN"] == "1" { app.launchEnvironment["CI_PLAIN"] = "1" }
        app.launch()
        sleep(2); shot("01-logo")
        // the questions at the start: Google's own message (its test account has one), then Apple's tracking question
        let message = app.webViews.staticTexts["Our app wants to stay free for you"].firstMatch
        let question = phone.alerts.firstMatch
        let consent = app.webViews.buttons["Consent"].firstMatch
        let until = Date().addingTimeInterval(120)
        var answered = false
        while !answered && Date() < until {
            if question.exists {
                shot("02-tracking-question")
                note("question: " + question.label + " | " + question.buttons.allElementsBoundByIndex.map { $0.label }.joined(separator: " / "))
                let yes = question.buttons["Allow"].firstMatch
                (yes.exists ? yes : question.buttons.firstMatch).tap()
                answered = true
            } else if message.exists {
                note("Google's message shown")
                let go = app.webViews.buttons["Continue"].firstMatch
                if let at = try? go.snapshot().frame, !at.isEmpty {      // it may be on its way out already, so no go.tap()
                    app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: at.midX, dy: at.midY)).tap()
                }
                sleep(2)
            } else if consent.exists {
                shot("02b-consent"); note("consent message shown"); consent.tap()
            } else { sleep(1) }
        }
        if !answered { note("no tracking question") }
        sleep(8); shot("03-menu-with-banner")

        // play: slide the cannon, then swipe up to shoot
        note("play button: \(press("Play"))")
        sleep(2)
        var x = 0.5
        for i in 1...9 {
            let to = [0.3, 0.7, 0.5, 0.25, 0.8, 0.4, 0.65, 0.35, 0.55][i - 1]
            if i % 3 == 1 { drag(x, 0.86, to, 0.86) }
            drag(to, 0.86, to, 0.64)
            x = to
            if i == 5 { shot("04-playing") }
        }
        shot("05-later")

        // a swipe up from the very bottom while playing must not leave the game
        var stayed = 0
        for _ in 1...3 {
            drag(0.5, 0.998, 0.5, 0.55)
            sleep(2)
            if app.state == .runningForeground && phone.alerts.count == 0 { stayed += 1 } else { app.activate(); sleep(2) }
        }
        shot("06-after-bottom-swipes")
        note("bottom-edge swipes: stayed in the game \(stayed) of 3")

        XCUIDevice.shared.press(.home)
        sleep(3)
        note("home button leaves the game: \(app.state != .runningForeground)")
        app.activate()
        sleep(3); shot("07-back-in-the-game")
        note("paused on return: \(app.webViews.buttons["Resume"].firstMatch.exists)")
        if !press("Main menu", wait: 3) { app.terminate(); app.launch(); sleep(8) }
        sleep(1)
        if press("Scores") {
            sleep(1); shot("08-scores")
            if press("World scores: Insane") { usleep(1_200_000); shot("09-world-scores") }
        }

        // closed and opened again: the saved game and the choices must still be there
        app.terminate()
        app.launch()
        let again = Date()
        // GitHub's simulators can be very slow to start: wait for the menu itself, not for a number of seconds
        let back = app.webViews.buttons["Settings"].firstMatch.waitForExistence(timeout: 120)
        note("menu after the restart: \(back), \(Int(Date().timeIntervalSince(again))) s after opening")
        sleep(2)
        note("asked again after a restart: \(phone.alerts.count > 0)")
        note("saved game offered: \(app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue'")).firstMatch.exists)")
        shot("09b-menu-after-restart")
        if press("Settings"), press("Privacy settings") {
            sleep(1); shot("10-privacy-settings")
            let box = app.webViews.switches.firstMatch.exists ? app.webViews.switches.firstMatch : app.webViews.checkBoxes.firstMatch
            if box.exists { box.tap(); sleep(8); shot("11-personalized-off") } else { note("no switch found") }
        }
        note("DONE")
    }
}

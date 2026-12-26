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
        app.launch()
        sleep(2); shot("01-logo")
        let question = phone.alerts.firstMatch
        if question.waitForExistence(timeout: 25) {
            shot("02-tracking-question")
            note("question: " + question.label + " | " + question.buttons.allElementsBoundByIndex.map { $0.label }.joined(separator: " / "))
            let yes = question.buttons["Allow"]
            (yes.exists ? yes : question.buttons.firstMatch).tap()
        } else { note("no tracking question") }
        let consent = app.webViews.buttons["Consent"].firstMatch
        if consent.waitForExistence(timeout: 2) { shot("02b-consent"); note("consent message shown"); consent.tap() }
        sleep(12); shot("03-menu-with-banner")

        // play: slide the cannon, then swipe up to shoot
        note("play button: \(press("Play"))")
        sleep(2)
        var x = 0.5
        for i in 1...16 {
            let to = Double.random(in: 0.2...0.8)
            drag(x, 0.88, to, 0.88)
            drag(to, 0.88, to, 0.66)
            x = to
            if i == 8 { shot("04-playing") }
        }
        shot("05-later")

        // a swipe up from the very bottom while playing must not leave the game
        var stayed = 0
        for _ in 1...4 {
            drag(0.5, 0.998, 0.5, 0.55)
            sleep(2)
            if app.state == .runningForeground && phone.alerts.count == 0 { stayed += 1 } else { app.activate(); sleep(2) }
        }
        shot("06-after-bottom-swipes")
        note("bottom-edge swipes: stayed in the game \(stayed) of 4")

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
            if press("World scores: Insane") { sleep(6); shot("09-world-scores") }
        }

        // closed and opened again: the saved game and the choices must still be there
        app.terminate()
        app.launch()
        sleep(9)
        note("asked again after a restart: \(phone.alerts.count > 0)")
        note("saved game offered: \(app.webViews.buttons["Continue"].firstMatch.exists)")
        if press("Settings"), press("Privacy settings") {
            sleep(1); shot("10-privacy-settings")
            let box = app.webViews.switches.firstMatch.exists ? app.webViews.switches.firstMatch : app.webViews.checkBoxes.firstMatch
            if box.exists { box.tap(); sleep(8); shot("11-personalized-off") } else { note("no switch found") }
        }
        note("DONE")
    }
}

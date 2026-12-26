import UIKit
import WebKit

/// The game below its banner ad.
final class GameViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler {
    static let scheme = "crystalinvasion"
    private static let start = "crystalinvasion://localhost/index.html"

    // The banner is 50 high, with a gap under it so a thumb going for the game's own buttons doesn't land on the ad.
    // The strip is always this high, so the game never jumps when an ad arrives.
    private static let stripHeight: CGFloat = 56

    private var webView: WKWebView!
    private let strip = UIView()
    private let haptics = Haptics()
    private var ads: BannerAds!
    private var scores: WorldScores!
    private var active = false
    private var reloadWhenActive = false
    private var menuShown = false           // the logo has played: now the questions about ads may come
    private var stops: [Date] = []          // times the page stopped in the last minute

    // The screen stays on while you play. After two minutes with no touch (the phone put down on the menu, say)
    // the phone's own auto-lock takes over again, and the next touch keeps it on once more.
    private let idleLimit: TimeInterval = 120
    private var lastTouch = Date()
    private var idleCheckPending = false

    override var prefersStatusBarHidden: Bool { true }
    // The thumb works right by the bottom edge: a swipe from an edge first shows the phone's little bar, and only a second
    // swipe goes home or opens Control Center. (iOS drops this protection if the bar is set to hide itself, so it isn't.)
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersHomeIndicatorAutoHidden: Bool { false }
    // Upright on a phone. On a big screen (the iPhone Duo opened out) the game turns with the phone.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { onBigScreen ? .all : .portrait }
    private var screenSize: CGSize = .zero
    private var onBigScreen: Bool { min(screenSize.width, screenSize.height) >= 600 }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Folding or opening the iPhone Duo moves the game to its other screen: ask again which ways it may turn.
        let size = view.window?.windowScene?.screen.bounds.size ?? .zero
        if size != screenSize {
            screenSize = size
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(named: "LaunchBackground") ?? .black
        strip.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(strip)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([strip.topAnchor.constraint(equalTo: safe.topAnchor),
                                     strip.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                                     strip.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
                                     strip.heightAnchor.constraint(equalToConstant: Self.stripHeight)])
        scores = WorldScores(screen: self, toast: { [weak self] in self?.toast($0) }, note: { [weak self] in self?.note($0) })
        ads = BannerAds(screen: self, strip: strip, changed: { [weak self] in self?.sendPrivacy() }, note: { [weak self] in self?.note($0) })
        makeWebView()
        openGame()
        scores.start()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }

    private func makeWebView() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(GameSchemeHandler(), forURLScheme: Self.scheme)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []      // the music can start with the game
        config.websiteDataStore = .default()                       // the saved game, scores and settings are kept
        config.userContentController.add(WeakScriptHandler(self), name: "ci")

        let web = WKWebView(frame: view.bounds, configuration: config)
        web.translatesAutoresizingMaskIntoConstraints = false
        web.isOpaque = false
        web.backgroundColor = .clear
        web.underPageBackgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never   // the page is already clear of the notch and the home bar
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = self
        #if DEBUG
        web.isInspectable = true
        #endif
        view.addSubview(web)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([web.topAnchor.constraint(equalTo: strip.bottomAnchor),
                                     web.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                                     web.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
                                     web.bottomAnchor.constraint(equalTo: safe.bottomAnchor)])      // clear of the home bar
        webView = web
    }

    /// Opens the game with a fresh bridge script: it carries the copy of the saved game.
    private func openGame() {
        let scripts = webView.configuration.userContentController
        scripts.removeAllUserScripts()
        scripts.addUserScript(WKUserScript(source: bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if let url = URL(string: Self.start) { webView.load(URLRequest(url: url)) }
    }

    /// What the game's page may ask of the app (window.CIApp), the same as in the Android app.
    private func bridgeScript() -> String {
        """
        (function(){
          var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ci;
          function post(m){ try{ if(h) h.postMessage(m); }catch(e){} }
          window.CIApp = {
            platform: 'ios',
            haptic: function(p){ post({cmd:'haptic', p: String(p)}); },
            submitScore: function(m, v){ post({cmd:'score', mode: String(m), score: Number(v)}); },
            showScores: function(m){ post({cmd:'board', mode: String(m)}); },
            openUrl: function(a){ post({cmd:'url', url: String(a)}); },
            getPrivacy: function(){ post({cmd:'privacy'}); },
            setPersonalAds: function(on){ post({cmd:'personal', on: !!on}); },
            showConsent: function(){ post({cmd:'consent'}); },
            setPlaying: function(on){},
            save: function(){ try{ var o={}; for(var i=0;i<localStorage.length;i++){ var k=localStorage.key(i); o[k]=localStorage.getItem(k); } post({cmd:'save', data:o}); }catch(e){} }
          };
          var copy = \(SaveBackup.asJavaScript());
          try{
            if(copy && typeof copy==='object' && localStorage.length===0){
              var n=0; for(var k in copy){ if(typeof copy[k]==='string'){ localStorage.setItem(k, copy[k]); n++; } }
              if(n) post({cmd:'log', msg:'saved game put back from the app copy ('+n+' items)'});
            }
          }catch(e){}
          document.addEventListener('visibilitychange', function(){ if(document.hidden) window.CIApp.save(); });
          window.addEventListener('error', function(e){ post({cmd:'log', msg:'page error: '+(e.message||'?')+' (line '+(e.lineno||0)+')'}); });
          window.addEventListener('unhandledrejection', function(e){ post({cmd:'log', msg:'page error: '+String(e && e.reason)}); });
        })();
        """
    }

    // MARK: - Messages from the page

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "haptic":
            if active { haptics.play(body["p"]) }
        case "score":
            if let mode = body["mode"] as? String, let score = (body["score"] as? NSNumber)?.doubleValue, score > 0, score < 9e18 {
                scores.submit(mode, Int(score))
            }
        case "board":
            scores.show((body["mode"] as? String) ?? "")
        case "url":
            openSite((body["url"] as? String) ?? "")
        case "privacy":
            sendPrivacy()
        case "personal":
            ads.setPersonal((body["on"] as? Bool) ?? false)
        case "consent":
            ads.showConsent()
        case "save":
            if let data = body["data"] as? [String: Any] { SaveBackup.write(data) }
        case "log":
            note((body["msg"] as? String) ?? "")
        #if DEBUG
        case "test":
            testLine((body["msg"] as? String) ?? "")
        #endif
        default:
            break
        }
    }

    private func run(_ js: String) {
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func sendPrivacy() {
        guard let data = try? JSONSerialization.data(withJSONObject: ads.state), let json = String(data: data, encoding: .utf8) else { return }
        run("window.ciPrivacy&&window.ciPrivacy(\(json))")
    }

    /// A short message in the game's own style.
    private func toast(_ words: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: [words]), let json = String(data: data, encoding: .utf8) else { return }
        run("window.ciToast&&window.ciToast(\(json)[0])")
    }

    /// About: the privacy policy and the game's web page. Only pages of the game's own site, never anything else.
    private func openSite(_ address: String) {
        guard let url = URL(string: address), url.scheme == "https", url.host == "www.exodusstar.com" else {
            note("the page asked to open something unknown")
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    // MARK: - Keeping the screen awake

    /// A touch anywhere (TouchWatchingWindow).
    func noteTouch() {
        lastTouch = Date()
        if active && !UIApplication.shared.isIdleTimerDisabled { keepAwake() }
    }

    private func keepAwake() {
        UIApplication.shared.isIdleTimerDisabled = true
        scheduleIdleCheck(after: idleLimit)
    }

    private func scheduleIdleCheck(after seconds: TimeInterval) {
        guard !idleCheckPending else { return }
        idleCheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self = self else { return }
            self.idleCheckPending = false
            guard self.active, UIApplication.shared.isIdleTimerDisabled else { return }
            let idle = Date().timeIntervalSince(self.lastTouch)
            if idle >= self.idleLimit {
                UIApplication.shared.isIdleTimerDisabled = false
                self.note("no touch for two minutes: the screen may lock as usual")
            } else {
                self.scheduleIdleCheck(after: self.idleLimit - idle + 0.5)
            }
        }
    }

    // MARK: - In front, or not

    func appBecameActive() {
        active = true
        lastTouch = Date()
        keepAwake()
        if menuShown { ads.resume() } else { waitForMenu(24) }
        scores.sendWaiting()
        if reloadWhenActive {
            reloadWhenActive = false
            openGame()
        } else {
            run("window.ciResume&&window.ciResume()")
        }
    }

    /// Apple's and Google's questions wait until the logo has played and the menu is up (at most twelve seconds).
    private func waitForMenu(_ looks: Int) {
        webView.evaluateJavaScript("!!(window.__ci&&__ci.state!=='intro')") { [weak self] answer, _ in
            guard let self = self, self.active, !self.menuShown else { return }
            if (answer as? Bool) == true || looks <= 0 {
                self.menuShown = true
                self.ads.resume()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.waitForMenu(looks - 1) }
            }
        }
    }

    func appWillResignActive() {
        active = false
        UIApplication.shared.isIdleTimerDisabled = false
        haptics.pause()
        ads.pause()
        // pause the game, stop the sound, and keep a copy of the saved game
        run("window.ciPause&&window.ciPause();window.CIApp&&CIApp.save&&CIApp.save();")
    }

    // MARK: - The page

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The page stopped (the phone ran short of memory, or a crash): start it again. The game comes back on its
        // menu, where Continue picks up the run from its last save. If it stops again and again, wait for the
        // player to come back to the game rather than go round in circles.
        let now = Date()
        stops = stops.filter { now.timeIntervalSince($0) < 60 } + [now]
        note("the page stopped (\(stops.count) in the last minute)")
        if active && stops.count <= 3 {
            openGame()
        } else {
            reloadWhenActive = true
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.request.url?.scheme == Self.scheme ? .allow : .cancel      // the game never leaves its page
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        sendPrivacy()
        #if DEBUG
        runTestIfAsked()
        #endif
    }

    /// The app's own notes: the phone's log, and in test builds the simulator test's log as well.
    private func note(_ text: String) {
        NSLog("CrystalInvasion: %@", text)
        #if DEBUG
        testLine("app: " + text)
        #endif
    }

    #if DEBUG
    /// The simulator test on GitHub starts the app with CI_TEST set; the test script is bundled in test builds only.
    private func runTestIfAsked() {
        guard ProcessInfo.processInfo.environment["CI_TEST"] != nil,
              let url = Bundle.main.url(forResource: "citest", withExtension: "js", subdirectory: "Game"),
              let script = try? String(contentsOf: url, encoding: .utf8) else { return }
        run((ProcessInfo.processInfo.environment["CI_PLAIN"] == "2" ? "window.CI_AUTO=1;" : "") + script)
    }

    /// Test lines go to the file the test names (CI_LOG).
    private func testLine(_ text: String) {
        guard let path = ProcessInfo.processInfo.environment["CI_LOG"] else { return }
        let line = Data((text + "\n").utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
            try? handle.close()
        } else {
            try? line.write(to: URL(fileURLWithPath: path))
        }
    }
    #endif
}

/// Hands the page's messages on to the game screen. WebKit holds on to its message handlers, so the screen is
/// held only weakly here.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

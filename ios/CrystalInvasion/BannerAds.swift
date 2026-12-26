import AppTrackingTransparency
import GoogleMobileAds
import UIKit
import UserMessagingPlatform

/// The banner at the top, and the player's choices about it. In order, at every start:
///   1. Apple's age range, where the law asks for it (StoreAge): under 18 means no personalized ads, whatever else is chosen;
///   2. Google's consent message, which shows itself only where it is needed (Europe, the UK, Switzerland);
///   3. Apple's tracking question, once, and only for players who could get personalized ads;
///   4. the banner, and only if Google's consent check says ads may be asked for.
/// These are the promises in the game's privacy policy (exodusstar.com/crystalinvasionprivacy): keep the two together.
@MainActor
final class BannerAds: NSObject, BannerViewDelegate {
    private static let testBanners = ["ca-app-pub-3940256099942544/2435281174", "ca-app-pub-3940256099942544/2934735716"]
    private static let bannerID = (Bundle.main.object(forInfoDictionaryKey: "CIBannerID") as? String) ?? testBanners[0]
    private static let testAds = testBanners.contains(bannerID)
    private static let retryFirst: TimeInterval = 30, retryMost: TimeInterval = 300

    private unowned let screen: UIViewController
    private let strip: UIView
    private let changed: () -> Void                    // tells the game's Privacy settings screen
    private let note: (String) -> Void
    private let storeAge = StoreAge()
    private let consent = ConsentInformation.shared

    private var age = StoreAge.Group.unknown
    private var view: BannerView?
    private var started = false, starting = false, ready = false, front = false, wantsLoad = false, askAgain = false
    private var wait = retryFirst
    private var retry: DispatchWorkItem?

    init(screen: UIViewController, strip: UIView, changed: @escaping () -> Void, note: @escaping (String) -> Void) {
        self.screen = screen
        self.strip = strip
        self.changed = changed
        self.note = note
    }

    private var under18: Bool { age == .child || age == .teen }

    private var chosenPersonal: Bool {
        get { UserDefaults.standard.object(forKey: "personalAds") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "personalAds") }
    }

    private var personal: Bool { !under18 && chosenPersonal }
    private var allowed: Bool { consent.canRequestAds || Self.testAds }    // Google's own test banner needs nobody's consent

    /// Called when the app is in front for the first time (Apple's questions need that).
    private func start() {
        started = true
        storeAge.ask(from: screen) { [weak self] group, why in
            guard let self = self else { return }
            self.age = group
            self.note("store age range: " + (group == .unknown ? "unknown (\(why))" : "known"))     // never the age itself
            self.changed()
            self.askConsent()
        }
    }

    private func askConsent() {
        askAgain = false
        let ask = RequestParameters()
        ask.isTaggedForUnderAgeOfConsent = under18
        #if DEBUG
        if ProcessInfo.processInfo.environment["CI_PLAIN"] != nil {     // one test phone plays without Google's test message
            if ProcessInfo.processInfo.environment["CI_PLAIN"] == "2" { begin() } else { askTracking { [weak self] in self?.begin() } }
            return
        }
        #endif
        consent.requestConsentInfoUpdate(with: ask) { [weak self] error in
            let problem = error?.localizedDescription
            DispatchQueue.main.async { self?.checked(problem) }
        }
    }

    private func checked(_ problem: String?) {
        if let problem = problem {                      // no internet, most likely: try again when the player comes back
            note("consent check: \(problem)")
            changed()
            askTracking { [weak self] in
                guard let self = self else { return }
                self.begin()
                self.askAgain = !self.starting
            }
            return
        }
        ConsentForm.loadAndPresentIfRequired(from: screen) { [weak self] error in
            let problem = error?.localizedDescription
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let problem = problem { self.note("consent message: \(problem)") }
                self.changed()
                self.askTracking { [weak self] in self?.begin() }
            }
        }
    }

    /// Apple's "Allow to track?" question. Not asked when the answer could change nothing: a player under 18, one who has
    /// turned personalized ads off, or one who has just said no to Google's consent message in Europe.
    private func askTracking(_ then: @escaping @MainActor () -> Void) {
        let store = UserDefaults.standard
        let refused = store.integer(forKey: "IABTCF_gdprApplies") == 1
            && !(store.string(forKey: "IABTCF_PurposeConsents") ?? "").hasPrefix("1")
        guard personal, !refused, ATTrackingManager.trackingAuthorizationStatus == .notDetermined else {
            note("tracking question: not needed (\(ATTrackingManager.trackingAuthorizationStatus.rawValue))")
            then()
            return
        }
        ATTrackingManager.requestTrackingAuthorization { [weak self] status in
            DispatchQueue.main.async {
                self?.note("tracking question: " + (status == .authorized ? "allowed" : status == .notDetermined ? "not shown" : "not allowed"))
                then()
            }
        }
    }

    /// Starts Google's ads once, and only when they are allowed.
    private func begin() {
        guard !starting, allowed else { return }
        starting = true
        let ads = MobileAds.shared
        ads.isApplicationMuted = true                                       // a banner never makes a sound over the game
        ads.audioVideoManager.isAudioSessionApplicationManaged = true       // nor does it touch the game's own sound
        applyRules()
        ads.start { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.ready = true
                self.load()
            }
        }
    }

    private func applyRules() {
        let rules = MobileAds.shared.requestConfiguration
        rules.maxAdContentRating = GADMaxAdContentRating.teen               // nothing above Teen
        rules.ageRestrictedTreatment = age == .child ? .child : age == .teen ? .teen : .unspecified
        rules.publisherPrivacyPersonalizationState = personal ? .default : .disabled
        rules.coarseLocationCollectionEnabled = false
    }

    private func load() {
        retry?.cancel()
        retry = nil
        guard ready, allowed else { return }
        guard front else { wantsLoad = true; return }
        wantsLoad = false
        let fresh = BannerView(adSize: AdSizeBanner)
        let old = view
        view = fresh
        fresh.adUnitID = Self.bannerID
        fresh.rootViewController = screen
        fresh.delegate = self
        fresh.translatesAutoresizingMaskIntoConstraints = false
        strip.addSubview(fresh)
        NSLayoutConstraint.activate([fresh.topAnchor.constraint(equalTo: strip.topAnchor),
                                     fresh.centerXAnchor.constraint(equalTo: strip.centerXAnchor)])
        old?.removeFromSuperview()
        fresh.load(Request())
    }

    func bannerViewDidReceiveAd(_ bannerView: BannerView) {
        guard bannerView === view else { return }
        wait = Self.retryFirst
        note("banner showing" + (Self.testAds ? " (Google's test ad)" : "") + ", personalized: \(personal)")
    }

    func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
        guard bannerView === view else { return }
        note("no banner now (\(error.localizedDescription)), trying again in \(Int(wait)) s")
        let again = DispatchWorkItem { [weak self] in self?.load() }
        retry = again
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: again)
        wait = min(Self.retryMost, wait * 2)
    }

    // MARK: - Privacy settings in the game

    /// What the Privacy settings screen shows.
    var state: [String: Bool] {
        ["personal": personal, "locked": under18, "consent": consent.privacyOptionsRequirementStatus == .required]
    }

    func setPersonal(_ on: Bool) {
        chosenPersonal = on
        note("personalized ads: " + (personal ? "on" : "off"))
        if ready {                                      // the banner on screen is replaced at once
            applyRules()
            askTracking { [weak self] in self?.load() }
        }
        changed()
    }

    /// Google's own screen for changing an earlier answer to the consent message.
    func showConsent() {
        ConsentForm.presentPrivacyOptionsForm(from: screen) { [weak self] error in
            let problem = error?.localizedDescription
            DispatchQueue.main.async { self?.consentChanged(problem) }
        }
    }

    private func consentChanged(_ problem: String?) {
        if let problem = problem { note("consent choices: \(problem)") }
        changed()
        if !ready {
            begin()
        } else if allowed {
            load()
        } else {
            retry?.cancel()
            view?.removeFromSuperview()
            view = nil
        }
    }

    // MARK: - The app comes and goes

    func resume() {
        front = true
        if !started { start() } else if askAgain { askConsent() }
        if wantsLoad { load() }
    }

    func pause() {
        front = false
        if retry != nil {
            retry?.cancel()
            retry = nil
            wantsLoad = true
        }
    }
}

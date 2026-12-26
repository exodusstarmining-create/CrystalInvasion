import DeclaredAgeRange
import UIKit

/// The player's age range from Apple, asked for only where a law requires apps to use it (Texas, for example). It decides
/// one thing: players under 18 never get personalized ads. The answer stays in memory and is never written down or sent.
@MainActor
final class StoreAge {
    enum Group { case unknown, child, teen, adult }

    private static let patience: TimeInterval = 5      // no answer (offline, say): carry on without one
    private var done: ((Group, String) -> Void)?
    private var waiting = false

    /// Answers exactly once, on the main thread.
    func ask(from screen: UIViewController, _ done: @escaping (Group, String) -> Void) {
        self.done = done
        guard #available(iOS 26.2, *) else { finish(.unknown, "this iOS has no age ranges"); return }
        waiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self] in
            if let self = self, self.waiting { self.finish(.unknown, "no answer in time") }
        }
        Task { @MainActor in
            do {
                let needed = try await AgeRangeService.shared.isEligibleForAgeFeatures
                waiting = false                         // from here on a person may be reading Apple's question: no hurry
                guard needed else { finish(.unknown, "not needed here"); return }
                switch try await AgeRangeService.shared.requestAgeRange(ageGates: 13, 18, in: screen) {
                case let .sharing(range): finish(Self.group(range.lowerBound, range.upperBound), "answered")
                case .declinedSharing: finish(.unknown, "not shared")
                @unknown default: finish(.unknown, "unknown answer")
                }
            } catch {
                waiting = false
                finish(.unknown, "\(error)")
            }
        }
    }

    /// A range that reaches below an age counts as below it: 13-17 is a teen, 10-14 is a child.
    static func group(_ lower: Int?, _ upper: Int?) -> Group {
        if lower == nil && upper == nil { return .unknown }
        let low = lower ?? 0
        return low >= 18 ? .adult : low >= 13 ? .teen : .child
    }

    private func finish(_ group: Group, _ why: String) {
        let answer = done
        done = nil
        answer?(group, why)
    }
}

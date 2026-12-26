import CoreHaptics
import UIKit

/// The game's vibrations on the iPhone's haptic engine.
///
/// The game describes each one the Android way: buzz, pause, buzz... in milliseconds, for example [60, 30, 160].
/// A short buzz becomes a single tap; a longer one becomes a tap followed by a rumble of the same length.
@MainActor
final class Haptics {
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine?
    private var running = false

    init() {
        guard supported else { return }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = false
            engine.stoppedHandler = { [weak self] _ in
                DispatchQueue.main.async { self?.running = false }
            }
            engine.resetHandler = { [weak self] in
                DispatchQueue.main.async { self?.running = false }
            }
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    /// Playable now? Without a haptic engine (the simulator, an iPod) the game simply has no vibration.
    var available: Bool { engine != nil }

    func play(_ value: Any?) {
        let pattern = Haptics.pattern(from: value)
        guard let engine = engine, !pattern.isEmpty else { return }
        var events: [CHHapticEvent] = []
        var time: TimeInterval = 0
        for (index, ms) in pattern.prefix(16).enumerated() {
            let length = max(0, min(ms, 1000)) / 1000
            if index % 2 == 0 && length > 0 {
                let strength = Float(min(1.0, 0.35 + length * 10))   // 11 ms: a light tap; 60 ms and up: full
                let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.3)
                events.append(CHHapticEvent(eventType: .hapticTransient,
                                            parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: strength), sharpness],
                                            relativeTime: time))
                if length > 0.04 {
                    events.append(CHHapticEvent(eventType: .hapticContinuous,
                                                parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: strength * 0.75), sharpness],
                                                relativeTime: time, duration: length))
                }
            }
            time += length
        }
        guard !events.isEmpty else { return }
        do {
            if !running {
                try engine.start()
                running = true
            }
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            running = false
        }
    }

    /// The app goes to the background: the engine stops, and starts again with the next vibration.
    func pause() {
        engine?.stop(completionHandler: nil)
        running = false
    }

    static func pattern(from value: Any?) -> [Double] {
        if let number = value as? NSNumber { return [number.doubleValue] }
        if let list = value as? [Any] { return list.compactMap { ($0 as? NSNumber)?.doubleValue } }
        if let text = value as? String {
            return text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        }
        return []
    }
}

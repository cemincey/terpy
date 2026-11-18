import CoreHaptics
import SwiftUI
import TerpyKit
import UIKit

/// The one haptics service (N1 U3). Every haptic in the app goes through here, and every call
/// reads the owner's setting: **Off** is silent everywhere. **Subtle** is today's behaviour;
/// **Full** plays the TerpyKit `HapticPattern` specs through Core Haptics and falls back to Subtle on
/// devices without the engine.
///
/// No other file may create a `UI…FeedbackGenerator` (`scripts/check-haptics.ps1` enforces it).
@MainActor
enum Haptics {
    /// Mirrored from `AppModel.haptics` (set at launch and on every change; Off in screenshot mode).
    static var level: HapticsLevel = .subtle

    static var isOn: Bool { level != .off }

    /// Theme-flavoured tick (dial steps, onboarding).
    static func tick(_ theme: Theme) {
        guard isOn else { return }
        let style: UIImpactFeedbackGenerator.FeedbackStyle = switch theme.haptic {
        case .soft: .soft
        case .physical: .rigid
        case .snappy: .medium
        }
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: 0.7)
    }

    static func selection() {
        guard isOn else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        guard isOn else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard isOn else { return }
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }

    // MARK: Full level (Core Haptics patterns)

    private static var engine: CHHapticEngine?

    static var supportsFull: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }

    /// Play a TerpyKit pattern. Off: nothing. Full (on supporting hardware): the real pattern.
    /// Otherwise (Subtle, or Full without the engine): one impact sized to the pattern's strongest tap.
    static func play(_ pattern: HapticPattern) {
        guard isOn else { return }
        if level == .full, supportsFull, playCore(pattern) { return }
        let peak = pattern.events.map(\.intensity).max() ?? 0.5
        let style: UIImpactFeedbackGenerator.FeedbackStyle = peak > 0.8 ? .medium : .light
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: Swift.max(0.4, peak))
    }

    private static func playCore(_ pattern: HapticPattern) -> Bool {
        do {
            let engine = try makeEngineIfNeeded()
            let events: [CHHapticEvent] = pattern.events.map { e in
                let params: [CHHapticEventParameter] = [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(e.intensity)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(e.sharpness)),
                ]
                switch e.kind {
                case .transient:
                    return CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: e.time)
                case .continuous:
                    return CHHapticEvent(eventType: .hapticContinuous, parameters: params,
                                         relativeTime: e.time, duration: e.durationS)
                }
            }
            let core = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: core)
            try engine.start()
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            engine = nil  // rebuilt on the next play
            return false
        }
    }

    private static func makeEngineIfNeeded() throws -> CHHapticEngine {
        if let engine { return engine }
        let e = try CHHapticEngine()
        e.isAutoShutdownEnabled = true
        engine = e
        return e
    }
}

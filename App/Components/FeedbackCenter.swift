import SwiftUI
import TerpyKit
import UIKit

/// The app's one door for confirmations, refusals and alarms (R9). Screens and stores send a
/// `FeedbackEvent`; TerpyKit's `FeedbackPlanner` decides the haptic, the cue and the banner, and
/// this type applies it. Haptics Off stays silent, sounds follow their own switch, and an
/// emergency banner never disappears on a timer (the toast host handles that).
///
/// Heat already had these moments scattered through `HeatStore`; routing them here keeps one
/// vocabulary and one banner host.
@MainActor
enum FeedbackCenter {
    /// Apply an event. `detail` replaces the planner's generic banner message when the caller has
    /// a more specific reason (a refused start, a failed stop). `heat` supplies the one toast host
    /// and the owner's haptics/app-active gate; pass nil for a haptic-only moment.
    static func send(_ event: FeedbackEvent, title: String? = nil, detail: String? = nil,
                     heat: HeatStore? = nil, theme: Theme? = nil) {
        let plan = FeedbackPlanner.plan(for: event)
        let foreground = UIApplication.shared.applicationState == .active
        if foreground, heat?.feedbackAllowed ?? true {
            play(plan.haptic, theme: theme)
            if let cue = plan.sound { SoundService.shared.play(cue) }
        }
        if let tone = plan.tone, let heat {
            heat.showToast(kind(tone), title ?? plan.title ?? "", detail ?? plan.message ?? "")
        }
    }

    private static func kind(_ tone: FeedbackTone) -> HeatStore.Toast.Kind {
        switch tone {
        case .info: .info
        case .warning: .warning
        case .emergency: .emergency
        }
    }

    private static func play(_ haptic: FeedbackHaptic, theme: Theme?) {
        switch haptic {
        case .none:
            break
        case .selection:
            Haptics.selection()
        case .tick:
            // Keep the theme's haptic weight on a dial/detent when the caller has a theme.
            if let theme { Haptics.tick(theme) } else { Haptics.impact(.light) }
        case .firm:
            Haptics.impact(.rigid)
        case .doubleSoft:
            Haptics.play(.doubleSoft)
        case .ready:
            // Full gets the real pattern; Subtle keeps the single success tap it has always had.
            if Haptics.level == .full { Haptics.play(.ready) } else { Haptics.notify(.success) }
        case .thud:
            Haptics.impact(.heavy)
        case .urgentTriple:
            Haptics.play(.urgentTriple)
        case .crispDouble:
            Haptics.play(.crispDouble)
        case .warningDouble:
            Haptics.notify(.warning)
        case .urgent:
            Haptics.notify(.error)
        case .softTick:
            Haptics.impact(.soft)
        case .threeTicks:
            Haptics.play(.threeTicks)
        case .win:
            Haptics.play(.win)
        case .loss:
            Haptics.play(.loss)
        }
    }
}

private extension HapticPattern {
    /// Two soft taps: "the device took the start".
    static let doubleSoft = HapticPattern(name: "doubleSoft", events: [
        .tap(0, 0.45, 0.4), .tap(0.10, 0.35, 0.4),
    ])
    /// Three hard taps: an alarm the hand cannot miss.
    static let urgentTriple = HapticPattern(name: "urgentTriple", events: [
        .tap(0, 0.9, 0.8), .tap(0.12, 0.9, 0.8), .tap(0.24, 1.0, 0.9),
    ])
    /// A crisp double for a boost.
    static let crispDouble = HapticPattern(name: "crispDouble", events: [
        .tap(0, 0.8, 0.9), .tap(0.07, 0.55, 0.7),
    ])
    /// Countdown ticks for a 1v1 round.
    static let threeTicks = HapticPattern(name: "threeTicks", events: [
        .tap(0, 0.5, 0.7), .tap(0.2, 0.5, 0.7), .tap(0.4, 0.9, 0.8),
    ])
    /// Three descending taps: a loss that does not try to soften the blow.
    static let loss = HapticPattern(name: "loss", events: [
        .tap(0, 0.7, 0.5), .tap(0.14, 0.55, 0.4), .tap(0.28, 0.4, 0.3),
    ])
}

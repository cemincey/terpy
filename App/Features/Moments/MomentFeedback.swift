import SwiftUI
import TerpyKit
import UIKit

/// Sound + haptics for the N3 moments (§4.2, §4.3), in one place so every screen fires the same
/// pair. Sound obeys Settings → Sound effects (`SoundService.enabled`); haptics obey the Haptics
/// level: **Off** silences everything, **Subtle** gives one short success tap on a win or a rank up
/// (through `Haptics`), **Full** plays the Core Haptics pattern instead. Nothing here ever touches the device.
@MainActor
enum MomentFeedback {
    /// Resolved alongside the sound character from the active surface capability.
    static var instrumentFeedback = false

    /// Preserve Off/Subtle/Full routing in Haptics, replacing ornamental patterns only on instruments.
    static func pattern(_ pattern: HapticPattern) {
        if instrumentFeedback { Haptics.impact(.rigid) } else { Haptics.play(pattern) }
    }

    /// The Full-level pattern only (Subtle/Off: nothing new).
    static func fullHaptic(_ pattern: HapticPattern) {
        guard Haptics.level == .full else { return }
        Self.pattern(pattern)
    }

    /// A win or a rank up: the pattern at Full, one short success tap at Subtle, nothing at Off.
    private static func winHaptic(_ pattern: HapticPattern) {
        switch Haptics.level {
        case .off: break
        case .subtle:
            if instrumentFeedback { Haptics.impact(.rigid) } else { Haptics.notify(.success) }
        case .full: Self.pattern(pattern)
        }
    }

    /// 3-2-1 before a round (sound only: the store already taps for each number).
    static func countdownTick() {
        SoundService.shared.play(.countdownTick)
    }

    /// One step of the score reveal count-up.
    static func scoreTick() {
        SoundService.shared.play(.scoreTick)
        fullHaptic(.scoreTick)
    }

    /// The winner stamp on a round result.
    static func roundResult(_ winner: RoundWinner) {
        switch winner {
        case .player:
            SoundService.shared.play(.roundWin)
            winHaptic(.win)
        case .opponent:
            SoundService.shared.play(.roundLoss)
        case .draw:
            SoundService.shared.play(.scoreTick)
        }
    }

    static func matchWin() {
        SoundService.shared.play(.matchWin)
        winHaptic(.win)
    }

    static func rankUp() {
        SoundService.shared.play(.rankUp)
        winHaptic(.rankUp)
    }

    /// True when long reveals should jump straight to their end (VoiceOver reads the result instead).
    static var skipAnimatedReveals: Bool { UIAccessibility.isVoiceOverRunning }
}

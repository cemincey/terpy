import SwiftUI
import TerpyKit
import UIKit

/// Sound + haptics for the N3 moments (§4.2, §4.3), in one place so every screen fires the same
/// pair. Sound obeys Settings → Sound effects (`SoundService.enabled`); haptics obey the Haptics
/// level: **Off** silences everything, **Subtle** keeps today's behaviour (no new taps are added
/// here), **Full** adds the Core Haptics pattern. Nothing here ever touches the device.
@MainActor
enum MomentFeedback {
    /// The Full-level pattern only (Subtle/Off: nothing new).
    static func fullHaptic(_ pattern: HapticPattern) {
        guard Haptics.level == .full else { return }
        Haptics.play(pattern)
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
            fullHaptic(.win)
        case .opponent:
            SoundService.shared.play(.roundLoss)
        case .draw:
            SoundService.shared.play(.scoreTick)
        }
    }

    static func matchWin() {
        SoundService.shared.play(.matchWin)
        fullHaptic(.win)
    }

    static func rankUp() {
        SoundService.shared.play(.rankUp)
        fullHaptic(.rankUp)
    }

    /// True when long reveals should jump straight to their end (VoiceOver reads the result instead).
    static var skipAnimatedReveals: Bool { UIAccessibility.isVoiceOverRunning }
}

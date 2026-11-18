import SwiftUI
import UIKit

/// The one haptics service (N1 U3). Every haptic in the app goes through here, and every call
/// reads the owner's setting: **Off** is silent everywhere. **Subtle** is today's behaviour;
/// **Full** gets its own Core Haptics patterns in N3 and behaves like Subtle until then.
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
}

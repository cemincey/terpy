import SwiftUI

/// The win burst, picked by the theme's `celebration` token so feature views never ask which
/// theme is active. Decorative only: hidden from VoiceOver, never hit-testable, never modal, and
/// never shown over a running cycle's Stop control (v1.1 §7). Callers decide *when* (a win) and
/// size it with `.frame`.
struct CelebrationBurst: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            switch theme.celebration {
            case .spray:
                // Tagged: the existing spray burst (fade under Reduce Motion).
                SprayBurst(color: theme.palette.accent)
            case .embers, .clayPop, .leaves, .neonPulse:
                // TODO(N3): the Glassware embers, Soft Clay pop, Sage leaves and Purp neon-pulse
                // bursts (each with a Reduce Motion fade). Nothing is drawn until then.
                EmptyView()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

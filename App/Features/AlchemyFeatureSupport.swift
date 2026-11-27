import SwiftUI

// Feature-local adapters preserve the original themes while respecting the engine capabilities.
// No theme identities are inspected here or in the screens that consume these helpers.
extension Theme {
    /// Capsules become square ledger blocks on a plate surface.
    var featureCapsule: RoundedRectangle {
        RoundedRectangle(cornerRadius: surface == .plate ? 0 : 1_000, style: .continuous)
    }

    func featureRadius(_ legacy: CGFloat) -> CGFloat { surface == .plate ? 0 : legacy }

    /// Stepped themes reveal in place: no simulated physics, slides, zooms or rotations.
    var featureMoves: Bool { !reduceMotion && motion.stepped == nil }

    func featureTransition(_ legacy: AnyTransition) -> AnyTransition {
        if reduceMotion { return .identity }
        return motion.stepped == nil ? legacy : revealTransition
    }

    /// Local moments enter through the same Bayer mask as scaffold and toast reveals.
    func featureRevealProgress(_ visible: Bool) -> Double {
        if reduceMotion { return 1 }
        switch reveal {
        case .fade: return 1
        case .dissolve: return visible ? 1 : 0
        }
    }
}

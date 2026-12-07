import SwiftUI

/// Shared render cadence for the app's `TimelineView`s.
///
/// `minimumInterval` is a lower bound, so 1/120 renders at 120 on a ProMotion phone and at 60 on
/// a 60 Hz phone. Stepped themes keep their own visible-frame intervals and do not use these.
enum MotionCadence {
    /// Dials, meters and other instrument surfaces: use the display's full rate.
    static let frame: Double = 1.0 / 120.0
    /// Particle canvases: 60 is already smooth, and doubling every particle is wasted work.
    static let particles: Double = 1.0 / 60.0
    /// Slow background drift (mesh gradients, leaf shadows): 30 removes the visible steps without
    /// running a full-screen shader at 120.
    static let ambient: Double = 1.0 / 30.0
}

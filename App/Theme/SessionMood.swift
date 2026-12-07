import SwiftUI

// R15 "Feel 2.0": the session's state, reduced to the few numbers the visuals need.
// Presentation only — nothing here reads or writes heat, time or the device.

/// What the session is doing, as the eye should read it.
enum SessionMood: String, Sendable {
    case calm, warming, ready, drawing, cooling

    static func read(phase: DialPhase, draw: Double, drawing: Bool) -> SessionMood {
        switch phase {
        case .idle: .calm
        case .cooldown: .cooling
        case .preheat: .warming
        case .ready, .active: (drawing && draw > 0.02) ? .drawing : .ready
        }
    }

    /// Backdrop drift, as a multiplier on the theme's own pace.
    var driftScale: Double {
        switch self {
        case .calm: 1
        case .warming: 2.4
        case .ready: 1.7
        case .drawing: 3.4
        case .cooling: 0.55
        }
    }

    /// Accent wash laid over the backdrop, 0…1.
    var glow: Double {
        switch self {
        case .calm: 0.10
        case .warming: 0.32
        case .ready: 0.44
        case .drawing: 0.56
        case .cooling: 0.15
        }
    }

    /// Halo spin, turns per minute (0 = still).
    var spin: Double {
        switch self {
        case .calm: 0
        case .warming: 2.4
        case .ready: 3.6
        case .drawing: 9
        case .cooling: 0.9
        }
    }

    var isAlive: Bool { self != .calm }
}

/// The backdrop answers the session: one radial wash whose strength and breath follow the mood.
/// Static (and nearly invisible) at rest, under Reduce Motion, Reduce Transparency, stepped themes
/// and screenshots — so a capture is always deterministic.
struct SessionGlow: View {
    @Environment(\.theme) private var theme
    var mood: SessionMood
    var animated: Bool

    var body: some View {
        if theme.reduceTransparency || !mood.isAlive {
            EmptyView()
        } else if still {
            wash(t: 0)
        } else {
            TimelineView(.animation(minimumInterval: MotionCadence.ambient)) { ctx in
                wash(t: ctx.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private var still: Bool { !animated || theme.reduceMotion || theme.motion.stepped != nil }

    private func wash(t: TimeInterval) -> some View {
        let breathe = 0.5 + 0.5 * sin(t / 3.4)
        let strength = mood.glow * (0.8 + 0.2 * breathe)
        return GeometryReader { geo in
            RadialGradient(
                colors: [theme.palette.accent.opacity(strength),
                         theme.palette.accent2.opacity(strength * 0.55),
                         theme.palette.background.opacity(0)],
                center: UnitPoint(x: 0.5, y: 0.36),
                startRadius: 0,
                endRadius: max(geo.size.width, geo.size.height) * 0.82
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One accent burst from the middle of the screen when the chamber reaches temperature. The room
/// answers the session, not just the dial. Off under Reduce Motion and in screenshots.
struct ReadyBurst: View {
    @Environment(\.theme) private var theme
    var moment: HeatStore.ReadyMoment?
    var animated: Bool
    /// 0 = invisible, 1 = spent.
    @State private var spread: Double = 1

    var body: some View {
        GeometryReader { geo in
            RadialGradient(
                colors: [theme.palette.accent.opacity(0.30 * (1 - spread)),
                         theme.palette.accent2.opacity(0.16 * (1 - spread)),
                         theme.palette.background.opacity(0)],
                center: .center,
                startRadius: 0,
                endRadius: max(geo.size.width, geo.size.height) * (0.22 + 0.78 * spread))
        }
        .opacity(spread < 1 ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: moment) {
            guard animated, !theme.reduceMotion, theme.motion.stepped == nil, moment != nil else { return }
            spread = 0
            // One frame later, so the reset is committed before the fade starts.
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(.easeOut(duration: 1.1)) { spread = 1 }
        }
    }
}

/// The halo behind the hero dial: a bloom that breathes, a sweep that turns with the session and a
/// ring that widens with the pull. Decorative — the dial's own rings, numbers and phase label carry
/// every fact, so VoiceOver ignores this entirely.
struct SessionAura: View {
    @Environment(\.theme) private var theme
    var mood: SessionMood
    var draw: Double
    var diameter: CGFloat
    var animated: Bool

    var body: some View {
        if theme.reduceTransparency {
            EmptyView()
        } else if still {
            layers(t: 0)
        } else {
            TimelineView(.animation(minimumInterval: MotionCadence.particles)) { ctx in
                layers(t: ctx.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private var still: Bool { !animated || theme.reduceMotion || theme.motion.stepped != nil }

    private func layers(t: TimeInterval) -> some View {
        let pull = min(max(draw, 0), 1)
        let breathe = 0.5 + 0.5 * sin(t / 2.6)
        let bloom = diameter * (1.06 + 0.03 * breathe + 0.10 * pull)
        return ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [theme.palette.accent.opacity(0.30 + 0.22 * pull),
                             theme.palette.accent2.opacity(0.12),
                             theme.palette.background.opacity(0)],
                    center: .center, startRadius: 0, endRadius: bloom / 2))
                .frame(width: bloom, height: bloom)
                .blur(radius: 18)
            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [theme.palette.accent.opacity(0),
                                 theme.palette.accent.opacity(0.65),
                                 theme.palette.accent2.opacity(0.85),
                                 theme.palette.accent.opacity(0)],
                        center: .center),
                    lineWidth: 2)
                .frame(width: diameter * 1.12, height: diameter * 1.12)
                .blur(radius: 5)
                .opacity(mood.isAlive ? 0.55 + 0.35 * pull : 0.22)
                .rotationEffect(.degrees(t * mood.spin * 6))
        }
        .frame(width: diameter * 1.3, height: diameter * 1.3)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

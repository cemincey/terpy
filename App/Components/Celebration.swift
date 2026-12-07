import SwiftUI
import TerpyKit

/// How big a celebration is (N3 §4.1 "sized by importance": round < match).
enum CelebrationImportance: Sendable, Equatable {
    case round, match

    /// Particle count multiplier.
    var density: Double { self == .match ? 1.8 : 1 }
    /// How far particles travel, as a fraction of the burst's frame.
    var reach: Double { self == .match ? 1 : 0.72 }
    /// Seconds the burst plays before it clears itself.
    var duration: Double { self == .match ? 2.2 : 1.4 }
}

/// The win burst, picked by the theme's `celebration` token so feature views never ask which
/// theme is active. Decorative only: hidden from VoiceOver, never hit-testable, never modal, and
/// never shown over a running cycle's Stop control (v1.1 §7). Callers decide *when* (a win) and
/// size it with `.frame`. Under Reduce Motion every style is a still frame that fades in and out.
struct CelebrationBurst: View {
    @Environment(\.theme) private var theme
    var importance: CelebrationImportance

    init(importance: CelebrationImportance = .round) {
        self.importance = importance
    }

    var body: some View {
        Group {
            if let effect = theme.winEffect {
                // An equipped win effect (§5.4) replaces the theme's own celebration.
                WinEffectBurst(effect: effect, importance: importance)
            } else {
                themeBurst
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var themeBurst: some View {
        Group {
            switch theme.celebration {
            case .spray:
                // Tagged: the existing spray burst (fade under Reduce Motion).
                SprayBurst(color: theme.palette.accent)
                    .scaleEffect(importance == .match ? 1 : 0.8)
            case .embers:
                ParticleBurst(kind: .embers, importance: importance)
            case .clayPop:
                ParticleBurst(kind: .clayPop, importance: importance)
            case .leaves:
                ParticleBurst(kind: .leaves, importance: importance)
            case .neonPulse:
                ParticleBurst(kind: .neonPulse, importance: importance)
            case .dissolve:
                DissolveBurst(importance: importance)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Particle bursts (Glassware, Soft Clay, Sage, Grandaddy Purp)

enum BurstKind: Sendable, Equatable {
    case embers      // Glassware: warm sparks rising off the glass
    case clayPop     // Soft Clay: a handful of pressed clay beads popping out
    case leaves      // Sage: a few leaves tossed up, then drifting down
    case neonPulse   // Grandaddy Purp: violet rings pulsing out, a few sparks
}

struct BurstParticle: Sendable, Equatable {
    var angle: Double
    var speed: Double
    var size: Double
    var delay: Double
    var spin: Double
    var tone: Int
    var wobble: Double
}

/// One burst that plays once and clears itself (TimelineView pauses and the canvas goes away).
struct ParticleBurst: View {
    @Environment(\.theme) private var theme
    let kind: BurstKind
    let importance: CelebrationImportance
    private let particles: [BurstParticle]

    @State private var start = Date()
    @State private var finished = false
    @State private var shown = false

    init(kind: BurstKind, importance: CelebrationImportance) {
        self.kind = kind
        self.importance = importance
        self.particles = ParticleBurst.makeParticles(kind, importance)
    }

    var body: some View {
        let colors: [Color] = BurstRenderer.colors(kind, theme.palette)
        let parts: [BurstParticle] = particles
        let kind: BurstKind = self.kind
        let reach: Double = importance.reach
        let duration: Double = importance.duration
        let rings: Int = importance == .match ? 3 : 2
        ZStack {
            if theme.reduceMotion {
                // Reduce Motion: a still frame, faded in and out. Nothing moves.
                Canvas { ctx, size in
                    BurstRenderer.draw(kind, in: &ctx, size: size, particles: parts, colors: colors,
                                       progress: 0.45, reach: reach, rings: rings)
                }
                .opacity(shown ? 1 : 0)
            } else if !finished {
                TimelineView(.animation(minimumInterval: MotionCadence.particles, paused: finished)) { tl in
                    let p: Double = Swift.min(Swift.max(tl.date.timeIntervalSince(start) / duration, 0), 1)
                    Canvas { ctx, size in
                        BurstRenderer.draw(kind, in: &ctx, size: size, particles: parts, colors: colors,
                                           progress: p, reach: reach, rings: rings)
                    }
                }
            }
        }
        .task {
            start = Date()
            if theme.reduceMotion {
                withAnimation(.easeIn(duration: 0.25)) { shown = true }
                try? await Task.sleep(for: .seconds(duration))
                withAnimation(.easeOut(duration: 0.4)) { shown = false }
            } else {
                try? await Task.sleep(for: .seconds(duration))
                finished = true
            }
        }
    }

    static func makeParticles(_ kind: BurstKind, _ importance: CelebrationImportance) -> [BurstParticle] {
        let base: Int = switch kind {
        case .embers: 34
        case .clayPop: 12
        case .leaves: 14
        case .neonPulse: 18
        }
        let count = Int((Double(base) * importance.density).rounded())
        var rng = FaceoffRandom(seed: 0x7E2B_5EED)
        var out: [BurstParticle] = []
        out.reserveCapacity(count)
        for _ in 0..<count {
            out.append(BurstParticle(
                angle: rng.unit() * 2 * Double.pi,
                speed: 0.45 + rng.unit() * 0.55,
                size: 0.5 + rng.unit() * 0.5,
                delay: rng.unit() * 0.25,
                spin: (rng.unit() - 0.5) * 2,
                tone: Int(rng.unit() * 1000),
                wobble: rng.unit() * 2 * Double.pi))
        }
        return out
    }
}

/// Pure drawing for the bursts: `progress` 0…1 over the burst's life.
enum BurstRenderer {
    static func colors(_ kind: BurstKind, _ p: ThemePalette) -> [Color] {
        switch kind {
        case .embers:
            let hot: [Color] = Array(p.heatStops.suffix(3))
            return hot.isEmpty ? [p.accent] : hot + [p.accent]
        case .clayPop: return [p.accent, p.accent2, p.success, p.warning]
        case .leaves: return [p.accent, p.success, p.accent2]
        case .neonPulse: return [p.accent, p.accent2]
        }
    }

    /// Local life of one particle (0 before its delay, 1 at the end).
    private static func life(_ progress: Double, _ delay: Double) -> Double {
        Swift.min(Swift.max((progress - delay) / Swift.max(1 - delay, 0.01), 0), 1)
    }

    private static func easeOut(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) * (1 - x) }

    private static func easeOutBack(_ x: Double) -> Double {
        let c1 = 1.70158, c3 = c1 + 1
        return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }

    static func draw(_ kind: BurstKind, in ctx: inout GraphicsContext, size: CGSize,
                     particles: [BurstParticle], colors: [Color], progress: Double,
                     reach: Double, rings: Int) {
        guard !colors.isEmpty, size.width > 0, size.height > 0 else { return }
        switch kind {
        case .embers: embers(&ctx, size, particles, colors, progress, reach)
        case .clayPop: clayPop(&ctx, size, particles, colors, progress, reach)
        case .leaves: leaves(&ctx, size, particles, colors, progress, reach)
        case .neonPulse: neon(&ctx, size, particles, colors, progress, reach, rings)
        }
    }

    private static func embers(_ ctx: inout GraphicsContext, _ size: CGSize, _ parts: [BurstParticle],
                               _ colors: [Color], _ progress: Double, _ reach: Double) {
        let cx: Double = Double(size.width) / 2, cy: Double = Double(size.height) * 0.72
        for p in parts {
            let l = life(progress, p.delay)
            guard l > 0, l < 1 else { continue }
            let spread = cos(p.angle) * Double(size.width) * 0.4 * reach
            let x = cx + spread * easeOut(l) + sin(l * 7 + p.wobble) * 5
            let y = cy - Double(size.height) * 0.7 * reach * p.speed * easeOut(l)
            let d = (2 + p.size * 4) * (1 - l * 0.6)
            let flicker = 0.75 + 0.25 * sin(l * 30 + p.wobble)
            let color = colors[p.tone % colors.count].opacity((1 - l) * flicker)
            var g = ctx
            g.addFilter(.shadow(color: color, radius: 4))
            g.fill(Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)), with: .color(color))
        }
    }

    private static func clayPop(_ ctx: inout GraphicsContext, _ size: CGSize, _ parts: [BurstParticle],
                                _ colors: [Color], _ progress: Double, _ reach: Double) {
        let cx: Double = Double(size.width) / 2, cy: Double = Double(size.height) / 2
        let radius = Double(Swift.min(size.width, size.height)) / 2 * reach
        for p in parts {
            let l = life(progress, p.delay)
            guard l > 0, l < 1 else { continue }
            let dist = easeOutBack(Swift.min(l * 1.6, 1)) * radius * p.speed
            let x = cx + cos(p.angle) * dist
            let y = cy + sin(p.angle) * dist
            let grow = Swift.min(l / 0.18, 1)
            let fade = l > 0.7 ? (1 - l) / 0.3 : 1
            let d = (10 + p.size * 14) * grow
            let rect = CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)
            let color = colors[p.tone % colors.count]
            ctx.fill(Path(ellipseIn: rect.offsetBy(dx: 2, dy: 3)), with: .color(Color.black.opacity(0.18 * fade)))
            ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(fade)))
            let hl = CGRect(x: Double(rect.minX) + d * 0.22, y: Double(rect.minY) + d * 0.18, width: d * 0.3, height: d * 0.22)
            ctx.fill(Path(ellipseIn: hl), with: .color(Color.white.opacity(0.4 * fade)))
        }
    }

    private static func leaves(_ ctx: inout GraphicsContext, _ size: CGSize, _ parts: [BurstParticle],
                               _ colors: [Color], _ progress: Double, _ reach: Double) {
        let cx: Double = Double(size.width) / 2, cy: Double = Double(size.height) * 0.45
        let radius = Double(Swift.min(size.width, size.height)) / 2 * reach
        for p in parts {
            let l = life(progress, p.delay)
            guard l > 0, l < 1 else { continue }
            let out = easeOut(Swift.min(l * 1.4, 1)) * radius * p.speed
            let x = cx + cos(p.angle) * out + sin(l * 5 + p.wobble) * 8
            let y = cy + sin(p.angle) * out * 0.7 + l * l * Double(size.height) * 0.3
            let fade = l > 0.65 ? (1 - l) / 0.35 : 1
            let w = 10 + p.size * 8, h = w * 0.45
            var g = ctx
            g.translateBy(x: CGFloat(x), y: CGFloat(y))
            g.rotate(by: .radians(p.wobble + p.spin * l * 2 * Double.pi))
            let leaf = Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
            let color = colors[p.tone % colors.count]
            g.fill(leaf, with: .color(color.opacity(0.9 * fade)))
            var vein = Path()
            vein.move(to: CGPoint(x: -w / 2 + 1, y: 0))
            vein.addLine(to: CGPoint(x: w / 2 - 1, y: 0))
            g.stroke(vein, with: .color(Color.white.opacity(0.35 * fade)), lineWidth: 0.8)
        }
    }

    private static func neon(_ ctx: inout GraphicsContext, _ size: CGSize, _ parts: [BurstParticle],
                             _ colors: [Color], _ progress: Double, _ reach: Double, _ rings: Int) {
        let cx: Double = Double(size.width) / 2, cy: Double = Double(size.height) / 2
        let radius = Double(Swift.min(size.width, size.height)) / 2 * reach
        for i in 0..<rings {
            let l = life(progress, Double(i) * 0.18)
            guard l > 0, l < 1 else { continue }
            let r = easeOut(l) * radius
            let color = colors[i % colors.count].opacity(1 - l)
            var g = ctx
            g.addFilter(.shadow(color: color, radius: 8))
            g.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                     with: .color(color), lineWidth: CGFloat(1 + 3 * (1 - l)))
        }
        for p in parts {
            let l = life(progress, 0.1 + p.delay)
            guard l > 0, l < 1 else { continue }
            let r = easeOut(l) * radius * p.speed
            let x = cx + cos(p.angle) * r, y = cy + sin(p.angle) * r
            let d = 2 + p.size * 3
            let color = colors[p.tone % colors.count].opacity((1 - l) * 0.9)
            var g = ctx
            g.addFilter(.shadow(color: color, radius: 5))
            g.fill(Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)), with: .color(color))
        }
    }
}

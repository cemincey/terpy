import SwiftUI
import TerpyKit

/// An equipped win effect (§5.4): replaces the theme's celebration burst. Same contract as `ParticleBurst`:
/// plays once and clears itself, decorative only (the host hides it from VoiceOver and hit testing),
/// and under Reduce Motion it is a still frame that fades in and out. `leafBurst` reuses the leaf burst.
struct WinEffectBurst: View {
    @Environment(\.theme) private var theme
    let effect: WinEffect
    let importance: CelebrationImportance
    private let particles: [BurstParticle]

    @State private var start = Date()
    @State private var finished = false
    @State private var shown = false

    init(effect: WinEffect, importance: CelebrationImportance) {
        self.effect = effect
        self.importance = importance
        self.particles = WinEffectBurst.makeParticles(effect, importance)
    }

    var body: some View {
        if effect == .dissolve {
            DissolveBurst(importance: importance)
        } else if effect == .leafBurst {
            ParticleBurst(kind: .leaves, importance: importance)
        } else {
            custom
        }
    }

    private var custom: some View {
        let colors: [Color] = WinEffectRenderer.colors(effect, theme.palette)
        let parts: [BurstParticle] = particles
        let effect: WinEffect = self.effect
        let reach: Double = importance.reach
        let duration: Double = importance.duration
        return ZStack {
            if theme.reduceMotion {
                Canvas { ctx, size in
                    WinEffectRenderer.draw(effect, in: &ctx, size: size, particles: parts, colors: colors,
                                           progress: 0.45, reach: reach)
                }
                .opacity(shown ? 1 : 0)
            } else if !finished {
                TimelineView(.animation(minimumInterval: MotionCadence.particles, paused: finished)) { tl in
                    let p: Double = Swift.min(Swift.max(tl.date.timeIntervalSince(start) / duration, 0), 1)
                    Canvas { ctx, size in
                        WinEffectRenderer.draw(effect, in: &ctx, size: size, particles: parts, colors: colors,
                                               progress: p, reach: reach)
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

    static func makeParticles(_ effect: WinEffect, _ importance: CelebrationImportance) -> [BurstParticle] {
        let base: Int = switch effect {
        case .sparkle: 14
        case .emberRain: 30
        case .pollenDrift: 26
        case .bubblePop: 12
        case .leafBurst, .smokeRing, .auroraWash, .prismFlash, .goldenBloom, .dissolve: 8
        }
        let count = Int((Double(base) * importance.density).rounded())
        var rng = FaceoffRandom(seed: 0x51F7_C0DE)
        var out: [BurstParticle] = []
        out.reserveCapacity(count)
        for _ in 0..<count {
            out.append(BurstParticle(
                angle: rng.unit() * 2 * Double.pi,
                speed: 0.45 + rng.unit() * 0.55,
                size: 0.5 + rng.unit() * 0.5,
                delay: rng.unit() * 0.3,
                spin: (rng.unit() - 0.5) * 2,
                tone: Int(rng.unit() * 1000),
                wobble: rng.unit() * 2 * Double.pi))
        }
        return out
    }
}

/// Pure drawing for the win effects: `progress` 0...1 over the effect's life.
enum WinEffectRenderer {
    static func colors(_ effect: WinEffect, _ p: ThemePalette) -> [Color] {
        switch effect {
        case .dissolve: return [p.accent]
        case .leafBurst: return [p.accent, p.success, p.accent2]
        case .smokeRing: return [p.textSecondary, p.accent]
        case .sparkle: return [p.accent, p.accent2, p.warning]
        case .emberRain: return [Color(hex: 0xFF8A3D), Color(hex: 0xFFB347), Color(hex: 0xE4572E)]
        case .auroraWash: return [Color(hex: 0x2EC4B6), Color(hex: 0x58A65C), Color(hex: 0xB388FF)]
        case .pollenDrift: return [Color(hex: 0xF2C14E), Color(hex: 0xFFE08A)]
        case .bubblePop: return [p.accent, p.accent2]
        case .prismFlash: return [p.accent]
        case .goldenBloom: return [Color(hex: 0xF2C14E), Color(hex: 0xFFD875), Color(hex: 0xD98E04)]
        }
    }

    private static func life(_ progress: Double, _ delay: Double) -> Double {
        Swift.min(Swift.max((progress - delay) / Swift.max(1 - delay, 0.01), 0), 1)
    }

    private static func easeOut(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) * (1 - x) }

    static func draw(_ effect: WinEffect, in ctx: inout GraphicsContext, size: CGSize,
                     particles: [BurstParticle], colors: [Color], progress: Double, reach: Double) {
        guard !colors.isEmpty, size.width > 0, size.height > 0 else { return }
        switch effect {
        case .leafBurst, .dissolve: break   // drawn by dedicated themed views
        case .smokeRing: smokeRing(&ctx, size, colors, progress, reach)
        case .sparkle: sparkle(&ctx, size, particles, colors, progress)
        case .emberRain: emberRain(&ctx, size, particles, colors, progress)
        case .auroraWash: auroraWash(&ctx, size, colors, progress)
        case .pollenDrift: pollenDrift(&ctx, size, particles, colors, progress)
        case .bubblePop: bubblePop(&ctx, size, particles, colors, progress)
        case .prismFlash: prismFlash(&ctx, size, colors, progress, reach)
        case .goldenBloom: goldenBloom(&ctx, size, colors, progress, reach)
        }
    }

    // MARK: Smoke ring: soft rings expanding and thinning out

    private static func smokeRing(_ ctx: inout GraphicsContext, _ size: CGSize, _ colors: [Color],
                                  _ progress: Double, _ reach: Double) {
        let cx = Double(size.width) / 2, cy = Double(size.height) / 2
        let radius = Double(Swift.min(size.width, size.height)) / 2 * reach
        for i in 0..<3 {
            let l = life(progress, Double(i) * 0.14)
            guard l > 0, l < 1 else { continue }
            let r = easeOut(l) * radius * (1 - Double(i) * 0.12)
            let rect = CGRect(x: cx - r, y: cy - r * 0.55, width: r * 2, height: r * 1.1)
            var g = ctx
            g.addFilter(.blur(radius: CGFloat(2 + 4 * l)))
            g.stroke(Path(ellipseIn: rect), with: .color(colors[i % colors.count].opacity((1 - l) * 0.8)),
                     lineWidth: CGFloat(7 * (1 - l) + 2))
        }
    }

    // MARK: Sparkle: four-point stars twinkling in place

    private static func star(center: CGPoint, radius: Double) -> Path {
        var path = Path()
        let inner = radius * 0.22
        for k in 0..<8 {
            let a = Double(k) * Double.pi / 4 - Double.pi / 2
            let r = k % 2 == 0 ? radius : inner
            let pt = CGPoint(x: Double(center.x) + cos(a) * r, y: Double(center.y) + sin(a) * r)
            if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    private static func sparkle(_ ctx: inout GraphicsContext, _ size: CGSize, _ parts: [BurstParticle],
                                _ colors: [Color], _ progress: Double) {
        for p in parts {
            let l = life(progress, p.delay * 1.6)
            guard l > 0, l < 1 else { continue }
            let x = Double(size.width) * (0.5 + 0.44 * cos(p.angle) * p.speed)
            let y = Double(size.height) * (0.5 + 0.4 * sin(p.angle) * p.speed)
            let twinkle = sin(l * Double.pi)
            let r = (5 + p.size * 11) * twinkle
            let color = colors[p.tone % colors.count].opacity(0.4 + 0.6 * twinkle)
            ctx.fill(star(center: CGPoint(x: x, y: y), radius: r), with: .color(color))
        }
    }

    // MARK: Ember rain: warm sparks falling

    private static func emberRain(_ ctx: inout GraphicsContext, _ size: CGSize, _ parts: [BurstParticle],
                                  _ colors: [Color], _ progress: Double) {
        for p in parts {
            let l = life(progress, p.delay)
            guard l > 0, l < 1 else { continue }
            let col = p.angle / (2 * Double.pi)
            let x = Double(size.width) * (0.05 + 0.9 * col) + sin(l * 6 + p.wobble) * 6
            let y = Double(size.height) * (-0.08 + 1.12 * l * (0.7 + 0.3 * p.speed))
            let d = 3 + p.size * 4
            let color = colors[p.tone % colors.count].opacity(Swift.min((1 - l) * 1.6, 1))
            var g = ctx
            g.addFilter(.shadow(color: color, radius: 4))
            g.fill(Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)), with: .color(color))
        }
    }

    // MARK: Aurora wash: three soft ribbons waving across the top

    private static func auroraWash(_ ctx: inout GraphicsContext, _ size: CGSize, _ colors: [Color],
                                   _ progress: Double) {
        let fade = sin(Swift.min(Swift.max(progress, 0), 1) * Double.pi)
        for i in 0..<3 {
            var path = Path()
            let baseY = Double(size.height) * (0.22 + 0.2 * Double(i))
            let steps = 24
            for s in 0...steps {
                let t = Double(s) / Double(steps)
                let x = Double(size.width) * t
                let y = baseY + sin(t * 5 + progress * 3 + Double(i) * 1.7) * Double(size.height) * 0.06
                if s == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            var g = ctx
            g.addFilter(.blur(radius: 12))
            g.stroke(path, with: .color(colors[i % colors.count].opacity(0.55 * fade)),
                     style: StrokeStyle(lineWidth: 26, lineCap: .round))
        }
    }

    // MARK: Pollen drift: warm specks floating up and across

    private static func pollenDrift(_ ctx: inout GraphicsContext, _ size: CGSize, _ parts: [BurstParticle],
                                    _ colors: [Color], _ progress: Double) {
        for p in parts {
            let l = life(progress, p.delay)
            guard l > 0, l < 1 else { continue }
            let col = p.angle / (2 * Double.pi)
            let x = Double(size.width) * (0.08 + 0.84 * col) + sin(l * 4 + p.wobble) * 14 + l * 20 * p.spin
            let y = Double(size.height) * (0.95 - 0.8 * l * p.speed)
            let d = 2.5 + p.size * 3.5
            let fade = sin(l * Double.pi)
            ctx.fill(Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)),
                     with: .color(colors[p.tone % colors.count].opacity(0.9 * fade)))
        }
    }

    // MARK: Bubble pop: bubbles rise, then pop outward

    private static func bubblePop(_ ctx: inout GraphicsContext, _ size: CGSize, _ parts: [BurstParticle],
                                  _ colors: [Color], _ progress: Double) {
        for p in parts {
            let l = life(progress, p.delay)
            guard l > 0, l < 1 else { continue }
            let col = p.angle / (2 * Double.pi)
            let x = Double(size.width) * (0.12 + 0.76 * col) + sin(l * 5 + p.wobble) * 6
            let y = Double(size.height) * (0.92 - 0.62 * Swift.min(l / 0.8, 1) * p.speed)
            let popping = l > 0.8
            let pop = popping ? (l - 0.8) / 0.2 : 0
            let r = (7 + p.size * 11) * (1 + pop * 0.6)
            let opacity = popping ? 1 - pop : 1
            let color = colors[p.tone % colors.count]
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            ctx.stroke(Path(ellipseIn: rect), with: .color(color.opacity(0.85 * opacity)),
                       lineWidth: popping ? 1 : 2)
            if !popping {
                let hl = CGRect(x: x - r * 0.55, y: y - r * 0.6, width: r * 0.4, height: r * 0.3)
                ctx.fill(Path(ellipseIn: hl), with: .color(Color.white.opacity(0.5)))
            }
        }
    }

    // MARK: Prism flash: a ring of rainbow rays bursting out

    private static func prismFlash(_ ctx: inout GraphicsContext, _ size: CGSize, _ colors: [Color],
                                   _ progress: Double, _ reach: Double) {
        let cx = Double(size.width) / 2, cy = Double(size.height) / 2
        let radius = Double(Swift.min(size.width, size.height)) / 2 * reach
        let l = life(progress, 0)
        guard l > 0, l < 1 else { return }
        let out = easeOut(l)
        for i in 0..<12 {
            let a = Double(i) / 12 * 2 * Double.pi + l * 0.6
            let inner = radius * 0.15 * out
            let outer = radius * out
            var path = Path()
            path.move(to: CGPoint(x: cx + cos(a) * inner, y: cy + sin(a) * inner))
            path.addLine(to: CGPoint(x: cx + cos(a) * outer, y: cy + sin(a) * outer))
            let hue = Double(i) / 12
            ctx.stroke(path, with: .color(Color(hue: hue, saturation: 0.7, brightness: 1).opacity(1 - l)),
                       style: StrokeStyle(lineWidth: CGFloat(5 * (1 - l * 0.6)), lineCap: .round))
        }
        let rr = radius * 0.28 * out
        ctx.stroke(Path(ellipseIn: CGRect(x: cx - rr, y: cy - rr, width: rr * 2, height: rr * 2)),
                   with: .color(colors[0].opacity((1 - l) * 0.9)), lineWidth: 2)
    }

    // MARK: Golden bloom: two rings of petals opening

    private static func goldenBloom(_ ctx: inout GraphicsContext, _ size: CGSize, _ colors: [Color],
                                    _ progress: Double, _ reach: Double) {
        let cx = Double(size.width) / 2, cy = Double(size.height) / 2
        let radius = Double(Swift.min(size.width, size.height)) / 2 * reach
        for ring in 0..<2 {
            let l = life(progress, Double(ring) * 0.15)
            guard l > 0, l < 1 else { continue }
            let open = easeOut(Swift.min(l * 1.5, 1))
            let fade = l > 0.7 ? (1 - l) / 0.3 : 1
            let length = radius * (ring == 0 ? 0.62 : 0.42) * open
            let width = radius * 0.2 * open
            for k in 0..<8 {
                let a = (Double(k) / 8 + Double(ring) / 16) * 2 * Double.pi
                var g = ctx
                g.translateBy(x: CGFloat(cx), y: CGFloat(cy))
                g.rotate(by: .radians(a))
                let petal = Path(ellipseIn: CGRect(x: length * 0.25, y: -width / 2, width: length, height: width))
                g.fill(petal, with: .color(colors[(k + ring) % colors.count].opacity(0.85 * fade)))
            }
        }
    }
}

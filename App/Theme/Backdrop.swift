import SwiftUI

/// Full-screen themed backdrop, picked by the theme's `backdrop` token: a drifting mesh
/// (Glassware), flat clay (Soft Clay), a concrete wall with procedural grain (Tagged), a canopy
/// (Sage) or a void (Grandaddy Purp). Static under Reduce Motion / screenshots.
struct ThemedBackdrop: View {
    @Environment(\.theme) private var theme
    var animated = true

    var body: some View {
        let moving = animated && !theme.reduceMotion
        switch theme.backdrop {
        case .mesh(let colors, let drift):
            MeshBackdrop(colors: colors, driftSeconds: moving ? drift : nil)
        case .flat, .crt:
            theme.palette.background
        case .wall:
            TaggedWall()
        case .canopy(let colors):
            CanopyBackdrop(colors: colors, moving: moving)
        case .void(let colors):
            // Very slow 45 s drift of the centre point (±0.08 / ±0.07 of the screen: slow and
            // small enough to read as breathing, not motion); static when `moving` is false.
            MeshBackdrop(colors: colors, driftSeconds: moving ? 45 : nil)
        case .field:
            FieldBackdrop()
        case .foundry:
            FoundryBackdrop()
        case .paper:
            PaperBackdrop()
        }
    }
}

// MARK: - R9 backdrops (Signal, Foundry, Vellum)

/// Signal: a black field with a sparse 1 pt grid. Static, no glow, no gradient. The grid is a
/// measurement aid, not decoration; it stays under 8 % so it never competes with the dial.
private struct FieldBackdrop: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 28
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            ctx.stroke(path, with: .color(theme.palette.stroke.opacity(0.55)), lineWidth: 0.5)
        }
        .background(theme.palette.background)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Foundry: concrete ground with ledger rules, heavier at the top edge. Each screen reads like a
/// printed form without drawing a fake paper texture or any image.
private struct FoundryBackdrop: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 32
            var rules = Path()
            var y: CGFloat = step
            while y <= size.height {
                rules.move(to: CGPoint(x: 0, y: y))
                rules.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            ctx.stroke(rules, with: .color(theme.palette.stroke.opacity(0.22)), lineWidth: 0.5)
            var header = Path()
            header.move(to: CGPoint(x: 16, y: 12))
            header.addLine(to: CGPoint(x: size.width - 16, y: 12))
            header.move(to: CGPoint(x: 16, y: 16))
            header.addLine(to: CGPoint(x: size.width - 16, y: 16))
            ctx.stroke(header, with: .color(theme.palette.stroke.opacity(0.55)), lineWidth: 1)
        }
        .background(theme.palette.background)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Vellum: paper ground, faint ruling and one margin rule. The red margin is the only accent on
/// the field; the owner's cards sit on top of it as clean pages.
private struct PaperBackdrop: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 28
            var ruling = Path()
            var y: CGFloat = 48
            while y <= size.height {
                ruling.move(to: CGPoint(x: 0, y: y))
                ruling.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            ctx.stroke(ruling, with: .color(theme.palette.stroke.opacity(0.35)), lineWidth: 0.5)
            var margin = Path()
            margin.move(to: CGPoint(x: 24, y: 0))
            margin.addLine(to: CGPoint(x: 24, y: size.height))
            ctx.stroke(margin, with: .color(theme.palette.accent.opacity(0.35)), lineWidth: 1)
        }
        .background(theme.palette.background)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A single procedural leaf silhouette: a pointed ellipse bent slightly to one side with a
/// curved tip. Drawn into whatever rect it is given (pointing up). No assets.
struct LeafShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        let top = CGPoint(x: rect.minX + w * 0.58, y: rect.minY)
        let bottom = CGPoint(x: rect.minX + w * 0.42, y: rect.maxY)
        p.move(to: bottom)
        p.addQuadCurve(to: top, control: CGPoint(x: rect.minX + w * 1.15, y: rect.minY + h * 0.55))
        p.addQuadCurve(to: bottom, control: CGPoint(x: rect.minX - w * 0.15, y: rect.minY + h * 0.40))
        p.closeSubpath()
        return p
    }
}

/// Sage's backdrop: the static moss mesh plus four large, soft leaf shadows (blur 34 pt, about
/// 25 % opacity) swaying on a 40 s loop. All leaves are darker than the mesh, so they can only
/// lower the lightest patch under text, never raise it past the contrast cap. Static when
/// `moving` is false (Reduce Motion, screenshots); omitted under Reduce Transparency (the mesh
/// itself collapses to the solid background).
private struct CanopyBackdrop: View {
    @Environment(\.theme) private var theme
    var colors: [Color]
    var moving: Bool

    private struct Leaf {
        var x: CGFloat       // centre, fraction of width
        var y: CGFloat       // centre, fraction of height
        var length: CGFloat  // fraction of the shorter side
        var angle: Double    // resting rotation, degrees
        var phase: Double    // sway phase offset, radians
    }

    private let leaves: [Leaf] = [
        Leaf(x: 0.12, y: 0.18, length: 0.62, angle: 28, phase: 0.0),
        Leaf(x: 0.90, y: 0.34, length: 0.55, angle: -32, phase: 1.7),
        Leaf(x: 0.30, y: 0.80, length: 0.66, angle: -14, phase: 3.1),
        Leaf(x: 0.82, y: 0.92, length: 0.50, angle: 40, phase: 4.6),
    ]

    private let period: Double = 40

    var body: some View {
        ZStack {
            MeshBackdrop(colors: colors, driftSeconds: nil)
            if !theme.reduceTransparency {
                if moving {
                    TimelineView(.animation(minimumInterval: MotionCadence.ambient)) { context in
                        shadows(t: context.date.timeIntervalSinceReferenceDate)
                    }
                } else {
                    shadows(t: 0)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func shadows(t: TimeInterval) -> some View {
        let turn: Double = (t.truncatingRemainder(dividingBy: period)) / period * 2 * Double.pi
        return GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach(0..<leaves.count, id: \.self) { i in
                    let leaf = leaves[i]
                    let sway: Double = sin(turn + leaf.phase)
                    let len: CGFloat = side * leaf.length
                    LeafShape()
                        .fill(Color(hex: 0x050805))
                        .frame(width: len * 0.42, height: len)
                        .rotationEffect(.degrees(leaf.angle + 5 * sway))
                        .position(x: geo.size.width * leaf.x + CGFloat(10 * sway),
                                  y: geo.size.height * leaf.y + CGFloat(6 * cos(turn + leaf.phase)))
                }
            }
            .blur(radius: 34)
            .opacity(0.25)
        }
    }
}

/// 3×3 MeshGradient over `palette.background`; the centre point drifts on a `driftSeconds` loop
/// (nil = static). Reduce Transparency → the solid background.
private struct MeshBackdrop: View {
    @Environment(\.theme) private var theme
    var colors: [Color]
    var driftSeconds: Double?

    var body: some View {
        if theme.reduceTransparency || colors.count != 9 {
            theme.palette.background
        } else if let period = driftSeconds, period > 0 {
            TimelineView(.animation(minimumInterval: MotionCadence.ambient)) { context in
                mesh(phase: context.date.timeIntervalSinceReferenceDate, period: period)
            }
        } else {
            mesh(phase: 0, period: 30)
        }
    }

    private func mesh(phase: TimeInterval, period: Double) -> some View {
        let t = Float((phase.truncatingRemainder(dividingBy: period)) / period * 2 * .pi)
        let dx: Float = 0.08 * sin(t)
        let dy: Float = 0.07 * cos(t)
        let points: [SIMD2<Float>] = [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.5], [0.5 + dx, 0.45 + dy], [1, 0.5],
            [0, 1], [0.5, 1], [1, 1],
        ]
        return MeshGradient(width: 3, height: 3, points: points, colors: colors)
            .background(theme.palette.background)
    }
}

/// #101010 with 3% procedural concrete grain. No photo textures.
private struct TaggedWall: View {
    @Environment(\.theme) private var theme

    var body: some View {
        theme.palette.background
            .overlay(
                Canvas { ctx, size in
                    var rng = SeededRNG(seed: 0x7A66)
                    let count = Int(size.width * size.height / 90)
                    for _ in 0..<count {
                        let x = Double(rng.next() % 10_000) / 10_000 * size.width
                        let y = Double(rng.next() % 10_000) / 10_000 * size.height
                        let s = 0.6 + Double(rng.next() % 100) / 100 * 1.4
                        let light = rng.next() % 2 == 0
                        ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)),
                                 with: .color(light ? .white : .black))
                    }
                }
                .opacity(0.03)
                .drawingGroup()
            )
    }
}

/// Small deterministic RNG for procedural decoration (same pattern every render).
struct SeededRNG {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
    mutating func unit() -> Double { Double(next() % 1_000_000) / 1_000_000 }
}

// MARK: - Tagged decoration (headers, empty states, celebrations only)

/// A hand-drawn marker underline under headings.
struct MarkerUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y = rect.midY
        p.move(to: CGPoint(x: rect.minX, y: y + 2))
        p.addCurve(to: CGPoint(x: rect.maxX, y: y - 1),
                   control1: CGPoint(x: rect.width * 0.3, y: y - 4),
                   control2: CGPoint(x: rect.width * 0.65, y: y + 5))
        return p
    }
}

/// A soft spray stroke (seeded dots in an ellipse), used under the active tab.
struct SprayStroke: View {
    var color: Color
    var seed: UInt64 = 42

    var body: some View {
        Canvas { ctx, size in
            var rng = SeededRNG(seed: seed)
            for _ in 0..<140 {
                let a = rng.unit() * 2 * .pi
                let r = sqrt(rng.unit())
                let x = size.width / 2 + cos(a) * r * size.width / 2
                let y = size.height / 2 + sin(a) * r * size.height / 2
                let d = 0.8 + rng.unit() * 2.2
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)),
                         with: .color(color.opacity(0.35 + (1 - r) * 0.6)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The one drip divider allowed per screen (§8.4).
struct DripDivider: View {
    @Environment(\.theme) private var theme

    var body: some View {
        let c = theme.palette.accent2
        return Canvas { ctx, size in
            ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 3)), with: .color(c))
            var rng = SeededRNG(seed: 0xD21B)
            var x = 12.0
            while x < size.width - 8 {
                let h = 4 + rng.unit() * (size.height - 8)
                let w = 3 + rng.unit() * 3
                ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: h), cornerRadius: w / 2),
                         with: .color(c))
                ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: h - w, width: w + 2, height: w + 2)), with: .color(c))
                x += 22 + rng.unit() * 46
            }
        }
        .frame(height: 22)
        .accessibilityHidden(true)
    }
}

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
        case .flat:
            theme.palette.background
        case .wall:
            TaggedWall()
        case .canopy(let colors):
            // TODO(N2-themes): 3–4 procedural leaf silhouettes (SwiftUI Path, blur 30–40 pt, ~25 %
            // opacity) swaying on a 40 s loop over this mesh; static when `moving` is false.
            MeshBackdrop(colors: colors, driftSeconds: nil)
        case .void(let colors):
            // TODO(N2-themes): confirm the 45 s void drift amplitude on the screenshots.
            MeshBackdrop(colors: colors, driftSeconds: moving ? 45 : nil)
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
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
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

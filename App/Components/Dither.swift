import SwiftUI
import UIKit
import TerpyKit

// Dither primitives for the plate theme (v2 R3; DESIGN.md §5, §9). The threshold maths lives in
// TerpyKit (`Bayer`, `DitherDissolve`, `DitherBreath`) and is tested on Windows; this file only draws it.
// Ordered (Bayer) dither is used for everything that animates or tiles. Cells are whole points,
// so the pattern stays on whole pixels at 2x and 3x (integer scale only, never stretched).

/// 8 × 8 Bayer tiles rendered once per (density, cell size, ink) and cached.
@MainActor
enum DitherTile {
    private static var cache: [String: UIImage] = [:]

    static func image(density: Double, cell: CGFloat, ink: UIColor, scale: CGFloat) -> UIImage {
        let level: Int = Int((Swift.min(Swift.max(density, 0), 1) * 64).rounded())
        let key: String = "\(level)|\(cell)|\(scale)|\(ink.description)"
        if let hit = cache[key] { return hit }
        let side: CGFloat = 8 * cell
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let d: Double = Double(level) / 64
        let img: UIImage = renderer.image { ctx in
            ink.setFill()
            for y in 0..<8 {
                for x in 0..<8 where Bayer.isInk(x: x, y: y, density: d, size: .eight) {
                    ctx.fill(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell))
                }
            }
        }
        cache[key] = img
        return img
    }
}

/// A region filled with a Bayer pattern of `ink` at `density` (0…1), tiled at integer scale.
struct DitherField: View {
    @Environment(\.displayScale) private var scale
    var density: Double
    var ink: Color
    var cell: CGFloat = 2

    var body: some View {
        let tile: UIImage = DitherTile.image(density: density, cell: cell, ink: UIColor(ink), scale: scale)
        Image(uiImage: tile)
            .resizable(resizingMode: .tile)
            .interpolation(.none)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// The modal scrim: a Bayer-50 checkerboard of the base colour over the page. No blur.
struct DitherScrim: View {
    @Environment(\.theme) private var theme

    var body: some View {
        DitherField(density: 0.5, ink: theme.palette.background, cell: 2)
            .ignoresSafeArea()
    }
}

/// The dither-breath loader (DESIGN.md §9): a framed square whose fill steps through the six levels
/// over 1.6 s. Under Reduce Motion it holds at 25 % beside the word "Working…". Nothing rotates.
struct DitherBreathLoader: View {
    @Environment(\.theme) private var theme
    var side: CGFloat = 20
    var label: String?

    var body: some View {
        let p = theme.palette
        HStack(spacing: Space.s) {
            Group {
                if theme.reduceMotion {
                    square(level: DitherBreath.held)
                } else {
                    TimelineView(.periodic(from: .now, by: DitherBreath.period / Double(DitherBreath.levels.count))) { tl in
                        square(level: DitherBreath.level(at: tl.date.timeIntervalSinceReferenceDate))
                    }
                }
            }
            .frame(width: side, height: side)
            if theme.reduceMotion || label != nil {
                Text(label ?? "Working…")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? "Working")
    }

    private func square(level: Double) -> some View {
        let p = theme.palette
        return DitherField(density: level, ink: p.textPrimary, cell: 2)
            .frame(width: side, height: side)
            .clipped()
            .overlay(Rectangle().stroke(p.textPrimary, lineWidth: theme.shape.hairline))
    }
}

/// A dither ramp along the dial's 270-degree sweep: density rises from `minDensity` to 1 with the
/// temperature, filling only up to `fraction`. Drawn in one Canvas path (one fill call). Same centre
/// line, radius and width as `DialArc`, so geometry and readability are unchanged.
struct DitherArcFill: View {
    var fraction: Double
    var radius: CGFloat
    var width: CGFloat
    var cell: CGFloat
    var ink: Color
    var minDensity: Double = 0.12

    var body: some View {
        let f: Double = Swift.min(Swift.max(fraction, 0), 1)
        let pad: CGFloat = width / 2 + cell
        Canvas { ctx, size in
            guard f > 0, size.width > 0, size.height > 0 else { return }
            let cx: CGFloat = size.width / 2, cy: CGFloat = size.height / 2
            let inner: CGFloat = radius - width / 2, outer: CGFloat = radius + width / 2
            let cols: Int = Int((size.width / cell).rounded(.up)), rows: Int = Int((size.height / cell).rounded(.up))
            var path = Path()
            for iy in 0..<rows {
                for ix in 0..<cols {
                    let x: CGFloat = (CGFloat(ix) + 0.5) * cell, y: CGFloat = (CGFloat(iy) + 0.5) * cell
                    let dx: CGFloat = x - cx, dy: CGFloat = y - cy
                    let dist: CGFloat = (dx * dx + dy * dy).squareRoot()
                    guard dist >= inner, dist <= outer else { continue }
                    var rel: Double = Double(atan2(dy, dx)) * 180 / Double.pi - DialArc.startDegrees
                    rel = rel.truncatingRemainder(dividingBy: 360)
                    if rel < 0 { rel += 360 }
                    guard rel <= DialArc.sweepDegrees * f else { continue }
                    let pos: Double = rel / DialArc.sweepDegrees
                    let density: Double = minDensity + (1 - minDensity) * pos
                    if Bayer.isInk(x: ix, y: iy, density: density) {
                        path.addRect(CGRect(x: CGFloat(ix) * cell, y: CGFloat(iy) * cell, width: cell, height: cell))
                    }
                }
            }
            ctx.fill(path, with: .color(ink))
        }
        .padding(-pad)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A dither ramp along a horizontal bar, density rising left to right (slider and gauge fills).
struct DitherBarFill: View {
    var cell: CGFloat
    var ink: Color
    var minDensity: Double = 0.12

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 0, size.height > 0 else { return }
            let cols: Int = Int((size.width / cell).rounded(.up)), rows: Int = Int((size.height / cell).rounded(.up))
            var path = Path()
            for iy in 0..<rows {
                for ix in 0..<cols {
                    let pos: Double = Double(ix) / Double(Swift.max(cols - 1, 1))
                    let density: Double = minDensity + (1 - minDensity) * pos
                    if Bayer.isInk(x: ix, y: iy, density: density) {
                        path.addRect(CGRect(x: CGFloat(ix) * cell, y: CGFloat(iy) * cell, width: cell, height: cell))
                    }
                }
            }
            ctx.fill(path, with: .color(ink))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Dissolve transition

/// Reveals its content pixel by pixel in Bayer-threshold order as `progress` runs 0 → 1; the same mask
/// in reverse is the exit. Animatable, so a stepped animation shows it in whole frames.
struct DitherDissolveEffect: ViewModifier, Animatable {
    var progress: Double
    var cell: CGFloat

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.mask {
            Canvas { ctx, size in
                if progress >= 1 {
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
                    return
                }
                guard progress > 0, size.width > 0, size.height > 0 else { return }
                let cols: Int = Int((size.width / cell).rounded(.up)), rows: Int = Int((size.height / cell).rounded(.up))
                var path = Path()
                for iy in 0..<rows {
                    for ix in 0..<cols where DitherDissolve.isRevealed(x: ix, y: iy, progress: progress) {
                        path.addRect(CGRect(x: CGFloat(ix) * cell, y: CGFloat(iy) * cell, width: cell, height: cell))
                    }
                }
                ctx.fill(path, with: .color(.black))
            }
        }
    }
}

extension AnyTransition {
    /// The signature transition: dither-dissolve in, the reverse out.
    static func ditherDissolve(cell: CGFloat = 4) -> AnyTransition {
        .modifier(active: DitherDissolveEffect(progress: 0, cell: cell),
                  identity: DitherDissolveEffect(progress: 1, cell: cell))
    }
}

/// Win burst for the plate theme (`CelebrationStyle.dissolve`): one inverted frame, then a ring of
/// Bayer dither that expands and thins out in whole 12 fps frames. Under Reduce Motion: a still frame
/// that fades in and out. Decorative; the caller sizes it.
struct DissolveBurst: View {
    @Environment(\.theme) private var theme
    var importance: CelebrationImportance
    @State private var start = Date()
    @State private var finished = false
    @State private var shown = false

    var body: some View {
        let ink: Color = theme.palette.accent
        let duration: Double = importance.duration
        ZStack {
            if theme.reduceMotion {
                Canvas { ctx, size in
                    DissolveBurst.draw(&ctx, size: size, progress: 0.4, ink: ink, reach: importance.reach)
                }
                .opacity(shown ? 1 : 0)
            } else if !finished {
                TimelineView(.periodic(from: start, by: 1.0 / 12)) { tl in
                    let t: Double = tl.date.timeIntervalSince(start) / duration
                    let p: Double = SteppedMotion(frames: Int(duration * 12), duration: duration).progress(at: tl.date.timeIntervalSince(start))
                    ZStack {
                        if t < 0.08 { Rectangle().fill(ink.opacity(0.35)) }   // one-frame inversion flash
                        Canvas { ctx, size in
                            DissolveBurst.draw(&ctx, size: size, progress: p, ink: ink, reach: importance.reach)
                        }
                    }
                }
            }
        }
        .task {
            start = Date()
            if theme.reduceMotion {
                withAnimation(.stepped(.instant)) { shown = true }
                try? await Task.sleep(for: .seconds(importance.duration))
                withAnimation(.stepped(.instant)) { shown = false }
            } else {
                try? await Task.sleep(for: .seconds(importance.duration))
                finished = true
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A thinning dither ring: the ring radius grows with progress, density falls from 0.9 to 0.
    static func draw(_ ctx: inout GraphicsContext, size: CGSize, progress: Double, ink: Color, reach: Double) {
        guard size.width > 0, size.height > 0, progress < 1 else { return }
        let cell: CGFloat = 3
        let cx: CGFloat = size.width / 2, cy: CGFloat = size.height * 0.5
        let maxR: CGFloat = Swift.min(size.width, size.height) * 0.5 * CGFloat(reach)
        let r: CGFloat = maxR * CGFloat(progress)
        let band: CGFloat = Swift.max(maxR * 0.22, cell * 2)
        let density: Double = 0.9 * (1 - progress)
        let cols: Int = Int((size.width / cell).rounded(.up)), rows: Int = Int((size.height / cell).rounded(.up))
        var path = Path()
        for iy in 0..<rows {
            for ix in 0..<cols {
                let x: CGFloat = (CGFloat(ix) + 0.5) * cell, y: CGFloat = (CGFloat(iy) + 0.5) * cell
                let dist: CGFloat = ((x - cx) * (x - cx) + (y - cy) * (y - cy)).squareRoot()
                guard abs(dist - r) <= band / 2 else { continue }
                if Bayer.isInk(x: ix, y: iy, density: density) {
                    path.addRect(CGRect(x: CGFloat(ix) * cell, y: CGFloat(iy) * cell, width: cell, height: cell))
                }
            }
        }
        ctx.fill(path, with: .color(ink))
    }
}

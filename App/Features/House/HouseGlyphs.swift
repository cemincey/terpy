import SwiftUI
import TerpyKit

/// Vector glyphs for Terp Slots (§6.5: drop, banger, swab, flame, diamond) and scratch-offs (adds jar
/// and dabber), drawn in the active theme's colours. Shape identifies the symbol; colour is extra.
enum HouseGlyphKind: String, Sendable, CaseIterable {
    case drop, banger, swab, flame, diamond, jar, dabber

    var name: String {
        switch self {
        case .drop: "Drop"
        case .banger: "Banger"
        case .swab: "Swab"
        case .flame: "Flame"
        case .diamond: "Diamond"
        case .jar: "Jar"
        case .dabber: "Dabber"
        }
    }
}

extension SlotSymbol {
    var houseGlyph: HouseGlyphKind {
        switch self {
        case .drop: .drop
        case .banger: .banger
        case .swab: .swab
        case .flame: .flame
        case .diamond: .diamond
        }
    }
}

extension ScratchSymbol {
    var houseGlyph: HouseGlyphKind {
        switch self {
        case .diamond: .diamond
        case .jar: .jar
        case .banger: .banger
        case .dabber: .dabber
        case .flame: .flame
        case .drop: .drop
        }
    }
}

/// One glyph. Decorative: the caller gives the cell its spoken name.
struct HouseGlyph: View {
    @Environment(\.theme) private var theme
    var kind: HouseGlyphKind
    var size: CGFloat = 44

    var body: some View {
        let p = theme.palette
        let line = Swift.max(2, size * 0.06)
        ZStack {
            GlyphShape(kind: kind, part: .body).fill(fill(p))
            GlyphShape(kind: kind, part: .body)
                .stroke(p.textPrimary, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
            GlyphShape(kind: kind, part: .detail)
                .stroke(detail(p), style: StrokeStyle(lineWidth: line * 0.8, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func fill(_ p: ThemePalette) -> Color {
        switch kind {
        case .drop: p.accent2
        case .banger: p.surfaceRaised
        case .swab: p.surfaceRaised
        case .flame: p.warning
        case .diamond: p.accent
        case .jar: p.accent2.opacity(0.7)
        case .dabber: p.surfaceRaised
        }
    }

    private func detail(_ p: ThemePalette) -> Color {
        switch kind {
        case .flame: theme.surface == .plate ? p.textPrimary : p.danger
        case .diamond: p.onAccent
        default: p.textPrimary
        }
    }
}

/// Glyph outlines in a unit square scaled to the frame.
struct GlyphShape: Shape {
    enum Part: Sendable { case body, detail }
    var kind: HouseGlyphKind
    var part: Part

    func path(in rect: CGRect) -> Path {
        let s = Swift.min(rect.width, rect.height)
        let ox = rect.midX - s / 2
        let oy = rect.midY - s / 2
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: ox + x * s, y: oy + y * s, width: w * s, height: h * s)
        }
        var p = Path()
        switch (kind, part) {
        case (.drop, .body):
            p.move(to: pt(0.5, 0.06))
            p.addCurve(to: pt(0.8, 0.64), control1: pt(0.58, 0.26), control2: pt(0.8, 0.42))
            p.addCurve(to: pt(0.5, 0.94), control1: pt(0.8, 0.81), control2: pt(0.67, 0.94))
            p.addCurve(to: pt(0.2, 0.64), control1: pt(0.33, 0.94), control2: pt(0.2, 0.81))
            p.addCurve(to: pt(0.5, 0.06), control1: pt(0.2, 0.42), control2: pt(0.42, 0.26))
            p.closeSubpath()
        case (.drop, .detail):
            p.move(to: pt(0.34, 0.66))
            p.addCurve(to: pt(0.44, 0.8), control1: pt(0.34, 0.73), control2: pt(0.38, 0.78))

        case (.flame, .body):
            p.move(to: pt(0.5, 0.04))
            p.addCurve(to: pt(0.84, 0.62), control1: pt(0.58, 0.24), control2: pt(0.84, 0.36))
            p.addCurve(to: pt(0.5, 0.96), control1: pt(0.84, 0.82), control2: pt(0.68, 0.96))
            p.addCurve(to: pt(0.16, 0.62), control1: pt(0.32, 0.96), control2: pt(0.16, 0.82))
            p.addCurve(to: pt(0.34, 0.32), control1: pt(0.16, 0.48), control2: pt(0.24, 0.38))
            p.addCurve(to: pt(0.42, 0.5), control1: pt(0.34, 0.42), control2: pt(0.37, 0.48))
            p.addCurve(to: pt(0.5, 0.04), control1: pt(0.52, 0.34), control2: pt(0.44, 0.18))
            p.closeSubpath()
        case (.flame, .detail):
            p.move(to: pt(0.5, 0.5))
            p.addCurve(to: pt(0.64, 0.76), control1: pt(0.56, 0.6), control2: pt(0.64, 0.66))
            p.addCurve(to: pt(0.36, 0.76), control1: pt(0.64, 0.9), control2: pt(0.36, 0.9))
            p.addCurve(to: pt(0.5, 0.5), control1: pt(0.36, 0.66), control2: pt(0.44, 0.6))

        case (.diamond, .body):
            p.move(to: pt(0.36, 0.14))
            p.addLine(to: pt(0.64, 0.14))
            p.addLine(to: pt(0.86, 0.38))
            p.addLine(to: pt(0.5, 0.9))
            p.addLine(to: pt(0.14, 0.38))
            p.closeSubpath()
        case (.diamond, .detail):
            p.move(to: pt(0.14, 0.38))
            p.addLine(to: pt(0.86, 0.38))
            p.move(to: pt(0.36, 0.14))
            p.addLine(to: pt(0.44, 0.38))
            p.addLine(to: pt(0.5, 0.9))
            p.move(to: pt(0.64, 0.14))
            p.addLine(to: pt(0.56, 0.38))
            p.addLine(to: pt(0.5, 0.9))

        case (.banger, .body):
            p.addRoundedRect(in: box(0.14, 0.34, 0.44, 0.52), cornerSize: CGSize(width: 0.1 * s, height: 0.1 * s))
            p.addRect(box(0.58, 0.54, 0.3, 0.1))
        case (.banger, .detail):
            p.addEllipse(in: box(0.14, 0.27, 0.44, 0.12))

        case (.swab, .body):
            p.addEllipse(in: box(0.1, 0.66, 0.22, 0.22))
            p.addEllipse(in: box(0.68, 0.12, 0.22, 0.22))
        case (.swab, .detail):
            p.move(to: pt(0.27, 0.73))
            p.addLine(to: pt(0.73, 0.27))

        case (.jar, .body):
            p.addRoundedRect(in: box(0.2, 0.3, 0.6, 0.6), cornerSize: CGSize(width: 0.12 * s, height: 0.12 * s))
            p.addRoundedRect(in: box(0.26, 0.12, 0.48, 0.16), cornerSize: CGSize(width: 0.04 * s, height: 0.04 * s))
        case (.jar, .detail):
            p.move(to: pt(0.3, 0.58))
            p.addLine(to: pt(0.7, 0.58))

        case (.dabber, .body):
            p.addRoundedRect(in: box(0.1, 0.72, 0.24, 0.12), cornerSize: CGSize(width: 0.05 * s, height: 0.05 * s))
            p.addEllipse(in: box(0.7, 0.1, 0.18, 0.14))
        case (.dabber, .detail):
            p.move(to: pt(0.3, 0.74))
            p.addLine(to: pt(0.74, 0.22))
        }
        return p
    }
}

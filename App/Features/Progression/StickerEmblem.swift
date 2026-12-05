import SwiftUI
import TerpyKit

/// Sticker emblems (§5.3): vector badges drawn in code, one outline per group, finished in the active
/// theme's style (glass rim, clay relief, or a Tagged outline with a hard offset). A hidden sticker that
/// isn't earned yet is a plain silhouette. State is never colour alone: locked and silhouette badges also
/// change glyph or carry a lock, and the screens say the state in words.
enum StickerEmblemState: Sendable { case earned, locked, silhouette }

/// One outline per sticker group.
struct EmblemShape: Shape {
    var group: StickerGroup

    func path(in rect: CGRect) -> Path {
        switch group {
        case .technique: return Self.scallop(in: rect, bumps: 12, depth: 0.07)
        case .faceoff: return Self.shield(in: rect)
        case .care: return Self.polygon(in: rect, sides: 6, rotation: -.pi / 2)
        case .cadence: return Path(ellipseIn: rect)
        case .collection: return Self.polygon(in: rect, sides: 4, rotation: -.pi / 4)
        }
    }

    private static func polygon(in rect: CGRect, sides: Int, rotation: CGFloat) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius: CGFloat = Swift.min(rect.width, rect.height) / 2
        for i in 0..<sides {
            let angle: CGFloat = rotation + CGFloat(i) * 2 * .pi / CGFloat(sides)
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private static func scallop(in rect: CGRect, bumps: Int, depth: CGFloat) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius: CGFloat = Swift.min(rect.width, rect.height) / 2
        let steps: Int = bumps * 10
        for i in 0...steps {
            let angle: CGFloat = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let dip: CGFloat = depth * (1 + cos(angle * CGFloat(bumps))) / 2
            let r: CGFloat = radius * (1 - dip)
            let point = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private static func shield(in rect: CGRect) -> Path {
        var path = Path()
        let w: CGFloat = rect.width
        let h: CGFloat = rect.height
        let x0: CGFloat = rect.minX
        let y0: CGFloat = rect.minY
        path.move(to: CGPoint(x: x0 + w * 0.5, y: y0))
        path.addLine(to: CGPoint(x: x0 + w * 0.94, y: y0 + h * 0.16))
        path.addLine(to: CGPoint(x: x0 + w * 0.94, y: y0 + h * 0.52))
        path.addQuadCurve(to: CGPoint(x: x0 + w * 0.5, y: y0 + h),
                          control: CGPoint(x: x0 + w * 0.9, y: y0 + h * 0.84))
        path.addQuadCurve(to: CGPoint(x: x0 + w * 0.06, y: y0 + h * 0.52),
                          control: CGPoint(x: x0 + w * 0.1, y: y0 + h * 0.84))
        path.addLine(to: CGPoint(x: x0 + w * 0.06, y: y0 + h * 0.16))
        path.closeSubpath()
        return path
    }
}

/// The glyph drawn in the middle of each emblem. SF Symbols are vectors too; an unknown id falls back to
/// its group's symbol.
enum StickerGlyphs {
    private static let byID: [String: String] = [
        "feather": "leaf.fill", "clockwork": "gearshape.fill", "on-the-dot": "scope",
        "low-and-slow": "tortoise.fill", "perfect-round": "star.fill", "glass-smooth": "drop.fill",
        "thermostat": "thermometer.medium", "zero-waste": "arrow.3.trianglepath", "ace-match": "bolt.fill",
        "quiet-match": "speaker.slash.fill",
        "first-blood": "flag.fill", "giant-killer": "mountain.2.fill", "clean-sweep": "sparkles",
        "comeback": "arrow.uturn.up", "tier-1-cleared": "1.circle.fill", "tier-2-cleared": "2.circle.fill",
        "tier-3-cleared": "3.circle.fill", "tier-4-cleared": "4.circle.fill", "lungs-of-steel": "lungs.fill",
        "dead-heat": "equal.circle.fill", "ghost-buster": "figure.walk.motion", "roster-run": "person.3.fill",
        "full-roster": "person.3.sequence.fill",
        "fresh-glass": "sparkle", "on-schedule": "calendar.badge.checkmark",
        "spare-parts": "wrench.and.screwdriver.fill", "long-haul": "hourglass", "fresh-part": "gearshape.fill",
        "daily-first": "sun.max.fill", "daily-7": "7.circle.fill", "daily-30": "30.circle.fill",
        "quest-first": "checklist", "quest-board-cleared": "checkmark.seal.fill",
        "quest-weeks-4": "square.grid.2x2.fill", "frost-saver": "snowflake", "level-10": "10.circle.fill",
        "level-25": "25.circle.fill", "level-50": "crown.fill",
        "first-cosmetic": "gift.fill", "full-set": "square.grid.3x3.fill", "every-theme": "paintpalette.fill",
        "collector": "tray.full.fill", "curator": "building.columns.fill", "rainbow": "rainbow",
        "dressed-up": "tshirt.fill"
    ]

    static func symbol(id: String, group: StickerGroup) -> String {
        if let s = byID[id] { return s }
        switch group {
        case .technique: return "target"
        case .faceoff: return "flag.fill"
        case .care: return "drop.fill"
        case .cadence: return "calendar"
        case .collection: return "gift.fill"
        }
    }
}

struct StickerEmblem: View {
    @Environment(\.theme) private var theme
    var id: String
    var group: StickerGroup
    var state: StickerEmblemState
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            base
            Image(systemName: glyph)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(glyphColor)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var glyph: String {
        state == .silhouette ? "questionmark" : StickerGlyphs.symbol(id: id, group: group)
    }

    private var glyphColor: Color {
        let p = theme.palette
        guard state == .earned else { return p.textSecondary }
        return theme.surface == .sticker ? p.onAccent : p.accentText
    }

    @ViewBuilder
    private var base: some View {
        if state == .earned {
            switch theme.surface {
            case .glass: glassBase
            case .clay: clayBase
            case .sticker: stickerBase
            case .plate: plateBase
            case .ruled: ruledBase
            }
        } else {
            quietBase
        }
    }

    private var glassBase: some View {
        let p = theme.palette
        let fill = LinearGradient(colors: [p.accent.opacity(0.38), p.accent2.opacity(0.16)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        return ZStack {
            EmblemShape(group: group).fill(fill)
            EmblemShape(group: group).stroke(p.accentText, lineWidth: 1.5)
        }
        .padding(Space.xs)
    }

    private var clayBase: some View {
        // Split up: one chained expression timed out the Swift type-checker in CI.
        let p = theme.palette
        let s: CGFloat = size
        let depthR: CGFloat = s * 0.06, depthX: CGFloat = s * 0.04, depthY: CGFloat = s * 0.05
        let liteR: CGFloat = s * 0.05, liteXY: CGFloat = -s * 0.03
        let pad: CGFloat = s * 0.06
        let rim: Color = p.accentText.opacity(0.55)
        let base = EmblemShape(group: group).fill(p.surfaceRaised)
        let outlined = base.overlay(EmblemShape(group: group).stroke(rim, lineWidth: 1))
        let deep = outlined.shadow(color: p.shadowDepth, radius: depthR, x: depthX, y: depthY)
        return deep
            .shadow(color: p.shadowHighlight, radius: liteR, x: liteXY, y: liteXY)
            .padding(pad)
    }

    private var stickerBase: some View {
        let p = theme.palette
        let offset: CGFloat = size * 0.055
        return ZStack {
            EmblemShape(group: group).fill(p.textPrimary).offset(x: offset, y: offset)
            EmblemShape(group: group).fill(p.accent)
            EmblemShape(group: group).stroke(p.textPrimary, lineWidth: 3)
        }
        .padding(size * 0.06)
    }

    /// Plate theme: the emblem as a hairline figure on the ink well, no fill gradient and no shadow.
    private var plateBase: some View {
        let p = theme.palette
        return ZStack {
            EmblemShape(group: group).fill(p.surface)
            EmblemShape(group: group).stroke(p.textPrimary, lineWidth: theme.shape.hairline)
        }
        .padding(Space.xs)
    }

    /// Vellum: a stamped ink figure on the raised page.
    private var ruledBase: some View {
        let p = theme.palette
        return ZStack {
            EmblemShape(group: group).fill(p.surfaceRaised)
            EmblemShape(group: group).stroke(p.accentText, lineWidth: 1.5)
        }
        .padding(Space.xs)
    }

    /// Locked and silhouette badges: same outline, flat and quiet. Silhouettes have a dashed edge.
    private var quietBase: some View {
        let p = theme.palette
        let dash: [CGFloat] = state == .silhouette ? [4, 3] : []
        return ZStack {
            EmblemShape(group: group).fill(p.track)
            EmblemShape(group: group).stroke(p.stroke, style: StrokeStyle(lineWidth: 1.5, dash: dash))
        }
        .padding(Space.xs)
    }
}

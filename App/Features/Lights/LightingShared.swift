import SwiftUI
import TerpyKit
import UIKit

// Shared pieces for the Lights screen: colour names, descriptions, the gradient strip and the
// LightColor <-> Color bridge. No hard-coded theme colours: the only literal colours are device LED
// swatches (data).

/// Spoken names for light colours, so VoiceOver says "Orange", not "#ff8a3d".
enum LightColorName {
    static func name(_ c: LightColor) -> String {
        let hsv = c.hsv
        if hsv.v < 0.12 { return "Black" }
        if hsv.s < 0.12 { return hsv.v > 0.85 ? "White" : (hsv.v > 0.45 ? "Gray" : "Dark gray") }
        let base: String
        switch hsv.h {
        case ..<15: base = "Red"
        case ..<40: base = "Orange"
        case ..<65: base = "Yellow"
        case ..<165: base = "Green"
        case ..<200: base = "Cyan"
        case ..<255: base = "Blue"
        case ..<290: base = "Violet"
        case ..<340: base = "Pink"
        default: base = "Red"
        }
        if hsv.v < 0.5 { return "Dark " + base.lowercased() }
        if hsv.s < 0.45 { return "Pale " + base.lowercased() }
        return base
    }

    static func name(_ colors: [LightColor]) -> String {
        guard let first = colors.first else { return "No colour" }
        return colors.count == 1 ? name(first) : "\(name(first)) gradient of \(colors.count) colours"
    }
}

/// A capsule showing a palette left to right (a still preview; no animation).
struct LightingGradientStrip: View {
    @Environment(\.theme) private var theme
    var colors: [LightColor]

    var body: some View {
        let cs = colors.isEmpty ? [theme.palette.track] : colors.map(\.color)
        Group {
            if theme.surface == .plate {
                HStack(spacing: 0) {
                    ForEach(cs.indices, id: \.self) { i in Rectangle().fill(cs[i]) }
                }
                .overlay(Rectangle().stroke(theme.palette.textSecondary, lineWidth: theme.shape.hairline))
            } else {
                theme.featureCapsule
                    .fill(LinearGradient(colors: cs.count == 1 ? [cs[0], cs[0]] : cs, startPoint: .leading, endPoint: .trailing))
            }
        }
        .accessibilityHidden(true)
    }
}

enum LightingDescriptions {
    static func colors(_ e: LightingEffect?) -> [LightColor] { e?.colors ?? [] }

    static func summary(_ e: LightingEffect?, phase: LightingPhase, fallback: LightingEffect?) -> String {
        switch e {
        case .solid(let c, let inhale): return (c.count == 1 ? "Still color" : "Still gradient, \(c.count) colors") + (inhale ? " · inhale glow" : "")
        case .mood(let m): return "\(m.mood.displayName) mood · tempo \(Int((m.tempo * 100).rounded()))%"
        case .legacy(_, let mode): return "\(mode.displayName) (legacy)"
        case .off: return "Off"
        case nil:
            if phase == .idle { return "Leave the device's lighting alone" }
            return fallback == nil ? "Same as idle (nothing set)" : "Same as idle"
        }
    }
}

extension LightColor {
    var color: Color { Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }

    /// From a SwiftUI color, clamped to 8-bit sRGB.
    init(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(clamping: Double(r) * 255, Double(g) * 255, Double(b) * 255)
    }
}

extension Array {
    /// nil instead of a crash for an out-of-range index.
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Which collapsed section a Lights write came from (so its result shows there).
enum LightsSection: String, Hashable, CaseIterable {
    case looks, motion, autoOff, phases, presets, writes

    var title: String {
        switch self {
        case .looks: "Looks"
        case .motion: "Motion"
        case .autoOff: "Auto-off and sunset fade"
        case .phases: "Per-phase lighting"
        case .presets: "Presets and profile color"
        case .writes: "Last writes"
        }
    }
}

/// The result of the last Lights write (or its error), shown inside the section whose control caused it.
struct LightingResultNote: View {
    var store: LightingStore
    var section: LightsSection
    var touched: LightsSection?

    var body: some View {
        if touched == section {
            if let error = store.error {
                TNote(error, tone: .error) { store.error = nil }
            } else if let note = store.note {
                TNote(note, tone: .info)
            }
        }
    }
}

/// A collapsed-by-default section: one 44 pt header row, content only when open. Quiet on purpose.
struct LightsDisclosure<Content: View>: View {
    @Environment(\.theme) private var theme
    var section: LightsSection
    var summary: String?
    @Binding var expanded: Set<LightsSection>
    @ViewBuilder var content: () -> Content

    var body: some View {
        let p = theme.palette
        let open = expanded.contains(section)
        TCard {
            Button {
                let change = { if open { expanded.remove(section) } else { expanded.insert(section) } }
                if theme.reduceMotion { change() } else { withAnimation(theme.motion.ease(0.2), change) }
            } label: {
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(section.title)
                            .font(theme.type.headline)
                            .foregroundStyle(p.textPrimary)
                        if let summary, !open {
                            Text(summary)
                                .font(theme.type.caption)
                                .foregroundStyle(p.textSecondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(theme.type.body.weight(theme.symbolWeight))
                        .foregroundStyle(p.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(TTapStyle())
            .accessibilityLabel(section.title)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityHint(open ? "Double tap to collapse" : "Double tap to expand")
            .accessibilityAddTraits(.isHeader)
            if open { content() }
        }
    }
}

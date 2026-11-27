import SwiftUI

/// The one loader. Every theme but the dither one gets the system `ProgressView` exactly as before;
/// the dither theme gets the dither-breath square (nothing rotates, DESIGN.md §9).
struct TLoader: View {
    @Environment(\.theme) private var theme
    /// Visible text beside the loader (also its VoiceOver label); nil = none.
    var label: String?
    var small = false
    /// Tint the system spinner with the accent text colour (what several call sites did).
    var tinted = false

    init(_ label: String? = nil, small: Bool = false, tinted: Bool = false) {
        self.label = label
        self.small = small
        self.tinted = tinted
    }

    var body: some View {
        switch theme.loader {
        case .system:
            system
        case .ditherBreath:
            DitherBreathLoader(side: small ? 14 : 20, label: label)
        }
    }

    @ViewBuilder private var system: some View {
        if small {
            indicator.controlSize(.small)
        } else {
            indicator
        }
    }

    @ViewBuilder private var indicator: some View {
        if tinted {
            spinner.tint(theme.palette.accentText)
        } else {
            spinner
        }
    }

    @ViewBuilder private var spinner: some View {
        if let label { ProgressView(label) } else { ProgressView() }
    }
}

/// A state glyph beside plain text (DESIGN.md §8.2). The glyph is a template vector asset from the
/// theme's `GlyphSet`; themes without one show the SF Symbol the caller gave. Always decorative: the
/// text next to it carries the state.
struct StateGlyphView: View {
    @Environment(\.theme) private var theme
    var glyph: StateGlyph
    /// SF Symbol used when the theme has no glyph set.
    var fallbackSymbol: String?
    @ScaledMetric(relativeTo: .caption) private var side: CGFloat = 14

    var body: some View {
        if let name = theme.glyphs?.asset(for: glyph) {
            Image(name)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: side, height: side)
                .accessibilityHidden(true)
        } else if let fallbackSymbol {
            Image(systemName: fallbackSymbol)
                .font(.caption.weight(theme.symbolWeight))
                .accessibilityHidden(true)
        }
    }
}

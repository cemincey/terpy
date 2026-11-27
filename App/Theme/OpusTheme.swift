import SwiftUI
import TerpyKit

extension Theme {
    /// The structural half of Alchemy (v2 R3): a duotone plate theme built from one OPUS MAGNUM palette,
    /// using only the engine tokens: plate surfaces, stepped motion, dither heat fill and loader, segmented
    /// meters, a dissolve reveal and celebration, the CRT overlay, and tints of one ink. There is no
    /// `if theme == .alchemy` anywhere in a feature view; every behaviour below is a token.
    ///
    /// Not yet selectable: R4 adds the `ThemeID`, the three typefaces, the glyph assets, the dial design,
    /// the copy and the per-screen modes on top of this, so this factory deliberately has system
    /// monospaced type and no glyph set.
    ///
    /// Light mode is Albedo (`OpusPalette.isLight`); dark palettes are chosen through `variant` (D3).
    @MainActor
    static func opus(id: ThemeID, _ ctx: ThemeContext, palette opus: OpusPalette) -> Theme {
        func c(_ hex: UInt32) -> Color { Color(hex: hex) }
        let base: Color = c(opus.base)
        let ink: Color = c(opus.ink)
        let ink72: Color = c(opus.tint(72))
        let more: Bool = ctx.increaseContrast
        let palette = ThemePalette(
            background: base,
            backgroundAlt: c(opus.tint(6)),
            surface: c(opus.tint(6)),
            surfaceRaised: c(opus.tint(12)),
            textPrimary: ink,
            // Increase Contrast promotes ink-72 text to full ink (DESIGN.md §12).
            textSecondary: more ? ink : ink72,
            accent: ink,
            accentText: ink,
            onAccent: base,
            accent2: ink72,
            heatStops: [c(opus.tint(24)), c(opus.tint(48)), ink72, ink],
            // success and warning are ink plus a glyph and text, never new hues (DESIGN.md §3.1).
            success: ink,
            warning: ink,
            danger: c(opus.alarm),
            stroke: more ? ink : c(opus.tint(24)),
            shadowHighlight: Color.clear,
            shadowDepth: Color.clear,
            track: c(opus.tint(12))
        )
        let variants: [ThemeVariant] = OpusPalette.all.filter { !$0.isLight }.map {
            ThemeVariant(id: $0.name, name: $0.name, meaning: $0.meaning, swatchBase: $0.base, swatchInk: $0.ink)
        }
        return Theme(
            id: id, isDark: !opus.isLight, palette: palette,
            type: ThemeTypography.system(heading: .monospaced, celebration: .monospaced, text: .monospaced),
            shape: ThemeShape(cardRadius: 0, controlRadius: 0, hairline: 1, outline: 1,
                              hardOffset: 0, clayOffset: 0, clayBlur: 0),
            motion: ThemeMotion(response: 0.2, damping: 1, reduceMotion: ctx.reduceMotion, stepped: .fast),
            surface: .plate, haptic: .physical, symbolWeight: .regular, appIconName: nil,
            decorated: false,
            supportsLight: true,
            ambient: .none,
            glow: nil,
            backdrop: .crt,
            celebration: .dissolve,
            widget: WidgetPalette(background: opus.base, text: opus.ink, accent: opus.ink, accent2: opus.tint(72)),
            reduceTransparency: ctx.reduceTransparency,
            increaseContrast: ctx.increaseContrast, reduceMotion: ctx.reduceMotion, context: ctx,
            plate: PlateStyle(),
            crt: CRTStyle(),
            segmented: SegmentedStyle(),
            heatFill: .dither(cell: 2),
            loader: .ditherBreath,
            reveal: .dissolve,
            variants: variants,
            variantID: opus.name
        )
    }

    /// The OPUS palette a context selects: Albedo in light mode, otherwise the chosen variant
    /// (Citrinitas, the heat palette, by default; an unknown id falls back to it).
    static func opusPalette(for ctx: ThemeContext) -> OpusPalette {
        if !ctx.dark { return .albedo }
        if let v = ctx.variant, let p = OpusPalette.named(v), !p.isLight { return p }
        return .citrinitas
    }
}

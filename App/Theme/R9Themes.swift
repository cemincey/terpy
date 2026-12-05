import SwiftUI

// R9 themes. Three structural additions, not three palettes: a 1-bit dither instrument (Signal),
// a stamped industrial panel (Foundry) and a paper field notebook (Vellum). Everything they do is
// expressed through the existing token engine — `surface`, `plate`, `segmented`, `heatFill`,
// `loader`, `reveal`, `backdrop`, `motion` — so no feature view ever checks a theme id.
//
// Contrast (computed, WCAG 2.1, ink on the card surface):
//   Signal   ink 17.7:1 · secondary 8.1:1 · accent text 17.7:1 · danger 6.3:1
//   Foundry  ink 12.4:1 · secondary 6.5:1 · accent text 6.6:1 · danger 5.3:1
//   Vellum   light ink 16.2:1 · secondary 7.0:1 · accent text 8.3:1 · danger 6.9:1
//            dark  ink 13.4:1 · secondary 7.1:1 · accent text 5.9:1 · danger 5.1:1

extension Theme {
    // MARK: Signal — a 1-bit instrument on a black field (dark only)
    @MainActor
    static func signal(_ ctx: ThemeContext) -> Theme {
        var c = ctx
        c.dark = true   // dark-only: the whole point is one ink on black
        let ink = Color(hex: 0xF5F5F5)
        let palette = ThemePalette(
            background: Color(hex: 0x050505),
            backgroundAlt: Color(hex: 0x0B0B0B),
            surface: Color(hex: 0x0E0E0E),
            surfaceRaised: Color(hex: 0x161616),
            textPrimary: ink,
            textSecondary: Color(hex: 0xA8A8A8),
            accent: ink,
            accentText: ink,
            onAccent: Color(hex: 0x050505),
            accent2: Color(hex: 0x7A7A7A),
            // A monochrome ramp: the dial dithers rather than tinting.
            heatStops: [Color(hex: 0xF5F5F5), Color(hex: 0xBDBDBD), Color(hex: 0x7A7A7A)],
            success: Color(hex: 0x7BE0A3),
            warning: Color(hex: 0xFFD166),
            danger: Color(hex: 0xFF5A4E),
            stroke: Color(hex: 0x2A2A2A),
            shadowHighlight: .clear,
            shadowDepth: .clear,
            track: Color(hex: 0x1C1C1C)
        )
        return Theme(
            id: .signal, isDark: true, palette: palette, type: .signalType(),
            shape: ThemeShape(cardRadius: 0, controlRadius: 0, hairline: 1, outline: 1,
                              hardOffset: 0, clayOffset: 0, clayBlur: 0),
            // Eight visible frames; state changes are cuts, never springs.
            motion: ThemeMotion(response: 0.2, damping: 1, reduceMotion: c.reduceMotion, stepped: .fast),
            surface: .plate, haptic: .snappy, symbolWeight: .regular, appIconName: nil,
            decorated: false,
            supportsLight: false,
            ambient: .none,
            glow: nil,
            backdrop: .field,
            celebration: .dissolve,
            widget: WidgetPalette(background: 0x050505, text: 0xF5F5F5, accent: 0xF5F5F5,
                                  accent2: 0x7A7A7A, plateStyle: true, alarm: 0xFF5A4E,
                                  face: .mono, marks: true, rules: false),
            reduceTransparency: c.reduceTransparency,
            increaseContrast: c.increaseContrast, reduceMotion: c.reduceMotion, context: c,
            plate: PlateStyle(markLength: 8, markOffset: 3, ruleGap: 2, doubleRuleInRitual: false),
            segmented: SegmentedStyle(),
            heatFill: .dither(cell: 2),
            loader: .ditherBreath,
            reveal: .dissolve,
            locksDuotone: true
        )
    }

    // MARK: Foundry — stamped steel and safety orange (dark only)
    static func foundry(_ ctx: ThemeContext) -> Theme {
        var c = ctx
        c.dark = true
        let orange = Color(hex: 0xE4552B)
        let palette = ThemePalette(
            background: Color(hex: 0x1A1A18),
            backgroundAlt: Color(hex: 0x20201D),
            surface: Color(hex: 0x262622),
            surfaceRaised: Color(hex: 0x30302B),
            textPrimary: Color(hex: 0xEDE8DC),
            textSecondary: Color(hex: 0xB0A99A),
            accent: orange,
            accentText: Color(hex: 0xFF8A63),   // orange fails as text on the panel
            onAccent: Color(hex: 0x1A1A18),
            accent2: Color(hex: 0xC9B458),
            heatStops: [Color(hex: 0x8C8C7A), Color(hex: 0xC9B458), orange, Color(hex: 0xD9483B)],
            success: Color(hex: 0x7FA36B),
            warning: Color(hex: 0xE0A63C),
            danger: Color(hex: 0xEC7668),
            stroke: Color(hex: 0x4A463C),
            shadowHighlight: .clear,
            shadowDepth: .clear,
            track: Color(hex: 0x33332D)
        )
        return Theme(
            id: .foundry, isDark: true, palette: palette, type: .foundryType(),
            // A stamped panel: 2 pt rules, 2 pt corners, no capsules, no glow.
            shape: ThemeShape(cardRadius: 2, controlRadius: 2, hairline: 2, outline: 2,
                              hardOffset: 0, clayOffset: 0, clayBlur: 0),
            motion: ThemeMotion(response: 0.2, damping: 1, reduceMotion: c.reduceMotion),
            surface: .plate, haptic: .physical, symbolWeight: .bold, appIconName: nil,
            decorated: false,
            supportsLight: false,
            ambient: .none,
            glow: nil,
            backdrop: .foundry,
            celebration: .embers,
            widget: WidgetPalette(background: 0x1A1A18, text: 0xEDE8DC, accent: 0xFF8A63,
                                  accent2: 0xC9B458, plateStyle: true, alarm: 0xEC7668,
                                  face: .condensed, marks: false, rules: false),
            reduceTransparency: c.reduceTransparency,
            increaseContrast: c.increaseContrast, reduceMotion: c.reduceMotion, context: c,
            plate: PlateStyle(markLength: 0, markOffset: 0, ruleGap: 2, doubleRuleInRitual: false),
            heatFill: .gradient,
            reveal: .fade
        )
    }

    // MARK: Vellum — paper and ink field notes (light + dark)
    static func vellum(_ ctx: ThemeContext) -> Theme {
        let dark = ctx.dark
        let palette = ThemePalette(
            background: dark ? Color(hex: 0x17150F) : Color(hex: 0xF3EEE3),
            backgroundAlt: dark ? Color(hex: 0x1E1B14) : Color(hex: 0xEAE4D6),
            surface: dark ? Color(hex: 0x211E16) : Color(hex: 0xFBF7EC),
            surfaceRaised: dark ? Color(hex: 0x2A261C) : Color(hex: 0xF6F0E2),
            textPrimary: dark ? Color(hex: 0xEDE6D6) : Color(hex: 0x1C1A16),
            textSecondary: dark ? Color(hex: 0xB3A992) : Color(hex: 0x5A5448),
            accent: dark ? Color(hex: 0xD9564A) : Color(hex: 0x9E2B25),
            accentText: dark ? Color(hex: 0xE8796E) : Color(hex: 0x8A241F),
            onAccent: dark ? Color(hex: 0x17150F) : Color(hex: 0xFBF7EC),
            accent2: dark ? Color(hex: 0x8FA58F) : Color(hex: 0x6B7F6E),
            heatStops: [Color(hex: 0x6B7F6E), Color(hex: 0xB08D57), Color(hex: 0x9E2B25)],
            success: dark ? Color(hex: 0x7FA36B) : Color(hex: 0x3F6B4A),
            warning: dark ? Color(hex: 0xE0A63C) : Color(hex: 0x8A6A1F),
            danger: dark ? Color(hex: 0xE06A5C) : Color(hex: 0x9E2B25),
            stroke: dark ? Color(hex: 0x3A3428) : Color(hex: 0xD6CDBB),
            shadowHighlight: .clear,
            shadowDepth: .clear,
            track: dark ? Color(hex: 0x2A261C) : Color(hex: 0xE3DACA)
        )
        return Theme(
            id: .vellum, isDark: dark, palette: palette,
            type: ThemeTypography.system(heading: .serif, celebration: .serif),
            shape: ThemeShape(cardRadius: 3, controlRadius: 4, hairline: 1, outline: 1,
                              hardOffset: 0, clayOffset: 0, clayBlur: 0),
            motion: ThemeMotion(response: 0.4, damping: 0.9, reduceMotion: ctx.reduceMotion),
            surface: .ruled, haptic: .soft, symbolWeight: .light, appIconName: nil,
            decorated: false,
            supportsLight: true,
            ambient: .none,
            glow: nil,
            backdrop: .paper,
            celebration: .leaves,
            widget: WidgetPalette(background: 0x17150F, text: 0xEDE6D6, accent: 0xE8796E,
                                  accent2: 0x8FA58F, plateStyle: true, alarm: 0xE06A5C,
                                  face: .serif, marks: false, rules: true),
            reduceTransparency: ctx.reduceTransparency,
            increaseContrast: ctx.increaseContrast, reduceMotion: ctx.reduceMotion, context: ctx,
            locksDuotone: true
        )
    }
}

private extension ThemeTypography {
    /// Signal: one monospaced voice, tabular numerals, no serif or rounded faces anywhere.
    static func signalType() -> ThemeTypography {
        ThemeTypography(
            display: .system(.largeTitle, design: .monospaced, weight: .bold),
            celebration: .system(size: 56, weight: .bold, design: .monospaced),
            title: .system(.title2, design: .monospaced, weight: .semibold),
            headline: .system(.headline, design: .monospaced, weight: .semibold),
            body: .system(.body, design: .monospaced),
            callout: .system(.callout, design: .monospaced),
            caption: .system(.caption, design: .monospaced),
            label: .system(.body, design: .monospaced, weight: .semibold),
            numeralsHero: Font.system(size: 64, weight: .semibold, design: .monospaced).monospacedDigit(),
            numerals: Font.system(.title2, design: .monospaced, weight: .semibold).monospacedDigit(),
            numeralsSmall: Font.system(.subheadline, design: .monospaced, weight: .semibold).monospacedDigit()
        )
    }

    /// Foundry: condensed heavy headings over SF Pro body, tabular condensed numerals.
    static func foundryType() -> ThemeTypography {
        ThemeTypography(
            display: .system(.largeTitle, design: .default, weight: .heavy).width(.condensed),
            celebration: .system(size: 56, weight: .heavy, design: .default).width(.condensed),
            title: .system(.title2, design: .default, weight: .heavy).width(.condensed),
            headline: .system(.headline, design: .default, weight: .bold),
            body: .system(.body),
            callout: .system(.callout),
            caption: .system(.caption),
            label: .system(.body, weight: .bold),
            numeralsHero: Font.system(size: 64, weight: .heavy, design: .default).width(.condensed).monospacedDigit(),
            numerals: Font.system(.title2, design: .default, weight: .bold).width(.condensed).monospacedDigit(),
            numeralsSmall: Font.system(.subheadline, design: .default, weight: .bold).width(.condensed).monospacedDigit()
        )
    }
}

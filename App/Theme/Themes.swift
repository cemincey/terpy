import SwiftUI

// The three themes (§8.2–8.4). Values mirror docs/THEMES.md — change both together.
// Every text/background pair below was checked at ≥ 4.5:1 (see docs/THEMES.md).

extension Theme {
    // MARK: Glassware (default)
    static func glassware(_ ctx: ThemeContext) -> Theme {
        let dark = ctx.dark
        let ember = Color(hex: 0xFF8A3D)
        let palette = ThemePalette(
            background: dark ? Color(hex: 0x0B0E12) : Color(hex: 0xEEF2F5),
            backgroundAlt: dark ? Color(hex: 0x10151B) : Color(hex: 0xE3E9EE),
            surface: dark ? Color(hex: 0x161B22) : Color(hex: 0xFFFFFF),
            surfaceRaised: dark ? Color(hex: 0x1E252E) : Color(hex: 0xF6F8FA),
            textPrimary: dark ? Color(hex: 0xF2F5F7) : Color(hex: 0x0E1419),
            textSecondary: dark ? Color(hex: 0xA7B3BF) : Color(hex: 0x4A5763),
            accent: ember,
            accentText: dark ? ember : Color(hex: 0xB04A0C),
            onAccent: Color(hex: 0x1A0E05),
            accent2: dark ? Color(hex: 0x7FE3FF) : Color(hex: 0x0B6F8A),
            heatStops: [Color(hex: 0x7FE3FF), Color(hex: 0xFFC46B), ember, Color(hex: 0xFF4D2E)],
            success: dark ? Color(hex: 0x5BE49B) : Color(hex: 0x17804A),
            warning: dark ? Color(hex: 0xFFC857) : Color(hex: 0x8A5A00),
            danger: dark ? Color(hex: 0xFF6B6B) : Color(hex: 0xB42318),
            stroke: dark ? Color.white.opacity(ctx.increaseContrast ? 0.45 : 0.18)
                         : Color.black.opacity(ctx.increaseContrast ? 0.45 : 0.10),
            shadowHighlight: .clear,
            shadowDepth: Color.black.opacity(dark ? 0.35 : 0.08),
            track: dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08)
        )
        let numeralsHero = Font.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit()
        let type = ThemeTypography(
            display: .system(.largeTitle, design: .default, weight: .bold),
            celebration: .system(size: 56, weight: .heavy, design: .rounded),
            title: .system(.title2, design: .default, weight: .semibold),
            headline: .system(.headline),
            body: .system(.body),
            callout: .system(.callout),
            caption: .system(.caption),
            label: .system(.body, design: .default, weight: .semibold),
            numeralsHero: numeralsHero,
            numerals: .system(.title2, design: .rounded, weight: .semibold).monospacedDigit(),
            numeralsSmall: .system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit()
        )
        return Theme(
            id: .glassware, isDark: dark, palette: palette, type: type,
            shape: ThemeShape(cardRadius: 24, controlRadius: 16, hairline: 1, outline: 1,
                              hardOffset: 0, clayOffset: 0, clayBlur: 0),
            motion: ThemeMotion(response: 0.35, damping: 0.8, reduceMotion: ctx.reduceMotion),
            surface: .glass, haptic: .soft, symbolWeight: .regular, appIconName: nil,
            decorated: false, reduceTransparency: ctx.reduceTransparency,
            increaseContrast: ctx.increaseContrast, reduceMotion: ctx.reduceMotion, context: ctx
        )
    }

    // MARK: Soft Clay (neumorphism)
    static func softClay(_ ctx: ThemeContext) -> Theme {
        let dark = ctx.dark
        let kiln = dark ? Color(hex: 0xFF7D45) : Color(hex: 0xE86A33)
        let palette = ThemePalette(
            background: dark ? Color(hex: 0x26282C) : Color(hex: 0xE6E1DA),
            backgroundAlt: dark ? Color(hex: 0x26282C) : Color(hex: 0xE6E1DA),
            surface: dark ? Color(hex: 0x26282C) : Color(hex: 0xE6E1DA),
            surfaceRaised: dark ? Color(hex: 0x2B2D32) : Color(hex: 0xEAE5DF),
            textPrimary: dark ? Color(hex: 0xECE7E1) : Color(hex: 0x2B2724),
            textSecondary: dark ? Color(hex: 0xB4ADA5) : Color(hex: 0x5E5750),
            accent: kiln,
            // Kiln Orange fails 4.5:1 as text on light clay (2.5:1); a deeper firing of the same
            // hue is used for accent *text* only. Fills keep the spec value.
            accentText: dark ? kiln : Color(hex: 0x9E3F16),
            onAccent: dark ? Color(hex: 0x1E1A17) : Color(hex: 0x2B2724),
            accent2: kiln,
            heatStops: dark ? [Color(hex: 0xB4ADA5), Color(hex: 0xFFB08A), kiln]
                            : [Color(hex: 0xA39B90), Color(hex: 0xF0A07A), kiln],
            success: dark ? Color(hex: 0x7FD49B) : Color(hex: 0x2E6B44),
            warning: dark ? Color(hex: 0xF2C26B) : Color(hex: 0x7A5200),
            danger: dark ? Color(hex: 0xFF8A80) : Color(hex: 0xA3271C),
            stroke: ctx.increaseContrast ? (dark ? Color(hex: 0x8A847D) : Color(hex: 0x6E665E))
                                         : .clear,
            shadowHighlight: dark ? Color(hex: 0x34373C) : Color.white.opacity(0.7),
            shadowDepth: dark ? Color(hex: 0x151618) : Color(hex: 0xA39B90, opacity: 0.55),
            track: dark ? Color(hex: 0x1E2023) : Color(hex: 0xD8D2CA)
        )
        let type = ThemeTypography(
            display: .system(.largeTitle, design: .rounded, weight: .bold),
            celebration: .system(size: 56, weight: .heavy, design: .rounded),
            title: .system(.title2, design: .rounded, weight: .semibold),
            headline: .system(.headline, design: .rounded),
            body: .system(.body, design: .rounded),
            callout: .system(.callout, design: .rounded),
            caption: .system(.caption, design: .rounded),
            label: .system(.body, design: .rounded, weight: .semibold),
            numeralsHero: .system(size: 60, weight: .semibold, design: .rounded).monospacedDigit(),
            numerals: .system(.title2, design: .rounded, weight: .semibold).monospacedDigit(),
            numeralsSmall: .system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit()
        )
        return Theme(
            id: .softClay, isDark: dark, palette: palette, type: type,
            shape: ThemeShape(cardRadius: 28, controlRadius: 20, hairline: 1, outline: 2,
                              hardOffset: 0, clayOffset: 6, clayBlur: 12),
            motion: ThemeMotion(response: 0.45, damping: 0.85, reduceMotion: ctx.reduceMotion),
            surface: .clay, haptic: .physical, symbolWeight: .medium, appIconName: nil,
            decorated: false, reduceTransparency: ctx.reduceTransparency,
            increaseContrast: ctx.increaseContrast, reduceMotion: ctx.reduceMotion, context: ctx
        )
    }

    // MARK: Tagged (dark only)
    @MainActor
    static func tagged(_ ctx: ThemeContext) -> Theme {
        let dt = ctx.dynamicType
        let acid = Color(hex: 0xB6FF3B)
        let pink = Color(hex: 0xFF3DA5)
        let palette = ThemePalette(
            background: Color(hex: 0x101010),
            backgroundAlt: Color(hex: 0x161616),
            surface: Color(hex: 0x1C1C1C),
            surfaceRaised: Color(hex: 0x262626),
            textPrimary: Color(hex: 0xF4F1EA),
            textSecondary: Color(hex: 0xB9B4AA),
            accent: acid,
            accentText: acid,
            onAccent: Color(hex: 0x101010),
            accent2: pink,
            heatStops: [Color(hex: 0x2EE6FF), acid, Color(hex: 0xFF7A1A), pink],
            success: acid,
            warning: Color(hex: 0xFF7A1A),
            danger: pink,
            stroke: Color(hex: 0xF4F1EA),
            shadowHighlight: .clear,
            shadowDepth: acid,
            track: Color(hex: 0x2E2E2E)
        )
        let type = ThemeTypography(
            display: TerpyFonts.display(38, relativeTo: .largeTitle, dt),
            celebration: TerpyFonts.display(64, relativeTo: .largeTitle, dt),
            title: TerpyFonts.grotesk(22, weight: 700, relativeTo: .title2, dt),
            headline: TerpyFonts.grotesk(17, weight: 650, relativeTo: .headline, dt),
            body: TerpyFonts.grotesk(17, weight: 450, relativeTo: .body, dt),
            callout: TerpyFonts.grotesk(16, weight: 450, relativeTo: .callout, dt),
            caption: TerpyFonts.grotesk(12.5, weight: 500, relativeTo: .caption1, dt),
            label: TerpyFonts.grotesk(17, weight: 700, relativeTo: .body, dt),
            numeralsHero: TerpyFonts.grotesk(62, weight: 700, relativeTo: .largeTitle, .large, monospacedDigits: true),
            numerals: TerpyFonts.grotesk(22, weight: 700, relativeTo: .title2, dt, monospacedDigits: true),
            numeralsSmall: TerpyFonts.grotesk(15, weight: 650, relativeTo: .subheadline, dt, monospacedDigits: true)
        )
        return Theme(
            id: .tagged, isDark: true, palette: palette, type: type,
            shape: ThemeShape(cardRadius: 14, controlRadius: 12, hairline: 1, outline: 3,
                              hardOffset: 6, clayOffset: 0, clayBlur: 0),
            motion: ThemeMotion(response: 0.25, damping: 0.7, reduceMotion: ctx.reduceMotion),
            surface: .sticker, haptic: .snappy, symbolWeight: .heavy, appIconName: nil,
            decorated: true, reduceTransparency: ctx.reduceTransparency,
            increaseContrast: ctx.increaseContrast, reduceMotion: ctx.reduceMotion, context: ctx
        )
    }
}

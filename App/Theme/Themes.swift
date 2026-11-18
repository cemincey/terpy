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
        let type = ThemeTypography.system()
        // 3×3 mesh, row-major (§8.2).
        let mesh: [Color]
        if dark {
            let base = Color(hex: 0x0B0E12)
            let teal = Color(hex: 0x0F3B3F), amber = Color(hex: 0x6B3A12), violet = Color(hex: 0x2A1F4D)
            mesh = [teal, base, violet,
                    base, amber.opacity(0.85), base,
                    violet, base, teal]
        } else {
            let base = Color(hex: 0xEEF2F5)
            let teal = Color(hex: 0xCDE9EA), peach = Color(hex: 0xF8DCC8), lilac = Color(hex: 0xE2DAF2)
            mesh = [teal, base, lilac,
                    base, peach, base,
                    lilac, base, teal]
        }
        return Theme(
            id: .glassware, isDark: dark, palette: palette, type: type,
            shape: ThemeShape(cardRadius: 24, controlRadius: 16, hairline: 1, outline: 1,
                              hardOffset: 0, clayOffset: 0, clayBlur: 0),
            motion: ThemeMotion(response: 0.35, damping: 0.8, reduceMotion: ctx.reduceMotion),
            surface: .glass, haptic: .soft, symbolWeight: .regular, appIconName: nil,
            decorated: false,
            supportsLight: true,
            ambient: .vapor,
            // Dial heat fill only, tinted with the profile colour (as before v1.1).
            glow: ThemeGlow(color: nil, radius: 10, opacity: 0.6, onControls: false),
            backdrop: .mesh(mesh, driftSeconds: 30),
            celebration: .embers,
            widget: WidgetPalette(background: 0x1A1420, text: 0xF2F5F7, accent: 0xFF8A3D, accent2: 0x7FE3FF),
            reduceTransparency: ctx.reduceTransparency,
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
        let type = ThemeTypography.system(heading: .rounded, celebration: .rounded, text: .rounded, heroSize: 60)
        return Theme(
            id: .softClay, isDark: dark, palette: palette, type: type,
            shape: ThemeShape(cardRadius: 28, controlRadius: 20, hairline: 1, outline: 2,
                              hardOffset: 0, clayOffset: 6, clayBlur: 12),
            motion: ThemeMotion(response: 0.45, damping: 0.85, reduceMotion: ctx.reduceMotion),
            surface: .clay, haptic: .physical, symbolWeight: .medium, appIconName: nil,
            decorated: false,
            supportsLight: true,
            ambient: .none,
            glow: nil,
            backdrop: .flat,
            celebration: .clayPop,
            widget: WidgetPalette(background: 0x26282C, text: 0xECE7E1, accent: 0xFF7D45, accent2: 0xFFB08A),
            reduceTransparency: ctx.reduceTransparency,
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
            decorated: true,
            supportsLight: false,
            ambient: .none,
            glow: nil,
            backdrop: .wall,
            celebration: .spray,
            widget: WidgetPalette(background: 0x101010, text: 0xF4F1EA, accent: 0xB6FF3B, accent2: 0xFF3DA5),
            reduceTransparency: ctx.reduceTransparency,
            increaseContrast: ctx.increaseContrast, reduceMotion: ctx.reduceMotion, context: ctx
        )
    }

    // MARK: Sage (dark only) — PLACEHOLDER
    //
    // TODO(N2-themes): build the full §3.2 palette (surfaceRaised, success/warning/danger, heat
    // gradient, stroke, track), shape (28/18), motion (0.45/0.85), the Sage-tinted glass, and the
    // canopy leaves. Until then this reuses Glassware's dark values with Sage's key colours and
    // every engine token (supportsLight, ambient, glow, backdrop, celebration, serif type) set.
    static func sage(_ ctx: ThemeContext) -> Theme {
        var dark = ctx
        dark.dark = true   // dark-only
        var t = Theme.glassware(dark)
        t.id = .sage
        t.isDark = true
        t.palette.background = Color(hex: 0x18211B)
        t.palette.backgroundAlt = Color(hex: 0x1F2B23)
        t.palette.surface = Color(hex: 0x243028)
        t.palette.surfaceRaised = Color(hex: 0x2D3B31)
        t.palette.textPrimary = Color(hex: 0xF1F4EC)
        t.palette.textSecondary = Color(hex: 0xB4C2B0)
        t.palette.accent = Color(hex: 0xB9D3A0)
        t.palette.accentText = Color(hex: 0xB9D3A0)
        t.palette.onAccent = Color(hex: 0x16210F)
        t.palette.accent2 = Color(hex: 0xE6DDB8)
        t.type = ThemeTypography.system(heading: .serif, celebration: .serif)
        t.supportsLight = false
        t.ambient = .leaves
        t.glow = nil
        let deep = Color(hex: 0x121A15), moss = Color(hex: 0x2E4034), light = Color(hex: 0x36503C)
        let base = Color(hex: 0x18211B)
        t.backdrop = .canopy([deep, moss, deep,
                              base, light, moss,
                              deep, base, deep])
        t.celebration = .leaves
        t.widget = WidgetPalette(background: 0x18211B, text: 0xF1F4EC, accent: 0xB9D3A0, accent2: 0xE6DDB8)
        t.context = dark
        return t
    }

    // MARK: Grandaddy Purp (dark only) — PLACEHOLDER
    //
    // TODO(N2-themes): build the full §3.3 palette (heat gradient, success/warning/danger, stroke,
    // track), shape (26/18), motion (0.30/0.75), violet-tinted glass + bevel, pressed-sinks-2pt,
    // and the void drift. Until then this reuses Glassware's dark values with Purp's key colours
    // and every engine token set.
    static func grandaddyPurp(_ ctx: ThemeContext) -> Theme {
        var dark = ctx
        dark.dark = true   // dark-only
        var t = Theme.glassware(dark)
        let purp = Color(hex: 0x8A46FF)
        t.id = .grandaddyPurp
        t.isDark = true
        t.palette.background = Color(hex: 0x07050D)
        t.palette.backgroundAlt = Color(hex: 0x0E0A18)
        t.palette.surface = Color(hex: 0x151022)
        t.palette.surfaceRaised = Color(hex: 0x1E1730)
        t.palette.textPrimary = Color(hex: 0xF3EEFF)
        t.palette.textSecondary = Color(hex: 0xB3A8CC)
        t.palette.accent = purp
        t.palette.accentText = Color(hex: 0xC4A1FF)
        t.palette.onAccent = Color(hex: 0xFFFFFF)
        t.palette.accent2 = Color(hex: 0xD6C4FF)
        t.supportsLight = false
        t.ambient = .neon
        t.glow = ThemeGlow(color: purp, radius: 18, opacity: 0.55, onControls: true)
        let base = Color(hex: 0x07050D), mid = Color(hex: 0x1A0F33), hi = Color(hex: 0x2A1458)
        t.backdrop = .void([mid, base, hi,
                            base, hi, base,
                            hi, base, mid])
        t.celebration = .neonPulse
        t.widget = WidgetPalette(background: 0x0E0A18, text: 0xF3EEFF, accent: 0xC4A1FF, accent2: 0xD6C4FF)
        t.context = dark
        return t
    }
}

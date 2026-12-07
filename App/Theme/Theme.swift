import SwiftUI
import UIKit
import TerpyKit

// Theme tokens (TERPY_MASTER_PROMPT.md §8.1). Feature views read colors, fonts, shapes and
// motion only from `Theme` via `@Environment(\.theme)` — never hard-coded values.

enum ThemeID: String, CaseIterable, Identifiable, Sendable {
    case glassware, softClay, tagged, sage, grandaddyPurp, alchemy, signal, foundry, vellum

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .glassware: "Glassware"
        case .softClay: "Soft Clay"
        case .tagged: "Tagged"
        case .sage: "Sage"
        case .grandaddyPurp: "Grandaddy Purp"
        case .alchemy: "Alchemy"
        case .signal: "Signal"
        case .foundry: "Foundry"
        case .vellum: "Vellum"
        }
    }

    var tagline: String {
        switch self {
        case .glassware: "Borosilicate glass in low light"
        case .softClay: "Tactile ceramic, pressed and extruded"
        case .tagged: "Night street-art wall, gallery-clean data"
        case .sage: "A greenhouse at dusk, frosted and quiet"
        case .grandaddyPurp: "Smoked glass lit from inside by violet"
        case .alchemy: "A ruled instrument · gold on soot"
        case .signal: "One bit of light on a black field"
        case .foundry: "Stamped steel, safety orange, chalk"
        case .vellum: "Paper, black ink, one red stamp"
        }
    }

    /// Whether this theme has a light variant. Read from the theme's own `supportsLight` token
    /// (filled by its factory in Themes.swift), so no caller needs to know which themes are dark-only.
    @MainActor
    var supportsLight: Bool { ThemeCatalog.supportsLight(self) }
}

/// Per-theme facts callers need *before* a full `ThemeContext` exists (AppModel's forced colour
/// scheme, the pickers' badges, the widget snapshot). Resolved once from the factories, so each
/// factory stays the single source of truth.
@MainActor
enum ThemeCatalog {
    private struct Entry {
        var supportsLight: Bool
        var widget: WidgetPalette
        var appIconName: String?
        var variants: [ThemeVariant]
    }

    private static var cache: [String: Entry] = [:]

    private static func entry(_ id: ThemeID, variant: String? = nil) -> Entry {
        let key = "\(id.rawValue)|\(variant ?? "")"
        if let e = cache[key] { return e }
        var ctx = ThemeContext(dark: true)
        ctx.variant = variant
        let t = Theme.make(id, ctx)
        let e = Entry(supportsLight: t.supportsLight, widget: t.widget, appIconName: t.appIconName, variants: t.variants)
        cache[key] = e
        return e
    }

    static func supportsLight(_ id: ThemeID) -> Bool { entry(id).supportsLight }

    /// Alternate app-icon set a theme matches (`AlternateIcons`); nil = the primary Tagged "T".
    static func appIconName(_ id: ThemeID) -> String? { entry(id).appIconName }

    /// Widget / Live Activity palette for a theme (and its sub-palette). Always the dark variant:
    /// widgets draw on a dark container background.
    static func widgetPalette(_ id: ThemeID, variant: String? = nil) -> WidgetPalette { entry(id, variant: variant).widget }

    /// Sub-palettes a theme offers (empty for the original five).
    static func variants(_ id: ThemeID) -> [ThemeVariant] { entry(id).variants }
}

/// How surfaces are drawn.
/// `.plate` (v2 R3): 0-radius hairline plates with registration marks; inversion for pressed/selected.
/// `.ruled` (R9): paper — a small radius, a hairline edge, a bottom rule and a margin rule on cards.
enum SurfaceStyle: Sendable { case glass, clay, sticker, plate, ruled }

enum HapticStyle: Sendable { case soft, physical, snappy }

/// Ambient motion around the dial while a cycle runs (off under Reduce Motion and when the dial
/// is not animated). Read only by `TDial`.
enum AmbientEffect: Sendable {
    case none
    case vapor    // Glassware: vapor wisps above the dial
    case leaves   // Sage: a few drifting leaf specks (≤ 20 particles)
    case neon     // Grandaddy Purp: the dial glow breathes with the heater
}

/// Soft coloured glow. Never the only sign of state: every place that glows also keeps the
/// ring / check / weight change the other themes use.
struct ThemeGlow: Sendable {
    /// nil = the contextual tint (the dial's profile colour, otherwise the accent).
    var color: Color?
    var radius: CGFloat
    var opacity: Double
    /// false = the dial's heat fill only (Glassware). true = also the selected tab, selected
    /// chips/segments, the primary button, toggles that are on and the slider thumb (Grandaddy Purp).
    var onControls: Bool
}

/// Tint and rim for `SurfaceStyle.glass` (Sage ~10 % moss, Purp ~14 % violet). nil on a theme =
/// plain `Glass.regular` (Glassware).
struct GlassTint: Sendable {
    var color: Color
    /// Tint strength applied to `Glass.regular` on raised surfaces.
    var opacity: Double
    /// White hairline rim opacity (1 pt); 0 = none (Purp draws a bevel instead).
    var rim: Double
}

/// The full-screen backdrop behind every screen. Read only by `ThemedBackdrop`.
enum BackdropStyle: Sendable {
    /// Plate theme: the flat base ground. The CRT texture is drawn by `CRTOverlay` (the `crt` token),
    /// never by the backdrop, so it covers sheets' content and plates too.
    case crt
    /// 3×3 MeshGradient (9 colours, row-major), drifting on a `driftSeconds` loop (nil = static).
    case mesh([Color], driftSeconds: Double?)
    /// Solid `palette.background` (Soft Clay).
    case flat
    /// Tagged's concrete wall with procedural grain.
    case wall
    /// Sage: static 3×3 mesh (9 colours) plus 3–4 procedural leaf silhouettes swaying on a 40 s loop.
    case canopy([Color])
    /// Grandaddy Purp: 3×3 mesh (9 colours) on a very slow 45 s drift.
    case void([Color])
    /// R9 Signal: black with a sparse measurement grid.
    case field
    /// R9 Foundry: concrete with ledger rules and a double header rule.
    case foundry
    /// R9 Vellum: paper with faint ruling and a red margin rule.
    case paper
}

/// How wins are celebrated. Read only by `CelebrationBurst` (App/Components/Celebration.swift).
enum CelebrationStyle: Sendable {
    case embers, clayPop, spray, leaves, neonPulse
    /// Plate theme: an inversion frame, then an expanding ring of Bayer dither (`DissolveBurst`).
    case dissolve
}

struct ThemePalette: Sendable {
    var background: Color          // base layer behind everything
    var backgroundAlt: Color       // second backdrop layer / tab bar base
    var surface: Color             // card fill when a solid fill is used
    var surfaceRaised: Color       // controls on top of cards
    var textPrimary: Color
    var textSecondary: Color
    var accent: Color              // fills: primary action, progress, selected state
    var accentText: Color          // accent used as text / thin strokes (contrast-checked)
    var onAccent: Color            // text/icon on an accent fill
    var accent2: Color             // secondary accent (Ice / second sticker accent)
    var heatStops: [Color]         // heat gradient, cold → hot
    var success: Color
    var warning: Color
    var danger: Color
    var stroke: Color              // hairlines / outlines
    var shadowHighlight: Color     // clay light source shadow
    var shadowDepth: Color         // clay depth shadow
    var track: Color               // empty part of dials/sliders/gauges
}

struct ThemeTypography: Sendable {
    var display: Font       // screen titles (Tagged: Sedgwick Ave Display)
    var celebration: Font   // big celebration score (display face)
    var title: Font
    var headline: Font
    var body: Font
    var callout: Font
    var caption: Font
    var label: Font         // button / control labels
    var numeralsHero: Font  // dial temperature
    var numerals: Font      // stats, gauges
    var numeralsSmall: Font
    // V3 display scale (system fonts only).
    var displayNumber: Font = .system(size: 72, weight: .semibold, design: .rounded).monospacedDigit()
    var heroNumber: Font = .system(size: 96, weight: .semibold, design: .rounded).monospacedDigit()
}

struct ThemeShape: Sendable {
    var cardRadius: CGFloat
    var controlRadius: CGFloat
    var hairline: CGFloat
    var outline: CGFloat       // Tagged sticker outline (3 pt)
    var hardOffset: CGFloat    // Tagged hard shadow (6 pt)
    var clayOffset: CGFloat    // Soft Clay shadow offset (6 pt)
    var clayBlur: CGFloat      // Soft Clay shadow blur (12 pt)
}

/// Spacing roles (v2 R1, Q1). Values come from the shared `Space` scale.
struct ThemeSpacing: Sendable {
    /// Left and right edge of every screen's content.
    var margin: CGFloat = Space.l
    /// Gap between blocks (cards, rows) in a screen's stack.
    var blockGap: CGFloat = Space.m
    /// Gap above a section label (block gap plus the extra). Label to its card is `blockGap`.
    var sectionGap: CGFloat = Space.xl
    var cardPadding: CGFloat = Space.l
    var cardPaddingCompact: CGFloat = Space.m
    /// Gap between rows inside a card and between related controls.
    var rowGap: CGFloat = Space.m
    /// Gap between a title and its caption.
    var captionGap: CGFloat = Space.xs
    // V3 geometry roles.
    var rowHeight: CGFloat = 56
    var heroInset: CGFloat = 0
    var bandGap: CGFloat = Space.xl
    var bandRule: CGFloat = 1
}

struct ThemeMotion: Sendable {
    var response: Double
    var damping: Double
    var reduceMotion: Bool
    /// Non-nil = this theme moves in visible frames and never springs or eases (v2 R3, DESIGN.md §9).
    var stepped: SteppedMotion? = nil

    /// The one place interaction animations come from; stepped themes return a stepped animation.
    var spring: Animation {
        if let stepped { return reduceMotion ? .stepped(.instant) : .stepped(stepped) }
        return reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: response, dampingFraction: damping)
    }
    var crossfade: Animation {
        if stepped != nil { return reduceMotion ? .stepped(.instant) : .stepped(.medium) }
        return .easeInOut(duration: reduceMotion ? 0.15 : 0.3)
    }
    /// Live values (draw meter, dial needles, telemetry) change many times a second. A short
    /// ease-out follows them at 120 Hz without a spring's overshoot or lag.
    var track: Animation {
        if let stepped { return reduceMotion ? .stepped(.instant) : .stepped(stepped) }
        return reduceMotion ? .linear(duration: 0.08) : .easeOut(duration: 0.12)
    }
}

struct Theme: Sendable {
    var id: ThemeID
    var isDark: Bool
    var palette: ThemePalette
    var type: ThemeTypography
    var shape: ThemeShape
    var motion: ThemeMotion
    var surface: SurfaceStyle
    var haptic: HapticStyle
    var symbolWeight: Font.Weight
    var appIconName: String?          // alternate icon set name (AlternateIcons); nil = primary Tagged "T"
    var decorated: Bool               // Tagged decoration (sprays, drips, marker underline)
    var supportsLight: Bool           // false = dark-only (AppModel forces dark; pickers preview dark)
    var ambient: AmbientEffect        // dial ambience while heating (TDial)
    var glow: ThemeGlow?              // nil = no glow anywhere
    var backdrop: BackdropStyle       // ThemedBackdrop
    var celebration: CelebrationStyle // CelebrationBurst
    var widget: WidgetPalette         // hex palette written into the App Group widget snapshot
    var reduceTransparency: Bool
    var increaseContrast: Bool
    var reduceMotion: Bool
    var context: ThemeContext         // inputs this theme was resolved from
    // v1.1 N2 surface/control tokens. Defaults = today's behaviour, so other factories omit them.
    var glassTint: GlassTint? = nil   // nil = plain Glass.regular
    var bevel: Bool = false           // Purp: 1.5 pt top-left edge gradient + soft inner shadow
    var pressedSink: CGFloat = 0      // Purp: a pressed control sinks this many points
    var primaryArrow: Bool = false    // Sage: navigating primary buttons end in an arrow glyph
    // v1.1 N4 §5.4 equipped cosmetics (applied by `Theme.make` from `ThemeContext.cosmetics`).
    var dialSkin: DialSkin = .solid   // TDial arc style; geometry unchanged
    var winEffect: WinEffect? = nil   // replaces `celebration` when set (CelebrationBurst)
    // v2 R1 rhythm roles. Every theme shares the scale (`Space`); a theme may change a role later.
    var space = ThemeSpacing()
    // v2 R3 engine tokens (EngineTokens.swift). All default to "off": the five original themes ignore them.
    var plate: PlateStyle? = nil            // plate frame details (with `surface == .plate`)
    var crt: CRTStyle? = nil                // scanlines + grain overlay; nil = none
    var segmented: SegmentedStyle? = nil    // non-nil = progress and gauges draw as cells
    var heatFill: HeatFill = .gradient      // dial / gauge / slider heat fill
    var loader: LoaderStyle = .system       // stand-in for a bare ProgressView
    var reveal: RevealStyle = .fade         // screen and plate entrance
    var glyphs: GlyphSet? = nil             // semantic state glyph assets
    var variants: [ThemeVariant] = []       // sub-palettes (picker shown when more than one)
    var variantID: String? = nil            // the sub-palette this theme was resolved with
    var instrumentDial = false              // ruled, segmented thermal instrument
    var locksDuotone = false                // cosmetics cannot inject extra hues, blur or moving ornaments
    var plateTitleFont: Font? = nil          // short inscriptional headings
    var phaseFont: Font? = nil               // named instrument phase
    var ritualTitleFont: Font? = nil         // expressive titles, never a control font

    var colorScheme: ColorScheme { isDark ? .dark : .light }
}

/// Accessibility + appearance inputs a theme is resolved against.
struct ThemeContext: Sendable {
    var dark: Bool
    var dynamicType: DynamicTypeSize = .large
    var reduceTransparency = false
    var increaseContrast = false
    var reduceMotion = false
    /// Equipped cosmetics (§5.4). Empty by default, so previews and tests get the plain theme.
    var cosmetics = ThemeCosmetics()
    /// Sub-palette id for themes that have variants (nil = the theme's default). Unknown ids fall back.
    var variant: String? = nil
}

extension Theme {
    @MainActor
    static func make(_ id: ThemeID, _ ctx: ThemeContext) -> Theme {
        let base: Theme = switch id {
        case .glassware: Theme.glassware(ctx)
        case .softClay: Theme.softClay(ctx)
        case .tagged: Theme.tagged(ctx)
        case .sage: Theme.sage(ctx)
        case .grandaddyPurp: Theme.grandaddyPurp(ctx)
        case .alchemy: Theme.opus(id: .alchemy, ctx, palette: Theme.opusPalette(for: ctx))
        case .signal: Theme.signal(ctx)
        case .foundry: Theme.foundry(ctx)
        case .vellum: Theme.vellum(ctx)
        }
        return base.applyingCosmetics(ctx.cosmetics)
    }

    /// Spring for this theme's interactions (honors Reduce Motion).
    var spring: Animation { motion.spring }

    /// Same theme with Dynamic Type capped at `limit`. Needed because Tagged's bundled fonts are
    /// scaled when the theme is resolved, so `.dynamicTypeSize(...)` alone doesn't shrink them.
    @MainActor
    func cappingDynamicType(at limit: DynamicTypeSize) -> Theme {
        guard context.dynamicType > limit else { return self }
        var c = context
        c.dynamicType = limit
        return Theme.make(id, c)
    }
}

extension ThemeTypography {
    /// R9: six semantic levels, mapped onto the existing faces so no view needs a size literal.
    /// New and edited views read these; the older names stay for the views not yet migrated.
    var screenTitle: Font { display }
    var sectionTitle: Font { title }
    var bodyCopy: Font { body }
    var dataValue: Font { numerals }
    var captionText: Font { caption }
    var actionLabel: Font { label }

    /// System-font typography (no bundled faces) — the font design hook. `heading` is the design
    /// for `display` and `title`, `celebration` for the big win numerals, `text` for everything
    /// else. Sage passes `.serif` (New York) for heading + celebration. Numerals always stay
    /// SF Pro Rounded with monospaced digits.
    static func system(heading: Font.Design = .default, celebration: Font.Design = .rounded,
                       text: Font.Design = .default, heroSize: CGFloat = 64) -> ThemeTypography {
        ThemeTypography(
            display: .system(.largeTitle, design: heading, weight: .bold),
            celebration: .system(size: 56, weight: .heavy, design: celebration),
            title: .system(.title2, design: heading, weight: .semibold),
            headline: .system(.headline, design: text),
            body: .system(.body, design: text),
            callout: .system(.callout, design: text),
            caption: .system(.caption, design: text),
            label: .system(.body, design: text, weight: .semibold),
            numeralsHero: Font.system(size: heroSize, weight: .semibold, design: .rounded).monospacedDigit(),
            numerals: Font.system(.title2, design: .rounded, weight: .semibold).monospacedDigit(),
            numeralsSmall: Font.system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit()
        )
    }
}

extension Theme {
    /// Glow colour for an element that is "on", or nil when this theme doesn't glow there.
    /// `onControl: false` = the dial's heat fill. Halved under Increase Contrast; `dimmed`
    /// (pressed) halves it again.
    func glowColor(onControl: Bool, tint: Color? = nil, dimmed: Bool = false) -> Color? {
        guard let glow, !onControl || glow.onControls else { return nil }
        var o = glow.opacity
        if increaseContrast { o *= 0.5 }
        if dimmed { o *= 0.5 }
        return (glow.color ?? tint ?? palette.accent).opacity(o)
    }
}

extension View {
    /// Adds the theme's control glow while `active` (Grandaddy Purp). No-op for themes without
    /// `glow.onControls`. Callers keep their own non-glow state cue: glow is never the only sign.
    func themeGlow(_ theme: Theme, active: Bool, tint: Color? = nil, dimmed: Bool = false) -> some View {
        let c: Color? = active ? theme.glowColor(onControl: true, tint: tint, dimmed: dimmed) : nil
        let r: CGFloat = c == nil ? 0 : (theme.glow?.radius ?? 0)
        return shadow(color: c ?? Color.clear, radius: r)
    }
}

// MARK: - Environment

private struct ThemeKey: EnvironmentKey {
    static let defaultValue: Theme = Theme.glassware(ThemeContext(dark: true))
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

// MARK: - Helpers

extension Color {
    /// `Color(hex: 0xFF8A3D)` or `Color(hex: 0xFF8A3D, opacity: 0.5)`.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension DynamicTypeSize {
    var contentSizeCategory: UIContentSizeCategory {
        switch self {
        case .xSmall: .extraSmall
        case .small: .small
        case .medium: .medium
        case .large: .large
        case .xLarge: .extraLarge
        case .xxLarge: .extraExtraLarge
        case .xxxLarge: .extraExtraExtraLarge
        case .accessibility1: .accessibilityMedium
        case .accessibility2: .accessibilityLarge
        case .accessibility3: .accessibilityExtraLarge
        case .accessibility4: .accessibilityExtraExtraLarge
        case .accessibility5: .accessibilityExtraExtraExtraLarge
        @unknown default: .large
        }
    }
}

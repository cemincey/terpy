import SwiftUI
import UIKit

// Theme tokens (TERPY_MASTER_PROMPT.md §8.1). Feature views read colors, fonts, shapes and
// motion only from `Theme` via `@Environment(\.theme)` — never hard-coded values.

enum ThemeID: String, CaseIterable, Identifiable, Sendable {
    case glassware, softClay, tagged

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .glassware: "Glassware"
        case .softClay: "Soft Clay"
        case .tagged: "Tagged"
        }
    }

    var tagline: String {
        switch self {
        case .glassware: "Borosilicate glass in low light"
        case .softClay: "Tactile ceramic, pressed and extruded"
        case .tagged: "Night street-art wall, gallery-clean data"
        }
    }

    /// Tagged is dark-only (§8.4).
    var supportsLight: Bool { self != .tagged }
}

/// How surfaces are drawn.
enum SurfaceStyle: Sendable { case glass, clay, sticker }

enum HapticStyle: Sendable { case soft, physical, snappy }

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

struct ThemeMotion: Sendable {
    var response: Double
    var damping: Double
    var reduceMotion: Bool

    var spring: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: response, dampingFraction: damping)
    }
    var crossfade: Animation { .easeInOut(duration: reduceMotion ? 0.15 : 0.3) }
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
    var appIconName: String?          // nil = primary icon (alternate icons land later)
    var decorated: Bool               // Tagged decoration (sprays, drips, marker underline)
    var reduceTransparency: Bool
    var increaseContrast: Bool
    var reduceMotion: Bool
    var context: ThemeContext         // inputs this theme was resolved from

    var colorScheme: ColorScheme { isDark ? .dark : .light }
}

/// Accessibility + appearance inputs a theme is resolved against.
struct ThemeContext: Sendable {
    var dark: Bool
    var dynamicType: DynamicTypeSize = .large
    var reduceTransparency = false
    var increaseContrast = false
    var reduceMotion = false
}

extension Theme {
    @MainActor
    static func make(_ id: ThemeID, _ ctx: ThemeContext) -> Theme {
        switch id {
        case .glassware: Theme.glassware(ctx)
        case .softClay: Theme.softClay(ctx)
        case .tagged: Theme.tagged(ctx)
        }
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

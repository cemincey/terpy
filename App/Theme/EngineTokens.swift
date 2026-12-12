import SwiftUI
import TerpyKit

// Engine tokens added in v2 R3 (docs/spec/03-v2.md §4.1) so a theme can be a duotone, hairline,
// stepped, dithered instrument (Alchemy / OPUS MAGNUM) with no `if theme == .alchemy` in any
// feature view. Every token defaults to "off", so the five existing themes are unchanged.
// Feature views read these tokens through `Theme` and the components below, never a theme id.

/// Ritual (expressive) or Laboratory (working). Decided per screen, not per project (DESIGN.md §2).
/// Themes may read it; the five original themes ignore it.
enum ScreenMode: Sendable, Equatable { case ritual, laboratory }

private struct ScreenModeKey: EnvironmentKey { static let defaultValue: ScreenMode = .laboratory }

extension EnvironmentValues {
    var screenMode: ScreenMode {
        get { self[ScreenModeKey.self] }
        set { self[ScreenModeKey.self] = newValue }
    }
}

/// `SurfaceStyle.plate`: a framed region like an engraved book plate. 0 radius, 1 pt hairline frame,
/// 8 pt registration marks just outside the corners of cards, a double rule in Ritual, and inversion
/// (ink ground, base figure) for the pressed and selected states. No shadow, blur, glass or gradient.
struct PlateStyle: Sendable {
    var markLength: CGFloat = 8
    /// How far outside the frame the registration marks sit.
    var markOffset: CGFloat = 3
    /// Gap between the two rules of a Ritual plate.
    var ruleGap: CGFloat = 2
    var doubleRuleInRitual = true
}

/// Share of black laid over the screen (scanlines) and of static grain, for one mode.
struct CRTLevels: Sendable, Equatable {
    var scan: Double
    var grain: Double
}

/// Static scanlines and grain (DESIGN.md §6): no curvature, flicker, bloom or animated noise. Drawn
/// by `CRTOverlay`, which never takes touches and is off under Increase Contrast and when the owner
/// switches it off.
struct CRTStyle: Sendable {
    /// One dark row every `period` points.
    var period: CGFloat = 3
    var ritual = CRTLevels(scan: 0.10, grain: 0.06)
    var laboratory = CRTLevels(scan: 0.05, grain: 0.035)
    /// Light palettes (Albedo) use their own levels in both modes.
    var light = CRTLevels(scan: 0.06, grain: 0.05)

    func levels(mode: ScreenMode, isDark: Bool) -> CRTLevels {
        let nominal = !isDark ? light : (mode == .ritual ? ritual : laboratory)
        // iOS floor overrides the sheet's nominal texture strength. Unchanged palette hues, less
        // texture: worst independent scanline/grain pixels remain within OpusContrastPolicy's budget.
        return CRTLevels(scan: min(nominal.scan, OpusContrastPolicy.scan), grain: min(nominal.grain, OpusContrastPolicy.grain))
    }
}

/// Progress and gauges draw as `[■■■■□□□□]` cells, never a smooth bar (DESIGN.md §7.4).
struct SegmentedStyle: Sendable {
    var cellWidth: CGFloat = 10
    var gap: CGFloat = 2
}

/// What the dial, gauges and sliders fill with where today's themes use a heat gradient.
enum HeatFill: Sendable {
    case gradient
    /// A dither ramp of one ink: density rises with temperature. `cell` is points per dither cell.
    case dither(cell: CGFloat)
}

/// What stands in for a bare `ProgressView`.
enum LoaderStyle: Sendable {
    case system
    /// A square whose Bayer fill breathes 6 → 25 → 50 → 75 → 50 → 25 % over 1.6 s. Nothing rotates.
    case ditherBreath
}

/// How screens and plates appear.
enum RevealStyle: Sendable {
    case fade
    /// Pixels appear in Bayer-threshold order (DESIGN.md §9).
    case dissolve
}

/// Semantic state glyphs (DESIGN.md §8.2). Shipped as vector assets, always shown beside plain text.
enum StateGlyph: String, CaseIterable, Sendable {
    case done, live, queued, idle, saved, active, alarm, info

    /// Plain-text name used for VoiceOver and as the label's fallback.
    var meaning: String {
        switch self {
        case .done: "Done"
        case .live: "In progress"
        case .queued: "Queued"
        case .idle: "Idle"
        case .saved: "Saved"
        case .active: "Active"
        case .alarm: "Problem"
        case .info: "Info"
        }
    }
}

/// A theme's glyph set: asset-catalog names (template vector images) per state.
struct GlyphSet: Sendable {
    var assets: [StateGlyph: String]
    func asset(for glyph: StateGlyph) -> String? { assets[glyph] }
}

/// A sub-palette inside one theme (D3): the picker row, the widget snapshot and the backup carry its id.
struct ThemeVariant: Sendable, Identifiable, Equatable {
    var id: String
    var name: String
    var meaning: String
    /// Swatch colours for the picker (base, ink), as 0xRRGGBB.
    var swatchBase: UInt32
    var swatchInk: UInt32
}

// MARK: - Palette inversion and token helpers

extension ThemePalette {
    /// Ink ground with a base figure: the plate theme's pressed / selected / emphasis state.
    var inverted: ThemePalette {
        var q = self
        q.background = textPrimary
        q.backgroundAlt = textPrimary
        q.surface = textPrimary
        q.surfaceRaised = textPrimary
        q.textPrimary = background
        q.textSecondary = background.opacity(0.72)
        q.accent = background
        q.accentText = background
        q.onAccent = textPrimary
        q.accent2 = background.opacity(0.72)
        q.stroke = background.opacity(0.24)
        q.track = background.opacity(0.24)
        return q
    }
}

extension Theme {
    /// The same theme with its palette inverted (content inside an inverted plate reads from it).
    var inverted: Theme {
        var t = self
        t.palette = palette.inverted
        return t
    }

    /// Shape style for a decorative heat arc or ring that today draws an `AngularGradient`. Gradient
    /// themes get the gradient; a dither theme gets flat ink (no gradient is ever drawn there).
    func heatShapeStyle(fallback: [Color]? = nil, startDegrees: Double, endDegrees: Double) -> AnyShapeStyle {
        switch heatFill {
        case .gradient:
            let stops: [Color] = fallback ?? palette.heatStops
            return AnyShapeStyle(AngularGradient(colors: stops, center: .center,
                                                 startAngle: .degrees(startDegrees), endAngle: .degrees(endDegrees)))
        case .dither:
            return AnyShapeStyle(palette.accent)
        }
    }

    /// Transition for a screen, plate or toast entering and leaving.
    var revealTransition: AnyTransition {
        switch reveal {
        case .fade: .opacity
        case .dissolve: .ditherDissolve(cell: 4)
        }
    }
}

// MARK: - Stepped animation

/// A SwiftUI animation that moves in whole frames instead of gliding (`SteppedMotion` supplies the
/// frame maths and is tested in TerpyKit). Replaces springs and easing for stepped themes.
struct SteppedAnimation: CustomAnimation {
    var motion: SteppedMotion

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        if time >= motion.duration { return nil }
        return value.scaled(by: motion.progress(at: time))
    }
}

extension Animation {
    static func stepped(_ motion: SteppedMotion) -> Animation { Animation(SteppedAnimation(motion: motion)) }
}

extension ThemeMotion {
    /// Spring-like response with the theme's own character: stepped themes get stepped frames, the
    /// rest a spring. Reduce Motion is a short ease (or instant for stepped themes).
    func springLike(response: Double, damping: Double, reducedDuration: Double = 0.2) -> Animation {
        if let stepped { return reduceMotion ? .stepped(.instant) : .stepped(stepped) }
        return reduceMotion ? .easeInOut(duration: reducedDuration) : .spring(response: response, dampingFraction: damping)
    }

    /// A plain ease-out of `duration` for gauges and meters; stepped themes snap in frames instead.
    func ease(_ duration: Double) -> Animation {
        if let stepped { return reduceMotion ? .stepped(.instant) : .stepped(stepped) }
        return .easeOut(duration: duration)
    }
}

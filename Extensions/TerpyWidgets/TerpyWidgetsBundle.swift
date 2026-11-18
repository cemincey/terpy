import SwiftUI
import WidgetKit

/// The one Terpy extension (§4, §5.5): Home/Lock Screen widgets, the Heat/Session and Faceoff
/// Live Activities, and the "Preheat in Terpy" Control Center control.
@main
struct TerpyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TerpyStatusWidget()
        HeatLiveActivity()
        FaceoffLiveActivity()
        PreheatControl()
    }
}

/// Widget-side palette (the app's themes aren't compiled into the extension). Theme colours come
/// from the palette the app writes into the App Group snapshot (v1.1 N2); without one (no group,
/// or a snapshot from an older build) they fall back to the original Ember / Ice colours.
enum WidgetStyle {
    /// The chosen theme's widget palette, read fresh each time (the file is tiny and the app may
    /// change themes while the extension process stays alive).
    static var palette: WidgetPalette { SnapshotStore.read()?.palette ?? .fallback }

    /// Theme accent (Ember on Glassware; Acid, Sage, Purp text … on the others).
    static var ember: Color { Color(terpyHex: palette.accent) }
    /// Theme second accent (Ice on Glassware).
    static var cool: Color { Color(terpyHex: palette.accent2) }
    static var background: Color { Color(terpyHex: palette.background) }
    static var text: Color { Color(terpyHex: palette.text) }

    /// Home-screen widget background: today's plum/ember gradient on the fallback palette,
    /// otherwise the theme background warmed by 10 % of its accent.
    static var containerColors: [Color] {
        let p = palette
        if p.background == WidgetPalette.fallback.background { return [Color(terpyHex: 0x1A1420), Color(terpyHex: 0x2A1B16)] }
        let base = Color(terpyHex: p.background)
        return [base, base.mix(with: Color(terpyHex: p.accent), by: 0.10)]
    }

    /// Live Activity lock-screen tint: the pre-v1.1 near-black on the fallback palette,
    /// otherwise the theme background (always dark, so the white text on it keeps its contrast).
    static var activityTint: Color {
        let p = palette
        let base = p.background == WidgetPalette.fallback.background ? Color(terpyHex: 0x141018) : Color(terpyHex: p.background)
        return base.opacity(0.82)
    }

    static let good = Color(terpyHex: 0x5FD38A)
    static let warn = Color(terpyHex: 0xFFC46B)
    static let low = Color(terpyHex: 0xFF5C5C)

    static func battery(_ pct: Int?) -> Color {
        guard let pct else { return .secondary }
        return pct <= 15 ? low : pct <= 35 ? warn : good
    }

    static func batterySymbol(_ pct: Int?, charging: Bool) -> String {
        if charging { return "battery.100percent.bolt" }
        guard let pct else { return "battery.0percent" }
        switch pct {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    static func phaseColor(_ phase: String) -> Color {
        switch phase {
        case "preheat": warn
        case "ready": good
        case "active": ember
        case "cooldown": cool
        default: .secondary
        }
    }
}

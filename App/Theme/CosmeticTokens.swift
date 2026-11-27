import SwiftUI
import UIKit
import TerpyKit

// Equipped cosmetics as theme tokens (v1.1 §5.4). The catalog (`Cosmetics.json`) names an item's `value`;
// these enums are what the app draws. Unknown values fall back to nothing (the theme's own look).
// Nothing here changes scoring, device behaviour or limits.

/// The dial's arc style. Geometry, hit area and readability are the same for every skin.
enum DialSkin: String, CaseIterable, Sendable {
    case solid, segmented, dotted, cometTail, tapered, ticked, dashed, braided, instrument

    var displayName: String {
        switch self {
        case .solid: "Solid"
        case .segmented: "Segmented"
        case .dotted: "Dotted"
        case .cometTail: "Comet tail"
        case .tapered: "Tapered"
        case .ticked: "Ticked"
        case .dashed: "Dashed"
        case .braided: "Braided"
        case .instrument: "Ruled instrument"
        }
    }
}

/// A win celebration that replaces the theme's own (`Theme.celebration`).
enum WinEffect: String, CaseIterable, Sendable {
    case leafBurst, smokeRing, sparkle, emberRain, auroraWash, pollenDrift, bubblePop, prismFlash, goldenBloom, dissolve

    var displayName: String {
        switch self {
        case .leafBurst: "Leaf burst"
        case .smokeRing: "Smoke ring"
        case .sparkle: "Sparkle"
        case .emberRain: "Ember rain"
        case .auroraWash: "Aurora wash"
        case .pollenDrift: "Pollen drift"
        case .bubblePop: "Bubble pop"
        case .prismFlash: "Prism flash"
        case .goldenBloom: "Golden bloom"
        case .dissolve: "Dither dissolve"
        }
    }
}

/// What the owner has equipped, resolved to what the theme engine needs.
struct ThemeCosmetics: Sendable, Equatable {
    /// `#RRGGBB` accent override, or nil for the theme's own accent.
    var accentHex: String?
    var dialSkin: DialSkin = .solid
    var winEffect: WinEffect?

    var isEmpty: Bool { accentHex == nil && dialSkin == .solid && winEffect == nil }
}

/// Reads the equipped cosmetic ids from the progression store. Reading `store.equipped` inside a view
/// body registers observation, so the theme is rebuilt when the owner equips or removes something.
@MainActor
enum CosmeticResolver {
    static func themeCosmetics(_ store: ProgressionStore) -> ThemeCosmetics {
        let equipped: EquippedCosmetics = store.equipped
        var out = ThemeCosmetics()
        if let item = ownedItem(equipped.accentColor, kind: .accentColor, store), ColorContrast.parse(hex: item.value) != nil {
            out.accentHex = item.value
        }
        if let item = ownedItem(equipped.dialSkin, kind: .dialSkin, store), let skin = DialSkin(rawValue: item.value) {
            out.dialSkin = skin
        }
        if let item = ownedItem(equipped.winEffect, kind: .winEffect, store), let fx = WinEffect(rawValue: item.value) {
            out.winEffect = fx
        }
        return out
    }

    /// The catalog item for an equipped id, only if it is of the right kind and still owned.
    static func ownedItem(_ id: String?, kind: CosmeticKind, _ store: ProgressionStore) -> Cosmetic? {
        guard let id, store.isOwned(id), let item = store.catalog.item(id), item.kind == kind else { return nil }
        return item
    }
}

// MARK: - Applying to a theme

extension Theme {
    /// This theme with the equipped cosmetics applied. The accent override replaces `accent`; `accentText`
    /// is the accent lightened (darkened on a light theme) until it reaches 4.5:1 on this theme's surface
    /// and background, and `onAccent` is black or white by contrast.
    func applyingCosmetics(_ c: ThemeCosmetics) -> Theme {
        if c.isEmpty || locksDuotone { return self }
        var t = self
        t.dialSkin = c.dialSkin
        t.winEffect = c.winEffect
        if let hex = c.accentHex, let d = accentDerivation(hex) {
            t.palette.accent = Color(hexString: d.accent)
            t.palette.accentText = Color(hexString: d.text)
            t.palette.onAccent = Color(hexString: d.on)
        }
        return t
    }

    private struct AccentColors {
        var accent: String
        var text: String
        var on: String
    }

    private func accentDerivation(_ hex: String) -> AccentColors? {
        let bg: ColorContrast.RGB? = palette.background.rgb(over: nil)
        let surface: ColorContrast.RGB? = palette.surface.rgb(over: bg)
        let backdrops: [ColorContrast.RGB] = [surface, bg].compactMap { $0 }
        var best: AccentColors?
        var bestLuminance = 0.0
        for rgb in backdrops {
            guard let d = ColorContrast.derive(accentHex: hex, surfaceHex: ColorContrast.hex(rgb)),
                  let text = ColorContrast.parse(hex: d.accentText) else { continue }
            let lum: Double = ColorContrast.luminance(text)
            // Dark theme: the lightest candidate passes on every backdrop. Light theme: the darkest.
            let better: Bool = best == nil || (isDark ? lum > bestLuminance : lum < bestLuminance)
            if better {
                best = AccentColors(accent: d.accent, text: d.accentText, on: d.onAccent)
                bestLuminance = lum
            }
        }
        if best != nil { return best }
        // The theme's colours can't be read: keep a readable pair rather than guess.
        guard let on = ColorContrast.onAccent(accentHex: hex), let rgb = ColorContrast.parse(hex: hex) else { return nil }
        return AccentColors(accent: ColorContrast.hex(rgb), text: isDark ? "#FFFFFF" : "#000000", on: on)
    }
}

extension Color {
    /// `Color(hexString: "#58A65C")`; falls back to white for anything unparseable.
    init(hexString: String) {
        let c = ColorContrast.parse(hex: hexString) ?? ColorContrast.RGB(r: 1, g: 1, b: 1)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1)
    }

    /// sRGB components, composited over `backdrop` when this colour is translucent. nil if unreadable.
    func rgb(over backdrop: ColorContrast.RGB?) -> ColorContrast.RGB? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        let alpha = Double(a)
        guard alpha < 0.999, let backdrop else { return ColorContrast.RGB(r: Double(r), g: Double(g), b: Double(b)) }
        return ColorContrast.RGB(r: Double(r) * alpha + backdrop.r * (1 - alpha),
                                 g: Double(g) * alpha + backdrop.g * (1 - alpha),
                                 b: Double(b) * alpha + backdrop.b * (1 - alpha))
    }
}

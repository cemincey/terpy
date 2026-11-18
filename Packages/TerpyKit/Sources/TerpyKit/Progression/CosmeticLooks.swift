import Foundation

/// Resolves a lighting-look cosmetic (`persona.*` and `look.*` ids, §5.4) to a real `LightingLook`.
/// Bot looks are built from the bot's palette; the rest are fixed palettes. Pure and Foundation-only.
/// Nothing here writes to the device: the Lights tab applies a look through `LightingStore`.
public enum CosmeticLooks {
    /// The look for a catalog item of kind `.lightingLook`, or nil for any other kind or an unknown id.
    public static func look(for item: Cosmetic, roster: PersonaRoster) -> LightingLook? {
        guard item.kind == .lightingLook else { return nil }
        return look(id: item.value, name: item.name, roster: roster)
    }

    /// The look for a lighting-look value (`persona.<bot id>` or `look.<name>`).
    public static func look(id: String, name: String, roster: PersonaRoster) -> LightingLook? {
        if id.hasPrefix("persona.") {
            let botID = String(id.dropFirst("persona.".count))
            guard let bot = roster.personas.first(where: { $0.id == botID }) else { return nil }
            let colors: [LightColor] = personaColors(palette: bot.palette, accentHex: bot.unlock.accentColorHex)
            return colors.isEmpty ? nil : LightingLook(id: id, name: name, colors: colors)
        }
        guard let hex = fixed[id] else { return nil }
        return LightingLook(id: id, name: name, colors: hex.compactMap { LightColor(hex: $0) })
    }

    /// Fixed palettes for the non-bot looks.
    static let fixed: [String: [String]] = [
        "look.golden-hour": ["#ffb000", "#ff6a00"],
        "look.deep-forest": ["#0b6e3a", "#2fa35f", "#8fd19e"],
        "look.northern-lights": ["#00ff9c", "#00c3ff", "#8a3dff"],
        "look.clear-glass": ["#f4fbff"],
        "look.ember-glow": ["#ff3d00", "#c21500"],
        "look.starfield": ["#1d2bff", "#7a5cff", "#e8ecff"],
    ]

    /// A bot's palette colours as LED colours: colours too dark to read as light are dropped, dim ones
    /// are brightened (hue kept), and the unlock accent fills in when needed. At most 2 colours.
    static func personaColors(palette: [String], accentHex: String) -> [LightColor] {
        var out: [LightColor] = []
        let sources: [String] = palette + [accentHex]
        for hex in sources {
            guard let c = LightColor(hex: hex), let l = lit(c), !out.contains(l) else { continue }
            out.append(l)
            if out.count == 2 { break }
        }
        return out
    }

    /// nil when the colour is too dark to light an LED; otherwise scaled so its brightest channel is at least 150.
    static func lit(_ c: LightColor) -> LightColor? {
        let peak: UInt8 = Swift.max(c.r, Swift.max(c.g, c.b))
        if peak < 70 { return nil }
        if peak >= 150 { return c }
        let k: Double = 150.0 / Double(peak)
        return LightColor(clamping: Double(c.r) * k, Double(c.g) * k, Double(c.b) * k)
    }
}

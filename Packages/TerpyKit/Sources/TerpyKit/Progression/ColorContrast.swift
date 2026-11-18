import Foundation

/// WCAG contrast math for cosmetic accent colours (§5.4). An accent colour overrides the theme's
/// `accent`; its text-on-surface variant (`accentText`) and the colour for content drawn on top of
/// it (`onAccent`) are derived here so every accent meets 4.5:1.
public enum ColorContrast {
    public static let minimumTextRatio = 4.5

    public struct RGB: Sendable, Equatable {
        public var r: Double
        public var g: Double
        public var b: Double
        public init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    }

    /// Parses `#RGB`, `#RRGGBB` or the same without `#`. Components are 0–1.
    public static func parse(hex: String) -> RGB? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return RGB(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    /// Uppercase `#RRGGBB`.
    public static func hex(_ c: RGB) -> String {
        func byte(_ x: Double) -> String {
            let n = Int((Swift.min(Swift.max(x, 0), 1) * 255).rounded())
            let s = String(n, radix: 16, uppercase: true)
            return s.count == 1 ? "0" + s : s
        }
        return "#" + byte(c.r) + byte(c.g) + byte(c.b)
    }

    /// WCAG relative luminance.
    public static func luminance(_ c: RGB) -> Double {
        func lin(_ x: Double) -> Double {
            x <= 0.03928 ? x / 12.92 : Foundation.pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    /// WCAG contrast ratio, 1–21.
    public static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let la = luminance(a)
        let lb = luminance(b)
        return (Swift.max(la, lb) + 0.05) / (Swift.min(la, lb) + 0.05)
    }

    public static func ratio(hex a: String, _ b: String) -> Double? {
        guard let ca = parse(hex: a), let cb = parse(hex: b) else { return nil }
        return ratio(ca, cb)
    }

    static func mix(_ c: RGB, toward t: RGB, amount: Double) -> RGB {
        RGB(r: c.r + (t.r - c.r) * amount, g: c.g + (t.g - c.g) * amount, b: c.b + (t.b - c.b) * amount)
    }

    /// The accent as readable text on `surfaceHex`: lightened in 2 % steps toward white until it reaches
    /// `minimum` (4.5:1). On a light surface (luminance above 0.5) it is darkened toward black instead.
    /// A colour that already passes is returned unchanged (normalised to `#RRGGBB`). If no mix reaches
    /// the ratio, the better of white and black is returned.
    public static func accentText(accentHex: String, surfaceHex: String, minimum: Double = minimumTextRatio) -> String? {
        guard let accent = parse(hex: accentHex), let surface = parse(hex: surfaceHex) else { return nil }
        if ratio(accent, surface) >= minimum { return hex(accent) }
        let white = RGB(r: 1, g: 1, b: 1)
        let black = RGB(r: 0, g: 0, b: 0)
        let target = luminance(surface) > 0.5 ? black : white
        var step = 1
        while step <= 50 {
            let candidate = mix(accent, toward: target, amount: Double(step) * 0.02)
            if ratio(candidate, surface) >= minimum { return hex(candidate) }
            step += 1
        }
        return ratio(white, surface) >= ratio(black, surface) ? hex(white) : hex(black)
    }

    /// Black or white, whichever has the higher contrast on the accent (for labels drawn on the accent).
    public static func onAccent(accentHex: String) -> String? {
        guard let accent = parse(hex: accentHex) else { return nil }
        let white = RGB(r: 1, g: 1, b: 1)
        let black = RGB(r: 0, g: 0, b: 0)
        return ratio(white, accent) >= ratio(black, accent) ? "#FFFFFF" : "#000000"
    }

    /// Everything the theme engine needs from one cosmetic accent.
    public struct DerivedAccent: Sendable, Equatable {
        public var accent: String
        public var accentText: String
        public var onAccent: String
        public var textRatio: Double
        public var onAccentRatio: Double
    }

    public static func derive(accentHex: String, surfaceHex: String) -> DerivedAccent? {
        guard let accent = parse(hex: accentHex), let text = accentText(accentHex: accentHex, surfaceHex: surfaceHex),
              let on = onAccent(accentHex: accentHex),
              let tr = ratio(hex: text, surfaceHex), let or = ratio(hex: on, hex(accent)) else { return nil }
        return DerivedAccent(accent: hex(accent), accentText: text, onAccent: on, textRatio: tr, onAccentRatio: or)
    }
}

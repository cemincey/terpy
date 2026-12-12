import Foundation

/// WCAG 2 contrast on sRGB hex colours (0xRRGGBB). Used to record and test the Alchemy palettes
/// against the floors in docs/spec/03-v2.md §4.3 (ink 7:1, ink-72 4.5:1, alarm 4.5:1).
public enum Contrast: Sendable {
    private static func channel(_ v: Double) -> Double {
        v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    public static func luminance(_ hex: UInt32) -> Double {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    /// Contrast ratio between two opaque colours, 1…21.
    public static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (Swift.max(la, lb) + 0.05) / (Swift.min(la, lb) + 0.05)
    }

    /// `ink` at `alpha` (0…1) over `base`, as opaque sRGB (how tints are composited).
    public static func blend(ink: UInt32, over base: UInt32, alpha: Double) -> UInt32 {
        let a = alpha.isFinite ? Swift.min(Swift.max(alpha, 0), 1) : 0
        func mix(_ shift: UInt32) -> UInt32 {
            let i = Double((ink >> shift) & 0xFF), b = Double((base >> shift) & 0xFF)
            return UInt32((i * a + b * (1 - a)).rounded())
        }
        return (mix(16) << 16) | (mix(8) << 8) | mix(0)
    }
}

/// One OPUS MAGNUM duotone (D:\Research\Alchemical\palettes.json, DESIGN.md §3.3): a base, an ink and
/// one alarm colour. Everything else is a tint of ink over base. The repo carries its own copy of the
/// values because CI cannot see the research drive.
public struct OpusPalette: Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var base: UInt32
    public var ink: UInt32
    public var alarm: UInt32
    /// The meaning line shown in the palette picker.
    public var meaning: String
    /// True for the one light palette.
    public var isLight: Bool

    public init(name: String, base: UInt32, ink: UInt32, alarm: UInt32, meaning: String, isLight: Bool = false) {
        self.name = name
        self.base = base
        self.ink = ink
        self.alarm = alarm
        self.meaning = meaning
        self.isLight = isLight
    }

    /// The fixed tint steps (percent of ink over base): 100, 72, 48, 24, 12, 6.
    public static let tintSteps: [Int] = [100, 72, 48, 24, 12, 6]

    /// Opaque colour of the ink tint at `percent` over the base.
    public func tint(_ percent: Int) -> UInt32 {
        Contrast.blend(ink: ink, over: base, alpha: Double(percent) / 100)
    }

    public var inkOnBase: Double { Contrast.ratio(ink, base) }
    public var ink72OnBase: Double { Contrast.ratio(tint(72), base) }
    public var alarmOnBase: Double { Contrast.ratio(alarm, base) }

    /// Rubedo's ink is red, so its alarm is the light opposite and is drawn as an inverted band.
    public var alarmIsInvertedBand: Bool { name == "Rubedo" }

    public static let nigredo = OpusPalette(name: "Nigredo", base: 0x0B0B0C, ink: 0xC8C2B2, alarm: 0xE5432B, meaning: "Blackening: the raw start")
    public static let albedo = OpusPalette(name: "Albedo", base: 0xECE6D8, ink: 0x1B1E25, alarm: 0xB3261E, meaning: "Whitening: the light palette", isLight: true)
    public static let citrinitas = OpusPalette(name: "Citrinitas", base: 0x15110A, ink: 0xE9B83A, alarm: 0xF0533A, meaning: "Yellowing: gold on soot")
    public static let rubedo = OpusPalette(name: "Rubedo", base: 0x120404, ink: 0xFF7A5A, alarm: 0xF4EEE2, meaning: "Reddening: the Stone")
    public static let azoth = OpusPalette(name: "Azoth", base: 0x0A0AD0, ink: 0xECECF6, alarm: 0xFFB35C, meaning: "The universal solvent: Hermetic blue")
    public static let mercurius = OpusPalette(name: "Mercurius", base: 0x0E1016, ink: 0xB9C3D3, alarm: 0xF0533A, meaning: "Quicksilver")
    public static let viriditas = OpusPalette(name: "Viriditas", base: 0x050F09, ink: 0x6EE08C, alarm: 0xFF5A3C, meaning: "Greening: phosphor")
    public static let vitriol = OpusPalette(name: "Vitriol", base: 0x061315, ink: 0x4FC9C1, alarm: 0xFF6B4A, meaning: "Dig inward: verdigris")
    public static let saturnus = OpusPalette(name: "Saturnus", base: 0x141517, ink: 0xAEB4BE, alarm: 0xF0533A, meaning: "Lead: weight, slowness")

    public static let all: [OpusPalette] = [citrinitas, nigredo, albedo, rubedo, azoth, mercurius, viriditas, vitriol, saturnus]

    public static func named(_ name: String) -> OpusPalette? {
        all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

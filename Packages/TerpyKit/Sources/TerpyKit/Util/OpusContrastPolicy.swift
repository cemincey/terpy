import Foundation

/// Accessibility overrides OPUS texture strength (v2 §4.3). The palette stays exact; text wells use
/// the base rather than tinted surfaces. These bounds cover independent worst-case text and ground
/// pixels, including scanline black + grain black versus grain white in the other pixel.
public enum OpusContrastPolicy {
    public static let scan = 0.03
    public static let grain = 0.005

    public static func extremes(_ color: UInt32) -> [UInt32] {
        [Contrast.blend(ink: 0, over: color, alpha: 1 - (1 - scan) * (1 - grain)),
         Contrast.blend(ink: 0xFFFFFF, over: color, alpha: grain)]
    }

    public static func worstRatio(_ foreground: UInt32, _ background: UInt32) -> Double {
        extremes(foreground).flatMap { f in extremes(background).map { b in Contrast.ratio(f, b) } }.min() ?? 1
    }

    /// Only allowed tint steps are used: promote low-contrast 72% metadata to full ink (Rubedo).
    public static func secondary(_ palette: OpusPalette) -> UInt32 {
        let tint = palette.tint(72)
        return worstRatio(tint, palette.base) >= 4.5 ? tint : palette.ink
    }
}

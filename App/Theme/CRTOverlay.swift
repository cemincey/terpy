import SwiftUI
import UIKit

/// Static scanlines and grain over the whole app (DESIGN.md §6): one dark row every `period` points
/// plus a fixed noise tile. No curvature, flicker, bloom or animated grain. Never takes touches and is
/// hidden from VoiceOver. Off under Increase Contrast and when the owner switches it off in Settings.
struct CRTOverlay: View {
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var scale
    var mode: ScreenMode

    var body: some View {
        if let crt = theme.crt, !theme.increaseContrast {
            let lv: CRTLevels = crt.levels(mode: mode, isDark: theme.isDark)
            ZStack {
                Image(uiImage: CRTTiles.scanlines(period: crt.period, scale: scale))
                    .resizable(resizingMode: .tile)
                    .interpolation(.none)
                    .opacity(lv.scan * 10)   // the tile's row is 10 % black; this scales it to lv.scan
                Image(uiImage: CRTTiles.grain(scale: scale))
                    .resizable(resizingMode: .tile)
                    .interpolation(.none)
                    .opacity(lv.grain * 10)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The two tiles, generated once. The scanline tile is `period` points tall with one black row; the
/// grain tile is fixed deterministic noise (the same every launch, so it can never read as flicker).
@MainActor
enum CRTTiles {
    private static var lines: [String: UIImage] = [:]
    private static var noise: [String: UIImage] = [:]

    static func scanlines(period: CGFloat, scale: CGFloat) -> UIImage {
        let key = "\(period)|\(scale)"
        if let hit = lines[key] { return hit }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let r = UIGraphicsImageRenderer(size: CGSize(width: 4, height: period), format: format)
        let img: UIImage = r.image { ctx in
            UIColor.black.withAlphaComponent(0.1).setFill()
            ctx.fill(CGRect(x: 0, y: period - 1, width: 4, height: 1))
        }
        lines[key] = img
        return img
    }

    static func grain(scale: CGFloat) -> UIImage {
        let key = "\(scale)"
        if let hit = noise[key] { return hit }
        let side: Int = 64
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let r = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        var state: UInt64 = 0x7E2B_5EED_C0DE_0001
        let img: UIImage = r.image { ctx in
            for y in 0..<side {
                for x in 0..<side {
                    state = state &* 6364136223846793005 &+ 1442695040888963407
                    let v: CGFloat = CGFloat((state >> 33) & 0xFF) / 255
                    UIColor(white: v > 0.5 ? 1 : 0, alpha: 0.1).setFill()
                    ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        noise[key] = img
        return img
    }
}

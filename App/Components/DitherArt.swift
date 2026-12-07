import SwiftUI
import TerpyKit

/// V3 DitherArt: procedural hero art using Bayer dithering over a gradient and a silhouette mask.
/// No bitmap assets.
struct DitherArt: View {
    @Environment(\.theme) private var theme
    var seed: Int = 1
    var height: CGFloat = 220

    var body: some View {
        let p = theme.palette
        GeometryReader { proxy in
            let w = max(proxy.size.width, 1)
            let h = max(proxy.size.height, 1)
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [p.background, p.backgroundAlt, p.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
                DitherField(density: 0.18, ink: p.textPrimary.opacity(0.18), cell: 3)
                    .mask(alignment: .bottomTrailing) {
                        DitherArtMask(seed: seed)
                    }
                DitherField(density: 0.10, ink: p.accent.opacity(0.28), cell: 2)
                    .frame(width: w * 0.62, height: h * 0.72)
                    .mask {
                        LinearGradient(colors: [.black, .black.opacity(0.2), .clear], startPoint: .bottomLeading, endPoint: .topTrailing)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionLabel(text: "TERPY")
                    Text("Instrument")
                        .font(theme.type.title)
                        .foregroundStyle(p.textPrimary)
                }
                .padding(theme.space.margin)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct DitherArtMask: View {
    var seed: Int
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let r = min(w, h) * 0.52
            ZStack {
                Circle()
                    .frame(width: r * 1.4, height: r * 1.4)
                    .offset(x: w * 0.18, y: h * 0.05)
                RoundedRectangle(cornerRadius: r * 0.12, style: .continuous)
                    .frame(width: r * 1.3, height: r * 0.34)
                    .rotationEffect(.degrees(Double((seed % 7) * 5) - 12))
                    .offset(x: -w * 0.05, y: h * 0.18)
                Capsule()
                    .frame(width: r * 0.28, height: r * 1.2)
                    .offset(x: w * 0.32, y: -h * 0.02)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.black)
        }
    }
}

import SwiftUI

/// Screenshot-only color witness. It uses the actual resolved theme and the RootView CRT overlay,
/// with broad flat patches so pixel contrast can be measured without font antialiasing contamination.
/// No device controls, persistence or live reads. Only enabled with Demo + screenshotMode + contrast.
struct AlchemyContrastProbe: View {
    @Environment(\.theme) private var theme
    var body: some View {
        GeometryReader { geo in
            ZStack {
                theme.palette.background
                VStack(spacing: Space.l) {
                    Text("ALCHEMY / CONTRAST").font(theme.phaseFont)
                    Text(theme.variantID ?? "Citrinitas").font(theme.type.headline)
                }
                .foregroundStyle(theme.palette.textPrimary)
                .position(x: geo.size.width / 2, y: geo.size.height * 0.15)
                HStack(spacing: Space.l) {
                    Rectangle().fill(theme.palette.textPrimary)
                    Rectangle().fill(theme.palette.textSecondary)
                    Rectangle().fill(theme.palette.danger)
                }
                .frame(width: geo.size.width - 2 * Space.l, height: 200)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                Text("INK / SECONDARY / ALARM · CRT ON")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textPrimary)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.73)
            }
        }
        .background(theme.palette.background)
        .accessibilityIdentifier("screen.contrast")
    }
}

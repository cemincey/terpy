import SwiftUI

/// V3 SectionLabel: small tracked uppercase section label.
struct SectionLabel: View {
    @Environment(\.theme) private var theme
    var text: String

    var body: some View {
        Text(text.uppercased())
            .font(theme.type.caption.weight(.semibold))
            .tracking(1.4) // space-ok: letter tracking, not layout spacing
            .foregroundStyle(theme.palette.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

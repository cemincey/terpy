import SwiftUI

/// V3 Band: full-width section with a hairline top rule and a small tracked label.
struct Band<Content: View>: View {
    @Environment(\.theme) private var theme
    var title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            Rectangle()
                .fill(theme.palette.stroke)
                .frame(height: max(theme.shape.hairline, 1)) // space-ok: hairline rule
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            SectionLabel(text: title)
            content()
        }
        .padding(.horizontal, theme.space.margin)
        .padding(.vertical, theme.space.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

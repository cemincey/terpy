import SwiftUI

/// V3 RuleRow: label / value / chevron, 56pt min height, no box. One accessible element.
struct RuleRow: View {
    @Environment(\.theme) private var theme
    var label: String
    var value: String? = nil
    var showsChevron: Bool = true

    var body: some View {
        HStack(spacing: theme.space.rowGap) {
            Text(label)
                .font(theme.type.body)
                .foregroundStyle(theme.palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let value, !value.isEmpty {
                Text(value)
                    .font(theme.type.callout.monospacedDigit())
                    .foregroundStyle(theme.palette.textSecondary)
                    .multilineTextAlignment(.trailing)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.palette.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 56) // space-ok: V3 contract row height
        .padding(.horizontal, theme.space.margin)
        .padding(.vertical, theme.space.captionGap)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
        .accessibilityAddTraits(showsChevron ? .isButton : [])
    }
}

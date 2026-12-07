import SwiftUI

/// V1 internal preview: renders the V3 primitives in the current theme.
/// Reachable only via `-screen primitives` in demo/screenshot mode.
struct PrimitivesPreviewScreen: View {
    @Environment(\.theme) private var theme

    var body: some View {
        TScreen(id: "primitives", title: "Primitives", subtitle: "V3 layout system preview", showsGear: false) {
            Hero(minHeight: 220) {
                DitherArt(seed: theme.id.rawValue.count, height: 220)
            } content: {
                VStack(alignment: .leading, spacing: Space.s) {
                    SectionLabel(text: "Hero")
                    NumberDisplay(value: "510", unit: "F")
                    Text("One hero per screen. Full-bleed, no card chrome.")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                }
                .padding(.horizontal, theme.space.margin)
                .padding(.vertical, theme.space.cardPadding)
            }

            Band(title: "Band") {
                Text("Bands carry sections with a hairline rule and a tracked label.")
                    .font(theme.type.body)
                    .foregroundStyle(theme.palette.textPrimary)
                RuleRow(label: "Rule row", value: "56 pt")
                RuleRow(label: "Second row", value: "Value")
                RuleRow(label: "No chevron", value: "Plain", showsChevron: false)
            }

            TCard(role: .hero) {
                SectionLabel(text: "Existing card")
                Text("Existing TCard still renders for comparison.")
                    .font(theme.type.body)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
    }
}

import SwiftUI

/// The theme picker used by onboarding ("Pick a look") and Settings → Theme: one live preview
/// tile per `ThemeID` in a 2-column grid (1 column at accessibility text sizes). The grid has no
/// scroll view of its own; both hosts already scroll, so any number of themes fits.
struct ThemePickerGrid: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(AppModel.self) private var model
    var selection: ThemeID
    var onSelect: (ThemeID) -> Void

    var body: some View {
        let perRow = dynamicType.isAccessibilitySize ? 1 : 2
        let ids: [ThemeID] = ThemeID.allCases
        let rows: [[ThemeID]] = stride(from: 0, to: ids.count, by: perRow).map { start in
            Array(ids[start..<min(start + perRow, ids.count)])
        }
        // `Grid` (not LazyVGrid) so both tiles in a row share the taller one's height.
        Grid(alignment: .topLeading, horizontalSpacing: Space.m, verticalSpacing: Space.m) {
            ForEach(rows, id: \.first) { row in
                GridRow {
                    ForEach(row) { id in
                        ThemePreviewTile(id: id, selected: id == selection) {
                            onSelect(id)
                            // N4: "every theme tried" sticker.
                            ProgressionHub.store(for: model).markThemeTried(id.rawValue)
                        }
                    }
                    if row.count < perRow {
                        // Keeps the odd last tile at one column's width.
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
        }
        .onAppear { ProgressionHub.store(for: model).markThemeTried(selection.rawValue) }
    }
}

/// A live, self-themed miniature for one theme: the real dial (scaled), the theme's backdrop and
/// surfaces, its title font and a Light/Dark badge. Selection = a 3 pt ring in the *current*
/// theme's accent plus the "Selected" badge with a check (never colour alone).
struct ThemePreviewTile: View {
    @Environment(\.theme) private var current
    var id: ThemeID
    var selected: Bool
    var action: () -> Void

    private let dialSize: CGFloat = 96

    var body: some View {
        // Dark-only themes always preview dark (their `supportsLight` token), whatever the
        // current appearance is.
        let theme = Theme.make(id, ThemeContext(dark: id.supportsLight ? current.isDark : true,
                                                reduceTransparency: current.reduceTransparency,
                                                increaseContrast: current.increaseContrast,
                                                reduceMotion: true))
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.s) {
                if theme.instrumentDial {
                    // Native 96px mask at 1x points: never fractionally scale a dithered preview.
                    AlchemyArtView(.sigil)
                        .frame(maxWidth: .infinity)
                } else {
                TDial(heaterF: 548, targetF: 565, phase: .active, progress: 0.7, timeRemaining: 24,
                      boostCount: 1, profileColor: theme.palette.accent, animated: false, diameter: 290)
                    .scaleEffect(dialSize / 290.0)
                    .frame(width: dialSize, height: dialSize)
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                Text(id.displayName)
                    .font(theme.type.title)
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
                Text(id.tagline)
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                TBadge(selected ? "Selected" : (id.supportsLight ? "Light + dark" : "Dark only"),
                       systemImage: selected ? "checkmark.circle.fill" : "circle.lefthalf.filled",
                       tone: selected ? .accent : .neutral)
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                ThemedBackdrop(animated: false)
                    .clipShape(RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous))
            }
            .overlay(
                RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous)
                    .stroke(selected ? current.palette.accentText : current.palette.stroke,
                            lineWidth: selected ? 3 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous))
            .environment(\.screenMode, .ritual)
            .environment(\.theme, theme)
            .environment(\.colorScheme, theme.colorScheme)
        }
        .buttonStyle(TTapStyle())   // answers the touch: dim + selection tick
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(id.displayName) theme. \(id.tagline). \(id.supportsLight ? "Light and dark" : "Dark only")")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("themeTile.\(id.rawValue)")
    }
}

/// Sub-palette picker for themes that have variants (Alchemy's OPUS palettes). Not shown for themes
/// without variants. The choice is part of the settings backup and the widget palette.
struct ThemeVariantPicker: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let variants = theme.variants
        if variants.count > 1 {
            let current: String? = theme.variantID ?? model.themeVariant
            TSectionLabel(text: "Palette")
            TCard {
                Text("Active palette: \(theme.variantID ?? variants[0].name)")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .accessibilityIdentifier("themeVariant.current")
                ForEach(variants) { v in
                    row(v, selected: v.id == current || (current == nil && v.id == variants.first?.id))
                }
                if model.themeID.supportsLight {
                    Text("Albedo is the light palette. Choosing another palette switches to dark appearance.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }
        }
    }

    private func row(_ v: ThemeVariant, selected: Bool) -> some View {
        let p = theme.palette
        return Button {
            model.setThemeVariant(v.id)
            FeedbackCenter.send(.touchDown, theme: theme)
        } label: {
            HStack(spacing: Space.m) {
                ZStack {
                    Rectangle().fill(Color(hex: v.swatchBase))
                    Rectangle().fill(Color(hex: v.swatchInk)).frame(width: 12, height: 12)
                }
                .frame(width: 32, height: 32)
                .overlay(Rectangle().stroke(p.stroke, lineWidth: 1))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: theme.space.captionGap) {
                    Text(v.name).font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Text(v.meaning).font(theme.type.caption).foregroundStyle(p.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(p.accentText)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(TTapStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(v.name). \(v.meaning)")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("themeVariant.\(v.id)")
    }
}

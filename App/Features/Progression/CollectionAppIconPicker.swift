import SwiftUI
import TerpyKit

/// Settings → Appearance → App icon (§5.4). The Terpy T, the two theme icons and the catalog icons you own;
/// locked ones say how to get them. An icon picked here is your explicit choice and wins over
/// "Match icon to theme" until you choose "Follow the theme again".
struct CollectionAppIconPicker: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(AppModel.self) private var model
    @State private var message: String?
    @State private var messageIsError = false
    @State private var changing = false

    var body: some View {
        let icons = AlternateIcons.shared
        let progression = ProgressionHub.store(for: model)
        let roster: PersonaRoster = FaceoffHub.store(for: model).roster
        let catalog: [Cosmetic] = progression.catalog.items(ofKind: .appIcon)
        TScreen(id: "settings.appIcon", title: "App icon", subtitle: "Pick the icon on your home screen", showsNavBar: true, mode: .laboratory) {
            if !icons.isSupported {
                TNote("Alternate icons aren't supported on this device, so the icon can't be changed here.", tone: .warning)
            }
            explainer(icons)
            TSectionLabel(text: "Available")
            TCard {
                optionRow(name: "Terpy T", detail: "The default icon", symbol: "app.fill",
                          isCurrent: icons.current == nil, icon: nil, cosmetic: nil)
                optionRow(name: "Sage", detail: "Sage theme icon", symbol: "leaf",
                          isCurrent: icons.current == .sage, icon: .sage, cosmetic: nil)
                optionRow(name: "Grandaddy Purp", detail: "Grandaddy Purp theme icon", symbol: "drop",
                          isCurrent: icons.current == .grandaddyPurp, icon: .grandaddyPurp, cosmetic: nil)
                ForEach(catalog.filter { progression.isOwned($0.id) }) { item in
                    if let icon = AlternateIcons.Icon.forCosmeticValue(item.value) {
                        optionRow(name: item.name, detail: "\(item.rarity.rawValue) · \(CollectionInfo.source(item.obtainedBy, roster: roster))",
                                  symbol: "app.badge", isCurrent: icons.current == icon, icon: icon, cosmetic: item)
                    }
                }
                // The result sits under the Use buttons, not at the top of the page.
                if let message {
                    TNote(message, tone: messageIsError ? .error : .success) { self.message = nil }
                }
            }
            lockedSection(catalog: catalog, progression: progression, roster: roster)
        }
    }

    private func explainer(_ icons: AlternateIcons) -> some View {
        TCard {
            Text("iOS shows an alert each time the icon changes. An icon you pick here wins over “Match icon to theme” in Settings.")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
            if icons.chosenExplicitly {
                TButton("Follow the theme again", systemImage: "arrow.triangle.2.circlepath", fullWidth: true) {
                    Task {
                        await icons.clearExplicitChoice(themeIconName: ThemeCatalog.appIconName(model.themeID))
                        messageIsError = false
                        message = "The icon follows the theme again."
                    }
                }
                .accessibilityHint("Lets Match icon to theme decide the icon again")
            }
        }
    }

    @ViewBuilder
    private func lockedSection(catalog: [Cosmetic], progression: ProgressionStore, roster: PersonaRoster) -> some View {
        let locked: [Cosmetic] = catalog.filter { !progression.isOwned($0.id) }
        if !locked.isEmpty {
            TSectionLabel(text: "Locked")
            TCard {
                ForEach(locked) { item in
                    lockedRow(item, roster: roster)
                }
            }
        }
    }

    private func lockedRow(_ item: Cosmetic, roster: PersonaRoster) -> some View {
        let source = CollectionInfo.source(item.obtainedBy, roster: roster)
        return HStack(spacing: Space.m) {
            Image(systemName: "lock.fill")
                .foregroundStyle(theme.palette.textSecondary)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(item.name).font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
                Text("\(item.rarity.rawValue) · \(source)")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(item.rarity.rawValue) app icon. Locked. \(source).")
    }

    private func optionRow(name: String, detail: String, symbol: String, isCurrent: Bool,
                           icon: AlternateIcons.Icon?, cosmetic: Cosmetic?) -> some View {
        let layout: AnyLayout = dynamicType.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
            : AnyLayout(HStackLayout(spacing: Space.m))
        return layout {
            Image(systemName: symbol)
                .font(theme.type.headline.weight(theme.symbolWeight))
                .foregroundStyle(theme.palette.accentText)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(name).font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
                Text(detail).font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name). \(detail). \(isCurrent ? "In use" : "")")
            if isCurrent {
                TBadge("In use", systemImage: "checkmark.circle.fill", tone: .success)
            } else {
                TButton(changing ? "Working…" : "Use", kind: .chip) { choose(name: name, icon, cosmetic) }
                    .disabled(changing || !AlternateIcons.shared.isSupported)
                    .accessibilityLabel("Use the \(name) icon")
            }
        }
        .frame(minHeight: 44)
    }

    private func choose(name: String, _ icon: AlternateIcons.Icon?, _ cosmetic: Cosmetic?) {
        changing = true
        Task {
            let problem = await CollectionActions.chooseIcon(icon, cosmetic: cosmetic, model: model)
            changing = false
            messageIsError = problem != nil
            message = problem ?? "Icon changed to \(name)."
            if problem == nil { FeedbackCenter.send(.confirmed) }
        }
    }
}

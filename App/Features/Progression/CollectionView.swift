import SwiftUI
import TerpyKit

/// The Collection (§5.4): every cosmetic in the catalog by kind, with rarity and how it is obtained, and
/// Use / Remove for the ones you own. Using an item applies it right away (accent, dial skin, win effect,
/// title, lighting look into the Studio, app icon). Locked items say how to get them; nothing here is for sale.
struct CollectionView: View {
    @Environment(AppModel.self) private var model
    @State private var result: CollectionResult?

    var body: some View {
        let store = ProgressionHub.store(for: model)
        let total: Int = store.catalog.items.count
        let have: Int = store.catalog.items.filter { store.isOwned($0.id) }.count
        TScreen(id: "collection", title: "Collection", subtitle: "\(have) of \(total) collected", showsNavBar: true, mode: .laboratory) {
            if store.isDemo {
                CollectionDemoCard(store: store)
            }
            ForEach(CollectionInfo.kindOrder, id: \.self) { kind in
                CollectionKindSection(kind: kind, store: store, result: $result)
            }
        }
    }
}

/// What the last Use / Remove did, shown beside the row that was tapped (not at the top of the page).
struct CollectionResult: Equatable {
    var kind: CosmeticKind
    var itemID: String?
    var text: String
    var isError: Bool
}

/// A short plain-language problem (an icon that wouldn't change). Icon + text, announced to VoiceOver.
struct CollectionMessage: View {
    @Environment(\.theme) private var theme
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
            Text(text).font(theme.type.callout)
        }
        .foregroundStyle(theme.palette.danger)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Demo mode only: opens every item in the demo copy so each kind can be tried. The real collection is
/// never touched (the store keeps a separate in-memory demo archive).
struct CollectionDemoCard: View {
    @Environment(\.theme) private var theme
    var store: ProgressionStore

    var body: some View {
        TCard {
            Text("Demo collection")
                .font(theme.type.headline)
                .foregroundStyle(theme.palette.textPrimary)
            Text("Demo mode keeps its own collection. Open everything in it to try each kind; your real collection isn't touched.")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
            TButton("Open everything in Demo", systemImage: "lock.open", fullWidth: true) {
                store.grantCosmetics(store.catalog.items.map(\.id))
            }
            .accessibilityIdentifier("collection.demoUnlock")
        }
    }
}

// MARK: - One kind

struct CollectionKindSection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let kind: CosmeticKind
    var store: ProgressionStore
    @Binding var result: CollectionResult?
    @State private var effectRun = 0
    @State private var effectShowing = false

    var body: some View {
        let items: [Cosmetic] = sortedItems()
        let have: Int = items.filter { store.isOwned($0.id) }.count
        let roster: PersonaRoster = FaceoffHub.store(for: model).roster
        let equippedID: String? = store.equipped.id(for: kind)
        VStack(alignment: .leading, spacing: Space.m) {
            TSectionLabel(text: "\(CollectionInfo.title(kind)) · \(have) of \(items.count)")
            TCard {
                Text(CollectionInfo.hint(kind))
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                if kind == .winEffect { effectPreview }
                ForEach(items) { item in
                    CollectionItemRow(
                        item: item,
                        owned: store.isOwned(item.id),
                        equipped: equippedID == item.id,
                        sourceText: CollectionInfo.source(item.obtainedBy, roster: roster),
                        lookColors: lookColors(item),
                        onUse: { use(item) },
                        onRemove: { remove() })
                    if let r = result, r.kind == kind, r.itemID == item.id {
                        TNote(r.text, tone: r.isError ? .error : .success) { result = nil }
                    }
                }
            }
            // The equipped item moves to the top of its kind; animate it so the tapped row doesn't jump.
            .animation(theme.reduceMotion ? nil : theme.spring, value: equippedID)
        }
    }

    /// Plays the celebration you have equipped (or the theme's own) once, so you can see it without winning.
    @ViewBuilder private var effectPreview: some View {
        TButton("Preview your win effect", systemImage: "play.circle") { playEffect() }
            .accessibilityHint("Plays the celebration once")
        if effectShowing {
            CelebrationBurst(importance: .match)
                .id(effectRun)
                .frame(height: 200)
        }
    }

    private func playEffect() {
        effectRun += 1
        effectShowing = true
        let run = effectRun
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if run == effectRun { effectShowing = false }
        }
    }

    /// In use first, then owned, then locked; within each, the catalog's own order.
    private func sortedItems() -> [Cosmetic] {
        let all: [Cosmetic] = store.catalog.items(ofKind: kind)
        let equippedID: String? = store.equipped.id(for: kind)
        func rank(_ c: Cosmetic) -> Int {
            if c.id == equippedID { return 0 }
            return store.isOwned(c.id) ? 1 : 2
        }
        return all.enumerated()
            .sorted { a, b in
                let ra = rank(a.element), rb = rank(b.element)
                return ra != rb ? ra < rb : a.offset < b.offset
            }
            .map(\.element)
    }

    private func lookColors(_ item: Cosmetic) -> [LightColor]? {
        guard item.kind == .lightingLook else { return nil }
        return CollectionActions.look(for: item, model: model)?.colors
    }

    private func use(_ item: Cosmetic) {
        Task {
            if let problem = await CollectionActions.use(item, model: model) {
                result = CollectionResult(kind: kind, itemID: item.id, text: problem, isError: true)
            } else {
                let text: String = item.kind == .lightingLook
                    ? CollectionActions.lookResultText(model: model)
                    : "Now using \(item.name)."
                result = CollectionResult(kind: kind, itemID: item.id, text: text, isError: false)
            }
        }
    }

    private func remove() {
        let equippedID: String? = store.equipped.id(for: kind)
        Task {
            await CollectionActions.remove(kind, model: model)
            result = CollectionResult(kind: kind, itemID: equippedID,
                                      text: "Back to the theme's own \(CollectionInfo.noun(kind)).", isError: false)
        }
    }
}

// MARK: - One item

struct CollectionItemRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    let item: Cosmetic
    let owned: Bool
    let equipped: Bool
    let sourceText: String
    let lookColors: [LightColor]?
    var onUse: () -> Void
    var onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().overlay(theme.palette.stroke).padding(.bottom, Space.m)
            if dynamicType.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.m) {
                    CollectionPreview(item: item, lookColors: lookColors)
                    info
                    action
                }
            } else {
                HStack(alignment: .center, spacing: Space.m) {
                    CollectionPreview(item: item, lookColors: lookColors)
                    info
                    Spacer(minLength: 0)
                    action
                }
            }
        }
        .accessibilityIdentifier("collection.item.\(item.id)")
    }

    private var statusText: String {
        if equipped { return "In use" }
        return owned ? "Owned" : "Locked"
    }

    private var statusSymbol: String {
        if equipped { return "checkmark.circle.fill" }
        return owned ? "tray.full" : "lock.fill"
    }

    private var statusTone: TBadgeTone { equipped ? .success : .neutral }

    private var spokenLabel: String {
        let kind = CollectionInfo.noun(item.kind)
        return "\(item.name), \(item.rarity.rawValue) \(kind). \(statusText). \(sourceText)."
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(item.name)
                .font(theme.type.headline)
                .foregroundStyle(theme.palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            badges
            Text(sourceText)
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    @ViewBuilder private var badges: some View {
        if dynamicType.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Space.xs) { badgeViews }
        } else {
            HStack(spacing: Space.xs) { badgeViews }
        }
    }

    @ViewBuilder private var badgeViews: some View {
        TBadge(item.rarity.rawValue, systemImage: CollectionInfo.rarityIcon(item.rarity),
               tone: item.rarity == .common ? .neutral : .accent)
        TBadge(statusText, systemImage: statusSymbol, tone: statusTone)
    }

    @ViewBuilder private var action: some View {
        if owned && equipped {
            TButton("Use default", kind: .secondary, action: onRemove)
                .accessibilityLabel("Remove \(item.name)")
                .accessibilityHint("Goes back to the theme's own \(CollectionInfo.noun(item.kind))")
        } else if owned {
            TButton("Use", kind: .chip, action: onUse)
                .accessibilityLabel("Use \(item.name)")
        }
    }
}

// MARK: - Preview tile

/// A small picture of the item. Decorative: the row's spoken label carries the name and state.
struct CollectionPreview: View {
    @Environment(\.theme) private var theme
    let item: Cosmetic
    let lookColors: [LightColor]?

    var body: some View {
        Group {
            switch item.kind {
            case .accentColor:
                theme.featureCapsule
                    .fill(Color(hexString: item.value))
                    .overlay(theme.featureCapsule.stroke(theme.surface == .plate ? theme.palette.textSecondary : theme.palette.stroke, lineWidth: 1))
                    .frame(width: 40, height: 40)
            case .dialSkin:
                DialSkinPreview(skin: DialSkin(rawValue: item.value) ?? .solid, size: 56)
            case .lightingLook:
                LightingGradientStrip(colors: lookColors ?? [])
                    .frame(width: 64, height: 32)
            case .winEffect, .appIcon, .title:
                symbolTile
            }
        }
        .frame(width: 64, height: 56)
        .accessibilityHidden(true)
    }

    private var symbolTile: some View {
        Image(systemName: CollectionInfo.symbol(item.kind))
            .font(theme.type.headline.weight(theme.symbolWeight))
            .foregroundStyle(theme.palette.accentText)
            .frame(width: 48, height: 48)
            .background(RoundedRectangle(cornerRadius: theme.featureRadius(12)).fill(theme.palette.surfaceRaised))
    }
}

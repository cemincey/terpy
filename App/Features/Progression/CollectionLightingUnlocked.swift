import SwiftUI
import TerpyKit

/// The Lights tab's "Unlocked" row (§5.4): lighting looks from the Collection (bot trophies and the
/// others), each built from its bot's palette or a fixed one. Tapping one uses it: it becomes the equipped
/// lighting look and loads into the Lighting Studio. The Studio's own guards decide whether it is shown
/// on the device (connected, and not while a cycle is heating). Hidden when nothing is unlocked.
struct CollectionUnlockedLooks: View {
    @Environment(AppModel.self) private var model
    var store: LightingStore

    var body: some View {
        let progression = ProgressionHub.store(for: model)
        let items: [Cosmetic] = progression.catalog.items(ofKind: .lightingLook).filter { progression.isOwned($0.id) }
        if !items.isEmpty {
            TSectionLabel(text: "Unlocked")
            CollectionUnlockedRow(items: items, selectedLookID: store.lookID,
                                  equippedID: progression.equipped.lightingLook)
        }
    }
}

private struct CollectionUnlockedRow: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let items: [Cosmetic]
    let selectedLookID: String?
    let equippedID: String?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.m) {
                ForEach(items) { item in
                    CollectionUnlockedButton(
                        item: item,
                        look: CollectionActions.look(for: item, model: model),
                        selected: selectedLookID == item.value,
                        equipped: equippedID == item.id)
                }
            }
            .padding(.horizontal, Space.xs)
            .padding(.vertical, Space.xs)
        }
        .scrollIndicators(.hidden)
    }
}

private struct CollectionUnlockedButton: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let item: Cosmetic
    let look: LightingLook?
    let selected: Bool
    let equipped: Bool

    var body: some View {
        let p = theme.palette
        Button {
            Task { await CollectionActions.use(item, model: model) }
        } label: {
            VStack(spacing: Space.xs) {
                LightingGradientStrip(colors: look?.colors ?? [])
                    .frame(width: 72, height: 40)
                    .overlay(Capsule().stroke(selected ? p.accentText : p.stroke, lineWidth: selected ? 2 : 1))
                Text(item.name)
                    .font(theme.type.caption)
                    .foregroundStyle(selected ? p.accentText : p.textSecondary)
                    .lineLimit(1)
                Text(item.rarity.rawValue)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 84, minHeight: 44)
        }
        .buttonStyle(.plain)
        .disabled(look == nil)
        .accessibilityLabel("\(item.name), \(item.rarity.rawValue) lighting look")
        .accessibilityValue(equipped ? "In use" : "")
        .accessibilityHint("Loads it into the Lighting Studio")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

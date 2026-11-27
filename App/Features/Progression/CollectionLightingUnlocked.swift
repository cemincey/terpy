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
    /// What the last tap did, under the row (it used to be thrown away).
    @State private var result: CollectionResult?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ScrollView(.horizontal) {
                HStack(spacing: Space.m) {
                    ForEach(items) { item in
                        CollectionUnlockedButton(
                            item: item,
                            look: CollectionActions.look(for: item, model: model),
                            selected: selectedLookID == item.value,
                            equipped: equippedID == item.id) { result = $0 }
                    }
                }
                .padding(.horizontal, Space.xs)
                .padding(.vertical, Space.xs)
            }
            .scrollIndicators(.hidden)
            if let r = result {
                TNote(r.text, tone: r.isError ? .error : .success) { result = nil }
            }
        }
    }
}

private struct CollectionUnlockedButton: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let item: Cosmetic
    let look: LightingLook?
    let selected: Bool
    let equipped: Bool
    var onResult: (CollectionResult) -> Void

    var body: some View {
        let p = theme.palette
        Button {
            Task {
                let problem = await CollectionActions.use(item, model: model)
                onResult(CollectionResult(kind: item.kind, itemID: item.id,
                                          text: problem ?? CollectionActions.lookResultText(model: model),
                                          isError: problem != nil))
            }
        } label: {
            VStack(spacing: Space.xs) {
                LightingGradientStrip(colors: look?.colors ?? [])
                    .frame(width: 72, height: 40)
                    .overlay(theme.featureCapsule.stroke(selected ? p.accentText : p.stroke, lineWidth: selected ? 2 : 1))
                    .overlay(alignment: .topTrailing) {
                        // A check as well as the heavier outline, so the chosen look isn't colour-only.
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(theme.type.caption)
                                .foregroundStyle(p.accentText)
                                .accessibilityHidden(true)
                        }
                    }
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
        .buttonStyle(TTapStyle())
        .disabled(look == nil)
        .accessibilityLabel("\(item.name), \(item.rarity.rawValue) lighting look")
        .accessibilityValue(equipped ? "In use" : "")
        .accessibilityHint("Loads it into the Lighting Studio")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

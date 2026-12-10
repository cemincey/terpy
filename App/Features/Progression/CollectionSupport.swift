import SwiftUI
import TerpyKit

/// Words, symbols and actions shared by the Collection screen, the Lights "Unlocked" row and the app-icon
/// picker (§5.4). Nothing here changes scoring, device behaviour or limits.
enum CollectionInfo {
    /// The order sections appear in.
    static let kindOrder: [CosmeticKind] = [.accentColor, .dialSkin, .winEffect, .lightingLook, .appIcon, .title]

    static func title(_ kind: CosmeticKind) -> String {
        switch kind {
        case .accentColor: "Accent colors"
        case .dialSkin: "Dial skins"
        case .winEffect: "Win effects"
        case .lightingLook: "Lighting looks"
        case .appIcon: "App icons"
        case .title: "Titles"
        }
    }

    /// Singular noun for spoken labels ("Fresh Leaf, common accent color").
    static func noun(_ kind: CosmeticKind) -> String {
        switch kind {
        case .accentColor: "accent color"
        case .dialSkin: "dial skin"
        case .winEffect: "win effect"
        case .lightingLook: "lighting look"
        case .appIcon: "app icon"
        case .title: "title"
        }
    }

    static func symbol(_ kind: CosmeticKind) -> String {
        switch kind {
        case .accentColor: "paintpalette"
        case .dialSkin: "gauge.with.dots.needle.67percent"
        case .winEffect: "sparkles"
        case .lightingLook: "lightbulb"
        case .appIcon: "app.badge"
        case .title: "text.quote"
        }
    }

    /// Where the kind applies, shown once under each section's label. Plain statements, no nudges.
    static func hint(_ kind: CosmeticKind) -> String {
        switch kind {
        case .accentColor: "Replaces the theme's highlight color. Text on it is lightened or darkened to stay readable."
        case .dialSkin: "Changes how the heat dial's arc is drawn. The numbers and layout stay the same."
        case .winEffect: "Replaces the theme's celebration after a win."
        case .lightingLook: "Appears in the Lights tab under Looks, Unlocked. Using it loads it into Lights and sends it to the lantern when your device is connected and not heating."
        case .appIcon: "Changes the home screen icon. iOS shows an alert each time."
        case .title: "The line under your name in the 1v1 lobby."
        }
    }

    static func rarityIcon(_ rarity: CosmeticRarity) -> String {
        switch rarity {
        case .common: "circle.fill"
        case .rare: "diamond.fill"
        case .epic: "hexagon.fill"
        case .legendary: "star.fill"
        }
    }

    /// How an item is obtained, in plain words. `roster` names the bot for a trophy.
    static func source(_ source: CosmeticSource, roster: PersonaRoster) -> String {
        switch source {
        case .level(let n):
            return n <= 0 ? "Starter item" : "Reach level \(n)"
        case .botTrophy(let id):
            let name: String = roster.personas.first { $0.id == id }?.displayName ?? "a bot"
            return "Trophy for beating \(name)"
        case .sticker(let id):
            let name: String = StickerBook.def(id)?.info.name ?? "a sticker"
            return "Earn the \(name) sticker"
        case .capsule:
            return "Capsule machine"
        }
    }
}

/// What using, removing and previewing a cosmetic does. Equip and unequip go through `ProgressionStore`;
/// the app applies them from there (theme tokens, Lights tab, app icon).
@MainActor
enum CollectionActions {
    /// The lighting look an item resolves to (bot palette or fixed palette), nil for an unknown id.
    static func look(for item: Cosmetic, model: AppModel) -> LightingLook? {
        CosmeticLooks.look(for: item, roster: FaceoffHub.store(for: model).roster)
    }

    /// Equip an owned item and apply it. Returns a short problem to show, or nil when it went fine.
    @discardableResult
    static func use(_ item: Cosmetic, model: AppModel) async -> String? {
        let store = ProgressionHub.store(for: model)
        guard store.equip(item.id) != nil else { return "That item isn't in your collection yet." }
        // No haptic here: the Use button's press style already ticked on touch-down.
        switch item.kind {
        case .lightingLook:
            // Loads the look into the Studio. The Studio's own guards decide whether it is shown on the
            // device (connected, not heating).
            if let look = look(for: item, model: model) { model.device.lighting.selectLook(look) }
            return nil
        case .appIcon:
            guard let icon = AlternateIcons.Icon.forCosmeticValue(item.value) else { return nil }
            return await chooseIcon(icon, cosmetic: item, model: model)
        case .accentColor, .dialSkin, .winEffect, .title:
            return nil
        }
    }

    /// What to tell the owner after a lighting look is used: it always loads into the Lights studio; the
    /// studio only sends it to the device when connected and not heating.
    static func lookResultText(model: AppModel) -> String {
        if model.deviceAvailable && !model.device.phase.isRunning {
            return "Loaded in Lights and sent to your lantern. Lights shows whether the device confirmed it."
        }
        let why = model.deviceAvailable ? "a cycle is running" : "your device isn't connected"
        return "Loaded in Lights (Profiles tab) only: \(why), so it isn't on the device."
    }

    /// Take the equipped item of a kind off. The theme goes back to its own look; an equipped app icon
    /// goes back to the theme's icon (or the Terpy T).
    static func remove(_ kind: CosmeticKind, model: AppModel) async {
        let store = ProgressionHub.store(for: model)
        let equippedID: String? = store.equipped.id(for: kind)
        store.unequip(kind)
        guard kind == .appIcon, let id = equippedID, let item = store.catalog.item(id),
              let icon = AlternateIcons.Icon.forCosmeticValue(item.value),
              AlternateIcons.shared.current == icon else { return }
        await AlternateIcons.shared.clearExplicitChoice(themeIconName: ThemeCatalog.appIconName(model.themeID))
        if !AlternateIcons.shared.matchIconToTheme { await AlternateIcons.shared.setIcon(nil) }
    }

    /// Pick an app icon (nil = the Terpy T) from the picker or the Collection. It becomes the owner's explicit
    /// choice, which wins over "Match icon to theme". Keeps the equipped appIcon cosmetic in step.
    @discardableResult
    static func chooseIcon(_ icon: AlternateIcons.Icon?, cosmetic: Cosmetic?, model: AppModel) async -> String? {
        let ok = await AlternateIcons.shared.choose(icon)
        guard ok else { return AlternateIcons.shared.lastError ?? "The icon couldn't be changed." }
        let store = ProgressionHub.store(for: model)
        if let cosmetic { store.equip(cosmetic.id) } else { store.unequip(.appIcon) }
        return nil
    }
}

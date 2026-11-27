import SwiftUI
import UIKit

/// Alternate app icons (v1.1 §3.4). The Tagged "T" (`AppIcon`) stays the primary icon;
/// these are the extra icon-set names shipped in the asset catalog. Settings → Appearance → App icon
/// and the Collection screen pick from them (§5.4). "Match icon to theme" is stored here; an icon the owner
/// chose explicitly wins over it until they clear that choice.
@MainActor
@Observable
final class AlternateIcons {
    /// Icon-set names, exactly as they appear in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`.
    enum Icon: String, CaseIterable, Sendable {
        case sage = "AppIcon-Sage"
        case grandaddyPurp = "AppIcon-GrandaddyPurp"
        case alchemy = "AppIcon-Alchemy"
        // Cosmetic-catalog icons (§5.4).
        case kief = "AppIcon-Kief"
        case goldLeaf = "AppIcon-GoldLeaf"
        case resinDrop = "AppIcon-ResinDrop"
        case lungsOfSteel = "AppIcon-LungsOfSteel"

        var displayName: String {
            switch self {
            case .sage: return "Sage"
            case .grandaddyPurp: return "Grandaddy Purp"
            case .alchemy: return "Alchemy"
            case .kief: return "Kief"
            case .goldLeaf: return "Gold Leaf"
            case .resinDrop: return "Resin Drop"
            case .lungsOfSteel: return "Lungs of Steel"
            }
        }

        /// The catalog `value` (`Cosmetics.json`, kind appIcon) this icon set belongs to; nil for the theme icons.
        var cosmeticValue: String? {
            switch self {
            case .sage, .grandaddyPurp: return nil
            case .alchemy: return "alchemy"
            case .kief: return "kief"
            case .goldLeaf: return "gold-leaf"
            case .resinDrop: return "resin-drop"
            case .lungsOfSteel: return "lungs-of-steel"
            }
        }

        /// The icon set for a catalog appIcon `value`; nil for an unknown value (falls back to the current icon).
        static func forCosmeticValue(_ value: String) -> Icon? {
            allCases.first { $0.cosmeticValue == value }
        }
    }

    static let shared = AlternateIcons()

    static let matchThemeKey = "terpy.altIcons.matchTheme"
    static let explicitKey = "terpy.altIcons.explicit"

    private let defaults: UserDefaults

    /// Currently selected alternate; nil = the primary Tagged "T".
    private(set) var current: Icon?
    /// Last error from `setIcon`, for the UI to show. Cleared on the next success.
    private(set) var lastError: String?
    /// True once the owner picked an icon themselves (picker or Collection). Theme matching then leaves it alone.
    private(set) var chosenExplicitly: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.current = AlternateIcons.readCurrent()
        self.chosenExplicitly = defaults.bool(forKey: AlternateIcons.explicitKey)
    }

    /// "Match icon to theme" flag. Default off (iOS shows an alert on every icon change).
    var matchIconToTheme: Bool {
        get { defaults.bool(forKey: AlternateIcons.matchThemeKey) }
        set { defaults.set(newValue, forKey: AlternateIcons.matchThemeKey) }
    }

    var isSupported: Bool { UIApplication.shared.supportsAlternateIcons }

    private static func readCurrent() -> Icon? {
        guard let name = UIApplication.shared.alternateIconName else { return nil }
        return Icon(rawValue: name)
    }

    /// Switch icon; pass nil for the primary. Returns true on success.
    @discardableResult
    func setIcon(_ icon: Icon?) async -> Bool {
        await setIcon(name: icon?.rawValue)
    }

    /// Switch by asset name; pass nil for the primary icon. Returns true on success.
    @discardableResult
    func setIcon(name: String?) async -> Bool {
        guard isSupported else {
            lastError = "Alternate icons are not supported on this device."
            return false
        }
        if UIApplication.shared.alternateIconName == name {
            current = Icon(rawValue: name ?? "")
            return true
        }
        do {
            try await UIApplication.shared.setAlternateIconName(name)
            current = AlternateIcons.readCurrent()
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Apply a theme's icon when "Match icon to theme" is on and the owner hasn't chosen an icon themselves.
    /// `theme.appIconName == nil` means primary.
    func applyForTheme(iconName: String?) async {
        guard matchIconToTheme, !chosenExplicitly else { return }
        await setIcon(name: iconName)
    }

    /// The owner picked this icon (nil = the Terpy T). It wins over "Match icon to theme" from now on.
    @discardableResult
    func choose(_ icon: Icon?) async -> Bool {
        let ok = await setIcon(icon)
        if ok { setExplicit(true) }
        return ok
    }

    /// Forget the explicit choice so "Match icon to theme" applies again (re-applied now if it is on).
    func clearExplicitChoice(themeIconName: String?) async {
        setExplicit(false)
        await applyForTheme(iconName: themeIconName)
    }

    private func setExplicit(_ on: Bool) {
        chosenExplicitly = on
        defaults.set(on, forKey: AlternateIcons.explicitKey)
    }
}

import SwiftUI
import UIKit

/// Alternate app icons (v1.1 §3.4). The Tagged "T" (`AppIcon`) stays the primary icon;
/// these are the extra icon-set names shipped in the asset catalog. Not wired into
/// Settings yet; the "Match icon to theme" flag is stored here for that wiring.
@MainActor
@Observable
final class AlternateIcons {
    /// Icon-set names, exactly as they appear in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`.
    enum Icon: String, CaseIterable, Sendable {
        case sage = "AppIcon-Sage"
        case grandaddyPurp = "AppIcon-GrandaddyPurp"

        var displayName: String {
            switch self {
            case .sage: return "Sage"
            case .grandaddyPurp: return "Grandaddy Purp"
            }
        }
    }

    static let shared = AlternateIcons()

    static let matchThemeKey = "terpy.altIcons.matchTheme"

    private let defaults: UserDefaults

    /// Currently selected alternate; nil = the primary Tagged "T".
    private(set) var current: Icon?
    /// Last error from `setIcon`, for the UI to show. Cleared on the next success.
    private(set) var lastError: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.current = AlternateIcons.readCurrent()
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

    /// Apply a theme's icon when "Match icon to theme" is on. `theme.appIconName == nil` means primary.
    func applyForTheme(iconName: String?) async {
        guard matchIconToTheme else { return }
        await setIcon(name: iconName)
    }
}

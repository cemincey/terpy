import Foundation
import Observation
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

enum TempUnit: String, CaseIterable, Identifiable, Sendable {
    case fahrenheit, celsius
    var id: String { rawValue }
    var label: String { self == .fahrenheit ? "°F" : "°C" }
}

enum HapticsLevel: String, CaseIterable, Identifiable, Sendable {
    case off, subtle, full
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .subtle: "Subtle"
        case .full: "Full"
        }
    }
}

enum OnboardingStep: String, CaseIterable, Sendable {
    case welcome, theme, bluetooth, scan
}

/// App-wide UI state: theme, appearance, Demo mode, onboarding and tab selection.
///
/// Launch arguments (used by `UITests/TerpyScreenshots`):
/// `-demo` turns Demo mode on · `-screenshotMode` freezes demo values, disables animation and
/// persistence · `-theme glassware|softClay|tagged` · `-appearance system|light|dark` ·
/// `-screen welcome|themes|bluetooth|scan|home|heat|lights|faceoff|settings`.
@MainActor
@Observable
final class AppModel {
    private(set) var themeID: ThemeID
    private(set) var appearance: AppearanceMode
    private(set) var demoMode: Bool
    private(set) var hasOnboarded: Bool
    private(set) var units: TempUnit
    private(set) var haptics: HapticsLevel
    private(set) var reduceMotionOverride: Bool
    private(set) var reduceTransparencyOverride: Bool

    var selectedTab: AppTab = .home
    var onboardingStep: OnboardingStep = .welcome

    let screenshotMode: Bool
    let demo: DemoDeviceSource

    private let defaults: UserDefaults

    private enum Key {
        static let theme = "terpy.theme", appearance = "terpy.appearance", demo = "terpy.demo"
        static let onboarded = "terpy.onboarded", units = "terpy.units", haptics = "terpy.haptics"
        static let reduceMotion = "terpy.reduceMotion", reduceTransparency = "terpy.reduceTransparency"
    }

    init(arguments: [String] = ProcessInfo.processInfo.arguments, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        demo = DemoDeviceSource()
        func arg(_ name: String) -> String? {
            guard let i = arguments.firstIndex(of: "-\(name)"), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        let shots = arguments.contains("-screenshotMode")
        screenshotMode = shots

        themeID = ThemeID(rawValue: arg("theme") ?? (shots ? "" : defaults.string(forKey: Key.theme) ?? "")) ?? .glassware
        appearance = AppearanceMode(rawValue: arg("appearance") ?? (shots ? "" : defaults.string(forKey: Key.appearance) ?? "")) ?? .system
        demoMode = arguments.contains("-demo") || (!shots && defaults.bool(forKey: Key.demo))
        hasOnboarded = !shots && defaults.bool(forKey: Key.onboarded)
        units = TempUnit(rawValue: shots ? "" : defaults.string(forKey: Key.units) ?? "") ?? .fahrenheit
        haptics = HapticsLevel(rawValue: shots ? "" : defaults.string(forKey: Key.haptics) ?? "") ?? .subtle
        reduceMotionOverride = !shots && defaults.bool(forKey: Key.reduceMotion)
        reduceTransparencyOverride = !shots && defaults.bool(forKey: Key.reduceTransparency)

        if let screen = arg("screen") {
            if let tab = AppTab(rawValue: screen) {
                hasOnboarded = true
                selectedTab = tab
            } else {
                hasOnboarded = false
                onboardingStep = switch screen {
                case "themes": .theme
                case "bluetooth": .bluetooth
                case "scan": .scan
                default: .welcome
                }
            }
        }
        if shots { demo.freezeForScreenshots() }
    }

    // MARK: Derived

    /// nil = follow the system. Tagged is always dark.
    var forcedScheme: ColorScheme? {
        if themeID == .tagged { return .dark }
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var deviceAvailable: Bool { demoMode }

    // MARK: Mutations (persisted unless in screenshot mode)

    func setTheme(_ id: ThemeID) { themeID = id; save(id.rawValue, Key.theme) }
    func setAppearance(_ a: AppearanceMode) { appearance = a; save(a.rawValue, Key.appearance) }
    func setUnits(_ u: TempUnit) { units = u; save(u.rawValue, Key.units) }
    func setHaptics(_ h: HapticsLevel) { haptics = h; save(h.rawValue, Key.haptics) }
    func setDemoMode(_ on: Bool) { demoMode = on; save(on, Key.demo) }
    func setReduceMotion(_ on: Bool) { reduceMotionOverride = on; save(on, Key.reduceMotion) }
    func setReduceTransparency(_ on: Bool) { reduceTransparencyOverride = on; save(on, Key.reduceTransparency) }

    func finishOnboarding(demo: Bool) {
        if demo { setDemoMode(true) }
        hasOnboarded = true
        selectedTab = .home
        save(true, Key.onboarded)
    }

    func restartOnboarding() {
        onboardingStep = .welcome
        hasOnboarded = false
        save(false, Key.onboarded)
    }

    private func save(_ value: Any, _ key: String) {
        guard !screenshotMode else { return }
        defaults.set(value, forKey: key)
    }
}

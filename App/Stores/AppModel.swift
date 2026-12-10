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
    case welcome, claim, firstDab
    // Legacy steps: not in the R10 path any more, but deep links and the screenshot harness still
    // resolve them (the views remain in OnboardingView).
    case theme, bluetooth, scan, connect

    /// R10: welcome → claim → first dab. The theme question moved to Home in R9; Bluetooth and
    /// scan merged into one claim screen, and the scripted demo is the last step.
    static var allCases: [OnboardingStep] { [.welcome, .claim, .firstDab] }
}

/// App-wide UI state: theme, appearance, Demo mode, onboarding and tab selection.
///
/// Launch arguments (used by `UITests/TerpyScreenshots`):
/// `-demo` turns Demo mode on · `-screenshotMode` freezes demo values, disables animation and
/// persistence · `-theme glassware|softClay|tagged|sage|grandaddyPurp` · `-appearance system|light|dark` ·
/// `-screen welcome|themes|bluetooth|scan|home|heat|ramp|studio|lights|stats|faceoff|settings` · `-variant <palette>` (themes with sub-palettes).
@MainActor
@Observable
final class AppModel {
    private(set) var themeID: ThemeID
    /// Sub-palette inside the theme (Alchemy's OPUS palette); nil = the theme's default. Themes without
    /// variants ignore it.
    private(set) var themeVariant: String?
    /// Settings → CRT texture (themes that have one). Default on; Increase Contrast turns it off regardless.
    private(set) var crtEnabled: Bool
    /// Ritual or Laboratory for the screen the owner is on (`TScreen` sets it); read by the CRT overlay.
    var screenMode: ScreenMode = .laboratory
    private(set) var appearance: AppearanceMode
    private(set) var demoMode: Bool
    private(set) var hasOnboarded: Bool
    /// R9: true once the owner has chosen a look (or skipped the one-time invitation). The theme
    /// question moved to after the first cycle; new installs start on the default theme.
    private(set) var themePicked: Bool
    /// R10: set when the owner takes a Demo path through onboarding, so the scripted first-dab
    /// walkthrough ends in Demo mode. Never persisted; a fresh launch re-reads the device source.
    private(set) var onboardingUsesDemo = false
    private(set) var units: TempUnit
    private(set) var haptics: HapticsLevel
    /// Settings → Sound effects (N3 §4.3). Default on; mirrored into `SoundService.enabled`.
    private(set) var soundEffects: Bool
    private(set) var reduceMotionOverride: Bool
    private(set) var reduceTransparencyOverride: Bool

    var selectedTab: AppTab = .home
    /// Text of a `terpy://ramp` link opened from outside the app. The Ramp page shows it as an import
    /// preview; nothing is saved, armed or sent to the device until the owner taps Save.
    var pendingRampImport: String?
    /// Settings is not a tab (v2 D1): a gear in every tab's header pushes it onto that tab's stack.
    /// `ShellView` shows it through this flag, so any screen can open it with `openSettings()`.
    var showSettings = false
    func openSettings() { showSettings = true }
    /// V1: internal Demo/screenshot-only primitives preview.
    var showPrimitives = false
    /// True while a screen's own Start/Stop/Boost row (`HeatActionArea`) is on screen. The shell's
    /// cycle strip hides then, so Stop is never shown twice, and returns the moment it scrolls away.
    var inlineHeatActionsVisible = false
    var onboardingStep: OnboardingStep = .welcome

    let screenshotMode: Bool
    /// Internal simulator harness only: use the plate engine without registering a new theme.
    let contrastProbe: Bool
    let plateEnginePreview: Bool
    /// Bluetooth: scan, claimed devices, transports (App/BLE).
    let connections: ConnectionManager
    /// The live device surface for every screen (Demo or the claimed Proxy).
    let device: DeviceStore

    private let defaults: UserDefaults

    private enum Key {
        static let theme = "terpy.theme", appearance = "terpy.appearance", demo = "terpy.demo"
        static let onboarded = "terpy.onboarded", units = "terpy.units", haptics = "terpy.haptics"
        static let sound = "terpy.soundEffects"
        static let reduceMotion = "terpy.reduceMotion", reduceTransparency = "terpy.reduceTransparency"
        static let themeVariant = "terpy.themeVariant", crt = "terpy.crt"
        static let themePicked = "terpy.themePicked"
    }

    init(arguments: [String] = ProcessInfo.processInfo.arguments, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let shotsArg = arguments.contains("-screenshotMode")
        connections = ConnectionManager(defaults: defaults, persist: !shotsArg)
        device = DeviceStore(connections: connections)
        func arg(_ name: String) -> String? {
            guard let i = arguments.firstIndex(of: "-\(name)"), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        let shots = arguments.contains("-screenshotMode")
        screenshotMode = shots
        contrastProbe = shots && arguments.contains("-demo") && arg("screen") == "contrast"
        plateEnginePreview = shots && arguments.contains("-demo") && arguments.contains("-plate-engine-preview")

        themeID = ThemeID(rawValue: arg("theme") ?? (shots ? "" : defaults.string(forKey: Key.theme) ?? "")) ?? .glassware
        themeVariant = arg("variant") ?? (shots ? nil : defaults.string(forKey: Key.themeVariant))
        crtEnabled = shots || defaults.object(forKey: Key.crt) == nil ? true : defaults.bool(forKey: Key.crt)
        appearance = AppearanceMode(rawValue: arg("appearance") ?? (shots ? "" : defaults.string(forKey: Key.appearance) ?? "")) ?? .system
        demoMode = arguments.contains("-demo") || (!shots && defaults.bool(forKey: Key.demo))
        hasOnboarded = !shots && defaults.bool(forKey: Key.onboarded)
        let savedPick: Bool? = defaults.object(forKey: Key.themePicked).map { _ in defaults.bool(forKey: Key.themePicked) }
        themePicked = shots || (savedPick ?? (defaults.string(forKey: Key.theme) != nil))
        units = TempUnit(rawValue: shots ? "" : defaults.string(forKey: Key.units) ?? "") ?? .fahrenheit
        let hapticsLevel = HapticsLevel(rawValue: shots ? "" : defaults.string(forKey: Key.haptics) ?? "") ?? .subtle
        haptics = hapticsLevel
        Haptics.level = shots ? .off : hapticsLevel
        let sound = shots || defaults.object(forKey: Key.sound) == nil ? true : defaults.bool(forKey: Key.sound)
        soundEffects = sound
        SoundService.enabled = sound && !shots
        reduceMotionOverride = !shots && defaults.bool(forKey: Key.reduceMotion)
        reduceTransparencyOverride = !shots && defaults.bool(forKey: Key.reduceTransparency)

        if let screen = arg("screen") {
            if let tab = AppTab(rawValue: screen) {
                hasOnboarded = true
                selectedTab = tab
            } else if screen == "settings" {
                hasOnboarded = true
                selectedTab = .home
                showSettings = true
            } else if screen == "primitives" {
                hasOnboarded = true
                selectedTab = .home
                showPrimitives = true
            } else {
                hasOnboarded = false
                onboardingStep = switch screen {
                case "themes": .theme
                case "bluetooth": .bluetooth
                case "scan": .scan
                case "claim": .claim
                case "firstDab": .firstDab
                default: .welcome
                }
            }
        }
        if shots {
            // V2 screenshot harness: `-dab prep` captures the idle state; default is Live.
            device.freezeForScreenshots(prep: arg("dab") == "prep")
        } else {
            activateSource()
            // Synthesize every cue once at launch (no audio files; nothing plays from this).
            SoundService.shared.prepare()
        }
    }

    /// Pick the device source: Demo if on; else the claimed device once onboarded.
    /// Never creates the Bluetooth manager (permission prompt) unless a device is already claimed.
    func activateSource() {
        if demoMode {
            device.useDemo()
        } else if hasOnboarded, let claimed = connections.primary {
            device.useDevice(claimed.id)
        } else {
            device.disconnectAll()
        }
    }

    func scenePhaseChanged(active: Bool) {
        guard !screenshotMode else { return }
        device.scenePhaseChanged(active: active)
    }

    // MARK: Derived

    /// nil = follow the system. Dark-only themes (the `supportsLight` token: Tagged, Sage,
    /// Grandaddy Purp) are always dark.
    var forcedScheme: ColorScheme? {
        if !themeID.supportsLight { return .dark }
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// True when Home has live values to show (Demo or a connected device).
    var deviceAvailable: Bool { device.isConnected }

    // MARK: Mutations (persisted unless in screenshot mode)

    func setTheme(_ id: ThemeID) {
        themeID = id
        themePicked = true
        save(id.rawValue, Key.theme)
        save(true, Key.themePicked)
    }

    /// The one-time post-first-dab invitation was dismissed without changing the theme.
    func markThemePicked() {
        themePicked = true
        save(true, Key.themePicked)
    }
    func setThemeVariant(_ id: String?) {
        if themeID == .alchemy, let id, ThemeCatalog.variants(themeID).contains(where: { $0.id == id }) {
            setAppearance(id == "Albedo" ? .light : .dark)
        }
        themeVariant = id
        if let id { save(id, Key.themeVariant) } else if !screenshotMode { defaults.removeObject(forKey: Key.themeVariant) }
    }
    func setCRT(_ on: Bool) { crtEnabled = on; save(on, Key.crt) }
    func setAppearance(_ a: AppearanceMode) {
        if a != .light, themeID == .alchemy, themeVariant == "Albedo" {
            themeVariant = nil
            if !screenshotMode { defaults.removeObject(forKey: Key.themeVariant) }
        }
        appearance = a
        save(a.rawValue, Key.appearance)
    }
    func setUnits(_ u: TempUnit) { units = u; save(u.rawValue, Key.units) }
    func setHaptics(_ h: HapticsLevel) { haptics = h; Haptics.level = screenshotMode ? .off : h; save(h.rawValue, Key.haptics) }
    func setSoundEffects(_ on: Bool) {
        soundEffects = on
        SoundService.enabled = on && !screenshotMode
        if !on { SoundService.shared.stopAll() }
        save(on, Key.sound)
    }
    func setDemoMode(_ on: Bool) {
        guard on != demoMode else { return }
        demoMode = on
        save(on, Key.demo)
        if !screenshotMode { activateSource() }
    }
    func setReduceMotion(_ on: Bool) { reduceMotionOverride = on; save(on, Key.reduceMotion) }
    func setReduceTransparency(_ on: Bool) { reduceTransparencyOverride = on; save(on, Key.reduceTransparency) }

    func finishOnboarding(demo: Bool) {
        hasOnboarded = true
        selectedTab = .home
        save(true, Key.onboarded)
        if demo { setDemoMode(true) } else { setDemoMode(false) }
    }

    /// R10: take the Demo path through onboarding. The first-dab walkthrough never heats anything,
    /// but finishing it should land in the device source the owner chose.
    func useDemoForOnboarding() {
        onboardingUsesDemo = true
        onboardingStep = .firstDab
    }

    /// A real device is claimed and connected: the scripted walkthrough comes next.
    func continueAfterClaim() {
        onboardingUsesDemo = false
        onboardingStep = .firstDab
    }

    /// End of the scripted first dab. Applies the source chosen earlier; no device was touched.
    func finishFirstDab() {
        finishOnboarding(demo: onboardingUsesDemo)
    }

    /// Onboarding: the owner tapped a scanned device. Claims it (the only way a device becomes
    /// connectable) and starts connect → unlock → device info → first-connect backup.
    func claimAndConnect(_ found: DiscoveredDevice) {
        connections.stopScan()
        let claimed = connections.claim(found)
        if demoMode { demoMode = false; save(false, Key.demo) }
        onboardingUsesDemo = false
        device.useDevice(claimed.id)
        // R10: the claim screen carries the connection state, name and first-dab invite inline.
        onboardingStep = .claim
    }

    /// Settings → Device → Claim a device: back into onboarding at the claim step.
    func startClaiming() {
        onboardingStep = .claim
        onboardingUsesDemo = false
        showSettings = false
        hasOnboarded = false
    }

    func restartOnboarding() {
        onboardingStep = .welcome
        onboardingUsesDemo = false
        showSettings = false
        hasOnboarded = false
        save(false, Key.onboarded)
    }

    private func save(_ value: Any, _ key: String) {
        guard !screenshotMode else { return }
        defaults.set(value, forKey: key)
    }
}

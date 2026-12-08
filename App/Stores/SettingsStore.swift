import Foundation
import Observation
import SwiftUI
import TerpyKit
import UIKit
import UserNotifications

/// Plain-language text for any error the M8 screens show.
func m8ErrorText(_ error: Error) -> String {
    if let e = error as? TerpyError { return e.userMessage }
    if let e = error as? AdvancedConsolePolicy.Refusal { return e.description }
    if let e = error as? DeviceSettingError { return e.description }
    if let e = error as? BackupError { return e.description }
    return error.localizedDescription
}

/// The M8 stores, created once and shared (same pattern as `FaceoffHub`).
@MainActor
enum M8Hub {
    private static var settingsStore: SettingsStore?
    private static var statsStore: StatsStore?
    private static var careStore: CareStore?
    private static var backupStore: AppBackupStore?

    static func settings(_ model: AppModel) -> SettingsStore {
        if let settingsStore { return settingsStore }
        let s = SettingsStore(model: model)
        settingsStore = s
        return s
    }

    static func stats(_ model: AppModel) -> StatsStore {
        if let statsStore { return statsStore }
        let s = StatsStore(model: model)
        statsStore = s
        return s
    }

    static func care(_ model: AppModel) -> CareStore {
        if let careStore { return careStore }
        let s = CareStore(model: model)
        careStore = s
        return s
    }

    static func backup(_ model: AppModel) -> AppBackupStore {
        if let backupStore { return backupStore }
        let s = AppBackupStore(model: model)
        backupStore = s
        return s
    }
}

/// App-level settings that M8 adds (§7.10): notification toggles per type, temperature caps,
/// clock sync, pacing, auto-backup, Advanced. Theme/units/haptics/demo stay on `AppModel`.
/// "Unsafe writes" is deliberately not persisted: it re-locks on every launch.
@MainActor
@Observable
final class SettingsStore {
    private let model: AppModel
    private let defaults: UserDefaults
    private let persist: Bool

    var notifyReady: Bool { didSet { save(notifyReady, Key.ready); applyToHeat() } }
    var notifyCycleDone: Bool { didSet { save(notifyCycleDone, Key.done); applyToHeat() } }
    var notifyBatteryLow: Bool { didSet { save(notifyBatteryLow, Key.batteryLow) } }
    var notifyChargingDone: Bool { didSet { save(notifyChargingDone, Key.chargingDone) } }
    var notifyCleaningDue: Bool { didSet { save(notifyCleaningDue, Key.cleaning); M8Hub.care(model).rescheduleReminders() } }
    var notifySigningExpiry: Bool { didSet { save(notifySigningExpiry, Key.signing); M8Services.shared?.applySigningPreference() } }
    var notifyDailyChallenge: Bool { didSet { save(notifyDailyChallenge, Key.daily); M8Services.shared?.scheduleDailyChallenge() } }

    /// Warn-above cap (boost may not pass it; §7.10 default 560 °F). Clamped ≤ never-exceed.
    var warnAboveF: Double { didSet { save(warnAboveF, Key.warn); applyToHeat() } }
    /// Never-exceed cap (≤ 590 °F, the device-safety floor).
    var neverExceedF: Double { didSet { save(neverExceedF, Key.never); applyToHeat() } }
    /// R13: chamber pearl size. Calibrates the draw detector only; heat, temp and time are untouched.
    var terpPearls: TerpPearlSize { didSet { save(terpPearls.rawValue, Key.pearls); applyToHeat() } }
    /// R15 M6: glass and cap, same rule — draw detector only.
    var chamberGlass: ChamberGlass { didSet { save(chamberGlass.rawValue, Key.glass); applyToHeat() } }
    var chamberCap: ChamberCap { didSet { save(chamberCap.rawValue, Key.cap); applyToHeat() } }
    var autoClockSync: Bool { didSet { save(autoClockSync, Key.clock) } }
    var pacingEnabled: Bool { didSet { save(pacingEnabled, Key.pacing) } }
    var toleranceBreakEnabled: Bool { didSet { save(toleranceBreakEnabled, Key.breaks) } }
    var autoBackup: TerpySettingsSnapshot.AutoBackup { didSet { save(autoBackup.rawValue, Key.autoBackup) } }
    /// Same key the M3 Settings screen used for "Show advanced".
    var advancedEnabled: Bool { didSet { save(advancedEnabled, Key.advanced) } }

    /// Raw frame console unlock — in memory only, so it re-locks when Terpy restarts (§7.10).
    var unsafeWritesUnlocked = false

    /// Last values read from the device (Settings → Device), kept for backups and battery notices.
    var lastReadout: DeviceSettingsReadout?

    private enum Key {
        static let ready = "terpy.notify.ready", done = "terpy.notify.cycleDone", batteryLow = "terpy.notify.batteryLow"
        static let chargingDone = "terpy.notify.chargingDone", cleaning = "terpy.notify.cleaningDue"
        static let signing = "terpy.notify.signingExpiry", daily = "terpy.notify.dailyChallenge"
        static let warn = "terpy.caps.warnF", never = "terpy.caps.neverF", clock = "terpy.device.autoClockSync"
        static let pacing = "terpy.stats.pacing", breaks = "terpy.stats.toleranceBreak"
        static let autoBackup = "terpy.backup.auto", advanced = "terpy.showAdvanced"
        static let pearls = "terpy.draw.terpPearls"
        static let glass = "terpy.draw.chamberGlass"
        static let cap = "terpy.draw.chamberCap"
        static var all: [String] {
            [ready, done, batteryLow, chargingDone, cleaning, signing, daily, warn, never, clock, pacing, breaks, autoBackup, advanced, pearls, glass, cap]
        }
    }

    static let capRange: ClosedRange<Double> = HeatLimits().minF...HeatLimits().maxF

    init(model: AppModel, defaults: UserDefaults = .standard) {
        self.model = model
        self.defaults = defaults
        persist = !model.screenshotMode
        let d = TerpySettingsSnapshot()
        func bool(_ k: String, _ fallback: Bool) -> Bool { defaults.object(forKey: k) == nil ? fallback : defaults.bool(forKey: k) }
        func num(_ k: String, _ fallback: Double) -> Double { defaults.object(forKey: k) == nil ? fallback : defaults.double(forKey: k) }
        notifyReady = bool(Key.ready, d.notifyReady)
        notifyCycleDone = bool(Key.done, d.notifyCycleDone)
        notifyBatteryLow = bool(Key.batteryLow, d.notifyBatteryLow)
        notifyChargingDone = bool(Key.chargingDone, d.notifyChargingDone)
        notifyCleaningDue = bool(Key.cleaning, d.reminders.cleaningDue)
        notifySigningExpiry = bool(Key.signing, d.reminders.signingExpiry)
        notifyDailyChallenge = bool(Key.daily, d.notifyDailyChallenge)
        var caps = d
        caps.neverExceedF = num(Key.never, d.neverExceedF)
        caps.warnAboveF = num(Key.warn, d.warnAboveF)
        caps.clampCaps()
        warnAboveF = caps.warnAboveF
        neverExceedF = caps.neverExceedF
        terpPearls = TerpPearlSize(rawValue: defaults.string(forKey: Key.pearls) ?? "") ?? .none
        chamberGlass = ChamberGlass(rawValue: defaults.string(forKey: Key.glass) ?? "") ?? .stock
        chamberCap = ChamberCap(rawValue: defaults.string(forKey: Key.cap) ?? "") ?? .stock
        autoClockSync = bool(Key.clock, d.device.autoClockSync)
        pacingEnabled = bool(Key.pacing, false)
        toleranceBreakEnabled = bool(Key.breaks, false)
        autoBackup = TerpySettingsSnapshot.AutoBackup(rawValue: defaults.string(forKey: Key.autoBackup) ?? "") ?? .off
        advancedEnabled = bool(Key.advanced, false)
        applyToHeat()
    }

    /// Set both caps through the clamp (§12.1: never-exceed ≤ 590 °F, warn ≤ never-exceed).
    func setCaps(warn: Double, never: Double) {
        var s = TerpySettingsSnapshot()
        s.neverExceedF = never
        s.warnAboveF = warn
        s.clampCaps()
        if neverExceedF != s.neverExceedF { neverExceedF = s.neverExceedF }
        if warnAboveF != s.warnAboveF { warnAboveF = s.warnAboveF }
    }

    /// Push the caps and notification kinds into M4's heat store.
    func applyToHeat() {
        let heat = model.device.heat
        heat.warnLimitF = warnAboveF
        heat.neverExceedF = neverExceedF
        heat.setChamber(ChamberSetup(pearls: terpPearls, glass: chamberGlass, cap: chamberCap))
        var kinds: Set<HeatNotice.Kind> = [.emergencyStop]
        if notifyReady { kinds.insert(.ready) }
        if notifyCycleDone { kinds.insert(.cycleDone) }
        heat.allowedNotices = kinds
    }

    // MARK: Snapshot (backup) and restore

    func snapshot() -> TerpySettingsSnapshot {
        var s = TerpySettingsSnapshot()
        s.themeID = model.themeID.rawValue
        s.themeVariant = model.themeVariant
        s.crtOverride = model.crtEnabled ? nil : false
        s.tempUnit = model.units == .celsius ? .celsius : .fahrenheit
        s.haptics = TerpySettingsSnapshot.Haptics(rawValue: model.haptics.rawValue) ?? .subtle
        s.reduceMotionOverride = model.reduceMotionOverride
        s.reduceTransparencyOverride = model.reduceTransparencyOverride
        s.warnAboveF = warnAboveF
        s.neverExceedF = neverExceedF
        s.holdToStart = true
        s.notifyReady = notifyReady
        s.notifyCycleDone = notifyCycleDone
        s.notifyBatteryLow = notifyBatteryLow
        s.notifyChargingDone = notifyChargingDone
        s.notifyDailyChallenge = notifyDailyChallenge
        s.reminders.cleaningDue = notifyCleaningDue
        s.reminders.signingExpiry = notifySigningExpiry
        s.demoMode = model.demoMode
        s.autoBackup = autoBackup
        s.pacingEnabled = pacingEnabled
        s.toleranceBreakEnabled = toleranceBreakEnabled
        s.advancedEnabled = advancedEnabled
        s.device.autoClockSync = autoClockSync
        if let r = lastReadout {
            s.device.deviceName = r.deviceName
            s.device.chargeLimit = r.chargeLimitPercent.flatMap { try? ChargeLimitSetting(percent: $0) }
            s.device.lowBatteryWarning = r.lowBatteryPercent.flatMap { try? LowBatteryWarningSetting(percent: $0) }
            s.device.stealth = r.stealth
        }
        s.clampCaps()
        return s
    }

    /// Apply a restored snapshot to the app. Device-side values are NOT written to the device
    /// (device writes need the owner's tap in Settings → Device); Demo mode is left as it is.
    func apply(_ s: TerpySettingsSnapshot) {
        if let id = ThemeID(rawValue: s.themeID) { model.setTheme(id) }
        model.setThemeVariant(s.themeVariant)
        model.setCRT(s.crtOverride ?? true)
        model.setUnits(s.tempUnit == .celsius ? .celsius : .fahrenheit)
        if let h = HapticsLevel(rawValue: s.haptics.rawValue) { model.setHaptics(h) }
        if let v = s.reduceMotionOverride { model.setReduceMotion(v) }
        if let v = s.reduceTransparencyOverride { model.setReduceTransparency(v) }
        setCaps(warn: s.warnAboveF, never: s.neverExceedF)
        notifyReady = s.notifyReady
        notifyCycleDone = s.notifyCycleDone
        notifyBatteryLow = s.notifyBatteryLow
        notifyChargingDone = s.notifyChargingDone
        notifyDailyChallenge = s.notifyDailyChallenge
        notifyCleaningDue = s.reminders.cleaningDue
        notifySigningExpiry = s.reminders.signingExpiry
        autoBackup = s.autoBackup
        pacingEnabled = s.pacingEnabled
        toleranceBreakEnabled = s.toleranceBreakEnabled
        advancedEnabled = s.advancedEnabled
        autoClockSync = s.device.autoClockSync
    }

    func resetToDefaults() {
        for k in Key.all { defaults.removeObject(forKey: k) }
        apply(TerpySettingsSnapshot())
        unsafeWritesUnlocked = false
    }

    private func save(_ value: Any, _ key: String) {
        guard persist else { return }
        defaults.set(value, forKey: key)
    }
}

/// M8's app-lifetime work (one hook in `TerpyApp.init`): clock sync on connect, battery samples
/// for Care, battery-low / charging-done notices, cleaning reminders, auto-backup when due, the
/// daily-challenge reminder and the signing-reminder toggle. Never starts heat (§12.1).
@MainActor
final class M8Services {
    static private(set) var shared: M8Services?

    private let model: AppModel
    private var loop: Task<Void, Never>?
    private var wasConnected = false
    private var lowNoticeSent = false
    private var fullNoticeSent = false
    private var observer: NSObjectProtocol?

    static let dailyChallengeID = "terpy.faceoff.daily"
    static let batteryLowID = "terpy.battery.low"
    static let chargingDoneID = "terpy.battery.full"

    static func install(_ model: AppModel) {
        guard shared == nil, !model.screenshotMode else { return }
        let s = M8Services(model: model)
        shared = s
        s.start()
    }

    private init(model: AppModel) { self.model = model }

    private func start() {
        _ = M8Hub.settings(model)   // pushes caps + notice kinds into HeatStore now
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.becameActive() }
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        becameActive()
    }

    private func becameActive() {
        M8Hub.backup(model).runAutoBackupIfDue()
        M8Hub.care(model).rescheduleReminders()
        scheduleDailyChallenge()
        applySigningPreference()
    }

    private func tick() {
        let dev = model.device
        let connected = dev.link.isConnected
        if connected && !wasConnected { connectedNow() }
        wasConnected = connected
        guard connected else { return }
        let pct = dev.battery * 100
        if dev.dashboard.batteryPct != nil {
            M8Hub.care(model).noteBattery(percent: pct, charging: dev.isCharging)
            batteryNotices(pct: pct, charging: dev.isCharging)
        }
    }

    private func connectedNow() {
        let settings = M8Hub.settings(model)
        let dev = model.device
        Task {
            if settings.autoClockSync, let line = try? await dev.syncClockIfNeeded() {
                dev.log.log(.info, "clock: \(line)")
            }
            if let r = await dev.readDeviceSettings() { settings.lastReadout = r }
        }
    }

    private func batteryNotices(pct: Double, charging: Bool) {
        let settings = M8Hub.settings(model)
        let low = settings.lastReadout?.lowBatteryPercent ?? 15
        if !charging, pct <= low {
            if !lowNoticeSent, settings.notifyBatteryLow {
                post(Self.batteryLowID, "Puffco battery at \(Int(pct.rounded())) %", "Charge it soon. Heat may refuse below 12 %.")
            }
            lowNoticeSent = true
        } else if pct > low + 5 || charging {
            lowNoticeSent = false
        }
        let limit = settings.lastReadout?.chargeLimitPercent ?? 100
        if charging, pct >= limit - 1 {
            if !fullNoticeSent, settings.notifyChargingDone {
                post(Self.chargingDoneID, "Puffco charged", "Battery at \(Int(pct.rounded())) % (limit \(Int(limit)) %).")
            }
            fullNoticeSent = true
        } else if !charging {
            fullNoticeSent = false
        }
    }

    private func post(_ id: String, _ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.threadIdentifier = "battery"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    /// Daily Challenge reminder at 10:00 (off by default).
    func scheduleDailyChallenge() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.dailyChallengeID])
        guard M8Hub.settings(model).notifyDailyChallenge else { return }
        let content = UNMutableNotificationContent()
        content.title = "Today's 1v1 challenge is up"
        content.body = "A new Daily Challenge is waiting in Terpy."
        var when = DateComponents()
        when.hour = 10
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        let request = UNNotificationRequest(identifier: Self.dailyChallengeID, content: content, trigger: trigger)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    /// M9 schedules the signing reminder on every foreground day; when the owner turns it off,
    /// remove it again a moment later (M9's scheduling is async).
    func applySigningPreference() {
        guard !M8Hub.settings(model).notifySigningExpiry else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [SigningExpiry.notificationID])
        }
    }
}

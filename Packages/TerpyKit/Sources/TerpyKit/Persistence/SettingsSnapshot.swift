import Foundation

/// App settings as stored in a backup (§7.10 App / Data & privacy). The app's live settings
/// store maps to and from this. Every field has a default, and decoding fills missing fields,
/// so a backup from an older app restores cleanly.
public struct TerpySettingsSnapshot: Codable, Sendable, Equatable {
    public enum Haptics: String, Codable, Sendable, CaseIterable { case off, subtle, full }
    public enum AutoBackup: String, Codable, Sendable, CaseIterable { case off, daily, weekly }

    public var themeID: String
    /// Sub-palette inside a theme (Alchemy's OPUS palette, v2 R3); nil = the theme's default.
    public var themeVariant: String?
    /// CRT texture on/off for themes that have one (v2 R3); nil = on.
    public var crtOverride: Bool?
    public var accentOverride: String?
    public var appIconID: String?
    public var tempUnit: TempUnit
    public var haptics: Haptics
    public var sounds: Bool
    public var reduceMotionOverride: Bool?
    public var reduceTransparencyOverride: Bool?
    public var warnAboveF: Double
    public var neverExceedF: Double
    public var holdToStart: Bool
    public var notifyReady: Bool
    public var notifyCycleDone: Bool
    public var notifyBatteryLow: Bool
    public var notifyChargingDone: Bool
    public var notifyDailyChallenge: Bool
    public var reminders: ReminderPreferences
    public var keepConnected: Bool
    public var autoReconnect: Bool
    public var logSessionsInBackground: Bool
    public var sessionLiveActivity: Bool
    public var demoMode: Bool
    public var autoBackup: AutoBackup
    /// Off by default (§7.9, §12.2).
    public var pacingEnabled: Bool
    public var toleranceBreakEnabled: Bool
    public var advancedEnabled: Bool
    public var device: DeviceSettingsSnapshot

    public init(themeID: String = "glassware", accentOverride: String? = nil, appIconID: String? = nil,
                tempUnit: TempUnit = .fahrenheit, haptics: Haptics = .subtle, sounds: Bool = false,
                reduceMotionOverride: Bool? = nil, reduceTransparencyOverride: Bool? = nil,
                warnAboveF: Double = 560, neverExceedF: Double = 590, holdToStart: Bool = true,
                notifyReady: Bool = true, notifyCycleDone: Bool = true, notifyBatteryLow: Bool = true,
                notifyChargingDone: Bool = false, notifyDailyChallenge: Bool = false,
                reminders: ReminderPreferences = ReminderPreferences(), keepConnected: Bool = true,
                autoReconnect: Bool = true, logSessionsInBackground: Bool = true, sessionLiveActivity: Bool = true,
                demoMode: Bool = false, autoBackup: AutoBackup = .off, pacingEnabled: Bool = false,
                toleranceBreakEnabled: Bool = false, advancedEnabled: Bool = false,
                device: DeviceSettingsSnapshot = DeviceSettingsSnapshot(),
                themeVariant: String? = nil, crtOverride: Bool? = nil) {
        self.themeID = themeID
        self.themeVariant = themeVariant
        self.crtOverride = crtOverride
        self.accentOverride = accentOverride
        self.appIconID = appIconID
        self.tempUnit = tempUnit
        self.haptics = haptics
        self.sounds = sounds
        self.reduceMotionOverride = reduceMotionOverride
        self.reduceTransparencyOverride = reduceTransparencyOverride
        self.warnAboveF = warnAboveF
        self.neverExceedF = neverExceedF
        self.holdToStart = holdToStart
        self.notifyReady = notifyReady
        self.notifyCycleDone = notifyCycleDone
        self.notifyBatteryLow = notifyBatteryLow
        self.notifyChargingDone = notifyChargingDone
        self.notifyDailyChallenge = notifyDailyChallenge
        self.reminders = reminders
        self.keepConnected = keepConnected
        self.autoReconnect = autoReconnect
        self.logSessionsInBackground = logSessionsInBackground
        self.sessionLiveActivity = sessionLiveActivity
        self.demoMode = demoMode
        self.autoBackup = autoBackup
        self.pacingEnabled = pacingEnabled
        self.toleranceBreakEnabled = toleranceBreakEnabled
        self.advancedEnabled = advancedEnabled
        self.device = device
        clampCaps()
    }

    /// Keep the temperature caps inside the device limits (§12.1): never-exceed ≤ 590 °F,
    /// warn ≤ never-exceed, both ≥ 350 °F.
    public mutating func clampCaps(limits: HeatLimits = HeatLimits()) {
        neverExceedF = limits.clamp(neverExceedF)
        warnAboveF = Swift.min(limits.clamp(warnAboveF), neverExceedF)
    }

    private enum CodingKeys: String, CodingKey {
        case themeID, accentOverride, appIconID, tempUnit, haptics, sounds, reduceMotionOverride,
             reduceTransparencyOverride, warnAboveF, neverExceedF, holdToStart, notifyReady, notifyCycleDone,
             notifyBatteryLow, notifyChargingDone, notifyDailyChallenge, reminders, keepConnected, autoReconnect,
             logSessionsInBackground, sessionLiveActivity, demoMode, autoBackup, pacingEnabled,
             toleranceBreakEnabled, advancedEnabled, device, themeVariant, crtOverride
    }

    public init(from decoder: Decoder) throws {
        let d = TerpySettingsSnapshot()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T {
            // A wrong-typed or unknown enum value falls back to the default instead of failing the restore.
            ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? fallback
        }
        func o<T: Decodable>(_ k: CodingKeys, _ fallback: T?) -> T? {
            ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? fallback
        }
        self.init(themeID: v(.themeID, d.themeID), accentOverride: o(.accentOverride, d.accentOverride),
                  appIconID: o(.appIconID, d.appIconID), tempUnit: v(.tempUnit, d.tempUnit),
                  haptics: v(.haptics, d.haptics), sounds: v(.sounds, d.sounds),
                  reduceMotionOverride: o(.reduceMotionOverride, d.reduceMotionOverride),
                  reduceTransparencyOverride: o(.reduceTransparencyOverride, d.reduceTransparencyOverride),
                  warnAboveF: v(.warnAboveF, d.warnAboveF), neverExceedF: v(.neverExceedF, d.neverExceedF),
                  holdToStart: v(.holdToStart, d.holdToStart), notifyReady: v(.notifyReady, d.notifyReady),
                  notifyCycleDone: v(.notifyCycleDone, d.notifyCycleDone),
                  notifyBatteryLow: v(.notifyBatteryLow, d.notifyBatteryLow),
                  notifyChargingDone: v(.notifyChargingDone, d.notifyChargingDone),
                  notifyDailyChallenge: v(.notifyDailyChallenge, d.notifyDailyChallenge),
                  reminders: v(.reminders, d.reminders), keepConnected: v(.keepConnected, d.keepConnected),
                  autoReconnect: v(.autoReconnect, d.autoReconnect),
                  logSessionsInBackground: v(.logSessionsInBackground, d.logSessionsInBackground),
                  sessionLiveActivity: v(.sessionLiveActivity, d.sessionLiveActivity),
                  demoMode: v(.demoMode, d.demoMode), autoBackup: v(.autoBackup, d.autoBackup),
                  pacingEnabled: v(.pacingEnabled, d.pacingEnabled),
                  toleranceBreakEnabled: v(.toleranceBreakEnabled, d.toleranceBreakEnabled),
                  advancedEnabled: v(.advancedEnabled, d.advancedEnabled), device: v(.device, d.device),
                  themeVariant: o(.themeVariant, d.themeVariant), crtOverride: o(.crtOverride, d.crtOverride))
    }
}

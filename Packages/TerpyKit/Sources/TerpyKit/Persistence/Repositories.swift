import Foundation

// Repository protocols the app's SwiftData layer implements (M8). TerpyKit stays
// SwiftData-free; these talk only in TerpyKit value types. Methods are `async throws` so a
// `@MainActor` SwiftData store can conform, and so can the in-memory actor used in tests.

public protocol ProfileRepository {
    func allProfiles() async throws -> [Profile]
    func saveProfile(_ p: Profile) async throws
    func deleteProfile(id: String) async throws
}

public protocol PresetRepository {
    /// User presets only (built-ins come from `BuiltInPresets`).
    func allUserPresets() async throws -> [Preset]
    func saveUserPreset(_ p: Preset) async throws
    func deleteUserPreset(id: String) async throws
}

public protocol LightingPresetRepository {
    func allLightingPresets() async throws -> [LightingPreset]
    func saveLightingPreset(_ p: LightingPreset) async throws
    func deleteLightingPreset(id: String) async throws
}

public protocol SlotSetRepository {
    func allSlotSets() async throws -> [SlotSet]
    func saveSlotSet(_ s: SlotSet) async throws
    func deleteSlotSet(id: String) async throws
}

public protocol SessionRepository {
    /// Sessions with `startedAt` in `[from, to)`, oldest first. nil bounds = open.
    func sessions(from: Date?, to: Date?) async throws -> [SessionHistoryRecord]
    func saveSession(_ s: SessionHistoryRecord) async throws
    func deleteSession(id: String) async throws
}

public protocol FaceoffStateRepository {
    func loadFaceoff() async throws -> FaceoffBackup
    func saveFaceoff(_ f: FaceoffBackup) async throws
}

public protocol SettingsRepository {
    func loadSettings() async throws -> TerpySettingsSnapshot
    func saveSettings(_ s: TerpySettingsSnapshot) async throws
}

public protocol CareRepository {
    func loadCare() async throws -> CareState
    func saveCare(_ c: CareState) async throws
    func allToleranceBreaks() async throws -> [ToleranceBreak]
    func saveToleranceBreaks(_ b: [ToleranceBreak]) async throws
}

/// N4 Progression and N5 The House (backup schema 3). `load` returns nil when the phone has none yet.
public protocol RewardsStateRepository {
    func loadProgression() async throws -> ProgressionArchive?
    func saveProgression(_ p: ProgressionArchive) async throws
    func loadEconomy() async throws -> EconomyArchive?
    func saveEconomy(_ e: EconomyArchive) async throws
}

public protocol DeviceSlotBackupRepository {
    func allDeviceSlotBackups() async throws -> [DeviceSlotBackup]
    func saveDeviceSlotBackup(_ b: DeviceSlotBackup) async throws
    func deleteDeviceSlotBackup(id: String) async throws
}

/// Everything a backup touches.
public typealias TerpyDataStore = ProfileRepository & PresetRepository & LightingPresetRepository & SlotSetRepository
    & SessionRepository & FaceoffStateRepository & SettingsRepository & CareRepository & DeviceSlotBackupRepository
    & RewardsStateRepository

/// Builds backups from a store and restores them into it.
public enum BackupService {
    public static func snapshot(of store: some TerpyDataStore, at date: Date, appVersion: String = TerpyKit.version) async throws -> TerpyBackup {
        TerpyBackup(createdAt: date, appVersion: appVersion,
                    profiles: try await store.allProfiles(),
                    presets: try await store.allUserPresets(),
                    lightingPresets: try await store.allLightingPresets(),
                    slotSets: try await store.allSlotSets(),
                    sessions: try await store.sessions(from: nil, to: nil),
                    faceoff: try await store.loadFaceoff(),
                    settings: try await store.loadSettings(),
                    care: try await store.loadCare(),
                    deviceSlotBackups: try await store.allDeviceSlotBackups(),
                    toleranceBreaks: try await store.allToleranceBreaks(),
                    progression: try await store.loadProgression(),
                    economy: try await store.loadEconomy())
    }

    /// Restore `incoming` into `store`. Computes the target with `RestorePlanner.apply`, then
    /// deletes what the target lacks and saves the rest. Returns the preview that was applied.
    @discardableResult
    public static func restore(_ incoming: TerpyBackup, into store: some TerpyDataStore, mode: RestoreMode, now: Date) async throws -> RestorePreview {
        let current = try await snapshot(of: store, at: now)
        let preview = RestorePlanner.preview(current: current, incoming: incoming, mode: mode)
        let target = RestorePlanner.apply(current: current, incoming: incoming, mode: mode)

        for id in Set(current.profiles.map(\.id)).subtracting(target.profiles.map(\.id)) { try await store.deleteProfile(id: id) }
        for p in target.profiles { try await store.saveProfile(p) }
        for id in Set(current.presets.map(\.id)).subtracting(target.presets.map(\.id)) { try await store.deleteUserPreset(id: id) }
        for p in target.presets { try await store.saveUserPreset(p) }
        for id in Set(current.lightingPresets.map(\.id)).subtracting(target.lightingPresets.map(\.id)) { try await store.deleteLightingPreset(id: id) }
        for p in target.lightingPresets { try await store.saveLightingPreset(p) }
        for id in Set(current.slotSets.map(\.id)).subtracting(target.slotSets.map(\.id)) { try await store.deleteSlotSet(id: id) }
        for s in target.slotSets { try await store.saveSlotSet(s) }
        for id in Set(current.sessions.map(\.id)).subtracting(target.sessions.map(\.id)) { try await store.deleteSession(id: id) }
        for s in target.sessions { try await store.saveSession(s) }
        for id in Set(current.deviceSlotBackups.map(\.id)).subtracting(target.deviceSlotBackups.map(\.id)) { try await store.deleteDeviceSlotBackup(id: id) }
        for b in target.deviceSlotBackups { try await store.saveDeviceSlotBackup(b) }
        try await store.saveFaceoff(target.faceoff)
        try await store.saveSettings(target.settings)
        try await store.saveCare(target.care)
        try await store.saveToleranceBreaks(target.toleranceBreaks)
        if let p = target.progression { try await store.saveProgression(p) }
        if let e = target.economy { try await store.saveEconomy(e) }
        return preview
    }
}

/// An in-memory `TerpyDataStore` for tests, previews and Demo mode. Keeps insertion order.
public actor InMemoryTerpyStore: TerpyDataStore {
    private var profiles: [Profile] = []
    private var presets: [Preset] = []
    private var lighting: [LightingPreset] = []
    private var slotSets: [SlotSet] = []
    private var sessionList: [SessionHistoryRecord] = []
    private var faceoff = FaceoffBackup()
    private var settings = TerpySettingsSnapshot()
    private var care = CareState()
    private var breaks: [ToleranceBreak] = []
    private var slotBackups: [DeviceSlotBackup] = []
    private var progression: ProgressionArchive?
    private var economy: EconomyArchive?

    public init() {}

    private static func upsert<T: Identifiable>(_ x: T, into a: inout [T]) where T.ID == String {
        if let i = a.firstIndex(where: { $0.id == x.id }) { a[i] = x } else { a.append(x) }
    }

    public func allProfiles() async throws -> [Profile] { profiles }
    public func saveProfile(_ p: Profile) async throws { Self.upsert(p, into: &profiles) }
    public func deleteProfile(id: String) async throws { profiles.removeAll { $0.id == id } }

    public func allUserPresets() async throws -> [Preset] { presets }
    public func saveUserPreset(_ p: Preset) async throws { Self.upsert(p, into: &presets) }
    public func deleteUserPreset(id: String) async throws { presets.removeAll { $0.id == id } }

    public func allLightingPresets() async throws -> [LightingPreset] { lighting }
    public func saveLightingPreset(_ p: LightingPreset) async throws { Self.upsert(p, into: &lighting) }
    public func deleteLightingPreset(id: String) async throws { lighting.removeAll { $0.id == id } }

    public func allSlotSets() async throws -> [SlotSet] { slotSets }
    public func saveSlotSet(_ s: SlotSet) async throws { Self.upsert(s, into: &slotSets) }
    public func deleteSlotSet(id: String) async throws { slotSets.removeAll { $0.id == id } }

    public func sessions(from: Date?, to: Date?) async throws -> [SessionHistoryRecord] {
        sessionList
            .filter { s in (from.map { s.startedAt >= $0 } ?? true) && (to.map { s.startedAt < $0 } ?? true) }
            .sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
    }
    public func saveSession(_ s: SessionHistoryRecord) async throws { Self.upsert(s, into: &sessionList) }
    public func deleteSession(id: String) async throws { sessionList.removeAll { $0.id == id } }

    public func loadFaceoff() async throws -> FaceoffBackup { faceoff }
    public func saveFaceoff(_ f: FaceoffBackup) async throws { faceoff = f }

    public func loadSettings() async throws -> TerpySettingsSnapshot { settings }
    public func saveSettings(_ s: TerpySettingsSnapshot) async throws { settings = s }

    public func loadCare() async throws -> CareState { care }
    public func saveCare(_ c: CareState) async throws { care = c }
    public func allToleranceBreaks() async throws -> [ToleranceBreak] { breaks }
    public func saveToleranceBreaks(_ b: [ToleranceBreak]) async throws { breaks = b }

    public func loadProgression() async throws -> ProgressionArchive? { progression }
    public func saveProgression(_ p: ProgressionArchive) async throws { progression = p }
    public func loadEconomy() async throws -> EconomyArchive? { economy }
    public func saveEconomy(_ e: EconomyArchive) async throws { economy = e }

    public func allDeviceSlotBackups() async throws -> [DeviceSlotBackup] { slotBackups }
    public func saveDeviceSlotBackup(_ b: DeviceSlotBackup) async throws { Self.upsert(b, into: &slotBackups) }
    public func deleteDeviceSlotBackup(id: String) async throws { slotBackups.removeAll { $0.id == id } }
}

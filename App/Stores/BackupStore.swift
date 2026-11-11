import Foundation
import Observation
import TerpyKit

// Named `AppBackupStore` because M3's `BackupStore` (first-connect device backups) already exists.

/// Profiles, user presets and slot sets until M5's app persistence lands: one JSON file, so
/// backups round-trip them today. M5 integration should point `AppDataStore` at its own store.
struct LibraryFileContents: Codable, Equatable {
    var profiles: [Profile] = []
    var presets: [Preset] = []
    var slotSets: [SlotSet] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profiles = (try? c.decodeIfPresent([Profile].self, forKey: .profiles)) ?? []
        presets = (try? c.decodeIfPresent([Preset].self, forKey: .presets)) ?? []
        slotSets = (try? c.decodeIfPresent([SlotSet].self, forKey: .slotSets)) ?? []
    }

    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Terpy/Library.json")
    }

    static func load() -> LibraryFileContents {
        guard let d = try? Data(contentsOf: url) else { return LibraryFileContents() }
        return (try? BackupCodec.makeDecoder().decode(LibraryFileContents.self, from: d)) ?? LibraryFileContents()
    }

    func save() throws {
        try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try BackupCodec.makeEncoder().encode(self).write(to: Self.url, options: .atomic)
    }
}

/// The app's `TerpyDataStore` (M8-core's repository protocols) over the real stores:
/// sessions → M4's cycle store (adapter), lighting presets → M6's persistence, faceoff → M7's
/// archive, care → `CareStore`, settings → `SettingsStore`, device slot backups → M3's
/// first-connect files. Faceoff and lighting writes land on disk; those screens pick them up on
/// the next launch (`AppBackupStore.restartNeeded`).
@MainActor
final class AppDataStore: TerpyDataStore {
    private let model: AppModel
    private let cycles: CycleSessionRepository
    private var library = LibraryFileContents.load()
    private lazy var lighting = LightingPersistence(inMemory: model.screenshotMode)
    private(set) var touchedOnDiskOnly = false

    init(model: AppModel) {
        self.model = model
        cycles = CycleSessionRepository(store: model.device.sessions)
    }

    private func saveLibrary() throws { try library.save() }

    // Profiles / presets / slot sets
    func allProfiles() async throws -> [Profile] { library.profiles }
    func saveProfile(_ p: Profile) async throws { upsert(p, &library.profiles); try saveLibrary() }
    func deleteProfile(id: String) async throws { library.profiles.removeAll { $0.id == id }; try saveLibrary() }
    func allUserPresets() async throws -> [Preset] { library.presets }
    func saveUserPreset(_ p: Preset) async throws { upsert(p, &library.presets); try saveLibrary() }
    func deleteUserPreset(id: String) async throws { library.presets.removeAll { $0.id == id }; try saveLibrary() }
    func allSlotSets() async throws -> [SlotSet] { library.slotSets }
    func saveSlotSet(_ s: SlotSet) async throws { upsert(s, &library.slotSets); try saveLibrary() }
    func deleteSlotSet(id: String) async throws { library.slotSets.removeAll { $0.id == id }; try saveLibrary() }

    // Lighting presets (M6)
    func allLightingPresets() async throws -> [LightingPreset] { lighting.presets() }
    func saveLightingPreset(_ p: LightingPreset) async throws {
        if lighting.presets().first(where: { $0.id == p.id }) == p { return }
        try lighting.save(p)
        touchedOnDiskOnly = true
    }
    func deleteLightingPreset(id: String) async throws { try lighting.deletePreset(id: id); touchedOnDiskOnly = true }

    // Sessions (M4 cycles through the adapter)
    func sessions(from: Date?, to: Date?) async throws -> [SessionHistoryRecord] { try await cycles.sessions(from: from, to: to) }
    func saveSession(_ s: SessionHistoryRecord) async throws { try await cycles.saveSession(s) }
    func deleteSession(id: String) async throws { try await cycles.deleteSession(id: id) }

    // Faceoff (M7)
    func loadFaceoff() async throws -> FaceoffBackup {
        let f = FaceoffHub.store(for: model)
        return FaceoffBackup(rating: f.rating, progress: f.progress, drawPeaks: f.peaks)
    }
    func saveFaceoff(_ b: FaceoffBackup) async throws {
        if try await loadFaceoff() == b { return }
        let archive = FaceoffArchive(inMemory: model.screenshotMode)
        archive.save(b.rating, .rating)
        archive.save(b.progress, .progress)
        archive.save(b.drawPeaks, .peaks)
        touchedOnDiskOnly = true
    }

    // Settings
    func loadSettings() async throws -> TerpySettingsSnapshot { M8Hub.settings(model).snapshot() }
    func saveSettings(_ s: TerpySettingsSnapshot) async throws { M8Hub.settings(model).apply(s) }

    // Care
    func loadCare() async throws -> CareState { M8Hub.care(model).state }
    func saveCare(_ c: CareState) async throws {
        let care = M8Hub.care(model)
        care.replaceAll(care: c, breaks: care.breaks)
    }
    func allToleranceBreaks() async throws -> [ToleranceBreak] { M8Hub.care(model).breaks }
    func saveToleranceBreaks(_ b: [ToleranceBreak]) async throws {
        let care = M8Hub.care(model)
        care.replaceAll(care: care.state, breaks: b)
    }

    // Device slot backups (M3 first-connect files). Local ones are never deleted.
    func allDeviceSlotBackups() async throws -> [DeviceSlotBackup] {
        BackupStore.allBackups().compactMap { url in
            guard url.lastPathComponent.hasPrefix("first-connect-"),
                  let data = try? Data(contentsOf: url), let b = try? DeviceBackup.decode(data) else { return nil }
            return Self.slotBackup(from: b)
        }
    }

    func saveDeviceSlotBackup(_ b: DeviceSlotBackup) async throws {
        guard let id = UUID(uuidString: b.deviceID) else { return }
        if try await allDeviceSlotBackups().contains(where: { $0.id == b.id }) { return }
        let device = Self.deviceBackup(from: b)
        let dir = BackupStore.folder(for: id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: device.capturedAt).replacingOccurrences(of: ":", with: "-")
        let url = dir.appendingPathComponent("first-connect-\(stamp).json")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try device.encoded().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func deleteDeviceSlotBackup(id: String) async throws {}

    // MARK: Mapping M3 DeviceBackup ⇄ DeviceSlotBackup

    static func slotBackup(from b: DeviceBackup) -> DeviceSlotBackup {
        var slots: [SlotSnapshot] = []
        for slot in 0..<Paths.slotCount {
            var raw: [SlotField: [UInt8]] = [:]
            for f in SlotField.allCases {
                if let bytes = b.values["/u/app/hc/\(slot)/\(f.deviceKey)"] { raw[f] = bytes }
            }
            guard !raw.isEmpty else { continue }
            let name = raw[.name].map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? "Slot \(slot + 1)"
            let tempF = raw[.temp].flatMap { ValueCodec.profileTemp($0) }.map { Temperature.cToF($0.value) } ?? 0
            slots.append(SlotSnapshot(slot: slot, values: SlotValues(name: name, tempF: tempF, timeS: 0, colorBytes: raw[.color] ?? []),
                                      raw: raw, capturedAt: b.capturedAt))
        }
        let id = "first-connect-\(b.deviceID)-\(Int(b.capturedAt.timeIntervalSince1970))"
        return DeviceSlotBackup(id: id, deviceID: b.deviceID, deviceName: b.info.name, kind: .firstConnect,
                                capturedAt: b.capturedAt, slots: slots)
    }

    static func deviceBackup(from s: DeviceSlotBackup) -> DeviceBackup {
        var values: [String: [UInt8]] = [:]
        for snap in s.slots {
            for (f, bytes) in snap.raw { values["/u/app/hc/\(snap.slot)/\(f.deviceKey)"] = bytes }
        }
        return DeviceBackup(deviceID: s.deviceID, capturedAt: s.capturedAt, info: DeviceInfo(name: s.deviceName),
                            values: values, missing: [:], possiblyTruncated: [])
    }

    private func upsert<T: Identifiable>(_ x: T, _ a: inout [T]) where T.ID == String {
        if let i = a.firstIndex(where: { $0.id == x.id }) { a[i] = x } else { a.append(x) }
    }
}

/// Data & privacy (§7.10): backup now, auto-backup to a Files folder (daily/weekly), restore with
/// a preview, reset app data. Everything stays on the phone; Terpy never uploads anything.
@MainActor
@Observable
final class AppBackupStore {
    private let model: AppModel
    private let defaults: UserDefaults
    private(set) var lastBackupAt: Date?
    private(set) var folderName: String?
    private(set) var busy = false
    var status: String?
    var errorText: String?
    /// A decoded backup waiting for the owner's confirm.
    private(set) var pending: TerpyBackup?
    private(set) var pendingSource: String?
    private(set) var previews: [RestoreMode: RestorePreview] = [:]
    /// Faceoff/lighting data was restored on disk; those screens load it on the next launch.
    private(set) var restartNeeded = false

    @ObservationIgnored private lazy var store = AppDataStore(model: model)
    private let codec = BackupCodec.standard
    private let calendar = CareCalendar.gregorian(timeZone: .current)

    private enum Key {
        static let bookmark = "terpy.backup.folderBookmark", last = "terpy.backup.lastAt", folder = "terpy.backup.folderName"
    }

    init(model: AppModel, defaults: UserDefaults = .standard) {
        self.model = model
        self.defaults = defaults
        lastBackupAt = defaults.object(forKey: Key.last) as? Date
        folderName = defaults.string(forKey: Key.folder)
    }

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? TerpyKit.version
    }

    func makeBackup() async throws -> TerpyBackup {
        try await BackupService.snapshot(of: store, at: Date(), appVersion: appVersion)
    }

    /// Backup now → a temp file for the share sheet (save to Files, AirDrop…).
    func backupFileForSharing() async -> URL? {
        errorText = nil
        do {
            let b = try await makeBackup()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(TerpyBackup.suggestedFileName(at: b.createdAt, calendar: calendar))
            try codec.encode(b).write(to: url, options: .atomic)
            return url
        } catch {
            errorText = "Backup failed: \(m8ErrorText(error))"
            return nil
        }
    }

    // MARK: Auto-backup folder

    func setFolder(_ url: URL) {
        errorText = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(data, forKey: Key.bookmark)
            defaults.set(url.lastPathComponent, forKey: Key.folder)
            folderName = url.lastPathComponent
            status = "Auto-backups go to \(url.lastPathComponent)."
        } catch {
            errorText = "Couldn't remember that folder: \(error.localizedDescription)"
        }
    }

    func clearFolder() {
        defaults.removeObject(forKey: Key.bookmark)
        defaults.removeObject(forKey: Key.folder)
        folderName = nil
    }

    private func resolveFolder() -> URL? {
        guard let data = defaults.data(forKey: Key.bookmark) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: Key.bookmark)
        }
        return url
    }

    func isDue(now: Date = Date()) -> Bool {
        let mode = M8Hub.settings(model).autoBackup
        guard mode != .off, folderName != nil else { return false }
        guard let last = lastBackupAt else { return true }
        let gap: TimeInterval = mode == .daily ? 20 * 3600 : 6.5 * 86_400
        return now.timeIntervalSince(last) >= gap
    }

    /// Called on every foreground. Never in Demo mode (Demo sessions aren't real history).
    func runAutoBackupIfDue() {
        guard !model.screenshotMode, !model.demoMode, !busy, isDue() else { return }
        Task { await writeToFolder(auto: true) }
    }

    func writeToFolder(auto: Bool = false) async {
        guard let folder = resolveFolder() else {
            if !auto { errorText = "Pick a backup folder first." }
            return
        }
        busy = true
        defer { busy = false }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            let b = try await makeBackup()
            let url = folder.appendingPathComponent(TerpyBackup.suggestedFileName(at: b.createdAt, calendar: calendar))
            var coordError: NSError?
            let box = WriteResultBox()
            let data = try codec.encode(b)
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { target in
                do { try data.write(to: target, options: .atomic) } catch { box.message = error.localizedDescription }
            }
            if let coordError { throw coordError }
            if let m = box.message { throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: m]) }
            lastBackupAt = b.createdAt
            defaults.set(b.createdAt, forKey: Key.last)
            status = "Backed up \(b.sessions.count) sessions to \(folder.lastPathComponent)."
        } catch {
            errorText = (auto ? "Auto-backup failed: " : "Backup failed: ") + m8ErrorText(error)
        }
    }

    // MARK: Restore

    func loadForRestore(_ url: URL) async {
        errorText = nil
        status = nil
        pending = nil
        previews = [:]
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let incoming = try codec.decode(data)
            let current = try await makeBackup()
            var p: [RestoreMode: RestorePreview] = [:]
            for mode in RestoreMode.allCases {
                p[mode] = RestorePlanner.preview(current: current, incoming: incoming, mode: mode)
            }
            pending = incoming
            pendingSource = url.lastPathComponent
            previews = p
        } catch {
            errorText = "That file can't be restored: \(m8ErrorText(error))"
        }
    }

    func cancelRestore() {
        pending = nil
        previews = [:]
    }

    var restoreBlockedReason: String? {
        if model.demoMode { return "Turn off Demo mode to restore (Demo sessions aren't saved)." }
        if model.device.phase.isRunning { return "Wait until the heat cycle ends." }
        return nil
    }

    func confirmRestore(mode: RestoreMode) async {
        guard let incoming = pending, restoreBlockedReason == nil else { return }
        busy = true
        defer { busy = false }
        do {
            let applied = try await BackupService.restore(incoming, into: store, mode: mode, now: Date())
            model.device.sessions.reload()
            M8Hub.stats(model).reload()
            restartNeeded = restartNeeded || store.touchedOnDiskOnly
            pending = nil
            previews = [:]
            status = applied.hasChanges ? "Restored (\(mode == .replace ? "replace" : "merge")). Device settings in the backup weren't written to the device; set them in Settings → Device."
                                        : "Nothing to change; this phone already matches the backup."
        } catch {
            errorText = "Restore stopped partway: \(m8ErrorText(error)). Your previous data may be partly replaced; restore again to finish."
        }
    }

    // MARK: Reset app data

    static let resetWord = "RESET"

    /// Deletes history, care, settings, faceoff progress, lighting presets and the library file.
    /// Keeps the claimed device and its first-connect slot backups (the only way back to factory slots).
    func resetAppData(typed: String) async {
        guard typed.trimmingCharacters(in: .whitespaces) == Self.resetWord else {
            errorText = "Type \(Self.resetWord) to confirm."
            return
        }
        guard !model.demoMode else { errorText = "Turn off Demo mode first, so the real data is what gets reset."; return }
        guard !model.device.phase.isRunning else { errorText = "Wait until the heat cycle ends."; return }
        busy = true
        defer { busy = false }
        let sessions = model.device.sessions
        for c in sessions.allCycles() { sessions.delete(id: c.id) }
        M8Hub.care(model).resetAll()
        M8Hub.settings(model).resetToDefaults()
        let archive = FaceoffArchive(inMemory: model.screenshotMode)
        for k in [FaceoffArchive.Key.rating, .progress, .peaks, .ghost, .history] { archive.remove(k) }
        let lighting = LightingPersistence(inMemory: model.screenshotMode)
        for p in lighting.presets() { try? lighting.deletePreset(id: p.id) }
        try? FileManager.default.removeItem(at: LibraryFileContents.url)
        defaults.removeObject(forKey: Key.last)
        lastBackupAt = nil
        M8Hub.stats(model).reload()
        restartNeeded = true
        status = "App data reset. Your claimed device and its original-slot backups were kept. Restart Terpy to finish."
    }
}

/// Carries a write error out of the file-coordinator block.
private final class WriteResultBox: @unchecked Sendable {
    var message: String?
}

import Foundation
import SwiftData
import TerpyKit

/// One persisted M5 value (a library profile, a user preset, a slot set, a before-write slot
/// backup, or a small blob such as the slot bindings), stored as JSON of a TerpyKit `Codable`
/// type. A key/value table keeps the schema stable while the TerpyKit types evolve.
@Model
final class ProfileRecord {
    @Attribute(.unique) var key: String
    var kind: String
    var sortIndex: Int
    var payload: Data
    var updatedAt: Date

    init(key: String, kind: String, sortIndex: Int, payload: Data, updatedAt: Date = .now) {
        self.key = key
        self.kind = kind
        self.sortIndex = sortIndex
        self.payload = payload
        self.updatedAt = updatedAt
    }
}

/// SwiftData store for M5 (`Profiles.store`, its own file so other features' containers never
/// collide). Conforms to M8-core's repository protocols so Backup/Restore can read and write the
/// same data. In-memory in screenshot mode.
@MainActor
final class ProfileArchive {
    enum Kind: String {
        case profile, preset, slotSet, slotBackup, meta
    }

    private let context: ModelContext?

    init(inMemory: Bool) {
        let schema = Schema([ProfileRecord.self])
        let config = inMemory
            ? ModelConfiguration("Profiles", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            : ModelConfiguration("Profiles", schema: schema, cloudKitDatabase: .none)
        if let container = try? ModelContainer(for: schema, configurations: [config]) {
            context = ModelContext(container)
        } else {
            context = nil   // the library still works for this launch; nothing persists
        }
    }

    var isAvailable: Bool { context != nil }

    fileprivate static func storageKey(_ kind: Kind, _ id: String) -> String { kind.rawValue + ":" + id }

    func loadAll<T: Decodable>(_ type: T.Type, kind: Kind) -> [T] {
        guard let context else { return [] }
        let k = kind.rawValue
        let fetch = FetchDescriptor<ProfileRecord>(predicate: #Predicate<ProfileRecord> { $0.kind == k },
                                                   sortBy: [SortDescriptor(\ProfileRecord.sortIndex)])
        let rows = (try? context.fetch(fetch)) ?? []
        let d = Self.decoder()
        return rows.compactMap { try? d.decode(T.self, from: $0.payload) }
    }

    func load<T: Decodable>(_ type: T.Type, kind: Kind, id: String) -> T? {
        guard let row = row(Self.storageKey(kind, id)) else { return nil }
        return try? Self.decoder().decode(T.self, from: row.payload)
    }

    func save<T: Encodable>(_ value: T, kind: Kind, id: String, sortIndex: Int = 0, commit: Bool = true) {
        guard let context, let data = try? Self.encoder().encode(value) else { return }
        let key = Self.storageKey(kind, id)
        if let r = row(key) {
            r.payload = data
            r.sortIndex = sortIndex
            r.updatedAt = .now
        } else {
            context.insert(ProfileRecord(key: key, kind: kind.rawValue, sortIndex: sortIndex, payload: data))
        }
        if commit { try? context.save() }
    }

    func remove(kind: Kind, id: String) {
        guard let context, let r = row(Self.storageKey(kind, id)) else { return }
        context.delete(r)
        try? context.save()
    }

    /// Rewrites the order of one kind (library reorder).
    func saveOrdered<T: Encodable & Identifiable>(_ values: [T], kind: Kind) where T.ID == String {
        for (i, v) in values.enumerated() { save(v, kind: kind, id: v.id, sortIndex: i, commit: false) }
        try? context?.save()
    }

    fileprivate func row(_ key: String) -> ProfileRecord? {
        guard let context else { return nil }
        var fetch = FetchDescriptor<ProfileRecord>(predicate: #Predicate<ProfileRecord> { $0.key == key })
        fetch.fetchLimit = 1
        return try? context.fetch(fetch).first
    }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

// MARK: - M8-core repositories (for Backup / Restore)

extension ProfileArchive: ProfileRepository, PresetRepository, SlotSetRepository, DeviceSlotBackupRepository {
    // `nonisolated` entry points that hop to the main actor, so the conformance never depends on
    // isolated-conformance rules.
    nonisolated func allProfiles() async throws -> [Profile] { await loadAll(Profile.self, kind: .profile) }
    nonisolated func saveProfile(_ p: Profile) async throws { await upsertProfile(p) }
    nonisolated func deleteProfile(id: String) async throws { await remove(kind: .profile, id: id) }

    nonisolated func allUserPresets() async throws -> [Preset] { await loadAll(Preset.self, kind: .preset) }
    nonisolated func saveUserPreset(_ p: Preset) async throws { await save(p, kind: .preset, id: p.id) }
    nonisolated func deleteUserPreset(id: String) async throws { await remove(kind: .preset, id: id) }

    nonisolated func allSlotSets() async throws -> [SlotSet] { await loadAll(SlotSet.self, kind: .slotSet) }
    nonisolated func saveSlotSet(_ s: SlotSet) async throws { await save(s, kind: .slotSet, id: s.id) }
    nonisolated func deleteSlotSet(id: String) async throws { await remove(kind: .slotSet, id: id) }

    nonisolated func allDeviceSlotBackups() async throws -> [DeviceSlotBackup] { await loadAll(DeviceSlotBackup.self, kind: .slotBackup) }
    nonisolated func saveDeviceSlotBackup(_ b: DeviceSlotBackup) async throws { await save(b, kind: .slotBackup, id: b.id) }
    nonisolated func deleteDeviceSlotBackup(id: String) async throws { await remove(kind: .slotBackup, id: id) }

    /// Keeps an existing profile's position; a new one goes to the end.
    private func upsertProfile(_ p: Profile) {
        let key = Self.storageKey(.profile, p.id)
        let index = row(key)?.sortIndex ?? loadAll(Profile.self, kind: .profile).count
        save(p, kind: .profile, id: p.id, sortIndex: index)
    }
}

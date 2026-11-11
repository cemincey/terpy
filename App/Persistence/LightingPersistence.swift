import Foundation
import SwiftData
import TerpyKit

/// A saved lighting preset (§7.7 "saved lighting presets, named and reusable").
/// The preset itself is TerpyKit's Codable `LightingPreset`, stored as JSON so SwiftData never has
/// to model the nested enums.
@Model
final class LightingPresetRecord {
    @Attribute(.unique) var id: String
    var name: String
    var createdAt: Date
    var payload: Data

    init(id: String, name: String, createdAt: Date = .now, payload: Data) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.payload = payload
    }

    var preset: LightingPreset? { try? JSONDecoder().decode(LightingPreset.self, from: payload) }
}

/// Per-profile-slot phase lighting (§7.7 "per-phase lighting … saved per profile").
@Model
final class LightingSlotRecord {
    @Attribute(.unique) var slot: Int
    var enabled: Bool
    var payload: Data

    init(slot: Int, enabled: Bool, payload: Data) {
        self.slot = slot
        self.enabled = enabled
        self.payload = payload
    }

    var phases: PhaseLighting? { try? JSONDecoder().decode(PhaseLighting.self, from: payload) }
}

/// Lighting's own SwiftData store (`Application Support/Terpy/Lighting.store`), separate from any
/// other milestone's container so the schemas never collide. In-memory for screenshots/previews,
/// and as a fallback if the on-disk store can't open.
@MainActor
final class LightingPersistence {
    let container: ModelContainer?
    private var context: ModelContext? { container?.mainContext }

    init(inMemory: Bool) {
        let schema = Schema([LightingPresetRecord.self, LightingSlotRecord.self])
        func make(_ memory: Bool) -> ModelContainer? {
            let config: ModelConfiguration
            if memory {
                config = ModelConfiguration("Lighting", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            } else {
                let dir = URL.applicationSupportDirectory.appending(path: "Terpy", directoryHint: .isDirectory)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                config = ModelConfiguration("Lighting", schema: schema, url: dir.appending(path: "Lighting.store"), cloudKitDatabase: .none)
            }
            return try? ModelContainer(for: schema, configurations: [config])
        }
        container = make(inMemory) ?? make(true)
    }

    // MARK: Presets

    func presets() -> [LightingPreset] {
        guard let context else { return [] }
        let d = FetchDescriptor<LightingPresetRecord>(sortBy: [SortDescriptor(\.createdAt)])
        return ((try? context.fetch(d)) ?? []).compactMap(\.preset)
    }

    func save(_ preset: LightingPreset) throws {
        guard let context else { return }
        let data = try JSONEncoder().encode(preset)
        let id = preset.id
        let existing = try context.fetch(FetchDescriptor<LightingPresetRecord>(predicate: #Predicate { $0.id == id }))
        if let r = existing.first {
            r.name = preset.name
            r.payload = data
        } else {
            context.insert(LightingPresetRecord(id: preset.id, name: preset.name, payload: data))
        }
        try context.save()
    }

    func deletePreset(id: String) throws {
        guard let context else { return }
        for r in try context.fetch(FetchDescriptor<LightingPresetRecord>(predicate: #Predicate { $0.id == id })) {
            context.delete(r)
        }
        try context.save()
    }

    // MARK: Per-slot phase lighting

    func slotLighting() -> [Int: (enabled: Bool, phases: PhaseLighting)] {
        guard let context else { return [:] }
        var out: [Int: (enabled: Bool, phases: PhaseLighting)] = [:]
        for r in (try? context.fetch(FetchDescriptor<LightingSlotRecord>())) ?? [] {
            if let p = r.phases { out[r.slot] = (r.enabled, p) }
        }
        return out
    }

    func saveSlot(_ slot: Int, enabled: Bool, phases: PhaseLighting) throws {
        guard let context else { return }
        let data = try JSONEncoder().encode(phases)
        let existing = try context.fetch(FetchDescriptor<LightingSlotRecord>(predicate: #Predicate { $0.slot == slot }))
        if let r = existing.first {
            r.enabled = enabled
            r.payload = data
        } else {
            context.insert(LightingSlotRecord(slot: slot, enabled: enabled, payload: data))
        }
        try context.save()
    }
}

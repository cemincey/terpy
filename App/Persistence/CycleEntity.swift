import Foundation
import SwiftData
import TerpyKit

/// SwiftData row for one recorded heat cycle (§5.4). Maps 1:1 to TerpyKit's `RecordedCycle`
/// (the value type everything else uses); the telemetry series is the compact `TelemetryBlob`.
///
/// Schema notes for later milestones: M7 fills `ripScore`; M8 maps rows into
/// `SessionHistoryRecord` for history and backups. Add fields as optionals (lightweight migration).
@Model
final class CycleEntity {
    @Attribute(.unique) var id: String
    var startedAt: Date
    var durationS: Double
    var sourceRaw: String
    var endReasonRaw: String
    var emergencyRaw: String?
    var profileSlot: Int?
    var profileName: String
    var profileTempF: Double?
    var profileTimeS: Double?
    var profileColorHex: Int?
    var targetTempF: Double?
    var peakTempF: Double
    var averageTempF: Double?
    var boostOffsetsS: [Double]
    var drawCount: Int
    var counted: Bool
    var notCountedRaw: [String]
    var batteryStartPct: Double?
    var batteryEndPct: Double?
    var isDemo: Bool
    @Attribute(.externalStorage) var telemetry: Data
    /// Faceoff Rip Score of this cycle (M7 → M10 wiring); nil when it wasn't a scored round.
    var ripScore: Double?

    init(_ r: RecordedCycle) {
        id = r.id
        startedAt = r.startedAt
        durationS = r.durationS
        sourceRaw = r.source.rawValue
        endReasonRaw = r.endReason.rawValue
        emergencyRaw = r.emergencyReason?.rawValue
        profileSlot = r.profile.slot
        profileName = r.profile.name
        profileTempF = r.profile.tempF
        profileTimeS = r.profile.timeS
        profileColorHex = r.profile.colorHex.map { Int($0) }
        targetTempF = r.targetTempF
        peakTempF = r.peakTempF
        averageTempF = r.averageTempF
        boostOffsetsS = r.boostOffsetsS
        drawCount = r.drawCount
        counted = r.counted
        notCountedRaw = r.notCountedReasons.map(\.rawValue)
        batteryStartPct = r.batteryStartPct
        batteryEndPct = r.batteryEndPct
        isDemo = r.isDemo
        telemetry = r.telemetry
        ripScore = r.ripScore
    }

    /// Back to the TerpyKit value. The quality gate is re-derived from duration and peak.
    var record: RecordedCycle {
        RecordedCycle(
            id: id, startedAt: startedAt, durationS: durationS,
            source: RecordedCycle.Source(rawValue: sourceRaw) ?? .unknown,
            endReason: RecordedCycle.EndReason(rawValue: endReasonRaw) ?? .completed,
            emergencyReason: emergencyRaw.flatMap(EmergencyReason.init(rawValue:)),
            profile: RecordedCycle.ProfileSnapshot(slot: profileSlot, name: profileName, tempF: profileTempF,
                                                   timeS: profileTimeS, colorHex: profileColorHex.map { UInt32(truncatingIfNeeded: $0) }),
            targetTempF: targetTempF, peakTempF: peakTempF, averageTempF: averageTempF,
            boostOffsetsS: boostOffsetsS, drawCount: drawCount,
            batteryStartPct: batteryStartPct, batteryEndPct: batteryEndPct, isDemo: isDemo, telemetry: telemetry,
            ripScore: ripScore)
    }
}

/// Repository over SwiftData (§5.4: models mapped to TerpyKit structs through a repository).
/// Main-actor bound because it uses the container's `mainContext`.
@MainActor
protocol CycleRepository {
    func save(_ r: RecordedCycle) throws
    func recent(limit: Int) throws -> [RecordedCycle]
    func cycles(from: Date, to: Date) throws -> [RecordedCycle]
    func delete(id: String) throws
}

@MainActor
final class SwiftDataCycleRepository: CycleRepository {
    let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    /// `inMemory` for Demo and screenshot mode, so virtual cycles never mix with real history.
    init(inMemory: Bool) throws {
        let config = ModelConfiguration(inMemory ? "TerpyCyclesDemo" : "TerpyCycles", isStoredInMemoryOnly: inMemory,
                                        cloudKitDatabase: .none)
        container = try ModelContainer(for: CycleEntity.self, configurations: config)
    }

    func save(_ r: RecordedCycle) throws {
        let id = r.id
        let existing = try context.fetch(FetchDescriptor<CycleEntity>(predicate: #Predicate { $0.id == id }))
        for e in existing { context.delete(e) }
        context.insert(CycleEntity(r))
        try context.save()
    }

    func recent(limit: Int) throws -> [RecordedCycle] {
        var d = FetchDescriptor<CycleEntity>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        d.fetchLimit = max(1, limit)
        return try context.fetch(d).map(\.record)
    }

    func cycles(from: Date, to: Date) throws -> [RecordedCycle] {
        let d = FetchDescriptor<CycleEntity>(predicate: #Predicate { $0.startedAt >= from && $0.startedAt < to },
                                             sortBy: [SortDescriptor(\.startedAt)])
        return try context.fetch(d).map(\.record)
    }

    func delete(id: String) throws {
        let existing = try context.fetch(FetchDescriptor<CycleEntity>(predicate: #Predicate { $0.id == id }))
        for e in existing { context.delete(e) }
        try context.save()
    }
}

/// Fallback when SwiftData can't open a store (keeps the app usable; nothing persists).
@MainActor
final class MemoryCycleRepository: CycleRepository {
    private var rows: [RecordedCycle] = []
    func save(_ r: RecordedCycle) throws { rows.removeAll { $0.id == r.id }; rows.append(r) }
    func recent(limit: Int) throws -> [RecordedCycle] { Array(rows.sorted { $0.startedAt > $1.startedAt }.prefix(limit)) }
    func cycles(from: Date, to: Date) throws -> [RecordedCycle] {
        rows.filter { $0.startedAt >= from && $0.startedAt < to }.sorted { $0.startedAt < $1.startedAt }
    }
    func delete(id: String) throws { rows.removeAll { $0.id == id } }
}

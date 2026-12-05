import Foundation
import SwiftData
import TerpyKit

/// One persisted Faceoff value, stored as JSON of a TerpyKit `Codable` type. A small key/value
/// table keeps the schema stable while the TerpyKit types evolve (decode failures fall back to
/// defaults instead of breaking the store).
@Model
final class FaceoffRecord {
    @Attribute(.unique) var key: String
    var payload: Data
    var updatedAt: Date

    init(key: String, payload: Data, updatedAt: Date = .now) {
        self.key = key
        self.payload = payload
        self.updatedAt = updatedAt
    }
}

/// Owner-facing Faceoff preferences (Settings → 1v1 and the lobby).
struct FaceoffPrefs: Codable, Equatable {
    var disclaimerSeen = false
    /// §7.8.6 "parody aliases" switch: show `parodyAlias` instead of the display name.
    var parodyAliases = false
    /// Settings → 1v1 → Roster renames, by persona ID. Wins over both names.
    var renames: [String: String] = [:]
    var difficulty: BotDifficulty = .real
    var keepItClose = false
    var enduranceRules = false
    /// MinceWare pull-warn: 0.85 easy (default), 0.75 normal, 0.6 strict.
    var pullWarn: Double = 0.85
    var calibratedAt: Date?
}

/// One finished match, for the trophy shelf and the Home strip.
struct FaceoffMatchSummary: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var date: Date
    var mode: FaceoffMode
    var opponentID: String?
    var opponentName: String
    var outcome: MatchOutcome
    var playerWins: Int
    var opponentWins: Int
    var bestRoundScore: Double
    var ratingDelta: Double
    var rated: Bool
}

/// SwiftData-backed store for Faceoff state (`TerpRating`, `FaceoffProgress`, normalizer peaks,
/// the Ghost record, prefs and recent matches). Uses its own store file (`Faceoff.store`) so it
/// never collides with other features' containers. In-memory in screenshot mode.
@MainActor
final class FaceoffArchive {
    enum Key: String {
        case rating, progress, peaks, ghost, prefs, history
        /// N3 `PersonalBests`.
        case personalBests
        /// Real counted round scores (the over/under line).
        case countedScores
        /// Bot's Rules restore records, so a relaunch can still put a profile back.
        case restoreRecords
    }

    private let context: ModelContext?

    init(inMemory: Bool) {
        let schema = Schema([FaceoffRecord.self])
        let config = inMemory
            ? ModelConfiguration("Faceoff", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            : ModelConfiguration("Faceoff", schema: schema, cloudKitDatabase: .none)
        if let container = try? ModelContainer(for: schema, configurations: [config]) {
            context = ModelContext(container)
        } else {
            context = nil   // the game still works for this launch; nothing persists
        }
    }

    var isAvailable: Bool { context != nil }

    func load<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        guard let context else { return nil }
        let k = key.rawValue
        var fetch = FetchDescriptor<FaceoffRecord>(predicate: #Predicate<FaceoffRecord> { $0.key == k })
        fetch.fetchLimit = 1
        guard let row = try? context.fetch(fetch).first else { return nil }
        return try? JSONDecoder().decode(T.self, from: row.payload)
    }

    func save<T: Encodable>(_ value: T, _ key: Key) {
        guard let context, let data = try? JSONEncoder().encode(value) else { return }
        let k = key.rawValue
        var fetch = FetchDescriptor<FaceoffRecord>(predicate: #Predicate<FaceoffRecord> { $0.key == k })
        fetch.fetchLimit = 1
        if let row = try? context.fetch(fetch).first {
            row.payload = data
            row.updatedAt = .now
        } else {
            context.insert(FaceoffRecord(key: k, payload: data))
        }
        try? context.save()
    }

    func remove(_ key: Key) {
        guard let context else { return }
        let k = key.rawValue
        try? context.delete(model: FaceoffRecord.self, where: #Predicate<FaceoffRecord> { $0.key == k })
        try? context.save()
    }
}

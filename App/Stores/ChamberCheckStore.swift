import Foundation
import Observation
import TerpyKit

/// R15 M2: the last few chamber checks, kept on this phone only. Nothing here reads or writes the
/// device; a check is graded from a cycle that already happened.
@MainActor
@Observable
final class ChamberCheckStore {
    private let defaults: UserDefaults
    private static let key = "terpy.chamberCheck.records"
    private static let cap = 20

    private(set) var records: [ChamberCheckRecord] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([ChamberCheckRecord].self, from: data) {
            records = decoded
        }
    }

    var latest: ChamberCheckRecord? { records.first }
    var previous: ChamberCheckRecord? { records.count > 1 ? records[1] : nil }

    var drift: ChamberCheckRecord.Drift? {
        guard let latest, let previous else { return nil }
        return ChamberCheckRecord.drift(now: latest, previous: previous)
    }

    /// Grade a recorded cycle and keep it as the newest check.
    @discardableResult
    func grade(_ record: SessionHistoryRecord, now: Date = Date()) -> ChamberCheckRecord {
        let check = ChamberCheckRecord.make(from: record, at: now)
        records.insert(check, at: 0)
        if records.count > Self.cap { records.removeLast(records.count - Self.cap) }
        save()
        return check
    }

    func clear() {
        records = []
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: Self.key)
        }
    }
}

/// One shared store, same pattern as `M8Hub`.
@MainActor
enum ChamberHub {
    private static var store: ChamberCheckStore?

    static func shared() -> ChamberCheckStore {
        if let store { return store }
        let s = ChamberCheckStore()
        store = s
        return s
    }
}

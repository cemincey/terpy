import Foundation
import Observation
import TerpyKit

/// M8-core's `SessionRepository` over M4's `SessionStore` / `CycleEntity` — the only session store.
/// Reads map cycles to `SessionHistoryRecord`; restores map back. Saving a record identical to
/// what's already stored is a no-op, so a restore never degrades a richer local cycle.
@MainActor
final class CycleSessionRepository: SessionRepository {
    private let store: SessionStore

    init(store: SessionStore) { self.store = store }

    func sessions(from: Date?, to: Date?) async throws -> [SessionHistoryRecord] {
        let cycles = store.cycles(from: from ?? .distantPast, to: to ?? .distantFuture)
        return cycles.map { CycleHistoryMapping.record($0) }
    }

    func saveSession(_ s: SessionHistoryRecord) async throws {
        let existing = store.cycles(from: s.startedAt, to: s.startedAt.addingTimeInterval(0.001)).first { $0.id == s.id }
        if let existing, CycleHistoryMapping.record(existing) == s { return }
        store.save(CycleHistoryMapping.cycle(s, isDemo: store.isDemo))
    }

    func deleteSession(id: String) async throws { store.delete(id: id) }
}

/// Stats & history (§7.9): everything the Stats screens chart, computed from the recorded cycles.
/// Works the same in Demo mode (Demo's in-memory cycle store).
@MainActor
@Observable
final class StatsStore {
    private let model: AppModel
    private(set) var records: [SessionHistoryRecord] = []
    private(set) var cyclesByID: [String: RecordedCycle] = [:]
    private(set) var loadedAt: Date?
    private(set) var exportError: String?

    let calendar = CareCalendar.gregorian(timeZone: .current)

    init(model: AppModel) { self.model = model }

    var aggregator: StatsAggregator { StatsAggregator(sessions: records, calendar: calendar) }

    /// Lifetime counted, non-care dabs Terpy has logged (the Care reminders' dab counter).
    var countedTotal: Int { records.filter { $0.counted && !$0.isCare }.count }

    var newestFirst: [SessionHistoryRecord] { records.sorted { $0.startedAt > $1.startedAt } }

    func reload() {
        let cycles = model.device.sessions.allCycles()
        cyclesByID = Dictionary(cycles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        records = cycles.map { CycleHistoryMapping.record($0) }
        loadedAt = Date()
    }

    /// Reload if the cycle store changed since the last load.
    func reloadIfStale() {
        let latest = model.device.sessions.lastCycle?.id
        if loadedAt == nil || latest != newestFirst.first?.id || model.device.sessions.isDemo != lastDemo {
            lastDemo = model.device.sessions.isDemo
            reload()
        }
    }
    @ObservationIgnored private var lastDemo = false

    // MARK: Ranges

    enum Span: String, CaseIterable, Identifiable {
        case week, month, quarter, year
        var id: String { rawValue }
        var label: String {
            switch self {
            case .week: "7 days"
            case .month: "30 days"
            case .quarter: "90 days"
            case .year: "1 year"
            }
        }
        var days: Int {
            switch self {
            case .week: 7
            case .month: 30
            case .quarter: 90
            case .year: 365
            }
        }
        var granularity: StatsGranularity {
            switch self {
            case .week, .month: .day
            case .quarter: .week
            case .year: .month
            }
        }
    }

    func range(_ span: Span, now: Date = Date()) -> Range<Date> {
        let end = CareCalendar.addingDays(1, to: CareCalendar.startOfDay(now, calendar: calendar), calendar: calendar)
        let start = CareCalendar.addingDays(-span.days, to: end, calendar: calendar)
        return start..<end
    }

    func buckets(_ span: Span, now: Date = Date()) -> [StatsBucket] {
        let r = range(span, now: now)
        return aggregator.buckets(span.granularity, from: r.lowerBound, to: r.upperBound)
    }

    // MARK: Export (share sheet)

    enum ExportKind: String, CaseIterable, Identifiable {
        case sessionsCSV, dailyCSV, maintenanceCSV, sessionsJSON
        var id: String { rawValue }
        var label: String {
            switch self {
            case .sessionsCSV: "Sessions (CSV)"
            case .dailyCSV: "Daily totals (CSV)"
            case .maintenanceCSV: "Maintenance log (CSV)"
            case .sessionsJSON: "Sessions with curves (JSON)"
            }
        }
    }

    func exportFile(_ kind: ExportKind) -> URL? {
        exportError = nil
        reload()
        let stamp = CareCalendar.dayKey(Date(), calendar: calendar)
        let data: Data
        let name: String
        do {
            switch kind {
            case .sessionsCSV:
                data = Data(TerpyExport.sessionsCSV(records).utf8)
                name = "terpy-sessions-\(stamp).csv"
            case .dailyCSV:
                let first = records.map(\.startedAt).min() ?? Date()
                let b = aggregator.buckets(.day, from: CareCalendar.startOfDay(first, calendar: calendar), to: Date())
                data = Data(TerpyExport.dailyCSV(b).utf8)
                name = "terpy-daily-\(stamp).csv"
            case .maintenanceCSV:
                data = Data(TerpyExport.maintenanceCSV(M8Hub.care(model).state).utf8)
                name = "terpy-maintenance-\(stamp).csv"
            case .sessionsJSON:
                data = try TerpyExport.sessionsJSON(records, includeTelemetry: true)
                name = "terpy-sessions-\(stamp).json"
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            exportError = "Couldn't write the export: \(m8ErrorText(error))"
            return nil
        }
    }
}

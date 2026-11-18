import Foundation
import TerpyKit

/// One heat cycle as seen by the app (either started in Terpy or with the device button).
struct CycleRecord: Codable, Sendable, Equatable, Identifiable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date
    var profileName: String
    var colorHex: UInt32
    var targetF: Int
    var peakF: Int
    /// Seconds from the first running sample to the last one.
    var durationS: Int
    /// Seconds spent in ready/active (the "dab" part).
    var activeS: Int
    var boosts: Int
    var startedInForeground: Bool
    var demo: Bool
    /// Same bar as TerpyKit's `CycleSummary`: ≥ 20 s and ≥ 450 °F.
    var counted: Bool
    /// Faceoff Rip Score of this cycle (M7), nil when it wasn't a scored round.
    var ripScore: Int?
}

/// Persistent log of every cycle (app- or device-button-started) for the widgets and the background
/// log export (`Application Support/Terpy/cycles.json`, last 500). Fed by M4's `HeatStore` events
/// (`.ended(RecordedCycle)`, M10 wiring) instead of inferring cycles from the phase stream.
@MainActor
final class BackgroundCycleLog {
    static let maxRecords = 500

    private(set) var records: [CycleRecord]
    private let url: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Terpy", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("cycles.json")
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        records = (try? Data(contentsOf: url)).flatMap { try? dec.decode([CycleRecord].self, from: $0) } ?? []
    }

    var last: CycleRecord? { records.last { $0.counted } }

    /// N1 B12: the widgets show real cycles only, or Demo cycles only while Demo mode is on.
    func last(demo: Bool) -> CycleRecord? { records.last { $0.counted && $0.demo == demo } }

    func todayCount(now: Date = Date(), demo: Bool = false) -> Int {
        let cal = Calendar.current
        return records.filter { $0.counted && $0.demo == demo && cal.isDate($0.endedAt, inSameDayAs: now) }.count
    }

    /// One finished cycle from `HeatStore` (already saved to history). Returns the log row.
    @discardableResult
    func append(_ r: RecordedCycle, startedInForeground: Bool) -> CycleRecord {
        let id = UUID(uuidString: r.id) ?? UUID()
        let points = r.points
        // "Active" = time from the first point at ≥ 95 % of target to the end (the dab part).
        var activeS = 0.0
        if let target = r.targetTempF ?? r.profile.tempF, target > 0,
           let firstHot = points.first(where: { ($0.tempC.map(Temperature.cToF) ?? 0) >= target * 0.95 }) {
            activeS = max(0, r.durationS - firstHot.t)
        }
        let record = CycleRecord(
            id: id, startedAt: r.startedAt, endedAt: r.endedAt, profileName: r.profile.name,
            colorHex: r.profile.colorHex ?? 0xFF8A3D, targetF: Int((r.targetTempF ?? r.profile.tempF ?? 0).rounded()),
            peakF: Int(r.peakTempF.rounded()), durationS: Int(r.durationS.rounded()), activeS: Int(activeS.rounded()),
            boosts: r.boostCount, startedInForeground: startedInForeground, demo: r.isDemo,
            counted: r.counted, ripScore: r.ripScore.map { Int($0.rounded()) })
        records.removeAll { $0.id == id }
        records.append(record)
        if records.count > Self.maxRecords { records.removeFirst(records.count - Self.maxRecords) }
        save()
        return record
    }

    /// M7 hook: attach a Rip Score to the logged cycle `cycleID` (or the most recent one).
    func attachRipScore(_ score: Int, cycleID: String? = nil) {
        let target = cycleID.flatMap(UUID.init(uuidString:))
        guard let i = target.flatMap({ t in records.lastIndex { $0.id == t } }) ?? (cycleID == nil ? records.indices.last : nil)
        else { return }
        records[i].ripScore = score
        save()
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(records) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

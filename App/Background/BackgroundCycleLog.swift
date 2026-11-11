import Foundation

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
    /// Filled by M7's scoring once it is wired (nil until then).
    var ripScore: Int?
}

/// Logs every cycle from `DeviceStore`'s phase stream (M9 stand-in until M4's cycle-event API lands;
/// see docs/handoff/M9.md "Hook points"). Disconnects don't end a cycle: the phase reads idle while
/// the link is down, so the recorder waits for a connected sample before deciding.
@MainActor
final class BackgroundCycleLog {
    struct Sample {
        var phase: DialPhase
        var connected: Bool
        var tempF: Double
        var targetF: Double
        var profile: ProfileChip
        var boosts: Int
        var foreground: Bool
        var demo: Bool
        var now: Date
    }

    static let maxRecords = 500

    private struct Open {
        var startedAt: Date
        var lastRunningAt: Date
        var activeSince: Date?
        var activeS: Double = 0
        var peakF: Double
        var targetF: Double
        var profile: ProfileChip
        var boosts: Int
        var foreground: Bool
        var demo: Bool
    }

    private var open: Open?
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

    var isCycleOpen: Bool { open != nil }
    var last: CycleRecord? { records.last { $0.counted } }

    func todayCount(now: Date = Date()) -> Int {
        let cal = Calendar.current
        return records.filter { $0.counted && cal.isDate($0.endedAt, inSameDayAs: now) }.count
    }

    /// Feed every state change. Returns the record when a cycle just finished.
    func observe(_ s: Sample) -> (started: Bool, finished: CycleRecord?) {
        guard s.connected else { return (false, nil) }
        if s.phase.isRunning {
            if var o = open {
                o.lastRunningAt = s.now
                o.peakF = max(o.peakF, s.tempF)
                if s.targetF > 0 { o.targetF = s.targetF }
                o.boosts = max(o.boosts, s.boosts)
                let dabbing = s.phase == .active || s.phase == .ready
                if dabbing, o.activeSince == nil { o.activeSince = s.now }
                if !dabbing, let since = o.activeSince { o.activeS += s.now.timeIntervalSince(since); o.activeSince = nil }
                open = o
                return (false, nil)
            }
            open = Open(startedAt: s.now, lastRunningAt: s.now,
                        activeSince: (s.phase == .active || s.phase == .ready) ? s.now : nil,
                        peakF: s.tempF, targetF: s.targetF, profile: s.profile, boosts: s.boosts,
                        foreground: s.foreground, demo: s.demo)
            return (true, nil)
        }
        guard let o = open else { return (false, nil) }
        open = nil
        let end = o.lastRunningAt
        var activeS = o.activeS
        if let since = o.activeSince { activeS += end.timeIntervalSince(since) }
        let duration = Int(end.timeIntervalSince(o.startedAt).rounded())
        let peak = Int(o.peakF.rounded())
        let record = CycleRecord(
            id: UUID(), startedAt: o.startedAt, endedAt: end, profileName: o.profile.name,
            colorHex: o.profile.colorHex, targetF: Int(o.targetF.rounded()), peakF: peak,
            durationS: duration, activeS: Int(activeS.rounded()), boosts: o.boosts,
            startedInForeground: o.foreground, demo: o.demo,
            counted: duration >= 20 && peak >= 450, ripScore: nil)
        records.append(record)
        if records.count > Self.maxRecords { records.removeFirst(records.count - Self.maxRecords) }
        save()
        return (false, record)
    }

    /// M7 hook: attach a Rip Score to the most recent cycle.
    func attachRipScore(_ score: Int) {
        guard let i = records.indices.last else { return }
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

import Foundation

/// The one mapping between M4's recorded cycle (`RecordedCycle`, persisted as the app's
/// `CycleEntity`) and M8's history record (`SessionHistoryRecord`, used by stats, export and
/// backup). There is one persisted shape — the cycle — and this maps it both ways (M4 handoff).
public enum CycleHistoryMapping {
    /// Profile names that mark a care cycle (never counted in stats).
    public static var careProfileNames: Set<String> {
        Set(BuiltInPresets.all.filter { !$0.countsTowardStats }.map { $0.name.lowercased() })
    }

    public static func slotID(_ slot: Int?) -> String? { slot.map { "slot-\($0)" } }

    public static func slot(fromID id: String?) -> Int? {
        guard let id, id.hasPrefix("slot-") else { return nil }
        return Int(id.dropFirst(5))
    }

    /// Cycle → history record. `ripScore` overrides the cycle's own score when given.
    public static func record(_ c: RecordedCycle, ripScore: Double? = nil) -> SessionHistoryRecord {
        let source: SessionHistoryRecord.Source
        switch c.source {
        case .terpy: source = .terpy
        case .deviceButton: source = .deviceButton
        case .unknown: source = .unknown
        }
        var points: [SessionHistoryRecord.TelemetryPoint] = []
        for p in c.points {
            guard let tc = p.tempC else { continue }
            points.append(SessionHistoryRecord.TelemetryPoint(t: p.t, tempF: Temperature.cToF(tc), draw: p.draw))
        }
        let isCare = careProfileNames.contains(c.profile.name.lowercased())
        return SessionHistoryRecord(
            id: c.id, startedAt: c.startedAt, durationS: c.durationS, source: source,
            profileID: slotID(c.profile.slot), profileName: c.profile.name,
            targetTempF: c.targetTempF ?? c.profile.tempF ?? c.peakTempF, peakTempF: c.peakTempF,
            averageTempF: c.averageTempF, boostCount: c.boostCount, drawCount: c.drawCount,
            ripScore: ripScore ?? c.ripScore, isCare: isCare, batteryStartPercent: c.batteryStartPct,
            batteryEndPercent: c.batteryEndPct, notes: endNote(c), telemetry: points)
    }

    /// History record → cycle (restore). Fields a history record doesn't carry (end reason, boost
    /// offsets, colour) get neutral values; the telemetry series is re-encoded.
    public static func cycle(_ s: SessionHistoryRecord, isDemo: Bool) -> RecordedCycle {
        let source: RecordedCycle.Source
        switch s.source {
        case .terpy, .faceoff: source = .terpy
        case .deviceButton: source = .deviceButton
        case .unknown: source = .unknown
        }
        var pts: [CyclePoint] = []
        for p in s.telemetry { pts.append(CyclePoint(t: p.t, tempC: Temperature.fToC(p.tempF), draw: p.draw)) }
        let reason: RecordedCycle.EndReason = s.notes.hasPrefix(Self.notePrefix) ? endReason(from: s.notes) : .completed
        return RecordedCycle(
            id: s.id, startedAt: s.startedAt, durationS: s.durationS, source: source, endReason: reason,
            profile: RecordedCycle.ProfileSnapshot(slot: slot(fromID: s.profileID), name: s.profileName,
                                                   tempF: s.targetTempF, timeS: nil),
            targetTempF: s.targetTempF, peakTempF: s.peakTempF, averageTempF: s.averageTempF,
            boostOffsetsS: Array(repeating: 0, count: s.boostCount), drawCount: s.drawCount,
            batteryStartPct: s.batteryStartPercent, batteryEndPct: s.batteryEndPercent, isDemo: isDemo,
            telemetry: TelemetryBlob.encodeData(pts), ripScore: s.ripScore)
    }

    static let notePrefix = "end: "

    private static func endNote(_ c: RecordedCycle) -> String {
        c.endReason == .completed ? "" : notePrefix + c.endReason.rawValue
    }

    private static func endReason(from note: String) -> RecordedCycle.EndReason {
        RecordedCycle.EndReason(rawValue: String(note.dropFirst(notePrefix.count))) ?? .completed
    }

    /// Plain-language end reason for history rows.
    public static func endText(_ r: RecordedCycle.EndReason) -> String {
        switch r {
        case .completed: return "Completed"
        case .stoppedFromTerpy: return "Stopped from Terpy"
        case .emergencyStop: return "Emergency stop"
        case .linkLost: return "Link lost mid-cycle"
        }
    }
}

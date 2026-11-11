import Foundation

/// RFC 4180 CSV writer: CRLF line ends, fields quoted when they contain `,` `"` CR or LF,
/// quotes doubled. Text fields that start with `=`, `+`, `-`, `@`, tab or CR get a leading `'`
/// so a spreadsheet doesn't run them as formulas (numbers are written unguarded).
public enum CSVWriter {
    public enum Field: Sendable, Equatable {
        case text(String)
        case number(Double?, decimals: Int)
        case integer(Int?)
        case bool(Bool)
        case date(Date?)
    }

    public static func escape(_ s: String) -> String {
        let needsQuote = s.contains(",") || s.contains("\"") || s.contains("\n") || s.contains("\r")
        let doubled = s.replacingOccurrences(of: "\"", with: "\"\"")
        return needsQuote ? "\"\(doubled)\"" : doubled
    }

    static func guardFormula(_ s: String) -> String {
        guard let first = s.unicodeScalars.first else { return s }
        return "=+-@\t\r".unicodeScalars.contains(first) ? "'" + s : s
    }

    public static func render(_ f: Field) -> String {
        switch f {
        case .text(let s): return escape(guardFormula(s))
        case .number(let d, let decimals):
            guard let d, d.isFinite else { return "" }
            return String(format: "%.\(Swift.max(0, Swift.min(6, decimals)))f", d)
        case .integer(let i): return i.map(String.init) ?? ""
        case .bool(let b): return b ? "true" : "false"
        case .date(let d): return d.map(TerpyISO8601.string) ?? ""
        }
    }

    public static func document(header: [String], rows: [[Field]]) -> String {
        var lines = [header.map(escape).joined(separator: ",")]
        for r in rows { lines.append(r.map(render).joined(separator: ",")) }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

/// CSV and JSON export (§7.9 "Export CSV and JSON"; §7.10 "export").
public enum TerpyExport {
    public static let sessionHeader = [
        "id", "started_at", "duration_s", "heat_time_s", "source", "profile_id", "profile_name", "preset_id",
        "target_temp_f", "peak_temp_f", "average_temp_f", "boosts", "draws", "rip_score", "counted",
        "not_counted_reasons", "care", "battery_start_pct", "battery_end_pct", "faceoff_match_id", "opponent_id", "notes",
    ]

    public static func sessionsCSV(_ sessions: [SessionHistoryRecord]) -> String {
        let rows: [[CSVWriter.Field]] = sessions.sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }.map { s in
            [.text(s.id), .date(s.startedAt), .number(s.durationS, decimals: 1), .number(s.heatTimeS, decimals: 1),
             .text(s.source.rawValue), .text(s.profileID ?? ""), .text(s.profileName), .text(s.presetID ?? ""),
             .number(s.targetTempF, decimals: 0), .number(s.peakTempF, decimals: 1), .number(s.averageTempF, decimals: 1),
             .integer(s.boostCount), .integer(s.drawCount), .number(s.ripScore, decimals: 1), .bool(s.counted),
             .text(s.notCountedReasons.map(\.rawValue).joined(separator: ";")), .bool(s.isCare),
             .number(s.batteryStartPercent, decimals: 0), .number(s.batteryEndPercent, decimals: 0),
             .text(s.faceoffMatchID ?? ""), .text(s.opponentID ?? ""), .text(s.notes)]
        }
        return CSVWriter.document(header: sessionHeader, rows: rows)
    }

    public static let maintenanceHeader = ["id", "date", "action", "part_id", "part_label", "dab_count", "note"]

    public static func maintenanceCSV(_ care: CareState) -> String {
        let labels = Dictionary(care.parts.map { ($0.id, $0.label) }, uniquingKeysWith: { a, _ in a })
        let rows: [[CSVWriter.Field]] = care.log.map { e in
            [.text(e.id), .date(e.date), .text(e.action.rawValue), .text(e.partID ?? ""),
             .text(e.partID.flatMap { labels[$0] } ?? ""), .integer(e.dabCount), .text(e.note)]
        }
        return CSVWriter.document(header: maintenanceHeader, rows: rows)
    }

    public static let dailyHeader = ["day", "dabs", "heat_time_s", "average_peak_temp_f"]

    public static func dailyCSV(_ buckets: [StatsBucket]) -> String {
        CSVWriter.document(header: dailyHeader, rows: buckets.map {
            [.text($0.key), .integer($0.dabs), .number($0.heatSeconds, decimals: 0), .number($0.averagePeakTempF, decimals: 1)]
        })
    }

    /// Readable JSON of sessions (ISO 8601 dates, sorted keys). Telemetry is optional to keep files small.
    public static func sessionsJSON(_ sessions: [SessionHistoryRecord], includeTelemetry: Bool = false) throws -> Data {
        let list = sessions.sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }.map { s -> SessionHistoryRecord in
            var c = s
            if !includeTelemetry { c.telemetry = [] }
            return c
        }
        return try makeReadableEncoder().encode(ExportEnvelope(kind: "terpy.sessions", exportedCount: list.count, sessions: list))
    }

    /// The full backup as JSON — identical to what Backup writes, so an export can be restored.
    public static func backupJSON(_ backup: TerpyBackup) throws -> Data {
        try BackupCodec.standard.encode(backup)
    }

    public static func makeReadableEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(TerpyISO8601.string(date))
        }
        return e
    }

    struct ExportEnvelope: Encodable {
        var kind: String
        var exportedCount: Int
        var sessions: [SessionHistoryRecord]
    }
}

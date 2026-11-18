import Foundation

/// A byte-exact copy of a device's profile slots (first-connect backup, or before an overwrite).
public struct DeviceSlotBackup: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable { case firstConnect, beforeWrite, manual }

    public var id: String
    /// The claimed device's identifier (CoreBluetooth peripheral UUID string).
    public var deviceID: String
    public var deviceName: String?
    public var kind: Kind
    public var capturedAt: Date
    public var slots: [SlotSnapshot]
    /// The device backup exactly as captured (every value, `missing`, `possiblyTruncated`, the
    /// device info incl. serial). Backup format 2+ (N1 B10); nil in format-1 files, which only
    /// carried the slot values.
    public var device: DeviceBackup?

    public init(id: String = UUID().uuidString, deviceID: String, deviceName: String? = nil, kind: Kind,
                capturedAt: Date, slots: [SlotSnapshot], device: DeviceBackup? = nil) {
        self.id = id
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.kind = kind
        self.capturedAt = capturedAt
        self.slots = slots
        self.device = device
    }
}

/// Faceoff state worth keeping across a reinstall.
public struct FaceoffBackup: Codable, Sendable, Equatable {
    public var rating: TerpRating
    public var progress: FaceoffProgress
    /// Draw-normalizer peak history (`RipReport.drawPeaks`).
    public var drawPeaks: [Double]

    public init(rating: TerpRating = TerpRating(), progress: FaceoffProgress = FaceoffProgress(), drawPeaks: [Double] = []) {
        self.rating = rating
        self.progress = progress
        self.drawPeaks = drawPeaks
    }
}

/// The whole-app backup document (§7.10 Data & privacy). Versioned; older versions are migrated
/// by `BackupCodec` before decoding.
public struct TerpyBackup: Codable, Sendable, Equatable {
    public static let kindMarker = "terpy.backup"
    /// 2 (v1.0.1): device slot backups carry the exact `DeviceBackup`.
    /// 3 (v1.1): optional `progression` and `economy` sections (N4 Progression, N5 The House).
    public static let currentSchemaVersion = 3

    public var kind: String
    public var schemaVersion: Int
    public var createdAt: Date
    public var appVersion: String
    public var profiles: [Profile]
    /// User-created presets (built-ins ship with the app and are not backed up).
    public var presets: [Preset]
    public var lightingPresets: [LightingPreset]
    public var slotSets: [SlotSet]
    public var sessions: [SessionHistoryRecord]
    public var faceoff: FaceoffBackup
    public var settings: TerpySettingsSnapshot
    public var care: CareState
    public var deviceSlotBackups: [DeviceSlotBackup]
    public var toleranceBreaks: [ToleranceBreak]
    /// XP, level, Daily/streak, quests, stickers and cosmetics (schema 3). nil in older files.
    public var progression: ProgressionArchive?
    /// The House wallet: ledger, RNG state, capsule pity, owned cosmetics, wagers (schema 3). nil in older files.
    public var economy: EconomyArchive?

    public init(createdAt: Date, appVersion: String = TerpyKit.version, profiles: [Profile] = [], presets: [Preset] = [],
                lightingPresets: [LightingPreset] = [], slotSets: [SlotSet] = [], sessions: [SessionHistoryRecord] = [],
                faceoff: FaceoffBackup = FaceoffBackup(), settings: TerpySettingsSnapshot = TerpySettingsSnapshot(),
                care: CareState = CareState(), deviceSlotBackups: [DeviceSlotBackup] = [], toleranceBreaks: [ToleranceBreak] = [],
                progression: ProgressionArchive? = nil, economy: EconomyArchive? = nil) {
        self.kind = Self.kindMarker
        self.schemaVersion = Self.currentSchemaVersion
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.profiles = profiles
        self.presets = presets
        self.lightingPresets = lightingPresets
        self.slotSets = slotSets
        self.sessions = sessions
        self.faceoff = faceoff
        self.settings = settings
        self.care = care
        self.deviceSlotBackups = deviceSlotBackups
        self.toleranceBreaks = toleranceBreaks
        self.progression = progression
        self.economy = economy
    }

    private enum CodingKeys: String, CodingKey {
        case kind, schemaVersion, createdAt, appVersion, profiles, presets, lightingPresets, slotSets, sessions,
             faceoff, settings, care, deviceSlotBackups, toleranceBreaks, progression, economy
    }

    /// Every collection is optional on decode, so a section added in a later version is simply empty
    /// in an older file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(String.self, forKey: .kind)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        appVersion = try c.decodeIfPresent(String.self, forKey: .appVersion) ?? "unknown"
        profiles = try c.decodeIfPresent([Profile].self, forKey: .profiles) ?? []
        presets = try c.decodeIfPresent([Preset].self, forKey: .presets) ?? []
        lightingPresets = try c.decodeIfPresent([LightingPreset].self, forKey: .lightingPresets) ?? []
        slotSets = try c.decodeIfPresent([SlotSet].self, forKey: .slotSets) ?? []
        sessions = try c.decodeIfPresent([SessionHistoryRecord].self, forKey: .sessions) ?? []
        faceoff = try c.decodeIfPresent(FaceoffBackup.self, forKey: .faceoff) ?? FaceoffBackup()
        settings = try c.decodeIfPresent(TerpySettingsSnapshot.self, forKey: .settings) ?? TerpySettingsSnapshot()
        care = try c.decodeIfPresent(CareState.self, forKey: .care) ?? CareState()
        deviceSlotBackups = try c.decodeIfPresent([DeviceSlotBackup].self, forKey: .deviceSlotBackups) ?? []
        toleranceBreaks = try c.decodeIfPresent([ToleranceBreak].self, forKey: .toleranceBreaks) ?? []
        progression = try c.decodeIfPresent(ProgressionArchive.self, forKey: .progression)
        economy = try c.decodeIfPresent(EconomyArchive.self, forKey: .economy)
    }

    /// Item counts for a "this backup contains…" line.
    public var summary: [String: Int] {
        ["profiles": profiles.count, "presets": presets.count, "lightingPresets": lightingPresets.count,
         "slotSets": slotSets.count, "sessions": sessions.count, "deviceSlotBackups": deviceSlotBackups.count,
         "maintenanceEntries": care.log.count, "trophies": faceoff.progress.trophies.count,
         "stickers": progression?.stickers.count ?? 0, "ledgerEntries": economy?.ledger.entries.count ?? 0]
    }

    /// `Terpy-Backup-2026-11-11.json` (local date).
    public static func suggestedFileName(at date: Date, calendar: Calendar) -> String {
        "Terpy-Backup-\(CareCalendar.dayKey(date, calendar: calendar)).json"
    }
}

// MARK: - Errors

public enum BackupError: Error, Sendable, Equatable, CustomStringConvertible {
    case notABackup
    case newerVersion(found: Int, supported: Int)
    case unsupportedVersion(Int)
    case missingMigration(from: Int)
    case corrupt(String)

    public var description: String {
        switch self {
        case .notABackup: return "This file isn't a Terpy backup."
        case .newerVersion(let f, let s): return "This backup is from a newer Terpy (format \(f); this app reads up to \(s)). Update Terpy first."
        case .unsupportedVersion(let v): return "Backup format \(v) is no longer supported."
        case .missingMigration(let v): return "Terpy can't upgrade backup format \(v)."
        case .corrupt(let why): return "The backup is damaged: \(why)"
        }
    }
}

// MARK: - Migrations

/// One step: upgrades a JSON object from `fromVersion` to `fromVersion + 1`. Works on the raw
/// JSON tree so a step never needs the old Swift types.
public struct BackupMigration: Sendable {
    public let fromVersion: Int
    public let note: String
    public let apply: @Sendable (inout [String: Any]) throws -> Void

    public init(fromVersion: Int, note: String, apply: @escaping @Sendable (inout [String: Any]) throws -> Void) {
        self.fromVersion = fromVersion
        self.note = note
        self.apply = apply
    }
}

extension BackupMigration {
    /// 1 → 2: device slot backups gain `device` (the exact first-connect backup). A format-1 file
    /// has none, so it is left absent: restoring it brings back the slot values, and "Restore
    /// originals" skips anything it can't prove complete (no truncated colour blobs).
    public static let v1ToV2 = BackupMigration(fromVersion: 1, note: "device slot backups carry the exact device backup") { tree in
        guard var list = tree["deviceSlotBackups"] as? [[String: Any]] else { return }
        for i in list.indices { list[i].removeValue(forKey: "device") }
        tree["deviceSlotBackups"] = list
    }
}

extension BackupMigration {
    /// 2 -> 3: `progression` and `economy` sections are added and optional, so a v2 file has none and
    /// restoring it leaves the phone's XP and wallet alone. Nothing to rewrite.
    public static let v2ToV3 = BackupMigration(fromVersion: 2, note: "optional progression and economy sections") { _ in }
}

/// Encodes and decodes `TerpyBackup`, running migrations on older files.
///
/// Dates are written as seconds since the Apple reference date (2001-01-01, a plain JSON number)
/// so they round-trip bit-exactly — ISO 8601 would drop sub-second precision and make every
/// session look "changed" in a restore preview. ISO 8601 strings are still accepted on read.
public struct BackupCodec: Sendable {
    public var currentVersion: Int
    public var minimumVersion: Int
    public var migrations: [BackupMigration]

    /// The app's codec, with every migration step to the current format.
    public static let standard = BackupCodec(currentVersion: TerpyBackup.currentSchemaVersion, minimumVersion: 1,
                                             migrations: [.v1ToV2, .v2ToV3])

    public init(currentVersion: Int, minimumVersion: Int = 1, migrations: [BackupMigration]) {
        self.currentVersion = currentVersion
        self.minimumVersion = minimumVersion
        self.migrations = migrations
    }

    public static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .deferredToDate
        return e
    }

    public static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let n = try? c.decode(Double.self) { return Date(timeIntervalSinceReferenceDate: n) }
            let s = try c.decode(String.self)
            if let date = TerpyISO8601.parse(s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unreadable date \(s)")
        }
        return d
    }

    public func encode(_ backup: TerpyBackup) throws -> Data {
        var b = backup
        b.kind = TerpyBackup.kindMarker
        b.schemaVersion = currentVersion
        return try Self.makeEncoder().encode(b)
    }

    private struct Header: Decodable {
        var kind: String?
        var schemaVersion: Int?
    }

    /// Read just the format version (for "Backup format N" in the restore screen).
    public func version(of data: Data) throws -> Int {
        guard let h = try? JSONDecoder().decode(Header.self, from: data), h.kind == TerpyBackup.kindMarker,
              let v = h.schemaVersion else { throw BackupError.notABackup }
        return v
    }

    /// The migration steps a file of `version` would go through.
    public func migrationPath(from version: Int) throws -> [BackupMigration] {
        if version > currentVersion { throw BackupError.newerVersion(found: version, supported: currentVersion) }
        if version < minimumVersion { throw BackupError.unsupportedVersion(version) }
        var steps: [BackupMigration] = []
        var v = version
        while v < currentVersion {
            guard let m = migrations.first(where: { $0.fromVersion == v }) else { throw BackupError.missingMigration(from: v) }
            steps.append(m)
            v += 1
        }
        return steps
    }

    public func decode(_ data: Data) throws -> TerpyBackup {
        let version = try version(of: data)
        let steps = try migrationPath(from: version)
        var payload = data
        if !steps.isEmpty {
            guard var tree = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw BackupError.corrupt("not a JSON object")
            }
            var v = version
            for step in steps {
                try step.apply(&tree)
                v += 1
                tree["schemaVersion"] = v
            }
            payload = try JSONSerialization.data(withJSONObject: tree)
        }
        do {
            return try Self.makeDecoder().decode(TerpyBackup.self, from: payload)
        } catch let e as DecodingError {
            throw BackupError.corrupt(Self.describe(e))
        }
    }

    static func describe(_ e: DecodingError) -> String {
        func path(_ ctx: DecodingError.Context) -> String {
            ctx.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        }
        switch e {
        case .keyNotFound(let k, let ctx): return "missing \(k.stringValue) at \(path(ctx))"
        case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx), .dataCorrupted(let ctx):
            return "bad value at \(path(ctx))"
        @unknown default: return "unreadable"
        }
    }
}

/// Minimal ISO 8601 parsing (with or without fractional seconds), shared by backup and export.
public enum TerpyISO8601 {
    public static func string(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    public static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

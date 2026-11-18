import Foundation

/// How a restore combines the backup with what is on the phone.
public enum RestoreMode: String, Codable, Sendable, CaseIterable {
    /// The phone ends up matching the backup (except first-connect device backups, which are
    /// always kept — they are the only way back to the factory slots).
    case replace
    /// Add what the backup has; the backup wins where both have the same item; nothing is removed.
    case merge
}

/// Added / removed / changed item IDs for one collection.
public struct CollectionDiff: Sendable, Equatable {
    public var added: [String]
    public var removed: [String]
    public var changed: [String]
    public var unchanged: Int

    public init(added: [String] = [], removed: [String] = [], changed: [String] = [], unchanged: Int = 0) {
        self.added = added
        self.removed = removed
        self.changed = changed
        self.unchanged = unchanged
    }

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }

    /// `current` → `incoming`, keyed by `id`. In merge mode nothing is removed.
    public static func compute<T: Equatable>(current: [T], incoming: [T], id: (T) -> String, mode: RestoreMode) -> CollectionDiff {
        var cur: [String: T] = [:]
        for x in current { cur[id(x)] = x }
        var inc: [String: T] = [:]
        for x in incoming { inc[id(x)] = x }
        var d = CollectionDiff()
        for k in inc.keys.sorted() {
            if let old = cur[k] {
                if old == inc[k]! { d.unchanged += 1 } else { d.changed.append(k) }
            } else {
                d.added.append(k)
            }
        }
        let gone = cur.keys.filter { inc[$0] == nil }.sorted()
        if mode == .replace { d.removed = gone } else { d.unchanged += gone.count }
        return d
    }
}

/// One changed setting, as display strings.
public struct SettingChange: Sendable, Equatable {
    public var key: String
    public var from: String
    public var to: String
}

/// What a restore would change (§7.10 "restore with a preview of what will change").
public struct RestorePreview: Sendable, Equatable {
    public var mode: RestoreMode
    public var backupCreatedAt: Date
    public var backupVersion: Int
    public var profiles: CollectionDiff
    public var presets: CollectionDiff
    public var lightingPresets: CollectionDiff
    public var slotSets: CollectionDiff
    public var sessions: CollectionDiff
    public var deviceSlotBackups: CollectionDiff
    public var maintenanceLog: CollectionDiff
    public var parts: CollectionDiff
    public var toleranceBreaks: CollectionDiff
    public var settings: [SettingChange]
    public var ratingFrom: Double
    public var ratingTo: Double
    public var trophiesFrom: Int
    public var trophiesTo: Int
    public var reminderRuleChanged: Bool
    public var batterySamplesFrom: Int
    public var batterySamplesTo: Int
    /// Progression XP and The House balance before and after (schema 3; 0 when absent).
    public var xpFrom: Int = 0
    public var xpTo: Int = 0
    public var terpsFrom: Int = 0
    public var terpsTo: Int = 0

    public var hasChanges: Bool {
        let diffs = [profiles, presets, lightingPresets, slotSets, sessions, deviceSlotBackups, maintenanceLog, parts, toleranceBreaks]
        return diffs.contains { !$0.isEmpty } || !settings.isEmpty || ratingFrom != ratingTo
            || trophiesFrom != trophiesTo || reminderRuleChanged || batterySamplesFrom != batterySamplesTo
            || xpFrom != xpTo || terpsFrom != terpsTo
    }

    /// Plain lines for the confirm sheet, e.g. "Sessions: 12 added, 3 removed".
    public var lines: [String] {
        func line(_ name: String, _ d: CollectionDiff) -> String? {
            var parts: [String] = []
            if !d.added.isEmpty { parts.append("\(d.added.count) added") }
            if !d.changed.isEmpty { parts.append("\(d.changed.count) changed") }
            if !d.removed.isEmpty { parts.append("\(d.removed.count) removed") }
            return parts.isEmpty ? nil : "\(name): " + parts.joined(separator: ", ")
        }
        var out = [line("Profiles", profiles), line("Presets", presets), line("Lighting presets", lightingPresets),
                   line("Slot sets", slotSets), line("Sessions", sessions), line("Device slot backups", deviceSlotBackups),
                   line("Maintenance log", maintenanceLog), line("Parts", parts), line("Breaks", toleranceBreaks)]
            .compactMap { $0 }
        if !settings.isEmpty { out.append("Settings: \(settings.count) changed") }
        if ratingFrom != ratingTo { out.append("Terp Rating: \(Int(ratingFrom.rounded())) → \(Int(ratingTo.rounded()))") }
        if trophiesFrom != trophiesTo { out.append("Trophies: \(trophiesFrom) → \(trophiesTo)") }
        if reminderRuleChanged { out.append("Cleaning reminder rule changed") }
        if xpFrom != xpTo { out.append("XP: \(xpFrom) → \(xpTo)") }
        if terpsFrom != terpsTo { out.append("Terps: \(terpsFrom) → \(terpsTo)") }
        if out.isEmpty { out.append("Nothing would change.") }
        return out
    }
}

public enum RestorePlanner {
    public static func preview(current: TerpyBackup, incoming: TerpyBackup, mode: RestoreMode) -> RestorePreview {
        let result = apply(current: current, incoming: incoming, mode: mode)
        // Diff against the *result*, so the preview shows exactly what applying will do
        // (including preserved first-connect backups and merge rules).
        func diff<T: Equatable>(_ a: [T], _ b: [T], _ id: (T) -> String) -> CollectionDiff {
            CollectionDiff.compute(current: a, incoming: b, id: id, mode: .replace)
        }
        return RestorePreview(
            mode: mode, backupCreatedAt: incoming.createdAt, backupVersion: incoming.schemaVersion,
            profiles: diff(current.profiles, result.profiles, \.id),
            presets: diff(current.presets, result.presets, \.id),
            lightingPresets: diff(current.lightingPresets, result.lightingPresets, \.id),
            slotSets: diff(current.slotSets, result.slotSets, \.id),
            sessions: diff(current.sessions, result.sessions, \.id),
            deviceSlotBackups: diff(current.deviceSlotBackups, result.deviceSlotBackups, \.id),
            maintenanceLog: diff(current.care.log, result.care.log, \.id),
            parts: diff(current.care.parts, result.care.parts, \.id),
            toleranceBreaks: diff(current.toleranceBreaks, result.toleranceBreaks, \.id),
            settings: settingChanges(current.settings, result.settings),
            ratingFrom: current.faceoff.rating.rating, ratingTo: result.faceoff.rating.rating,
            trophiesFrom: current.faceoff.progress.trophies.count, trophiesTo: result.faceoff.progress.trophies.count,
            reminderRuleChanged: current.care.reminderRule != result.care.reminderRule
                || current.care.cleaningBaseline != result.care.cleaningBaseline,
            batterySamplesFrom: current.care.battery.samples.count, batterySamplesTo: result.care.battery.samples.count,
            xpFrom: current.progression?.xp ?? 0, xpTo: result.progression?.xp ?? 0,
            terpsFrom: current.economy?.ledger.balance ?? 0, terpsTo: result.economy?.ledger.balance ?? 0)
    }

    /// The data the phone should hold after the restore. Pure; the app writes it through the repositories.
    public static func apply(current: TerpyBackup, incoming: TerpyBackup, mode: RestoreMode) -> TerpyBackup {
        var out = incoming
        out.kind = TerpyBackup.kindMarker
        out.schemaVersion = TerpyBackup.currentSchemaVersion
        switch mode {
        case .replace:
            // A backup from before schema 3 has no XP or wallet: keep the phone's rather than wiping them.
            out.progression = incoming.progression ?? current.progression
            out.economy = incoming.economy ?? current.economy
            out.deviceSlotBackups = merged(incoming.deviceSlotBackups,
                                           keeping: current.deviceSlotBackups.filter { $0.kind == .firstConnect }, \.id)
        case .merge:
            out.profiles = merged(incoming.profiles, keeping: current.profiles, \.id)
            out.presets = merged(incoming.presets, keeping: current.presets, \.id)
            out.lightingPresets = merged(incoming.lightingPresets, keeping: current.lightingPresets, \.id)
            out.slotSets = merged(incoming.slotSets, keeping: current.slotSets, \.id)
            out.sessions = merged(incoming.sessions, keeping: current.sessions, \.id).sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
            out.deviceSlotBackups = merged(incoming.deviceSlotBackups, keeping: current.deviceSlotBackups, \.id)
            out.toleranceBreaks = merged(incoming.toleranceBreaks, keeping: current.toleranceBreaks, \.id)
            out.care.parts = merged(incoming.care.parts, keeping: current.care.parts, \.id)
            out.care.log = merged(incoming.care.log, keeping: current.care.log, \.id).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            // Keep the newer cleaning baseline.
            if let c = current.care.cleaningBaseline, (out.care.cleaningBaseline?.lastCleanedAt ?? .distantPast) < c.lastCleanedAt {
                out.care.cleaningBaseline = c
            }
            var battery = BatteryLevelHistory(samples: [], maxSamples: incoming.care.battery.maxSamples,
                                              maxAge: incoming.care.battery.maxAge, minInterval: 0)
            let all = (current.care.battery.samples + incoming.care.battery.samples).sorted { $0.date < $1.date }
            var seen = Set<Double>()
            for s in all where seen.insert(s.date.timeIntervalSinceReferenceDate).inserted { battery.append(s) }
            battery.minInterval = incoming.care.battery.minInterval
            out.care.battery = battery
            out.faceoff.drawPeaks = incoming.faceoff.drawPeaks.isEmpty ? current.faceoff.drawPeaks : incoming.faceoff.drawPeaks
            // XP, stickers and a wallet can't be blended without inventing or losing Terps, so merge keeps
            // whichever archive has progressed further (XP; ledger entries), never a mix. Ties take the backup.
            switch (incoming.progression, current.progression) {
            case let (i?, c?): out.progression = i.xp >= c.xp ? i : c
            case let (i?, nil): out.progression = i
            case let (nil, c?): out.progression = c
            case (nil, nil): break
            }
            switch (incoming.economy, current.economy) {
            case let (i?, c?): out.economy = i.ledger.entries.count >= c.ledger.entries.count ? i : c
            case let (i?, nil): out.economy = i
            case let (nil, c?): out.economy = c
            case (nil, nil): break
            }
        }
        return out
    }

    /// `primary` items in order, then any `keeping` items whose id isn't in `primary`.
    static func merged<T>(_ primary: [T], keeping: [T], _ id: (T) -> String) -> [T] {
        let ids = Set(primary.map(id))
        return primary + keeping.filter { !ids.contains(id($0)) }
    }

    /// Field-level settings diff, dotted keys (`device.chargeLimit`), sorted.
    public static func settingChanges(_ a: TerpySettingsSnapshot, _ b: TerpySettingsSnapshot) -> [SettingChange] {
        let fa = flatten(a)
        let fb = flatten(b)
        let keys = Set(fa.keys).union(fb.keys).sorted()
        return keys.compactMap { k in
            let x = fa[k] ?? "—"
            let y = fb[k] ?? "—"
            return x == y ? nil : SettingChange(key: k, from: x, to: y)
        }
    }

    /// Flattens with `Mirror` (stored properties, recursing into nested structs), so the output is
    /// the same on every platform and Bools print as true/false.
    static func flatten(_ s: TerpySettingsSnapshot) -> [String: String] {
        var out: [String: String] = [:]
        func walk(_ v: Any, _ prefix: String) {
            let m = Mirror(reflecting: v)
            switch m.displayStyle {
            case .struct?:
                for child in m.children {
                    guard let label = child.label else { continue }
                    walk(child.value, prefix.isEmpty ? label : prefix + "." + label)
                }
            case .optional?:
                if let inner = m.children.first { walk(inner.value, prefix) } else { out[prefix] = "—" }
            default:
                out[prefix] = describe(v)
            }
        }
        walk(s, "")
        return out
    }

    static func describe(_ v: Any) -> String {
        if let d = v as? Double {
            if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
            return String(d)
        }
        if let e = v as? any RawRepresentable { return "\(e.rawValue)" }
        return "\(v)"
    }
}

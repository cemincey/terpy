import Foundation

// MARK: - Cleaning reminders (§7.10 Care)

/// When the owner wants a cleaning reminder: every N dabs, every N days, or both
/// (whichever comes first). Both nil = reminders off.
public struct CleaningReminderRule: Codable, Sendable, Equatable {
    public static let dabRange = 1...500
    public static let dayRange = 1...90

    public var everyDabs: Int?
    public var everyDays: Int?

    public init(everyDabs: Int? = 20, everyDays: Int? = 7) {
        self.everyDabs = everyDabs.map { Self.clamp($0, Self.dabRange) }
        self.everyDays = everyDays.map { Self.clamp($0, Self.dayRange) }
    }

    public static let off = CleaningReminderRule(everyDabs: nil, everyDays: nil)

    public var isEnabled: Bool { everyDabs != nil || everyDays != nil }

    static func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { Swift.min(Swift.max(v, r.lowerBound), r.upperBound) }

    // Re-clamp on decode so a hand-edited backup can't set 0 or 10 000.
    private enum CodingKeys: String, CodingKey { case everyDabs, everyDays }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(everyDabs: try c.decodeIfPresent(Int.self, forKey: .everyDabs),
                  everyDays: try c.decodeIfPresent(Int.self, forKey: .everyDays))
    }
}

/// Where a cleaning reminder stands right now.
public struct CleaningReminderStatus: Sendable, Equatable {
    public var isDue: Bool
    /// Counted dabs since the last cleaning.
    public var dabsSinceCleaning: Int
    /// Local days since the last cleaning.
    public var daysSinceCleaning: Int
    /// Dabs left before the dab threshold (nil when no dab rule). 0 when due.
    public var dabsRemaining: Int?
    /// Days left before the day threshold (nil when no day rule). 0 when due.
    public var daysRemaining: Int?
    /// Local date the day rule falls due (nil when no day rule).
    public var dueDateByDays: Date?
    /// 0…1, the further-along of the two thresholds (for a progress ring).
    public var progress: Double
    /// Which thresholds are met.
    public var dueBecause: [Trigger]

    public enum Trigger: String, Codable, Sendable { case dabCount, days }
}

/// The baseline a cleaning reminder counts from.
public struct CleaningBaseline: Codable, Sendable, Equatable {
    public var lastCleanedAt: Date
    /// Lifetime counted dabs at the moment of the last cleaning.
    public var dabCountAtCleaning: Int

    public init(lastCleanedAt: Date, dabCountAtCleaning: Int) {
        self.lastCleanedAt = lastCleanedAt
        self.dabCountAtCleaning = Swift.max(0, dabCountAtCleaning)
    }

    public func status(rule: CleaningReminderRule, now: Date, dabCount: Int, calendar: Calendar) -> CleaningReminderStatus {
        let dabs = Swift.max(0, dabCount - dabCountAtCleaning)
        let days = Swift.max(0, CareCalendar.daysBetween(lastCleanedAt, now, calendar: calendar))
        var triggers: [CleaningReminderStatus.Trigger] = []
        var progress = 0.0
        var dabsRemaining: Int?
        var daysRemaining: Int?
        var dueDate: Date?
        if let n = rule.everyDabs {
            dabsRemaining = Swift.max(0, n - dabs)
            progress = Swift.max(progress, Double(dabs) / Double(n))
            if dabs >= n { triggers.append(.dabCount) }
        }
        if let n = rule.everyDays {
            daysRemaining = Swift.max(0, n - days)
            dueDate = CareCalendar.addingDays(n, to: calendar.startOfDay(for: lastCleanedAt), calendar: calendar)
            progress = Swift.max(progress, Double(days) / Double(n))
            if days >= n { triggers.append(.days) }
        }
        return CleaningReminderStatus(isDue: !triggers.isEmpty, dabsSinceCleaning: dabs, daysSinceCleaning: days,
                                      dabsRemaining: dabsRemaining, daysRemaining: daysRemaining,
                                      dueDateByDays: dueDate, progress: Swift.min(1, progress), dueBecause: triggers)
    }
}

// MARK: - Parts tracker

/// Kinds of parts and accessories the owner can track. `other` carries a custom label on the part.
public enum CarePartKind: String, Codable, Sendable, CaseIterable {
    case chamber, atomizer, glass, carbCap, attachment, other

    public var displayName: String {
        switch self {
        case .chamber: return "Chamber"
        case .atomizer: return "Atomizer"
        case .glass: return "Glass"
        case .carbCap: return "Carb cap"
        case .attachment: return "Attachment"
        case .other: return "Other"
        }
    }
}

/// One tracked part: dabs since it went in and since it was last cleaned.
public struct TrackedPart: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: CarePartKind
    public var label: String
    public var installedAt: Date
    public var dabCountAtInstall: Int
    public var lastCleanedAt: Date?
    public var dabCountAtCleaning: Int?
    /// Optional "consider replacing after N dabs" the owner sets. Terpy does not invent one.
    public var replaceAfterDabs: Int?

    public init(id: String = UUID().uuidString, kind: CarePartKind, label: String? = nil,
                installedAt: Date, dabCountAtInstall: Int, replaceAfterDabs: Int? = nil) {
        self.id = id
        self.kind = kind
        self.label = label ?? kind.displayName
        self.installedAt = installedAt
        self.dabCountAtInstall = Swift.max(0, dabCountAtInstall)
        self.lastCleanedAt = nil
        self.dabCountAtCleaning = nil
        self.replaceAfterDabs = replaceAfterDabs.map { Swift.max(1, $0) }
    }

    public func dabsSinceInstall(currentDabCount: Int) -> Int { Swift.max(0, currentDabCount - dabCountAtInstall) }

    /// Since the last cleaning, or since install if never cleaned.
    public func dabsSinceCleaning(currentDabCount: Int) -> Int {
        Swift.max(0, currentDabCount - (dabCountAtCleaning ?? dabCountAtInstall))
    }

    public func isReplacementSuggested(currentDabCount: Int) -> Bool {
        guard let n = replaceAfterDabs else { return false }
        return dabsSinceInstall(currentDabCount: currentDabCount) >= n
    }
}

// MARK: - Maintenance log

public enum MaintenanceAction: String, Codable, Sendable, CaseIterable {
    case cleaned, qtipClean, isoSoak, partReplaced, inspected, other

    public var displayName: String {
        switch self {
        case .cleaned: return "Cleaned"
        case .qtipClean: return "Warm Q-tip clean"
        case .isoSoak: return "ISO soak"
        case .partReplaced: return "Part replaced"
        case .inspected: return "Inspected"
        case .other: return "Other"
        }
    }

    /// Whether this action resets the cleaning reminder / a part's "since cleaning" counter.
    public var countsAsCleaning: Bool {
        switch self {
        case .cleaned, .qtipClean, .isoSoak, .partReplaced: return true
        case .inspected, .other: return false
        }
    }
}

public struct MaintenanceLogEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var date: Date
    public var action: MaintenanceAction
    /// The tracked part this is about (nil = the device in general).
    public var partID: String?
    public var note: String
    /// Lifetime counted dabs at the time, so later views can say "after 42 dabs".
    public var dabCount: Int

    public init(id: String = UUID().uuidString, date: Date, action: MaintenanceAction, partID: String? = nil,
                note: String = "", dabCount: Int) {
        self.id = id
        self.date = date
        self.action = action
        self.partID = partID
        self.note = note
        self.dabCount = Swift.max(0, dabCount)
    }
}

// MARK: - Aggregate care state (what the backup stores)

/// All Care data in one value: reminder rule and baseline, parts, maintenance log, battery history.
public struct CareState: Codable, Sendable, Equatable {
    public var reminderRule: CleaningReminderRule
    public var cleaningBaseline: CleaningBaseline?
    public var parts: [TrackedPart]
    public var log: [MaintenanceLogEntry]
    public var battery: BatteryLevelHistory

    public init(reminderRule: CleaningReminderRule = CleaningReminderRule(), cleaningBaseline: CleaningBaseline? = nil,
                parts: [TrackedPart] = [], log: [MaintenanceLogEntry] = [], battery: BatteryLevelHistory = BatteryLevelHistory()) {
        self.reminderRule = reminderRule
        self.cleaningBaseline = cleaningBaseline
        self.parts = parts
        self.log = log
        self.battery = battery
    }

    private enum CodingKeys: String, CodingKey { case reminderRule, cleaningBaseline, parts, log, battery }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reminderRule = try c.decodeIfPresent(CleaningReminderRule.self, forKey: .reminderRule) ?? CleaningReminderRule()
        cleaningBaseline = try c.decodeIfPresent(CleaningBaseline.self, forKey: .cleaningBaseline)
        parts = try c.decodeIfPresent([TrackedPart].self, forKey: .parts) ?? []
        log = try c.decodeIfPresent([MaintenanceLogEntry].self, forKey: .log) ?? []
        battery = try c.decodeIfPresent(BatteryLevelHistory.self, forKey: .battery) ?? BatteryLevelHistory()
    }

    /// Reminder status. With no baseline yet (never cleaned in Terpy) the count starts at `firstUseAt`.
    public func reminderStatus(now: Date, dabCount: Int, calendar: Calendar, firstUseAt: Date? = nil) -> CleaningReminderStatus? {
        guard reminderRule.isEnabled else { return nil }
        let base = cleaningBaseline ?? CleaningBaseline(lastCleanedAt: firstUseAt ?? now, dabCountAtCleaning: 0)
        return base.status(rule: reminderRule, now: now, dabCount: dabCount, calendar: calendar)
    }

    /// Log an entry and apply its side effects consistently:
    /// a cleaning action resets the reminder baseline (only when it's about the device or a
    /// chamber/atomizer — cleaning a carb cap doesn't clean the chamber) and the part's counter;
    /// `partReplaced` re-installs the part at the entry's dab count.
    public mutating func record(_ entry: MaintenanceLogEntry) {
        log.append(entry)
        log.sort { ($0.date, $0.id) < ($1.date, $1.id) }
        let part = entry.partID.flatMap { id in parts.firstIndex { $0.id == id } }
        if let i = part {
            if entry.action == .partReplaced {
                parts[i].installedAt = entry.date
                parts[i].dabCountAtInstall = entry.dabCount
                parts[i].lastCleanedAt = nil
                parts[i].dabCountAtCleaning = nil
            } else if entry.action.countsAsCleaning {
                parts[i].lastCleanedAt = entry.date
                parts[i].dabCountAtCleaning = entry.dabCount
            }
        }
        let resetsReminder: Bool = {
            guard entry.action.countsAsCleaning else { return false }
            guard let i = part else { return entry.partID == nil }
            return parts[i].kind == .chamber || parts[i].kind == .atomizer
        }()
        if resetsReminder {
            // Never move the baseline backwards when an older entry is back-filled.
            if let b = cleaningBaseline, b.lastCleanedAt > entry.date { return }
            cleaningBaseline = CleaningBaseline(lastCleanedAt: entry.date, dabCountAtCleaning: entry.dabCount)
        }
    }

    public func entries(forPart id: String) -> [MaintenanceLogEntry] { log.filter { $0.partID == id } }
}

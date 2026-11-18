import Foundation

/// Why a care event paid or did not (§5.1 care rule). Surfaced so the UI can say so plainly.
public enum CareOutcomeReason: String, Codable, Sendable {
    case paid
    /// A clean logged with no reminder due date in force.
    case noDueDate
    /// A clean logged before the reminder's due date.
    case beforeDueWindow
    /// A clean logged more than 3 days after the due date.
    case afterDueWindow
    /// Already one paid clean in the last 7 days.
    case weeklyCap
    /// This part's swap already paid inside its replacement interval.
    case partAlreadyPaid
    /// The Warm Q-tip routine runs a heat cycle, so it pays nothing.
    case qtipNoPay
    /// Inspections and other log entries are not paid care tasks.
    case notPaidKind
}

public struct CareOutcome: Codable, Sendable, Equatable {
    public var xp: Int
    public var reason: CareOutcomeReason
    public var kind: CareEventKind
    public var partID: String?
    public var paid: Bool { xp > 0 }
}

/// What the care rule needs to remember between events.
public struct CareLedger: Codable, Sendable, Equatable {
    public var lastPaidCleanAt: Date?
    /// Last paid swap per tracked part.
    public var partSwapPaidAt: [String: Date] = [:]
    public init() {}

    private enum CodingKeys: String, CodingKey { case lastPaidCleanAt, partSwapPaidAt }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastPaidCleanAt = try c.decodeIfPresent(Date.self, forKey: .lastPaidCleanAt)
        partSwapPaidAt = try c.decodeIfPresent([String: Date].self, forKey: .partSwapPaidAt) ?? [:]
    }
}

/// The care pay rule. Pays on time, once per 7 days for cleans (whatever the reminder interval, which may
/// be set by dab count), once per part per replacement interval for swaps, nothing for the Q-tip routine.
public enum CareRules {
    public static let cleanXP = 30
    /// A clean is "on time" from the due date through 3 days after.
    public static let windowDays = 3
    /// At most one paid clean in any 7 days.
    public static let cleanCooldownDays = 7
    public static let defaultPartIntervalDays = 30

    public struct Evaluation: Sendable, Equatable {
        public var outcome: CareOutcome
        public var ledger: CareLedger
        /// This clean was logged after its window closed (breaks the on-time run).
        public var wasLate: Bool
    }

    public static func evaluate(_ event: CareEvent, ledger: CareLedger, calendar: Calendar) -> Evaluation {
        var ledger = ledger
        func result(_ xp: Int, _ reason: CareOutcomeReason, late: Bool = false) -> Evaluation {
            Evaluation(outcome: CareOutcome(xp: xp, reason: reason, kind: event.kind, partID: event.partID),
                       ledger: ledger, wasLate: late)
        }
        switch event.kind {
        case .qtipRoutine:
            return result(0, .qtipNoPay)
        case .inspection, .other:
            return result(0, .notPaidKind)
        case .partSwap:
            guard let part = event.partID else { return result(0, .notPaidKind) }
            let interval = event.replacementIntervalDays ?? defaultPartIntervalDays
            if let last = ledger.partSwapPaidAt[part],
               CareCalendar.daysBetween(last, event.date, calendar: calendar) < interval {
                return result(0, .partAlreadyPaid)
            }
            ledger.partSwapPaidAt[part] = event.date
            return result(cleanXP, .paid)
        case .clean:
            guard let due = event.dueDate else { return result(0, .noDueDate) }
            let offset = CareCalendar.daysBetween(due, event.date, calendar: calendar)
            if offset < 0 { return result(0, .beforeDueWindow) }
            if offset > windowDays { return result(0, .afterDueWindow, late: true) }
            if let last = ledger.lastPaidCleanAt,
               CareCalendar.daysBetween(last, event.date, calendar: calendar) < cleanCooldownDays {
                return result(0, .weeklyCap)
            }
            ledger.lastPaidCleanAt = event.date
            return result(cleanXP, .paid)
        }
    }
}

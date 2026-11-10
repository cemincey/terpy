import Foundation

/// A named set of profiles written to the device in one action (§7.6), e.g. "Daily", "Faceoff".
public struct SlotSet: Sendable, Equatable, Codable, Identifiable {
    public struct Assignment: Sendable, Equatable, Codable {
        public var slot: Int
        public var profileId: String
        public init(slot: Int, profileId: String) {
            self.slot = slot
            self.profileId = profileId
        }
    }

    public var id: String
    public var name: String
    public var assignments: [Assignment]

    public init(id: String = UUID().uuidString, name: String, assignments: [Assignment]) {
        self.id = id
        self.name = name
        self.assignments = assignments
    }
}

public enum SlotSetProblem: Sendable, Equatable {
    case duplicateSlot(Int)
    case slotOutOfRange(Int)
    case missingProfile(id: String)
    case missingSnapshot(slot: Int)
    case empty
}

/// One combined diff preview + per-slot plans for a set.
public struct SlotSetPlan: Sendable, Equatable {
    public let setId: String
    public let slotPlans: [SlotWritePlan]
    public let problems: [SlotSetProblem]

    /// All diff rows across slots, ordered by slot then write order (one combined preview).
    public var combinedChanges: [SlotChange] { slotPlans.flatMap(\.changes) }
    public var adjustments: [ProfileAdjustment] { slotPlans.flatMap(\.adjustments) }
    public var canExecute: Bool { problems.isEmpty && slotPlans.allSatisfy(\.canExecute) }
}

public struct SlotSetReport: Sendable, Equatable {
    public let reports: [SlotWriteReport]
    public let blocked: Bool
    public var succeeded: Bool { !blocked && reports.allSatisfy(\.succeeded) }
    /// Reports whose slot failed and can be offered a rollback.
    public var rollbackOffers: [SlotWriteReport] { reports.filter(\.needsRollbackOffer) }
}

public enum SlotSetPlanner {
    public static func plan(_ set: SlotSet, library: [Profile], current: [SlotSnapshot],
                            limits: ProfileLimits = .default, context: SlotWriteContext) -> SlotSetPlan {
        var problems: [SlotSetProblem] = []
        if set.assignments.isEmpty { problems.append(.empty) }
        var seen = Set<Int>()
        var plans: [SlotWritePlan] = []
        for a in set.assignments.sorted(by: { $0.slot < $1.slot }) {
            if a.slot < 0 || a.slot >= limits.slotCount { problems.append(.slotOutOfRange(a.slot)); continue }
            if !seen.insert(a.slot).inserted { problems.append(.duplicateSlot(a.slot)); continue }
            guard let profile = library.first(where: { $0.id == a.profileId }) else {
                problems.append(.missingProfile(id: a.profileId)); continue
            }
            guard let snap = current.first(where: { $0.slot == a.slot }) else {
                problems.append(.missingSnapshot(slot: a.slot)); continue
            }
            plans.append(SlotSyncPlanner.plan(profile: profile, current: snap, limits: limits, context: context))
        }
        return SlotSetPlan(setId: set.id, slotPlans: plans, problems: problems)
    }

    /// Writes each slot in order; stops after the first slot that fails (its report carries the
    /// rollback offer). Refuses to start if any slot is blocked or the set has problems.
    public static func execute(_ plan: SlotSetPlan, io: some SlotIO) async -> SlotSetReport {
        guard plan.canExecute else { return SlotSetReport(reports: [], blocked: true) }
        var reports: [SlotWriteReport] = []
        for p in plan.slotPlans {
            let r = await SlotSyncExecutor.execute(p, io: io)
            reports.append(r)
            if !r.succeeded { break }
        }
        return SlotSetReport(reports: reports, blocked: false)
    }
}

import Foundation

/// M10 wiring: ties a finished faceoff round's Rip Score to the heat cycle it scored, so Stats,
/// history exports and the widgets show it (`RecordedCycle.ripScore`).
///
/// A round's live screen opens before the owner starts heat, and the round can resolve either
/// before or after the recorder closes the cycle. So the link matches a cycle that **started**
/// between shortly before the live screen opened and the moment the round resolved, and stays
/// pending (for a cycle that is still being recorded) for at most `maxPendingS`.
public struct RipScoreLink: Sendable, Equatable {
    /// Heat may already be starting during the 3-2-1 countdown.
    public static let leadS: Double = 10
    /// A pending score is dropped after this long without a matching cycle.
    public static let maxPendingS: Double = 600

    public var score: Double
    public var roundStartedAt: Date
    public var resolvedAt: Date

    public init(score: Double, roundStartedAt: Date, resolvedAt: Date) {
        self.score = score.isFinite ? Swift.min(100, Swift.max(0, score)) : 0
        self.roundStartedAt = roundStartedAt
        self.resolvedAt = Swift.max(resolvedAt, roundStartedAt)
    }

    /// True when a cycle that started at `cycleStartedAt` is the one this round scored.
    public func matches(cycleStartedAt: Date) -> Bool {
        cycleStartedAt >= roundStartedAt.addingTimeInterval(-Self.leadS) && cycleStartedAt <= resolvedAt
    }

    public func isExpired(at now: Date) -> Bool { now.timeIntervalSince(resolvedAt) > Self.maxPendingS }

    /// The newest matching cycle among `cycles` (any order), or nil.
    public func pick(_ cycles: [RecordedCycle]) -> RecordedCycle? {
        cycles.filter { matches(cycleStartedAt: $0.startedAt) }.max { $0.startedAt < $1.startedAt }
    }
}

import Foundation

/// A personal best that was just set (N3 §4.1). The result screens call these out and N4 pays
/// PB XP from them. `previous` is `nil` for the first ever value, which is a baseline rather
/// than a beaten record: `isFirst` lets callers skip the celebration for it.
public struct PersonalBestEvent: Codable, Sendable, Equatable {
    public enum Kind: Codable, Sendable, Equatable, Hashable {
        case overallScore
        case botScore(botID: String)
        case modeScore(FaceoffMode)
        case steadiness
        case cleanStreak
    }

    public var kind: Kind
    public var value: Double
    public var previous: Double?

    public init(kind: Kind, value: Double, previous: Double?) {
        self.kind = kind
        self.value = value
        self.previous = previous
    }

    public var isFirst: Bool { previous == nil }

    /// Neutral, one-line wording for result screens.
    public var line: String {
        switch kind {
        case .overallScore: return "New best round: \(Int(value.rounded()))"
        case .botScore: return "New best against this opponent: \(Int(value.rounded()))"
        case .modeScore(let m): return "New best in \(m.rawValue): \(Int(value.rounded()))"
        case .steadiness: return "New best steadiness: \(Int(value.rounded()))%"
        case .cleanStreak: return "Longest clean streak: \(Int(value)) rounds"
        }
    }
}

/// The owner's personal bests across Faceoffs. Pure value type: the app persists it as JSON.
///
/// Only rounds that passed the quality gate count. A "clean" round has no ease-off warning
/// (no over-hard pull, `hardPullCount == 0`). Steadiness is the round's smoothness fraction
/// scaled to 0–100.
public struct PersonalBests: Codable, Sendable, Equatable {
    public var bestScore: Double?
    public var botScores: [String: Double]
    /// Keyed by `FaceoffMode.rawValue`.
    public var modeScores: [String: Double]
    public var bestSteadiness: Double?
    public var longestCleanStreak: Int
    public var currentCleanStreak: Int

    public init(bestScore: Double? = nil, botScores: [String: Double] = [:],
                modeScores: [String: Double] = [:], bestSteadiness: Double? = nil,
                longestCleanStreak: Int = 0, currentCleanStreak: Int = 0) {
        self.bestScore = bestScore
        self.botScores = botScores
        self.modeScores = modeScores
        self.bestSteadiness = bestSteadiness
        self.longestCleanStreak = longestCleanStreak
        self.currentCleanStreak = currentCleanStreak
    }

    /// Smallest streak that is worth a callout.
    public static let minCalloutStreak = 2

    /// Fold one resolved round in. Returns the bests it set, in a stable order.
    @discardableResult
    public mutating func update(round: FaceoffRoundRecord, mode: FaceoffMode,
                                botID: String?) -> [PersonalBestEvent] {
        guard round.playerCounted else { return [] }
        var events: [PersonalBestEvent] = []
        let score = round.playerScore.isFinite ? round.playerScore : 0

        if bestScore.map({ score > $0 }) ?? true {
            events.append(PersonalBestEvent(kind: .overallScore, value: score, previous: bestScore))
            bestScore = score
        }
        if let botID {
            let prev = botScores[botID]
            if prev.map({ score > $0 }) ?? true {
                events.append(PersonalBestEvent(kind: .botScore(botID: botID), value: score, previous: prev))
                botScores[botID] = score
            }
        }
        let prevMode = modeScores[mode.rawValue]
        if prevMode.map({ score > $0 }) ?? true {
            events.append(PersonalBestEvent(kind: .modeScore(mode), value: score, previous: prevMode))
            modeScores[mode.rawValue] = score
        }

        let rawSteady = round.player.fractions.smoothness * 100
        let steady = Swift.min(Swift.max(rawSteady.isFinite ? rawSteady : 0, 0), 100)
        if bestSteadiness.map({ steady > $0 }) ?? true {
            events.append(PersonalBestEvent(kind: .steadiness, value: steady, previous: bestSteadiness))
            bestSteadiness = steady
        }

        if round.player.hardPullCount == 0 {
            currentCleanStreak += 1
            if currentCleanStreak > longestCleanStreak {
                let prev = longestCleanStreak
                longestCleanStreak = currentCleanStreak
                if currentCleanStreak >= PersonalBests.minCalloutStreak {
                    events.append(PersonalBestEvent(kind: .cleanStreak, value: Double(currentCleanStreak),
                                                    previous: prev > 0 ? Double(prev) : nil))
                }
            }
        } else {
            currentCleanStreak = 0
        }
        return events
    }

    /// Fold a finished match in (every round, in order). Returns all bests set, one per kind.
    @discardableResult
    public mutating func update(with match: FaceoffMatch) -> [PersonalBestEvent] {
        var botID: String?
        if case .bot(let id) = match.config.opponent { botID = id }
        var all: [PersonalBestEvent] = []
        for r in match.rounds {
            all.append(contentsOf: update(round: r, mode: match.config.mode, botID: botID))
        }
        return PersonalBests.collapse(all)
    }

    /// Keep only the final event per kind (with the first event's `previous`), so a match that
    /// improved a record twice reports once.
    public static func collapse(_ events: [PersonalBestEvent]) -> [PersonalBestEvent] {
        var firstPrevious: [PersonalBestEvent.Kind: Double?] = [:]
        var last: [PersonalBestEvent.Kind: PersonalBestEvent] = [:]
        var order: [PersonalBestEvent.Kind] = []
        for e in events {
            if firstPrevious[e.kind] == nil {
                firstPrevious[e.kind] = .some(e.previous)
                order.append(e.kind)
            }
            last[e.kind] = e
        }
        var out: [PersonalBestEvent] = []
        for k in order {
            guard var e = last[k] else { continue }
            if let p = firstPrevious[k] { e.previous = p }
            out.append(e)
        }
        return out
    }
}

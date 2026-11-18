import Foundation

// Weekly quests (§5.2): three per ISO week, seeded from the week key so they are the same after a reinstall.
// Technique and care only; each completable in one or two matches (or one care log entry).

public enum QuestCategory: String, Codable, Sendable { case technique, care }

/// What a quest evaluates. `priorBeatenBotIDs` is the beaten set before this match was folded in.
public enum QuestEvent: Sendable {
    case match(MatchSummary, priorBeatenBotIDs: Set<String>)
    case care(CareEvent, CareOutcome)
}

public struct QuestTemplate: Sendable, Identifiable {
    public var id: String
    public var title: String
    public var category: QuestCategory
    public var target: Int
    /// Progress added by one event (0 when it does not apply).
    public var step: @Sendable (QuestEvent) -> Int
}

public struct QuestState: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var category: QuestCategory
    public var progress: Int
    public var target: Int
    public var completed: Bool
}

public struct QuestBoard: Codable, Sendable, Equatable {
    public static let xpPerQuest = 120
    public var weekKey: String
    public var quests: [QuestState]
    /// Set once all three are done (the board-cleared count is bumped once per week).
    public var cleared: Bool

    public init(weekKey: String = "", quests: [QuestState] = [], cleared: Bool = false) {
        self.weekKey = weekKey
        self.quests = quests
        self.cleared = cleared
    }

    private enum CodingKeys: String, CodingKey { case weekKey, quests, cleared }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weekKey = try c.decodeIfPresent(String.self, forKey: .weekKey) ?? ""
        quests = try c.decodeIfPresent([QuestState].self, forKey: .quests) ?? []
        cleared = try c.decodeIfPresent(Bool.self, forKey: .cleared) ?? false
    }
}

public enum WeeklyQuests {
    public static let perWeek = 3

    static func matchOf(_ e: QuestEvent) -> MatchSummary? {
        if case .match(let m, _) = e { return m }
        return nil
    }

    static func roundQuest(_ id: String, _ title: String, test: @escaping @Sendable (RoundSummary, MatchSummary) -> Bool) -> QuestTemplate {
        QuestTemplate(id: id, title: title, category: .technique, target: 1) { e in
            guard let m = WeeklyQuests.matchOf(e) else { return 0 }
            return m.countedRounds.contains { test($0, m) } ? 1 : 0
        }
    }

    public static let techniqueTemplates: [QuestTemplate] = [
        roundQuest("steady-hand-smooth", "Win a Steady Hand round with smoothness of 20 or more") { r, m in
            m.mode == .steadyHand && r.wonRound && r.smoothness >= 20
        },
        QuestTemplate(id: "quiet-match", title: "Finish a match with no ease-off warnings",
                      category: .technique, target: 1) { e in
            guard let m = WeeklyQuests.matchOf(e), !m.countedRounds.isEmpty, m.easeOffWarnings == 0 else { return 0 }
            return 1
        },
        QuestTemplate(id: "new-bot", title: "Beat a bot you have never beaten",
                      category: .technique, target: 1) { e in
            guard case .match(let m, let prior) = e, m.countsAsBeat, let id = m.botID, !prior.contains(id) else { return 0 }
            return 1
        },
        roundQuest("flavor-80", "Score 80 or more on a Flavor-band profile") { r, _ in
            r.isFlavorBand && r.score >= 80
        },
        roundQuest("sharp-timing", "Hit timing of 22 or more in a round") { r, _ in r.timing >= 22 },
        roundQuest("round-85", "Post a Rip Score of 85 or more in a round") { r, _ in r.score >= 85 },
        QuestTemplate(id: "two-quiet-rounds", title: "Play two rounds with no ease-off warnings",
                      category: .technique, target: 2) { e in
            guard let m = WeeklyQuests.matchOf(e) else { return 0 }
            return m.countedRounds.filter { $0.easeOffWarnings == 0 }.count
        },
        QuestTemplate(id: "steady-pair", title: "Hit consistency of 15 or more in two rounds",
                      category: .technique, target: 2) { e in
            guard let m = WeeklyQuests.matchOf(e) else { return 0 }
            return m.countedRounds.filter { $0.consistency >= 15 }.count
        }
    ]

    public static let careTemplates: [QuestTemplate] = [
        QuestTemplate(id: "clean-on-schedule", title: "Log a clean on schedule",
                      category: .care, target: 1) { e in
            guard case .care(let ev, let out) = e, ev.kind == .clean, out.paid else { return 0 }
            return 1
        },
        QuestTemplate(id: "swap-on-schedule", title: "Log a part swap on schedule",
                      category: .care, target: 1) { e in
            guard case .care(let ev, let out) = e, ev.kind == .partSwap, out.paid else { return 0 }
            return 1
        }
    ]

    public static var allTemplates: [QuestTemplate] { techniqueTemplates + careTemplates }
    public static func template(_ id: String) -> QuestTemplate? { allTemplates.first { $0.id == id } }

    /// The three quests for a week: two technique, and a third that is care or technique (a coin flip from the
    /// same seed). Same week key, same quests, on any device.
    public static func templates(forWeekKey weekKey: String) -> [QuestTemplate] {
        var rng = FaceoffRandom(seedString: "terpy-quests-" + weekKey)
        var technique = techniqueTemplates
        var chosen: [QuestTemplate] = []
        for _ in 0..<2 {
            let i = rng.index(technique.count)
            chosen.append(technique.remove(at: i))
        }
        if rng.chance(0.5) {
            chosen.append(careTemplates[rng.index(careTemplates.count)])
        } else {
            chosen.append(technique[rng.index(technique.count)])
        }
        return chosen
    }

    public static func board(forWeekKey weekKey: String) -> QuestBoard {
        let states: [QuestState] = templates(forWeekKey: weekKey).map {
            QuestState(id: $0.id, title: $0.title, category: $0.category, progress: 0, target: $0.target, completed: false)
        }
        return QuestBoard(weekKey: weekKey, quests: states, cleared: false)
    }

    /// Fold an event into the board. Returns ids of quests completed by it. Completed quests stay completed.
    public static func apply(_ event: QuestEvent, to board: inout QuestBoard) -> [String] {
        var done: [String] = []
        for i in board.quests.indices where !board.quests[i].completed {
            guard let t = template(board.quests[i].id) else { continue }
            let add = t.step(event)
            guard add > 0 else { continue }
            board.quests[i].progress = Swift.min(board.quests[i].target, board.quests[i].progress + add)
            if board.quests[i].progress >= board.quests[i].target {
                board.quests[i].completed = true
                done.append(board.quests[i].id)
            }
        }
        return done
    }
}

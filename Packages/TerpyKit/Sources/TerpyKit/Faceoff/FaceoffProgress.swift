import Foundation

public enum FaceoffUnlockItem: Codable, Sendable, Equatable, Hashable {
    case lightingPreset(String)
    case accentColor(String)
    case appIcon(String)
    /// A persona became available on the Ladder.
    case opponent(String)
}

/// Per-bot head-to-head record.
public struct HeadToHead: Codable, Sendable, Equatable {
    public var wins = 0
    public var losses = 0
    public var draws = 0
    public var bestRoundScore: Double = 0
    public init() {}
}

/// Ladder progress, unlocks, head-to-head records and the trophy shelf (§7.8.1, §7.8.5).
/// Ladder rule: Tier 1 is open; each later tier opens once every bot in the tier below has
/// been beaten. The Final Boss (Tier 5) opens after every Tier 4 bot is beaten.
public struct FaceoffProgress: Codable, Sendable, Equatable {
    public private(set) var beatenBotIDs: Set<String> = []
    public private(set) var records: [String: HeadToHead] = [:]
    public private(set) var unlocks: [FaceoffUnlockItem] = []
    /// Persona IDs with a trophy (first win), in the order earned.
    public private(set) var trophies: [String] = []

    public init() {}

    public func isUnlocked(_ persona: BotPersona, roster: PersonaRoster = .builtIn) -> Bool {
        guard persona.tier > 1 else { return true }
        let below = roster.personas(inTier: persona.tier - 1)
        return below.allSatisfy { beatenBotIDs.contains($0.id) }
    }

    public func unlockedPersonas(roster: PersonaRoster = .builtIn) -> [BotPersona] {
        roster.personas.filter { isUnlocked($0, roster: roster) }
    }

    /// The unlock table: what beating each bot grants.
    public static func unlockTable(roster: PersonaRoster = .builtIn) -> [String: [FaceoffUnlockItem]] {
        var table: [String: [FaceoffUnlockItem]] = [:]
        for p in roster.personas {
            var items: [FaceoffUnlockItem] = [.lightingPreset(p.unlock.lightingPresetID),
                                              .accentColor(p.unlock.accentColorHex)]
            if let icon = p.unlock.appIconID { items.append(.appIcon(icon)) }
            table[p.id] = items
        }
        return table
    }

    /// Record a finished match. Returns newly unlocked items (including newly opened opponents).
    @discardableResult
    public mutating func record(_ match: FaceoffMatch, roster: PersonaRoster = .builtIn) -> [FaceoffUnlockItem] {
        guard let persona = match.persona, let outcome = match.outcome else { return [] }
        var h = records[persona.id] ?? HeadToHead()
        switch outcome {
        case .win: h.wins += 1
        case .loss: h.losses += 1
        case .draw: h.draws += 1
        }
        h.bestRoundScore = Swift.max(h.bestRoundScore, match.rounds.map(\.playerScore).max() ?? 0)
        records[persona.id] = h

        // Unlocks only from matches that count (quality gate) and never from ghosts.
        guard outcome == .win, match.isRatedEligible, !beatenBotIDs.contains(persona.id) else { return [] }
        let openBefore = Set(unlockedPersonas(roster: roster).map(\.id))
        beatenBotIDs.insert(persona.id)
        trophies.append(persona.id)
        var fresh = Self.unlockTable(roster: roster)[persona.id] ?? []
        let openAfter = unlockedPersonas(roster: roster).map(\.id)
        fresh += openAfter.filter { !openBefore.contains($0) }.map { FaceoffUnlockItem.opponent($0) }
        unlocks += fresh
        return fresh
    }
}

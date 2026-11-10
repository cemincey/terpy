import Foundation

/// Bot tiers and their fixed ratings (§7.8.5).
public enum BotTier: Int, Codable, Sendable, CaseIterable {
    case t1 = 1, t2, t3, t4, t5

    public var rating: Double {
        switch self {
        case .t1: return 900
        case .t2: return 1200
        case .t3: return 1500
        case .t4: return 1800
        case .t5: return 2200
        }
    }
}

/// Rank tiers by Terp Rating (§7.8.5).
public enum TerpRank: String, Codable, Sendable, CaseIterable {
    case kief, hash, shatter, budder, sauce, diamonds, liveRosin, lungsOfSteel

    public var displayName: String {
        switch self {
        case .kief: return "Kief"
        case .hash: return "Hash"
        case .shatter: return "Shatter"
        case .budder: return "Budder"
        case .sauce: return "Sauce"
        case .diamonds: return "Diamonds"
        case .liveRosin: return "Live Rosin"
        case .lungsOfSteel: return "Lungs of Steel"
        }
    }

    /// Inclusive lower bound (Kief has none).
    public var lowerBound: Double {
        switch self {
        case .kief: return -.infinity
        case .hash: return 900
        case .shatter: return 1100
        case .budder: return 1300
        case .sauce: return 1500
        case .diamonds: return 1700
        case .liveRosin: return 1900
        case .lungsOfSteel: return 2100
        }
    }

    public static func forRating(_ rating: Double) -> TerpRank {
        guard rating.isFinite else { return .kief }
        return allCases.last { rating >= $0.lowerBound } ?? .kief
    }
}

/// Elo with K = 32.
public enum FaceoffElo {
    public static let k: Double = 32
    public static let startRating: Double = 1000

    public static func expected(player: Double, opponent: Double) -> Double {
        1 / (1 + Foundation.pow(10, (opponent - player) / 400))
    }

    public static func delta(player: Double, opponent: Double, outcome: MatchOutcome, k: Double = k) -> Double {
        k * (outcome.eloScore - expected(player: player, opponent: opponent))
    }
}

/// The player's Terp Rating with the anti-grind daily cap (§7.8.5, Emberline's daily cap):
/// net *gains* per local day are capped; losses always apply, so a capped day can be won back.
/// Only matches whose sessions passed the §7.3 gate change the rating.
public struct TerpRating: Codable, Sendable, Equatable {
    public private(set) var rating: Double
    public private(set) var dayKey: String?
    /// Net change applied on `dayKey`.
    public private(set) var netToday: Double
    public var maxNetGainPerDay: Double

    public init(rating: Double = FaceoffElo.startRating, maxNetGainPerDay: Double = 150) {
        self.rating = rating
        self.dayKey = nil
        self.netToday = 0
        self.maxNetGainPerDay = maxNetGainPerDay
    }

    public var rank: TerpRank { TerpRank.forRating(rating) }

    /// Apply an Elo delta for a match played on `dayKey` (e.g. `"2026-11-10"`, local date).
    /// Returns the change actually applied.
    @discardableResult
    public mutating func apply(delta: Double, dayKey: String, counted: Bool) -> Double {
        guard counted, delta.isFinite else { return 0 }
        if self.dayKey != dayKey {
            self.dayKey = dayKey
            netToday = 0
        }
        var applied = delta
        if delta > 0 {
            applied = Swift.max(0, Swift.min(delta, maxNetGainPerDay - netToday))
        }
        rating += applied
        netToday += applied
        return applied
    }

    /// Convenience: rate a finished match against a bot.
    @discardableResult
    public mutating func apply(match: FaceoffMatch, dayKey: String) -> Double {
        guard let outcome = match.outcome, let persona = match.persona else { return 0 }
        let d = FaceoffElo.delta(player: rating, opponent: persona.rating, outcome: outcome)
        return apply(delta: d, dayKey: dayKey, counted: match.isRatedEligible)
    }
}

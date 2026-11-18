import Foundation

/// A whole 3×3 card, generated and stored at purchase (§6.6). Three matching symbols win that
/// symbol's prize; a card never shows two triples.
public struct ScratchCard: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let purchasedAt: Date
    /// Row-major, 9 cells.
    public let cells: [ScratchSymbol]
    public let winningSymbol: ScratchSymbol?
    public let prize: Int
    public let wasFree: Bool
    /// Set when the owner has scratched it (or tapped "Reveal all").
    public var revealed: Bool
}

public enum ScratchOff {
    /// Prize tier for a card: the winning symbol, or `nil` for a losing card.
    public static func rollPrize(_ config: EconomyConfig.Scratch, rng: inout FaceoffRandom) -> EconomyConfig.ScratchPrize? {
        let total = config.prizes.map(\.weight).reduce(0, +) + config.loseWeight
        var r = rng.index(Swift.max(total, 1))
        for p in config.prizes {
            if r < p.weight { return p }
            r -= p.weight
        }
        return nil
    }

    /// Generate the card's cells for a decided prize. Winning: exactly three of the winning
    /// symbol, every other symbol at most twice. Losing: every symbol at most twice.
    public static func cells(winning: ScratchSymbol?, config: EconomyConfig.Scratch, rng: inout FaceoffRandom) -> [ScratchSymbol] {
        let symbols = config.prizes.map(\.symbol)
        var pool: [ScratchSymbol] = []
        for s in symbols where s != winning { pool += [s, s] }
        shuffle(&pool, rng: &rng)
        var grid: [ScratchSymbol]
        if let w = winning {
            grid = [w, w, w] + pool.prefix(6)
        } else {
            grid = Array(pool.prefix(9))
        }
        shuffle(&grid, rng: &rng)
        return grid
    }

    /// Fisher–Yates with the House RNG (platform-independent; no stdlib shuffle).
    static func shuffle<T>(_ a: inout [T], rng: inout FaceoffRandom) {
        guard a.count > 1 else { return }
        for i in stride(from: a.count - 1, to: 0, by: -1) {
            let j = rng.index(i + 1)
            if i != j { a.swapAt(i, j) }
        }
    }

    public static func makeCard(id: String, at time: Date, free: Bool, config: EconomyConfig.Scratch,
                                rng: inout FaceoffRandom) -> ScratchCard {
        let prize = rollPrize(config, rng: &rng)
        let grid = cells(winning: prize?.symbol, config: config, rng: &rng)
        return ScratchCard(id: id, purchasedAt: time, cells: grid, winningSymbol: prize?.symbol,
                           prize: prize?.prize ?? 0, wasFree: free, revealed: false)
    }

    /// The symbol appearing three times on `cells`, if any (used to check a card).
    public static func triple(in cells: [ScratchSymbol]) -> ScratchSymbol? {
        var counts: [ScratchSymbol: Int] = [:]
        for c in cells { counts[c, default: 0] += 1 }
        return counts.first(where: { $0.value >= 3 })?.key
    }

    /// Exact expected return per paid card.
    public static func theoreticalReturn(_ config: EconomyConfig.Scratch) -> Double {
        let total = Double(config.prizes.map(\.weight).reduce(0, +) + config.loseWeight)
        guard total > 0, config.price > 0 else { return 0 }
        let ev = config.prizes.reduce(0.0) { $0 + Double($1.prize * $1.weight) } / total
        return ev / Double(config.price)
    }

    public static func winRate(_ config: EconomyConfig.Scratch) -> Double {
        let wins = Double(config.prizes.map(\.weight).reduce(0, +))
        let total = wins + Double(config.loseWeight)
        return total > 0 ? wins / total : 0
    }
}

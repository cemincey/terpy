import Foundation

public struct SlotsOutcome: Codable, Sendable, Equatable {
    /// Stop index on each reel's strip, left to right. The reels show exactly these stops.
    public let stops: [Int]
    public let symbols: [SlotSymbol]
    /// Multiple of the bet paid (0 for no win).
    public let multiplier: Int
    public let bet: Int
    public var payout: Int { bet * multiplier }
}

/// Terp Slots (§6.5): three reels, one payline. Integer multipliers, so the return is the same
/// at every bet size; the table and strips live in `EconomyConfig.Slots`.
public enum TerpSlots {
    /// The pay multiplier for a line of three symbols.
    public static func multiplier(for line: [SlotSymbol], config: EconomyConfig.Slots) -> Int {
        guard line.count == 3 else { return 0 }
        if line[0] == line[1], line[1] == line[2],
           let pay = config.threeOfAKind.first(where: { $0.symbol == line[0] }) {
            return pay.multiplier
        }
        let scatters = line.filter { $0 == config.scatterSymbol }.count
        return config.scatterPays.first(where: { $0.count == scatters })?.multiplier ?? 0
    }

    /// One spin. The RNG picks each reel's stop; the result is decided before any animation.
    public static func spin(bet: Int, config: EconomyConfig.Slots, rng: inout FaceoffRandom) -> SlotsOutcome {
        var stops: [Int] = []
        var symbols: [SlotSymbol] = []
        for reel in config.reels {
            let s = rng.index(reel.count)
            stops.append(s)
            symbols.append(reel[s])
        }
        return SlotsOutcome(stops: stops, symbols: symbols, multiplier: multiplier(for: symbols, config: config), bet: bet)
    }

    /// Exact return to player from the table, by enumerating every stop combination.
    public static func theoreticalReturn(_ config: EconomyConfig.Slots) -> Double {
        guard config.reels.count == 3 else { return 0 }
        let a = config.reels[0], b = config.reels[1], c = config.reels[2]
        var total = 0
        for x in a { for y in b { for z in c { total += multiplier(for: [x, y, z], config: config) } } }
        return Double(total) / Double(a.count * b.count * c.count)
    }

    /// Probability of any win.
    public static func hitRate(_ config: EconomyConfig.Slots) -> Double {
        guard config.reels.count == 3 else { return 0 }
        let a = config.reels[0], b = config.reels[1], c = config.reels[2]
        var hits = 0
        for x in a { for y in b { for z in c where multiplier(for: [x, y, z], config: config) > 0 { hits += 1 } } }
        return Double(hits) / Double(a.count * b.count * c.count)
    }
}

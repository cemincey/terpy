import Foundation

/// Deterministic, platform-independent RNG for Faceoffs (SplitMix64).
///
/// Every random choice in the Faceoff core (bot sampling, daily challenges, banter picks)
/// goes through this type so a match seeded the same way replays identically on any
/// platform (§5.2, §7.8.4). Named `FaceoffRandom` to avoid colliding with the M1 core's
/// seeded RNG. It deliberately does not rely on stdlib `random(in:using:)` helpers for its
/// own math, so results never depend on stdlib implementation details.
public struct FaceoffRandom: RandomNumberGenerator, Sendable, Equatable, Codable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        self.state = seed
    }

    /// Seed from a string (e.g. `"terpy-daily-2026-11-10"`) via FNV-1a.
    public init(seedString: String) {
        self.init(seed: FaceoffRandom.hash(seedString))
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform double in `[0, 1)` with 53 bits of precision.
    public mutating func unit() -> Double {
        Double(next() >> 11) * 0x1p-53
    }

    /// Uniform double in `[lower, upper)`.
    public mutating func uniform(_ lower: Double, _ upper: Double) -> Double {
        lower + (upper - lower) * unit()
    }

    /// Normal sample (Box–Muller). `sd <= 0` returns `mean`.
    public mutating func normal(mean: Double, sd: Double) -> Double {
        let u1 = Swift.max(unit(), 1e-12)
        let u2 = unit()
        guard sd > 0 else { return mean }
        let z = (-2 * Foundation.log(u1)).squareRoot() * Foundation.cos(2 * Double.pi * u2)
        return mean + sd * z
    }

    /// `true` with probability `p` (clamped to 0...1).
    public mutating func chance(_ p: Double) -> Bool {
        unit() < Swift.min(Swift.max(p, 0), 1)
    }

    /// Uniform index in `0..<count` (`count` must be > 0).
    public mutating func index(_ count: Int) -> Int {
        precondition(count > 0, "index(_:) needs a positive count")
        return Int(next() % UInt64(count))
    }

    /// A uniformly chosen element, or `nil` for an empty array.
    public mutating func pick<T>(_ items: [T]) -> T? {
        items.isEmpty ? nil : items[index(items.count)]
    }

    /// FNV-1a 64-bit hash of the string's UTF-8 bytes. Stable across platforms and runs
    /// (unlike `Hasher`, which is randomly seeded per process).
    public static func hash(_ string: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in string.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x0000_0100_0000_01B3
        }
        return h
    }

    /// Derive an independent sub-seed (e.g. per round) from a parent seed and a salt.
    public static func derive(_ seed: UInt64, _ salt: UInt64) -> UInt64 {
        var r = FaceoffRandom(seed: seed ^ (salt &* 0xD1B5_4A32_D192_ED03))
        return r.next()
    }
}

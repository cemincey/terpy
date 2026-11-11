import Foundation

/// One battery reading (from `/p/bat/soc` and `/p/bat/chg/stat`).
public struct BatteryLevelSample: Codable, Sendable, Equatable {
    public var date: Date
    /// 0…100.
    public var percent: Double
    public var charging: Bool

    public init(date: Date, percent: Double, charging: Bool) {
        self.date = date
        self.percent = percent
        self.charging = charging
    }
}

/// A bounded battery-level history (§7.10 Battery care). Samples are thinned on append so the
/// app can feed every vitals read (every 15 s idle) without the history growing without bound.
public struct BatteryLevelHistory: Codable, Sendable, Equatable {
    public static let defaultMaxSamples = 2_000
    public static let defaultMaxAge: TimeInterval = 60 * 86_400

    public private(set) var samples: [BatteryLevelSample]
    public var maxSamples: Int
    public var maxAge: TimeInterval
    /// A new sample within this interval of the last one, with the same rounded % and charging
    /// state, is dropped.
    public var minInterval: TimeInterval

    public init(samples: [BatteryLevelSample] = [], maxSamples: Int = Self.defaultMaxSamples,
                maxAge: TimeInterval = Self.defaultMaxAge, minInterval: TimeInterval = 600) {
        self.samples = samples.sorted { $0.date < $1.date }
        self.maxSamples = Swift.max(10, maxSamples)
        self.maxAge = maxAge
        self.minInterval = minInterval
    }

    /// Add a reading. Non-finite or out-of-range percentages are rejected (returns false).
    @discardableResult
    public mutating func append(_ s: BatteryLevelSample) -> Bool {
        guard s.percent.isFinite, s.percent >= 0, s.percent <= 100 else { return false }
        if let last = samples.last {
            if s.date < last.date { return false }
            let same = last.percent.rounded() == s.percent.rounded() && last.charging == s.charging
            if same && s.date.timeIntervalSince(last.date) < minInterval { return false }
        }
        samples.append(s)
        prune(now: s.date)
        return true
    }

    public mutating func prune(now: Date) {
        let cutoff = now.addingTimeInterval(-maxAge)
        if let first = samples.firstIndex(where: { $0.date >= cutoff }), first > 0 {
            samples.removeFirst(first)
        } else if samples.last.map({ $0.date < cutoff }) == true {
            samples.removeAll()
        }
        if samples.count > maxSamples { samples.removeFirst(samples.count - maxSamples) }
    }

    public var latest: BatteryLevelSample? { samples.last }

    public func samples(since: Date) -> [BatteryLevelSample] { samples.filter { $0.date >= since } }

    /// Sum of % gained while charging — 100 = roughly one full charge cycle equivalent.
    public func chargedPercent(since: Date) -> Double {
        let xs = samples(since: since)
        var total = 0.0
        for (a, b) in zip(xs, xs.dropFirst()) where b.charging && b.percent > a.percent {
            total += b.percent - a.percent
        }
        return total
    }

    /// Number of separate charging periods since `since`.
    public func chargeSessions(since: Date) -> Int {
        var n = 0
        var prev = false
        for s in samples(since: since) {
            if s.charging && !prev { n += 1 }
            prev = s.charging
        }
        return n
    }
}

/// Plain battery tips (§7.10). General lithium-ion guidance plus the spec's one Puffco-specific
/// line about the charge limit — no invented device-specific care instructions.
public enum BatteryCareTips {
    public static func tips(chargeLimit: ChargeLimitSetting?, history: BatteryLevelHistory, now: Date) -> [String] {
        var out: [String] = []
        if let limit = chargeLimit, limit == .full {
            out.append("Stopping at 80–90% slows battery wear. You can set a charge limit in Device settings.")
        }
        let week = history.samples(since: now.addingTimeInterval(-7 * 86_400))
        let lows = week.filter { $0.percent < 10 && !$0.charging }.count
        if lows > 0 {
            out.append("The battery dropped below 10% this week. Charging a little earlier is easier on it.")
        }
        if let last = history.latest, !last.charging, last.percent < 12 {
            out.append("Heat needs at least 12% (or the charger connected).")
        }
        if out.isEmpty { out.append("Battery looks fine. Nothing to do.") }
        return out
    }
}

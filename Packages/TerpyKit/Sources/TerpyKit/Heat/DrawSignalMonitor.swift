import Foundation

/// Watches the raw draw signal during a cycle (R6 F2): keeps a bounded raw-sample capture for
/// diagnostics and says when the sensor looks dead ("flat") instead of silently showing 0.
/// Pure value type; reads only, no BLE traffic of its own.
public struct DrawSignalMonitor: Sendable, Equatable {
    public enum Health: String, Sendable, Equatable {
        /// Not enough samples yet to judge.
        case unknown
        /// The signal moves.
        case ok
        /// Enough samples over enough time, and the raw value hardly changed at all.
        case flat
    }

    public struct Sample: Sendable, Equatable {
        public let t: Double
        public let raw: Double
    }

    public static let capacity = 120
    public static let minSamples = 25
    public static let minSpanS: Double = 5
    /// Peak-to-peak below this over the window counts as "not responding".
    public static let flatRange: Double = 0.002

    public private(set) var samples: [Sample] = []

    public init() {}

    public mutating func reset() { samples.removeAll(keepingCapacity: true) }

    public mutating func record(raw: Double, time: Double) {
        guard raw.isFinite, time.isFinite else { return }
        samples.append(Sample(t: time, raw: raw))
        if samples.count > Self.capacity { samples.removeFirst(samples.count - Self.capacity) }
    }

    public var range: (min: Double, max: Double)? {
        guard let lo = samples.map(\.raw).min(), let hi = samples.map(\.raw).max() else { return nil }
        return (lo, hi)
    }

    public var health: Health {
        guard samples.count >= Self.minSamples, let first = samples.first, let last = samples.last,
              last.t - first.t >= Self.minSpanS, let r = range else { return .unknown }
        return r.max - r.min < Self.flatRange ? .flat : .ok
    }

    /// `t,raw` lines for the diagnostics export (newest last).
    public var csv: String {
        samples.map { String(format: "%.2f,%.5f", $0.t, $0.raw) }.joined(separator: "\n")
    }
}

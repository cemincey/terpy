import Foundation

/// Read-only per-second capture of the cycle clocks (R7, PROTOCOL_NOTES Q21). It records values the
/// poll loop already read; it sends nothing and never touches the device.
public struct CycleTimingCapture: Sendable, Equatable {
    public struct Row: Sendable, Equatable {
        /// Seconds since the cycle started (the button press), by the session clock.
        public var t: Double
        public var state: String
        public var deviceElapsedS: Double?
        public var deviceTotalS: Double?
        public var holdRemainingS: Int?
        public var tempF: Double?

        /// Device `tott − elap`, never negative.
        public var deviceRemainingS: Double? {
            guard let e = deviceElapsedS, let t = deviceTotalS else { return nil }
            return max(0, t - e)
        }
    }

    public static let maxRows = 1800
    public static let header = "t_s,state,device_elap_s,device_tott_s,device_remaining_s,hold_remaining_s,temp_f"

    public private(set) var rows: [Row] = []
    private var startT: Double?
    private var lastRowT = -Double.infinity
    public private(set) var recording = false

    public init() {}

    /// A new cycle began at session time `t`: the previous capture is replaced.
    public mutating func begin(at t: Double) {
        rows = []; startT = t.isFinite ? t : nil; lastRowT = -.infinity; recording = startT != nil
    }

    public mutating func stop() { recording = false }

    /// Add a row if at least one second has passed since the last. Returns whether one was added.
    @discardableResult
    public mutating func record(at t: Double, state: String, elapsedS: Double?, totalS: Double?,
                                holdRemainingS: Int?, tempC: Double?) -> Bool {
        guard recording, let start = startT, t.isFinite, t - lastRowT >= 1 else { return false }
        lastRowT = t
        if rows.count >= Self.maxRows { return false }
        rows.append(Row(t: max(0, t - start), state: state, deviceElapsedS: elapsedS.flatMap { $0.isFinite ? $0 : nil },
                        deviceTotalS: totalS.flatMap { $0.isFinite ? $0 : nil }, holdRemainingS: holdRemainingS,
                        tempF: tempC.flatMap { $0.isFinite ? Temperature.cToF($0) : nil }))
        return true
    }

    public var csv: String {
        func f(_ v: Double?) -> String { v.map { String(format: "%.1f", $0) } ?? "" }
        var lines = [Self.header]
        for r in rows {
            lines.append([f(r.t), r.state, f(r.deviceElapsedS), f(r.deviceTotalS), f(r.deviceRemainingS),
                          r.holdRemainingS.map(String.init) ?? "", f(r.tempF)].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Terpy's countdown versus the device's own `tott − elap` (R7). Shown only when they differ by
/// more than `thresholdS`.
public enum TimingDisagreement {
    public static let thresholdS: Double = 5

    public static func deviceRemainingS(elapsedS: Double?, totalS: Double?) -> Int? {
        guard let e = elapsedS, let t = totalS, e.isFinite, t.isFinite, t > 0 else { return nil }
        return Int(max(0, t - e).rounded(.up))
    }

    public static func differs(terpyRemainingS: Int, deviceRemainingS: Int?) -> Bool {
        guard let d = deviceRemainingS else { return false }
        return abs(Double(terpyRemainingS - d)) > thresholdS
    }

    public static let explanation = "The device counts its own clock, which may include heat-up. Terpy counts from Ready."
}

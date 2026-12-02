import Foundation

// M3: pure pieces of the app's BLE layer, kept here so they are tested on Windows/Linux.
// The CoreBluetooth code in App/BLE only feeds them advertisement data and timestamps.

/// Which advertisements are Puffco devices (§6.2). Service-UUID match wins; otherwise the
/// advertised/local name must start with a known prefix. Manufacturer ID 0x0C03 is a hint only.
public enum PuffcoScanFilter {
    public static var namePrefixes: [String] { PuffcoUUID.namePrefixes }
    public static var manufacturerID: UInt16 { PuffcoUUID.manufacturerID }

    public enum Match: String, Sendable, Equatable {
        case serviceUUID, manufacturerID, namePrefix
    }

    /// `serviceUUIDs` are lowercase-or-uppercase UUID strings from the advertisement.
    public static func match(name: String?, serviceUUIDs: [String], manufacturerData: [UInt8]?) -> Match? {
        let lorax = PuffcoUUID.loraxService.lowercased()
        let pikachu = PuffcoUUID.pikachuService.lowercased()
        if serviceUUIDs.contains(where: { let u = $0.lowercased(); return u == lorax || u == pikachu }) { return .serviceUUID }
        if let n = name, namePrefixes.contains(where: { n.hasPrefix($0) }) { return .namePrefix }
        if let m = manufacturerData, m.count >= 2, UInt16(m[0]) | UInt16(m[1]) << 8 == manufacturerID { return .manufacturerID }
        return nil
    }

    /// Model guess from the advertised name (for the scan list only — the chamber read decides).
    public static func modelGuess(name: String?) -> String {
        guard let n = name?.lowercased() else { return "Puffco device" }
        if n.contains("proxy") { return "Puffco Proxy" }
        if n.contains("pivot") { return "Puffco Pivot" }
        if n.contains("peak") { return "Puffco Peak" }
        return "Puffco device"
    }

    /// True when the model is one Terpy has been built for (the Proxy); others show "untested".
    public static func isTestedModel(name: String?) -> Bool { modelGuess(name: name) == "Puffco Proxy" }
}

/// Foreground auto-reconnect delays (§5.3): 1 → 2 → 5 → 15 s, then 15 s forever.
public struct ReconnectBackoff: Sendable, Equatable {
    public static let schedule: [Double] = [1, 2, 5, 15]
    public private(set) var failures = 0

    public init() {}

    /// Delay before the next attempt; counts this failure.
    public mutating func nextDelay() -> Double {
        let d = Self.schedule[min(failures, Self.schedule.count - 1)]
        failures += 1
        return d
    }

    public mutating func reset() { failures = 0 }
}

/// What Home shows, reduced from telemetry. No I/O; the app store owns one and feeds it samples.
public struct DashboardState: Sendable, Equatable {
    public enum Phase: String, Sendable, Equatable, CaseIterable {
        case idle, preheat, ready, active, cooldown
        public var isRunning: Bool { self != .idle }
    }

    public var operatingState: OperatingState?
    public var heatPhase: HeatPhase = .disconnected
    public var tempC: Double?
    public var targetC: Double?
    public var elapsedS: Double?
    public var totalS: Double?
    public var batteryPct: Double?
    public var charging: Bool?
    /// Boosts the app sent during the current cycle.
    public private(set) var boostCount = 0
    /// R6 F1: Terpy's own hold clock, anchored when the cycle reaches temperature. Heat-up is
    /// never counted. The device's `elap`/`tott` are only the fallback (see `usesDeviceClock`).
    public private(set) var hold = HoldClock()
    /// Profile hold time in seconds, set by the app before `apply`. Used only when the device
    /// reports no total (`totalS` already includes boosts).
    public var holdDurationHintS: Double?
    /// Session-clock time of the last applied sample.
    public private(set) var lastSampleT: Double?
    /// The app joined a cycle already at temperature (heat-up unseen), so only the device's
    /// own clock is available.
    public private(set) var joinedMidCycle = false
    /// R7: the link dropped while a cycle was running. The device may still be heating, so the
    /// hold clock keeps running (display only) until a reconnect adopts it or it expires.
    public private(set) var linkLost = false
    public private(set) var linkLostAt: Double?
    /// A reconnect that finds the device still heating within this long adopts the running hold clock.
    public static let adoptWindowS: Double = 90
    /// After this long without a link the lost-link display is dropped (the device has finished or is out of reach).
    public static let linkLostMaxS: Double = 600

    /// Hold length for the running cycle: the device total (it grows with boosts), else the
    /// profile's time plus 10 s per boost sent by the app.
    public var holdDurationS: Double? {
        if let t = totalS, let c = HoldClock.clampDuration(t) { return c }
        if let h = holdDurationHintS, let c = HoldClock.clampDuration(h + Double(boostCount) * 10) { return c }
        return nil
    }

    /// True when remaining time comes from the device's `tott − elap`.
    public var usesDeviceClock: Bool { !hold.isRunning }

    public init() {}

    /// UI phase (the dial's ring). Fade counts as active; sleep/off/error/unknown show idle.
    public var phase: Phase {
        switch heatPhase {
        case .preheating: .preheat
        case .ready: .ready
        case .active, .fading: .active
        case .cooldown: .cooldown
        default: .idle
        }
    }

    /// Seconds of hold left. Preheat shows the full hold (heat-up is not counted); Ready/Active
    /// count down from the moment temperature was reached (R6 F1).
    public var timeRemainingS: Int {
        switch phase {
        case .preheat:
            return holdDurationS.map { Int($0.rounded(.up)) } ?? 0
        case .active, .ready:
            if let t = lastSampleT, let d = holdDurationS, let r = hold.remaining(at: t, total: d) { return r }
            guard let total = totalS, total > 0 else { return 0 }
            return max(0, Int((total - (elapsedS ?? 0)).rounded(.up)))
        default:
            return 0
        }
    }

    /// 0…1: preheat fills the first quarter by temperature; active fills the rest by time.
    public var progress: Double {
        switch phase {
        case .idle: return 0
        case .preheat:
            guard let t = tempC, let target = targetC, target > 30 else { return 0 }
            return min(max((t - 22) / (target - 22), 0), 1) * 0.25
        case .ready, .active:
            if let t = lastSampleT, let d = holdDurationS, let p = hold.progress(at: t, total: d) { return 0.25 + 0.75 * p }
            if phase == .ready { return 0.25 }
            guard let total = totalS, total > 0 else { return 0.25 }
            return 0.25 + 0.75 * min(max((elapsedS ?? 0) / total, 0), 1)
        case .cooldown: return 1
        }
    }

    public mutating func apply(_ s: TelemetrySample, phase hp: HeatPhase, events: [HeatEvent]) {
        if let st = s.state { operatingState = st }
        let adoptable = linkLost && hold.isRunning && (linkLostAt.map { s.time - $0 <= Self.adoptWindowS } ?? false)
        linkLost = false
        linkLostAt = nil
        lastSampleT = s.time
        heatPhase = hp
        applyHold(s, events: events, adopting: adoptable)
        if let t = s.tempC { tempC = t }
        if let t = s.targetC { targetC = t }
        if s.elapsedS != nil { elapsedS = s.elapsedS }
        if s.totalS != nil { totalS = s.totalS }
        if let b = s.batteryPct { batteryPct = b }
        if let c = s.charging { charging = c }
        if events.contains(where: { if case .cycleStarted = $0 { return true } else { return false } }) { boostCount = 0 }
    }

    /// Hold-clock bookkeeping. A cycle that starts already at temperature in the same batch was
    /// joined mid-way: its heat-up was not seen, so the device's clock stays in charge.
    private mutating func applyHold(_ s: TelemetrySample, events: [HeatEvent], adopting: Bool = false) {
        let started = events.contains { if case .cycleStarted = $0 { return true } else { return false } }
        // R7: a reconnect that finds the device still heating keeps the hold clock it was running.
        if started && adopting && phase != .idle { return }
        if started { hold.reset(); joinedMidCycle = false }
        for case .reachedTemperature(let at, _) in events {
            if started { joinedMidCycle = true; continue }
            hold.start(at: at)
        }
        if phase == .idle { hold.reset(); joinedMidCycle = false }
    }

    public mutating func noteBoostSent() { boostCount += 1 }

    /// R7: the link dropped. During a running cycle keep the phase and the hold clock (the device
    /// may still be heating); otherwise behave like `markDisconnected()`.
    public mutating func markLinkLost(at t: Double) {
        guard phase.isRunning else { markDisconnected(); return }
        linkLost = true
        linkLostAt = t.isFinite ? t : lastSampleT
        if t.isFinite, t > (lastSampleT ?? -.infinity) { lastSampleT = t }
    }

    /// Advance the display clock while no samples arrive (link lost). Returns false once the
    /// lost-link display has expired and was cleared.
    @discardableResult
    public mutating func advance(to t: Double) -> Bool {
        guard linkLost else { return true }
        if let at = linkLostAt, t - at > Self.linkLostMaxS { markDisconnected(); return false }
        if t.isFinite, t > (lastSampleT ?? -.infinity) { lastSampleT = t }
        return true
    }

    /// The device's own `tott − elap`, whole seconds (nil without both values).
    public var deviceRemainingS: Int? { TimingDisagreement.deviceRemainingS(elapsedS: elapsedS, totalS: totalS) }

    /// True when Terpy's hold countdown and the device's differ by more than 5 s while running.
    public var timingDisagrees: Bool {
        guard phase == .ready || phase == .active, hold.isRunning else { return false }
        return TimingDisagreement.differs(terpyRemainingS: timeRemainingS, deviceRemainingS: deviceRemainingS)
    }

    public mutating func markDisconnected() {
        linkLost = false
        linkLostAt = nil
        hold.reset()
        joinedMidCycle = false
        heatPhase = .disconnected
        operatingState = nil
    }
}

/// Timestamped, redacted ring buffer of BLE frames and session events (§5.6: last 5,000),
/// exportable from Settings → Advanced → Diagnostics. Auth bytes are redacted upstream by
/// `FrameLog`; as a second line of defence any registered secret's hex is scrubbed here.
public final class DiagnosticsLog: LogSink, @unchecked Sendable {
    public struct Entry: Sendable, Equatable {
        public let time: Date
        public let level: LogLevel
        public let message: String
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var secrets: [String] = []
    private var connectionEvents: [Entry] = []
    public let capacity: Int
    private let now: @Sendable () -> Date

    public init(capacity: Int = 5000, now: @escaping @Sendable () -> Date = { Date() }) {
        self.capacity = capacity
        self.now = now
    }

    /// Never logged; only used to scrub. Hex both lowercase and uppercase.
    public func registerSecret(_ key: AccessKey) {
        let hex = key.bytes.map { String(format: "%02x", $0) }.joined()
        let spaced = key.bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
        lock.withLock { secrets += [hex, hex.uppercased(), spaced, spaced.uppercased()] }
    }

    public func log(_ level: LogLevel, _ message: String) {
        let clean = scrub(message)
        let e = Entry(time: now(), level: level, message: clean)
        lock.withLock {
            entries.append(e)
            if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
        }
    }

    /// Connect/disconnect/reconnect history (kept separately so frame volume can't push it out).
    public func connectionEvent(_ message: String) {
        let e = Entry(time: now(), level: .info, message: scrub(message))
        lock.withLock {
            connectionEvents.append(e)
            if connectionEvents.count > 200 { connectionEvents.removeFirst(connectionEvents.count - 200) }
        }
        log(.info, "[link] \(message)")
    }

    public var snapshot: [Entry] { lock.withLock { entries } }
    public var connectionHistory: [Entry] { lock.withLock { connectionEvents } }
    public var count: Int { lock.withLock { entries.count } }

    public func clear() { lock.withLock { entries.removeAll(); connectionEvents.removeAll() } }

    private func scrub(_ s: String) -> String {
        let list = lock.withLock { secrets }
        var out = s
        for secret in list where !secret.isEmpty { out = out.replacingOccurrences(of: secret, with: "<redacted>") }
        return out
    }

    /// Plain-text export: header lines, connection history, then frames (oldest first).
    public func exportText(header: [String]) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var lines = ["Terpy diagnostics"] + header.map(scrub) + ["", "## Connection events"]
        lines += connectionHistory.map { "\(f.string(from: $0.time)) \($0.message)" }
        lines += ["", "## Frames and session log (\(count) of max \(capacity))"]
        lines += snapshot.map { "\(f.string(from: $0.time)) [\($0.level)] \($0.message)" }
        return lines.joined(separator: "\n") + "\n"
    }
}

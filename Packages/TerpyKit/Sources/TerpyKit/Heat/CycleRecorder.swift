import Foundation

/// One heat cycle as the M4 recorder logs it (§7.3). Every cycle is recorded, whether it was
/// started from Terpy or from the device button; `counted` is the ≥ 20 s and ≥ 450 °F gate.
///
/// M8 maps this into `SessionHistoryRecord` for history/backups (same field meanings; the
/// telemetry blob decodes with `TelemetryBlob.decode`). Rip Score is filled in by M7 integration.
public struct RecordedCycle: Codable, Sendable, Equatable, Identifiable {
    public enum Source: String, Codable, Sendable {
        /// Start was sent by Terpy shortly before the cycle began.
        case terpy
        /// The cycle began with no Terpy start: the device button.
        case deviceButton
        /// Terpy connected while the cycle was already running.
        case unknown
    }

    public enum EndReason: String, Codable, Sendable {
        /// The device ended it (time ran out, or the device button).
        case completed
        case stoppedFromTerpy
        case emergencyStop
        /// The link dropped mid-cycle; the record ends at the last sample.
        case linkLost
    }

    /// The active profile at cycle start.
    public struct ProfileSnapshot: Codable, Sendable, Equatable {
        public var slot: Int?
        public var name: String
        public var tempF: Double?
        public var timeS: Double?
        public var colorHex: UInt32?

        public init(slot: Int?, name: String, tempF: Double?, timeS: Double?, colorHex: UInt32? = nil) {
            self.slot = slot
            self.name = name
            self.tempF = tempF
            self.timeS = timeS
            self.colorHex = colorHex
        }
    }

    public var id: String
    public var startedAt: Date
    public var durationS: Double
    public var source: Source
    public var endReason: EndReason
    public var emergencyReason: EmergencyReason?
    public var profile: ProfileSnapshot
    /// Highest device target seen during the cycle.
    public var targetTempF: Double?
    public var peakTempF: Double
    /// Mean chamber temperature from "ready" onward (nil if it never got there).
    public var averageTempF: Double?
    /// Seconds from start at which Terpy sent each boost.
    public var boostOffsetsS: [Double]
    public var drawCount: Int
    public var counted: Bool
    public var notCountedReasons: [SessionQualityGate.Reason]
    public var batteryStartPct: Double?
    public var batteryEndPct: Double?
    public var isDemo: Bool
    /// `TelemetryBlob` v1 bytes.
    public var telemetry: Data
    /// Faceoff Rip Score for this cycle (M7), nil when the cycle wasn't a scored round.
    /// Optional, so records saved before M10 still decode.
    public var ripScore: Double?
    /// Which path sent the Stop that ended this cycle (R7). nil when nothing stopped it from Terpy.
    public var stopSource: StopSource?

    public init(id: String = UUID().uuidString, startedAt: Date, durationS: Double, source: Source,
                endReason: EndReason, emergencyReason: EmergencyReason? = nil, profile: ProfileSnapshot,
                targetTempF: Double?, peakTempF: Double, averageTempF: Double?, boostOffsetsS: [Double],
                drawCount: Int, batteryStartPct: Double?, batteryEndPct: Double?, isDemo: Bool,
                telemetry: Data, ripScore: Double? = nil, stopSource: StopSource? = nil,
                gate: SessionQualityGate = SessionQualityGate()) {
        self.stopSource = stopSource
        self.id = id
        self.startedAt = startedAt
        self.durationS = durationS.isFinite ? Swift.max(0, durationS) : 0
        self.source = source
        self.endReason = endReason
        self.emergencyReason = emergencyReason
        self.profile = profile
        self.targetTempF = targetTempF
        self.peakTempF = peakTempF.isFinite ? peakTempF : 0
        self.averageTempF = averageTempF
        self.boostOffsetsS = boostOffsetsS
        self.drawCount = Swift.max(0, drawCount)
        self.batteryStartPct = batteryStartPct
        self.batteryEndPct = batteryEndPct
        self.isDemo = isDemo
        self.telemetry = telemetry
        self.ripScore = ripScore.flatMap { $0.isFinite ? $0 : nil }
        let verdict = gate.evaluate(durationSeconds: self.durationS, peakTempF: self.peakTempF)
        self.counted = verdict.counted
        self.notCountedReasons = verdict.reasons
    }

    public var boostCount: Int { boostOffsetsS.count }
    public var endedAt: Date { startedAt.addingTimeInterval(durationS) }
    public var points: [CyclePoint] { TelemetryBlob.decode(telemetry) ?? [] }

    /// "Not counted: too short (12 s)" style text, nil when counted.
    public var notCountedText: String? {
        guard !counted else { return nil }
        let parts = notCountedReasons.map { r -> String in
            switch r {
            case .tooShort: "under 20 s"
            case .tooCool: "under 450 °F"
            }
        }
        return "Not counted: " + (parts.isEmpty ? "quality gate" : parts.joined(separator: " and "))
    }
}

/// What the app knows that the telemetry doesn't (profile, wall clock, battery).
public struct CycleContext: Sendable, Equatable {
    public var profile: RecordedCycle.ProfileSnapshot
    /// Wall-clock time matching the sample being ingested.
    public var now: Date
    public var batteryPct: Double?
    public var isDemo: Bool

    public init(profile: RecordedCycle.ProfileSnapshot, now: Date, batteryPct: Double?, isDemo: Bool) {
        self.profile = profile
        self.now = now
        self.batteryPct = batteryPct
        self.isDemo = isDemo
    }
}

/// Session recorder (§7.3). Feed it every telemetry tick with the state machine's events; it
/// returns a `RecordedCycle` when a cycle ends. Pure: no I/O, no timers, no heat commands.
///
/// Times are the session clock (`TelemetrySample.time`); the app passes the same clock's `now`
/// to `noteTerpyStart`/`noteTerpyStop`/`noteBoost`.
public struct CycleRecorder: Sendable {
    public struct Config: Sendable, Equatable {
        /// Keep at most one point per this many seconds (polls run at 200 ms while heating).
        public var minPointIntervalS: Double = 0.5
        public var maxPoints: Int = 1200
        /// A cycle that begins within this long after Terpy sent Start is Terpy's.
        public var terpyStartWindowS: Double = 8
        /// After a link drop mid-cycle, a reconnect that finds the device still heating within
        /// this long of the last sample resumes the same record (N1 B6).
        public var resumeWindowS: Double = 45
        public init() {}
    }

    private struct InProgress: Sendable {
        var startT: Double
        var startedAt: Date
        var source: RecordedCycle.Source
        var profile: RecordedCycle.ProfileSnapshot
        var batteryStart: Double?
        var isDemo: Bool
        var points: [CyclePoint] = []
        var lastPointT = -Double.infinity
        var boosts: [Double] = []
        var maxTargetC: Double?
        var peakC: Double = -.infinity
        var readySum = 0.0
        var readyN = 0
        var reached = false
        var stopSent = false
        var stopSource: StopSource?
        var emergency: EmergencyReason?
        var lastT: Double
        var lastBattery: Double?
    }

    public let config: Config
    private var current: InProgress?
    /// The record of a cycle whose link dropped, waiting for a reconnect (N1 B6).
    private var parked: InProgress?
    private var parkedPuffs = PuffCounter()
    private var parkedInhale = InhaleMeter()
    private var parkedDirectPuffs = 0
    /// True when the last `ingest` resumed a parked record instead of starting a new one.
    public private(set) var resumedLastTick = false
    private var terpyStartAt: Double?
    private var sawNonHeating = false
    private var normalizer = DrawNormalizer(config: .live)
    private var puffs = PuffCounter(countAt: PullThresholds.markLevel, rearmAt: PullThresholds.rearmLevel)
    private var inhale = InhaleMeter()
    private var directPuffs = 0
    private var lastDrawSampleAt: Double?
    /// Which detector the heat path uses. Set by the app once device info is known.
    public var drawSensorMode: DrawSensorMode = .adaptive
    /// Accessory calibration: the chamber (pearl, glass, cap) changes the draw signal, never the heat.
    public private(set) var chamber = ChamberSetup()
    public var terpPearls: TerpPearlSize { chamber.pearls }
    public private(set) var lastDrawLevel: Double = 0
    public private(set) var drawSeconds: Double = 0
    public private(set) var isDrawing = false

    public init(config: Config = Config()) { self.config = config }

    public var isRecording: Bool { current != nil }
    /// Live series of the running cycle (for the Heat screen graph).
    public var livePoints: [CyclePoint] { current?.points ?? [] }
    public var liveBoostCount: Int { current?.boosts.count ?? 0 }
    public var liveDrawCount: Int { drawSensorMode == .direct01 ? directPuffs : puffs.count }
    /// R12: pulls the direct detector threw away because the sensor stayed pinned.
    public var drawDiscardedCount: Int { drawSensorMode == .direct01 ? inhale.discardedPulls : 0 }
    /// R12: lag/hold-corrected duration of the last direct pull.
    public var lastDirectPullS: Double { drawSensorMode == .direct01 ? inhale.lastPullS : 0 }
    public var liveSource: RecordedCycle.Source? { current?.source }
    public func elapsed(at t: Double) -> Double? { current.map { Swift.max(0, t - $0.startT) } }

    /// Switch detectors. Resets the live draw display, not the recorded cycle.
    public mutating func setDrawSensorMode(_ mode: DrawSensorMode) {
        guard mode != drawSensorMode else { return }
        drawSensorMode = mode
        drawSeconds = 0
        isDrawing = false
        lastDrawLevel = 0
        inhale = InhaleMeter(config: InhaleMeter.Config(setup: chamber))
        directPuffs = 0
    }

    /// Accessory calibration: rebuild the direct detector for this pearl size. It changes the
    /// confirmation, merge and rise windows only. A change mid-pull starts a fresh pull; the
    /// recorded cycle and its pull count are untouched.
    public mutating func setTerpPearls(_ size: TerpPearlSize) {
        setChamber(ChamberSetup(pearls: size, glass: chamber.glass, cap: chamber.cap))
    }

    /// R15 M6: the whole chamber — pearl, glass and cap. Same rule: detector windows only.
    public mutating func setChamber(_ setup: ChamberSetup) {
        guard setup != chamber else { return }
        chamber = setup
        inhale = InhaleMeter(config: InhaleMeter.Config(setup: setup))
    }

    /// Feed one draw reading, independent of a full telemetry tick. The fast draw sampler uses
    /// this so the meter gets ~15-20 samples a second instead of one per poll.
    @discardableResult
    public mutating func ingestDraw(raw: Double, time: Double, live: Bool = true) -> Double {
        let level: Double
        switch drawSensorMode {
        case .adaptive:
            let out = normalizer.update(raw: raw, time: time)
            level = out.level
            isDrawing = out.inPull
            drawSeconds = 0
            if current != nil { puffs.update(level: out.level) }
        case .direct01:
            let out = inhale.update(raw: raw, time: time, live: live)
            level = out.level
            isDrawing = out.inPull
            drawSeconds = out.seconds
            if current != nil, out.counted { directPuffs += 1 }
        }
        lastDrawLevel = level
        if live { lastDrawSampleAt = time }
        return level
    }

    /// The app sent Start (a direct user action) at `t`.
    public mutating func noteTerpyStart(at t: Double) { terpyStartAt = t }
    /// The app sent Stop at `t`.
    public mutating func noteTerpyStop(at t: Double, source: StopSource = .other) {
        current?.stopSent = true
        if current?.stopSource != .safety { current?.stopSource = source }
    }
    /// The app sent Boost at `t` (and the device accepted it).
    public mutating func noteBoost(at t: Double) {
        guard var c = current else { return }
        c.boosts.append(Swift.max(0, t - c.startT))
        current = c
    }

    /// New connection: forget whether we've seen the device idle (a running cycle seen first is `.unknown`).
    public mutating func linkStarted() {
        sawNonHeating = false
        terpyStartAt = nil
        inhale.reset()
        directPuffs = 0
        lastDrawSampleAt = nil
        drawSeconds = 0
        isDrawing = false
    }

    /// A parked record is waiting for a reconnect.
    public var hasParkedCycle: Bool { parked != nil }

    /// Ingest one tick. Returns the finished record when this tick ended a cycle.
    public mutating func ingest(_ s: TelemetrySample, events: [HeatEvent], context: CycleContext) -> RecordedCycle? {
        var finished: RecordedCycle?
        resumedLastTick = false

        // N1 B6: a parked record either resumes (device still heating, inside the window) or closes.
        var resumeStart: Double?
        if let p = parked {
            let startedAt = events.lazy.compactMap { e -> Double? in if case .cycleStarted(let at) = e { at } else { nil } }.first
            if let at = startedAt, at - p.lastT <= config.resumeWindowS, at >= p.lastT {
                resumeStart = at
            } else if startedAt != nil || (s.state.map { !$0.isHeating } ?? false) || s.time - p.lastT > config.resumeWindowS {
                finished = closeParked()
            }
        }

        for e in events {
            switch e {
            case .cycleStarted(let at) where resumeStart == at && parked != nil:
                current = parked
                puffs = parkedPuffs
                inhale = parkedInhale
                directPuffs = parkedDirectPuffs
                parked = nil
                terpyStartAt = nil
                resumedLastTick = true
            case .cycleStarted(let at):
                if current != nil { finished = finish(endT: s.time, reason: .linkLost) }
                let source: RecordedCycle.Source
                if let ts = terpyStartAt, at - ts <= config.terpyStartWindowS, at >= ts - 1 { source = .terpy }
                else if sawNonHeating { source = .deviceButton }
                else { source = .unknown }
                terpyStartAt = nil
                puffs = PuffCounter(countAt: PullThresholds.markLevel, rearmAt: PullThresholds.rearmLevel)
                inhale.reset()
                directPuffs = 0
                lastDrawSampleAt = nil
                lastDrawLevel = 0
                drawSeconds = 0
                isDrawing = false
                current = InProgress(startT: at, startedAt: context.now.addingTimeInterval(at - s.time),
                                     source: source, profile: context.profile, batteryStart: context.batteryPct, isDemo: context.isDemo,
                                     lastT: s.time, lastBattery: context.batteryPct)
            case .reachedTemperature:
                current?.reached = true
            case .emergencyStop(let reason):
                if current?.emergency == nil { current?.emergency = reason }
                current?.stopSource = .safety
            default:
                break
            }
        }

        if let state = s.state, !state.isHeating { sawNonHeating = true }

        var level: Double?
        if let raw = s.draw {
            level = ingestDraw(raw: raw, time: s.time)
        }
        // Direct mode samples faster than the poll; keep the graph's draw band current even on
        // ticks that carried no draw read of their own.
        var pointDraw = level
        if pointDraw == nil, drawSensorMode == .direct01,
           let at = lastDrawSampleAt, s.time - at <= 1.0 {
            pointDraw = lastDrawLevel
        }

        if var c = current {
            c.lastT = s.time
            if let b = context.batteryPct { c.lastBattery = b }
            if let t = s.tempC { c.peakC = Swift.max(c.peakC, t) }
            if let t = s.targetC { c.maxTargetC = Swift.max(c.maxTargetC ?? t, t) }
            if c.reached, let t = s.tempC { c.readySum += t; c.readyN += 1 }
            let rel = Swift.max(0, s.time - c.startT)
            if rel - c.lastPointT >= config.minPointIntervalS || c.points.isEmpty {
                if c.points.count >= config.maxPoints {
                    // Thin by half (keep every other point) so long cycles still fit.
                    c.points = c.points.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
                }
                c.points.append(CyclePoint(t: rel, tempC: s.tempC, draw: pointDraw))
                c.lastPointT = rel
            }
            current = c
        }

        for case .cycleEnded(let summary) in events where current != nil {
            if let f = finish(endT: summary.endedAt, reason: nil, peakC: summary.peakTempC) {
                finished = f
            }
        }
        return finished
    }

    /// The link dropped mid-cycle: park the record so a quick reconnect can resume it (N1 B6).
    /// Call `closeParked()` if no reconnect comes within `resumeWindowS`.
    public mutating func suspend() {
        guard let c = current else { return }
        if parked != nil { _ = closeParked() }
        parked = c
        parkedPuffs = puffs
        parkedInhale = inhale
        parkedDirectPuffs = directPuffs
        current = nil
    }

    /// Close a parked record as `linkLost` at its last sample (nil when nothing is parked).
    public mutating func closeParked() -> RecordedCycle? {
        guard let p = parked else { return nil }
        let live = current
        let livePuffs = puffs
        let liveInhale = inhale
        let liveDirectPuffs = directPuffs
        current = p
        puffs = parkedPuffs
        inhale = parkedInhale
        directPuffs = parkedDirectPuffs
        parked = nil
        let r = finish(endT: p.lastT, reason: .linkLost)
        current = live
        puffs = livePuffs
        inhale = liveInhale
        directPuffs = liveDirectPuffs
        return r
    }

    /// Close the running record at its last sample (`linkLost`). A parked record stays parked.
    public mutating func abandon() -> RecordedCycle? {
        guard let c = current else { return nil }
        return finish(endT: c.lastT, reason: .linkLost)
    }

    /// The source changed: close everything that is open, parked first.
    public mutating func abandonAll() -> [RecordedCycle] {
        [closeParked(), abandon()].compactMap { $0 }
    }

    private mutating func finish(endT: Double, reason: RecordedCycle.EndReason?, peakC: Double? = nil) -> RecordedCycle? {
        guard let c = current else { return nil }
        current = nil
        let end: RecordedCycle.EndReason = reason ?? (c.emergency != nil ? .emergencyStop : (c.stopSent ? .stoppedFromTerpy : .completed))
        let peak = Swift.max(c.peakC, peakC ?? -.infinity)
        return RecordedCycle(
            startedAt: c.startedAt, durationS: endT - c.startT, source: c.source, endReason: end,
            emergencyReason: c.emergency, profile: c.profile,
            targetTempF: c.maxTargetC.map(Temperature.cToF) ?? c.profile.tempF,
            peakTempF: peak.isFinite ? Temperature.cToF(peak) : 0,
            averageTempF: c.readyN > 0 ? Temperature.cToF(c.readySum / Double(c.readyN)) : nil,
            boostOffsetsS: c.boosts, drawCount: liveDrawCount,
            batteryStartPct: c.batteryStart, batteryEndPct: c.lastBattery, isDemo: c.isDemo,
            telemetry: TelemetryBlob.encodeData(c.points),
            stopSource: (c.stopSent || c.emergency != nil) ? c.stopSource : nil)
    }
}

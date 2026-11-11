import Foundation

/// Runs one `RampEngine` for one heat cycle from the app's read loop (M5-core integration item 5).
///
/// - The curve's t = 0 is the end of preheat: nothing is written while the device preheats.
/// - `elapsedS` / `totalS` are the session clock in seconds (already converted from the learned
///   unit by `DeviceSession.readTimeS`); missing values fall back to time since Ready and the curve length.
/// - `sessionTargetF` must be the cycle's starting target, read once before the first write.
/// - `/p/app/htr/tcmd` is read about every 1.5 s while running so the governor can verify writes.
/// - After each non-zero boost-offset write, `/p/app/tmpo` is read back so the engine learns the
///   firmware's cap (integration item 6).
/// - There is no start path: the engine never acts while the device isn't heating (§12.1).
public struct RampCycleDriver: Sendable {
    public static let heaterCommandIntervalS: Double = 1.5

    public let profileId: String
    public let profileName: String
    public let sessionTargetF: Double?
    public private(set) var engine: RampEngine
    public private(set) var curveStartS: Double?
    public private(set) var lastHeaterReadS: Double?
    public private(set) var writes = 0
    public private(set) var interrupted = false

    public init(profileId: String, profileName: String, source: RampSource, sessionTargetF: Double?,
                limits: ProfileLimits, config: RampEngineConfig = RampEngineConfig(),
                memory: RampGovernorMemory = RampGovernorMemory()) {
        self.profileId = profileId
        self.profileName = profileName
        self.sessionTargetF = sessionTargetF.flatMap { $0.isFinite ? $0 : nil }
        self.engine = RampEngine(source: source, limits: limits, config: config, memory: memory)
    }

    public var status: RampStatus { engine.status }
    public var memory: RampGovernorMemory { engine.memory }
    public var mode: RampDriverMode { engine.mode }

    /// One read-loop tick. `heating` = preheat/active/ready/fade; `preheating` = still in preheat.
    @discardableResult
    public mutating func tick(heating: Bool, preheating: Bool, elapsedS: Double?, totalS: Double?,
                              nowS: Double, sink: some RampReadbackSink) async -> [RampAction] {
        if heating && preheating && !engine.status.isTerminal { return [] }
        if heating && curveStartS == nil { curveStartS = nowS }

        var heater: Double?
        if heating, !engine.status.isTerminal,
           lastHeaterReadS.map({ nowS - $0 >= Self.heaterCommandIntervalS }) ?? true {
            heater = await sink.readHeaterCommandF()
            lastHeaterReadS = nowS
        }

        let since = curveStartS.map { max(0, nowS - $0) } ?? 0
        let e = elapsedS.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? since
        let fallbackTotal = curveDurationS
        let t = totalS.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? fallbackTotal
        let input = RampTickInput(elapsedS: e, totalS: max(t, 1), nowS: nowS, isHeating: heating,
                                  sessionTargetF: sessionTargetF, heaterCommandF: heater)
        let actions = await engine.step(input, sink: sink)
        for a in actions {
            switch a {
            case .writeLiveTarget: writes += 1
            case .writeBoostOffset(let d):
                writes += 1
                if d != 0, let back = await sink.readBoostOffsetF() {
                    engine.observeBoostOffsetReadBack(requestedDeltaF: d, readDeltaF: back, atS: nowS)
                }
            case .requestBoost: break
            }
        }
        return actions
    }

    /// Bluetooth dropped mid-ramp: log "ramp interrupted"; the device finishes its base cycle.
    public mutating func linkLost(atS nowS: Double) {
        guard !engine.status.isTerminal else { return }
        engine.linkLost(atS: nowS)
        interrupted = true
    }

    /// The user cancelled the ramp; the session continues. Clears any boost offset.
    public mutating func cancel(atS nowS: Double, sink: some RampSink) async {
        let cleanup = engine.cancel(atS: nowS)
        for case .writeBoostOffset(let d) in cleanup {
            try? await sink.writeBoostOffset(d)
        }
    }

    /// Length of the curve (or 60 s for parametric shapes without a device total).
    var curveDurationS: Double {
        if case .curve(let c) = engine.source { return max(c.durationS, 1) }
        return 60
    }
}

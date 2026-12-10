import Foundation

/// Proof that a heat start came from a direct user action (Â§12.1). Bots, ramps, schedules,
/// reconnects and background events must never construct one.
public struct UserHeatRequest: Sendable, Equatable {
    public enum Source: String, Sendable { case tap, confirmedShortcut }
    public let source: Source
    public init(_ source: Source) { self.source = source }
}

/// A value pushed by a WATCH on the event characteristic.
public struct WatchUpdate: Sendable, Equatable {
    public let handle: UInt16
    public let path: String?
    public let value: [UInt8]
}

/// One draw-sensor reading as it came off the wire (Sensor check, N1 §2.1).
public struct DrawReading: Sendable, Equatable {
    public var raw: [UInt8]?
    public var value: Double?
    public var format: NumberFormat?
    public var error: String?
    /// Session clock seconds.
    public var at: Double
    public init(raw: [UInt8]?, value: Double?, format: NumberFormat?, error: String?, at: Double) {
        self.raw = raw; self.value = value; self.format = format; self.error = error; self.at = at
    }
}

public enum StopOutcome: Sendable, Equatable {
    /// At least one of the stop writes was accepted.
    case sent(acceptedWrites: Int)
    /// Every write failed: the user must press the device button.
    case failedPressDeviceButton
}

/// One device connection. All I/O goes through a single serialized request queue: one
/// request in flight, FIFO within a priority lane, the high lane (Stop) ahead of normal (Â§5.3).
public actor DeviceSession {

    public enum Priority: Sendable { case high, normal }

    public struct Config: Sendable {
        /// Per-request timeout (Â§5.3: 2 s; the device's own reply budget is 3 s, Â§6.3).
        public var requestTimeoutS: Double = 2
        /// Extra attempts for idempotent reads only. Writes and heat commands never auto-retry.
        public var readRetries: Int = 2
        public var connectAttempts: Int = 3
        public var connectBackoffS: Double = 0.7
        public var settleAfterSubscribeS: Double = 0.08
        public var silentStateRetryDelayS: Double = 0.7
        public var stopBurstCount: Int = 3
        public var stopBurstGapS: Double = 0.045
        public var tempReadbackToleranceC: Double = 0.6
        public var timeReadbackToleranceS: Double = 0.5
        public init() {}
    }

    /// Counters for tests and the diagnostics screen.
    public struct Diagnostics: Sendable, Equatable {
        public var sent = 0
        public var timeouts = 0
        public var retries = 0
        public var lateReplies = 0
        public var corruptFrames = 0
        public var maxInFlight = 0
        public var emergencyStops = 0
        /// Stale-temperature alarms that got the one confirm read (R7), and how many it cleared.
        public var staleConfirms = 0
        public var staleConfirmsCleared = 0
    }

    private struct Pending {
        let continuation: CheckedContinuation<[UInt8], Error>
        let opcode: Opcode
        let context: String
        var timeoutTask: Task<Void, Never>?
    }

    public let config: Config
    public let policy: SafetyPolicy
    private let transport: PuffcoTransport
    private let clock: TerpyClock
    private let log: LogSink

    private var seq = SequenceCounter()
    private var pending: [UInt16: Pending] = [:]
    private var busy = false
    private var highWaiters: [CheckedContinuation<Void, Never>] = []
    private var normalWaiters: [CheckedContinuation<Void, Never>] = []
    private var inFlight = 0
    private var connected = false
    private var preferWriteWithResponse = false
    private var pumpTask: Task<Void, Never>?
    private var watchedPaths: [UInt16: String] = [:]
    private let watchContinuation: AsyncStream<WatchUpdate>.Continuation

    public private(set) var diagnostics = Diagnostics()
    public private(set) var formats = FormatCache()
    public private(set) var machine: HeatStateMachine
    /// R16: offset paths this session wrote a non-zero value to and has not seen back at zero.
    /// Start is refused while one of them can't be confirmed cleared.
    private var dirtyOffsets: Set<String> = []
    /// R16: the time offset this session wrote, for a device whose `/p/app/timo` can't be read.
    private var trackedTimeOffsetS: Double = 0
    private static let offsetPaths = [Paths.boostOverride, Paths.timeOverride]
    public private(set) var lastBatteryPct: Double?
    public private(set) var lastCharging: Bool?
    public private(set) var limits: DeviceLimits?
    /// Last draw-sensor read (raw bytes, decoded value, format, error) for the Sensor check screen.
    public private(set) var lastDrawReading: DrawReading?
    public private(set) var drawReadCount = 0
    public private(set) var drawReadFailures = 0
    /// True only when discovery completed and found no Lorax command/reply characteristics: the
    /// one failure that means "unsupported device" rather than "link lost" (N1 S3).
    public private(set) var discoveredUnsupported = false

    /// Watched values pushed by the device.
    public nonisolated let watchUpdates: AsyncStream<WatchUpdate>

    public init(transport: PuffcoTransport, clock: TerpyClock = SystemClock(), log: LogSink = NullLogSink(),
                policy: SafetyPolicy = SafetyPolicy(), config: Config = Config(), formats: FormatCache = FormatCache()) {
        self.transport = transport
        self.clock = clock
        self.log = log
        self.policy = policy
        self.config = config
        self.formats = formats
        var mc = HeatStateMachine.Config()
        mc.userMaxF = policy.limits.maxF
        self.machine = HeatStateMachine(config: mc)
        (watchUpdates, watchContinuation) = AsyncStream<WatchUpdate>.makeStream()
    }

    public var isConnected: Bool { connected }
    public var queuedCount: Int { highWaiters.count + normalWaiters.count }

    // MARK: - Connect + auth (Â§6.9)

    /// GATT connect (retries) â†’ discover â†’ read version (ignored) â†’ subscribe â†’ settle.
    public func connect() async throws {
        var lastError: Error = TerpyError.transport("connect failed")
        var linked = false
        for attempt in 1...max(1, config.connectAttempts) {
            do { try await transport.connect(); linked = true; break } catch {
                lastError = error
                log.log(.warning, "connect attempt \(attempt) failed: \(error)")
                if attempt < config.connectAttempts { try await clock.sleep(seconds: config.connectBackoffS * Double(attempt)) }
            }
        }
        guard linked else { throw (lastError as? TerpyError) ?? TerpyError.transport("\(lastError)") }

        let chars = try await transport.discover()
        guard chars.contains(.command), chars.contains(.reply) else {
            discoveredUnsupported = true
            throw TerpyError.notSupported("Lorax command/reply characteristics not found (legacy Flat firmware?)")
        }
        startPump()
        _ = try? await transport.read(.version)
        try await transport.setNotify(true, for: .reply)
        if chars.contains(.event) { try? await transport.setNotify(true, for: .event) }
        connected = true
        try await clock.sleep(seconds: config.settleAfterSubscribeS)
        log.log(.info, "connected")
    }

    /// SEED â†’ token â†’ UNLOCK (Â§6.5). The key is never logged.
    public func unlock(key: AccessKey) async throws {
        let seed = try await dispatch(.seed, context: "seed")
        guard let token = PuffcoAuth.token(key: key, seed: seed) else { throw TerpyError.auth("seed shorter than 16 bytes") }
        do {
            _ = try await dispatch(.unlock, token, priority: .high, context: "unlock")
        } catch TerpyError.protocolError(let code, _) {
            throw TerpyError.auth("device rejected the token: \(DeviceStatus(code: code).meaning)")
        }
        log.log(.info, "unlocked")
    }

    /// Full ladder: connect, unlock, read state; if the state read is silent, wait, restart
    /// notifications, unlock again and re-read. Then LIMITS (optional).
    public func start(key: AccessKey) async throws -> OperatingState {
        try await connect()
        var unlocked = true
        do { try await unlock(key: key) } catch { unlocked = false; log.log(.warning, "first unlock failed: \(error)") }
        do {
            return try await finishStart(unlocked: unlocked)
        } catch {
            try await clock.sleep(seconds: config.silentStateRetryDelayS)
            try? await transport.setNotify(false, for: .reply)
            try await transport.setNotify(true, for: .reply)
            if !unlocked { try await unlock(key: key) }
            return try await finishStart(unlocked: true)
        }
    }

    private func finishStart(unlocked: Bool) async throws -> OperatingState {
        let state = try await readState()
        limits = try? await negotiateLimits()
        return state
    }

    public func negotiateLimits() async throws -> DeviceLimits {
        let b = try await dispatch(.limits, context: "limits")
        guard let l = DeviceLimits.decode(b) else { throw TerpyError.protocolError(code: 71, context: "limits") }
        return l
    }

    /// Close the link and stop consuming the transport's events: the pump exits, so a newer
    /// session on the same transport gets every reply (N1 S1).
    public func disconnect() async {
        pumpTask?.cancel()
        pumpTask = nil
        await transport.disconnect()
        markDisconnected(reason: "client disconnect")
        watchContinuation.finish()
    }

    /// True while this session's notification pump is running (tests).
    public var isPumping: Bool { pumpTask != nil }

    // MARK: - Request queue

    private func acquire(_ priority: Priority) async {
        if !busy { busy = true; return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            switch priority {
            case .high: highWaiters.append(c)
            case .normal: normalWaiters.append(c)
            }
        }
        // Ownership was handed over by `release()`; `busy` is still true.
    }

    private func release() {
        if !highWaiters.isEmpty { highWaiters.removeFirst().resume() }
        else if !normalWaiters.isEmpty { normalWaiters.removeFirst().resume() }
        else { busy = false }
    }

    /// Send one command from OUTSIDE the session (the Advanced console's raw frames). Guarded (M10
    /// hardening): only reads/stats/open/close/limits and offset-0 WriteShort frames that pass
    /// `SafetyPolicy.validateRawFrame` â€” no auth, handle writes, watches, prunes, mode writes or
    /// hard-blocked paths, so nothing can bypass the safety floor through a raw frame.
    public func request(_ op: Opcode, _ payload: [UInt8] = [], priority: Priority = .normal, context: String) async throws -> [UInt8] {
        try policy.validateRawFrame(op, payload, timeUnit: formats.timeUnit)
        return try await dispatch(op, payload, priority: priority, context: context)
    }

    /// Send one command and await its reply data. Idempotent reads retry on timeout (â‰¤ `readRetries`).
    /// Unguarded: only the session's own typed, already-validated APIs call this.
    func dispatch(_ op: Opcode, _ payload: [UInt8] = [], priority: Priority = .normal, context: String,
                  attempts maxAttempts: Int? = nil) async throws -> [UInt8] {
        let full = op.isIdempotent ? 1 + max(0, config.readRetries) : 1
        let attempts = maxAttempts.map { max(1, min($0, full)) } ?? full
        var lastError: Error = TerpyError.timeout(context)
        for attempt in 0..<attempts {
            if attempt > 0 { diagnostics.retries += 1 }
            await acquire(priority)
            do {
                let data = try await sendOnce(op, payload, context: context)
                release()
                return data
            } catch let e as TerpyError {
                release()
                if case .timeout = e, attempt < attempts - 1 { lastError = e; continue }
                throw e
            } catch {
                release()
                throw error
            }
        }
        throw lastError
    }

    private func sendOnce(_ op: Opcode, _ payload: [UInt8], context: String) async throws -> [UInt8] {
        guard connected else { throw TerpyError.notConnected }
        let s = seq.next()
        let frame = CommandFrame(seq: s, opcode: op, payload: payload)
        log.log(.debug, FrameLog.describe(command: frame))
        inFlight += 1
        diagnostics.maxInFlight = max(diagnostics.maxInFlight, inFlight)
        diagnostics.sent += 1
        defer { inFlight -= 1 }

        let timeoutS = config.requestTimeoutS
        let clock = self.clock
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[UInt8], Error>) in
            var p = Pending(continuation: cont, opcode: op, context: context, timeoutTask: nil)
            p.timeoutTask = Task {
                do { try await clock.sleep(seconds: timeoutS) } catch { return }
                self.expire(seq: s)
            }
            pending[s] = p
            let bytes = frame.bytes
            Task { await self.writeCommand(bytes, seq: s) }
        }
    }

    private func writeCommand(_ bytes: [UInt8], seq s: UInt16) async {
        do {
            try await transport.write(bytes, to: .command, withResponse: preferWriteWithResponse)
        } catch {
            guard !preferWriteWithResponse else { fail(seq: s, error: error); return }
            // Fall back to write-with-response (Â§6.1) and remember it for this link.
            preferWriteWithResponse = true
            do { try await transport.write(bytes, to: .command, withResponse: true) } catch { fail(seq: s, error: error) }
        }
    }

    private func expire(seq s: UInt16) {
        guard let p = pending.removeValue(forKey: s) else { return }
        diagnostics.timeouts += 1
        log.log(.warning, "timeout seq=\(s) \(p.context)")
        p.continuation.resume(throwing: TerpyError.timeout(p.context))
    }

    private func fail(seq s: UInt16, error: Error) {
        guard let p = pending.removeValue(forKey: s) else { return }
        p.timeoutTask?.cancel()
        p.continuation.resume(throwing: (error as? TerpyError) ?? TerpyError.transport("\(error)"))
    }

    // MARK: - Notification pump

    private func startPump() {
        guard pumpTask == nil else { return }
        // A fresh stream; making it finishes any older session's stream on this transport.
        let stream = transport.makeEventStream()
        pumpTask = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                await self.handle(event)
            }
        }
    }

    private func handle(_ event: TransportEvent) {
        switch event {
        case .notification(.reply, let bytes):
            guard let f = ReplyFrame.decode(bytes) else {
                diagnostics.corruptFrames += 1
                log.log(.warning, "corrupt reply \(Hex.string(bytes))")
                return
            }
            guard let p = pending.removeValue(forKey: f.seq) else {
                diagnostics.lateReplies += 1
                log.log(.debug, "late/unmatched reply seq=\(f.seq)")
                return
            }
            p.timeoutTask?.cancel()
            log.log(.debug, FrameLog.describe(reply: f, requestOpcode: p.opcode))
            if f.isOK { p.continuation.resume(returning: f.data) }
            else { p.continuation.resume(throwing: TerpyError.protocolError(code: f.status, context: p.context)) }

        case .notification(.event, let bytes):
            guard let f = EventFrame.decode(bytes) else { diagnostics.corruptFrames += 1; return }
            if case .values(let values) = f.body {
                for v in values { watchContinuation.yield(WatchUpdate(handle: v.handle, path: watchedPaths[v.handle], value: v.value)) }
            }
            if case .pruned(let handles) = f.body { for h in handles { watchedPaths.removeValue(forKey: h) } }
            let ack = Payload.ack([(f.seq, f.opcode)])
            Task { _ = try? await self.dispatch(.ack, ack, context: "ack") }

        case .notification:
            break

        case .disconnected(let reason):
            markDisconnected(reason: reason ?? "link lost")
        }
    }

    private func markDisconnected(reason: String) {
        connected = false
        let all = pending
        pending.removeAll()
        for (_, p) in all {
            p.timeoutTask?.cancel()
            p.continuation.resume(throwing: TerpyError.transport("disconnected: \(reason)"))
        }
        log.log(.info, "disconnected: \(reason)")
    }

    // MARK: - Path I/O

    public func readShort(_ path: String, maxLength: UInt16 = 64, priority: Priority = .normal,
                          attempts: Int? = nil) async throws -> [UInt8] {
        try await dispatch(.readShort, Payload.readShort(path: path, maxLength: maxLength), priority: priority,
                           context: "read \(path)", attempts: attempts)
    }

    /// Guarded write. Hard-blocked paths, raw mode writes and out-of-limit temps/times throw
    /// `.unsafeWrite` / `.outOfRange` before anything is queued (Â§12.1).
    public func writeShort(_ path: String, _ value: [UInt8], flags: WriteFlags? = nil, priority: Priority = .normal) async throws {
        try policy.validateWrite(path: path, value: value, timeUnit: formats.timeUnit)
        // R16: remembered before the write, because a write that timed out may still have landed.
        if Self.offsetPaths.contains(path), value.contains(where: { $0 != 0 }) { dirtyOffsets.insert(path) }
        try await rawWrite(path, value, flags: flags, priority: priority)
    }

    private func rawWrite(_ path: String, _ value: [UInt8], flags: WriteFlags?, priority: Priority) async throws {
        let f = flags ?? ((Paths.spec(for: path)?.truncateOnWrite ?? false) ? .truncate : [])
        _ = try await dispatch(.writeShort, Payload.writeShort(path: path, value: value, flags: f), priority: priority, context: "write \(path)")
    }

    private func sendMode(_ cmd: ModeCommand, priority: Priority) async throws {
        let v = [cmd.rawValue]
        try policy.validateWrite(path: Paths.mode, value: v, timeUnit: formats.timeUnit, allowModeWrite: true)
        try await rawWrite(Paths.mode, v, flags: [], priority: priority)
    }

    /// Non-heat mode commands (sleep, power off, idle, battery sweep). Start/Stop/Boost have their own API.
    public func send(_ cmd: ModeCommand) async throws {
        switch cmd {
        case .start, .stop, .boost:
            throw TerpyError.unsafeWrite("use startHeatCycle / stopHeatCycle / boost")
        default:
            try await sendMode(cmd, priority: .normal)
        }
    }

    /// OPEN + WATCH a path; updates arrive on `watchUpdates`.
    @discardableResult
    public func watch(_ path: String, size: UInt16, periodMs: UInt16 = 250) async throws -> UInt16 {
        let h = try await dispatch(.open, Payload.open(path: path), context: "open \(path)")
        guard let handle = LE.u16(h) else { throw TerpyError.protocolError(code: 71, context: "open \(path)") }
        guard let p = Payload.watch(handle: handle, periodMs: periodMs, size: size) else {
            throw TerpyError.outOfRange("watch size \(size) > 255")
        }
        _ = try await dispatch(.watch, p, context: "watch \(path)")
        watchedPaths[handle] = path
        return handle
    }

    public func unwatch(handle: UInt16) async throws {
        _ = try await dispatch(.unwatch, Payload.handle(handle), context: "unwatch")
        _ = try await dispatch(.close, Payload.handle(handle), context: "close")
        watchedPaths.removeValue(forKey: handle)
    }

    // MARK: - Typed reads

    public func readState() async throws -> OperatingState {
        let b = try await readShort(Paths.state, maxLength: 1)
        guard let raw = b.first else { throw TerpyError.protocolError(code: 71, context: "empty state") }
        return OperatingState(raw: raw)
    }

    /// Chamber temperature Â°C (falls back to `/p/htr/temp` if the app path is missing).
    public func readChamberTempC(priority: Priority = .normal, attempts: Int? = nil) async throws -> Double? {
        var b: [UInt8]
        do { b = try await readShort(Paths.temp, maxLength: 4, priority: priority, attempts: attempts) }
        catch TerpyError.protocolError(let code, _) where code == DeviceStatus.pathNotFound.code {
            b = try await readShort(Paths.tempFallback, maxLength: 4, priority: priority, attempts: attempts)
        }
        guard let d = ValueCodec.chamberTemp(b) else { return nil }
        formats.numberFormats[Paths.temp] = d.format
        return d.value
    }

    public func readTargetC(priority: Priority = .normal, attempts: Int? = nil) async throws -> Double? {
        let b = try await readShort(Paths.target, maxLength: 4, priority: priority, attempts: attempts)
        return (ValueCodec.profileTemp(b) ?? ValueCodec.chamberTemp(b))?.value
    }

    /// Session clock values. Uses the learned unit, else float32 seconds (current firmware).
    public func readTimeS(_ path: String) async throws -> Double? {
        let b = try await readShort(path, maxLength: 4)
        return (formats.timeUnit ?? .f32).decode(b)
    }

    public func readBattery() async throws -> (pct: Double?, charging: Bool?) {
        let soc = ValueCodec.battery(try await readShort(Paths.battery, maxLength: 4))
        let chg = try await readShort(Paths.charging, maxLength: 1).first.map { $0 <= 1 }
        lastBatteryPct = soc ?? lastBatteryPct
        lastCharging = chg ?? lastCharging
        return (soc, chg)
    }

    /// Draw sensor read (Q6). The first non-zero value that decodes unambiguously fixes the format
    /// for this link (`formats`), so later frames decode the same way. Every read, good or not,
    /// is kept in `lastDrawReading` for Settings → Diagnostics → Sensor check.
    public func readDraw() async throws -> Double? {
        let known = formats.numberFormats[Paths.drawSensor]
        let b: [UInt8]
        do { b = try await readShort(Paths.drawSensor, maxLength: 4) } catch {
            drawReadFailures += 1
            lastDrawReading = DrawReading(raw: nil, value: nil, format: known,
                                          error: (error as? TerpyError)?.userMessage ?? "\(error)", at: clock.now)
            throw error
        }
        return noteDrawBytes(b)
    }

    /// Decode draw bytes from a read or a WATCH push; learns the format and records the reading.
    @discardableResult
    public func noteDrawBytes(_ b: [UInt8]) -> Double? {
        let known = formats.numberFormats[Paths.drawSensor]
        let d = ValueCodec.draw(b, known: known)
        if known == nil, let d, d.value != 0 { formats.numberFormats[Paths.drawSensor] = d.format }
        drawReadCount += 1
        lastDrawReading = DrawReading(raw: b, value: d?.value, format: d?.format ?? known,
                                      error: d == nil ? "can't decode \(b.count) byte(s)" : nil, at: clock.now)
        return d?.value
    }

    /// `/p/app/led/dia` (Proxy dynamic-inhale alpha). The inhale reading (`led/dif`) is only live
    /// while this is greater than zero; otherwise the device freezes `dif` on its last value.
    /// Read-only. nil when the device doesn't answer or the bytes are not a float32.
    public func readDrawAlpha() async -> Double? {
        guard let b = try? await readShort(Paths.drawAlpha, maxLength: 4),
              let f = LE.f32(b), f.isFinite else { return nil }
        return Double(f)
    }

    /// Vote the time unit from the 4 slot times (Â§6.8) and cache it.
    @discardableResult
    public func learnTimeUnit(isProxy: Bool = false) async throws -> TimeUnit? {
        var slots: [[UInt8]] = []
        for i in 0..<Paths.slotCount { slots.append(try await readShort(Paths.profile(i, .time), maxLength: 4)) }
        let unit = TimeUnitLearner.vote(slots: slots, isProxy: isProxy)
        if let unit { formats.timeUnit = unit }
        return unit
    }

    /// Pick value encodings after unlock (Â§6.6/Â§6.8). Current Lorax firmware uses float32 seconds
    /// (report 02; the owner's Proxy is on the latest firmware, 2026-11-11), so that is the default
    /// for a Lorax device; the slot vote still runs first and wins when it is decisive.
    /// Returns the unit in use and whether it came from the vote (`learned`) or the firmware default.
    @discardableResult
    public func prepareEncodings(info: DeviceInfo) async -> (unit: TimeUnit?, learned: Bool) {
        if let unit = try? await learnTimeUnit(isProxy: info.isProxy) { return (unit, true) }
        if info.firmware?.isLorax ?? info.isProxy {
            formats.timeUnit = .f32
            log.log(.info, "time unit: float32 seconds (current-firmware default; vote inconclusive)")
            return (.f32, false)
        }
        log.log(.warning, "time unit unknown: time writes stay disabled")
        return (nil, false)
    }

    // MARK: - Telemetry â†’ state machine

    /// One read-loop tick (Â§6.9): state, temp, target (optional), draw, elapsed, total.
    /// Feeds the state machine and performs any emergency stop it asks for.
    public func poll(includeTarget: Bool = true, includeBattery: Bool = false,
                     includeDraw: Bool = true) async throws -> (TelemetrySample, [HeatEvent]) {
        var s = TelemetrySample(time: clock.now)
        s.state = try await readState()
        s.tempC = try? await readChamberTempC()
        if includeTarget { s.targetC = try? await readTargetC() }
        if includeDraw { s.draw = try? await readDraw() }
        s.elapsedS = try? await readTimeS(Paths.elapsed)
        s.totalS = try? await readTimeS(Paths.total)
        if includeBattery, let (p, c) = try? await readBattery() { s.batteryPct = p; s.charging = c }
        s.time = clock.now
        return (s, try await ingest(s))
    }

    /// Feed a sample (from polling or watch pushes) to the state machine.
    public func ingest(_ s: TelemetrySample) async throws -> [HeatEvent] {
        var events = machine.ingest(s)
        // R7: a stale-temperature alarm gets ONE high-priority read-only confirm before any Stop.
        let isStale: (HeatEvent) -> Bool = { if case .emergencyStop(.staleTemperature) = $0 { true } else { false } }
        if events.contains(where: isStale) {
            events.removeAll(where: isStale)
            events += await confirmStaleTemperature(sinceLastGoodS: machine.lastTempAt.map { s.time - $0 })
        }
        for case .emergencyStop(let reason) in events {
            diagnostics.emergencyStops += 1
            log.log(.error, "emergency stop: \(reason)")
            _ = try await stopHeatCycle()
        }
        return events
    }

    /// One read-only confirm of temperature (then state, then target) at high priority, one attempt
    /// each, fed back through the state machine. Over-temperature and target-above-limit still stop;
    /// a second stale result stops as before. Never writes anything itself (R7, early-stop cause 2).
    private func confirmStaleTemperature(sinceLastGoodS: Double?) async -> [HeatEvent] {
        diagnostics.staleConfirms += 1
        machine.resetEmergencyThrottle()
        var c = TelemetrySample(time: clock.now)
        c.tempC = try? await readChamberTempC(priority: .high, attempts: 1)
        if let b = try? await readShort(Paths.state, maxLength: 1, priority: .high, attempts: 1), let raw = b.first {
            c.state = OperatingState(raw: raw)
        }
        if c.tempC != nil { c.targetC = try? await readTargetC(priority: .high, attempts: 1) }
        c.time = clock.now
        let events = machine.ingest(c)
        let stops = events.contains { if case .emergencyStop = $0 { true } else { false } }
        if !stops { diagnostics.staleConfirmsCleared += 1 }
        let ago = sinceLastGoodS.map { String(format: "%.1f", $0) } ?? "?"
        log.log(.warning, "stale temperature confirm: last good \(ago) s ago, confirm temp \(c.tempC == nil ? "failed" : "ok"), state \(c.state.map { "\($0.raw)" } ?? "?") -> \(stops ? "STOP" : "no stop")")
        return events
    }

    /// Called by the app's poll loop: consecutive failed ticks lengthen the stale limit (R7).
    public func setLinkTrouble(_ trouble: Bool) { machine.setLinkTrouble(trouble) }

    // MARK: - Heat control (Â§6.9, Â§12.1)

    /// Start a heat cycle. Requires a `UserHeatRequest`; checks the interlocks; writes `[7]` once
    /// (never retried). Throws `.interlock` with a plain reason if refused.
    @discardableResult
    public func startHeatCycle(_ request: UserHeatRequest, slot: Int? = nil) async throws -> Int? {
        // N1 S5: Start is high priority and could overtake a queued slot select, heating the old
        // slot while the card shows the new one. Let selects finish first; after the start write,
        // read back which slot is actually heating (nil if that read fails; Start is never retried).
        await waitForPendingSelects()
        if let slot, !(0..<Paths.slotCount).contains(slot) { throw TerpyError.outOfRange("slot \(slot)") }
        let conditions = StartConditions(state: machine.lastState, lastTempC: machine.lastTempC,
                                         batteryPct: lastBatteryPct, charging: lastCharging ?? false)
        try Interlocks.checkStart(conditions)
        log.log(.info, "start requested by \(request.source.rawValue)\(slot.map { " on slot \($0 + 1)" } ?? "")")
        // R16: select, then start. The device heats what it latched at its last select, so a start
        // on its own heats a slot picked elsewhere or the values from before an edit. Both writes
        // ride the high-priority lane in order, each acknowledged before the next is sent.
        if let slot { try await assertSelection(slot) }
        // R16: an offset left on the device would shift this cycle away from the profile on screen,
        // possibly over the cap. No heat while one is known to remain.
        guard await clearLiveOffsets(priority: .high) else {
            log.log(.warning, "start refused: a temperature or time offset could not be cleared")
            throw TerpyError.interlock("an offset from the last cycle couldn't be cleared — reconnect, then try again")
        }
        try await sendMode(.start, priority: .high)
        let heating = try? await readActiveProfile()
        return heating
    }

    /// Put the device on `slot` before a start. A refused write is fine when the device is already
    /// there; otherwise the start is refused, because it would heat a profile nobody is looking at.
    private func assertSelection(_ slot: Int) async throws {
        do {
            try await writeShort(Paths.activeProfile, [UInt8(slot)], priority: .high)
        } catch let error as TerpyError {
            guard case .protocolError = error else { throw error }
            let now = try? await readShort(Paths.activeProfile, maxLength: 1, priority: .high, attempts: 1).first
            guard let now, Int(now) == slot else {
                log.log(.warning, "start refused: select of slot \(slot + 1) failed (\(error)); device reports \(now.map { "\($0)" } ?? "nothing")")
                throw TerpyError.interlock("the device didn't switch to profile \(slot + 1) — press its button once to wake it, then try again")
            }
            log.log(.info, "select of slot \(slot + 1) refused but the device is already on it")
        }
    }

    /// R16: zero the temperature and time offsets (`tmpo`, `timo`) while no cycle runs. An offset
    /// left by a nudge, a ramp or another app would shift the next cycle away from its profile. Zero
    /// is all-zero bytes in every encoding. A path that answers "not found" to the read is zeroed
    /// blind. Returns false when an offset is known to remain: one that was read non-zero, or one
    /// this session wrote, and the zero could not be written or confirmed.
    @discardableResult
    public func clearLiveOffsets(priority: Priority = .normal) async -> Bool {
        if let s = machine.lastDeviceState ?? machine.lastState, s.isHeating { return true }
        var clean = true
        var linkDown = false
        for path in Self.offsetPaths {
            var needsZero = false
            var readNonZero = false
            if !linkDown {
                do {
                    let b = try await readShort(path, maxLength: 4, priority: priority, attempts: 1)
                    if b.contains(where: { $0 != 0 }) { needsZero = true; readNonZero = true }
                } catch let error as TerpyError {
                    if case .protocolError = error { needsZero = true } else { linkDown = true }
                } catch {
                    linkDown = true
                }
            }
            if linkDown {
                // No answer at all: don't queue more traffic. Only an offset we wrote ourselves blocks.
                if dirtyOffsets.contains(path) { clean = false }
                continue
            }
            if needsZero {
                do {
                    try await rawWrite(path, [0, 0, 0, 0], flags: [], priority: priority)
                    if readNonZero { log.log(.info, "cleared a leftover offset on \(path)") }
                } catch {
                    if readNonZero || dirtyOffsets.contains(path) {
                        clean = false
                        log.log(.warning, "couldn't clear the offset on \(path): \(error)")
                    }
                    continue
                }
            }
            dirtyOffsets.remove(path)
            if path == Paths.timeOverride { trackedTimeOffsetS = 0 }
        }
        return clean
    }

    /// R16: write `/p/app/tmpo` in the device's own number format (float32 °C, or int32 tenths on a
    /// Proxy). Ramps go through here; they used to write float32 whatever the device stores.
    public func writeTempOffset(deltaF: Double) async throws {
        guard deltaF.isFinite else { throw TerpyError.outOfRange("temperature offset") }
        let format = await tempOffsetFormat()
        guard let bytes = ValueCodec.encodeTemp(celsius: deltaF * 5 / 9, format: format) else {
            throw TerpyError.outOfRange("temperature offset")
        }
        try await writeShort(Paths.boostOverride, bytes)
    }

    /// The format the active profile's temperature is stored in; the offset uses the same one.
    private func tempOffsetFormat() async -> NumberFormat {
        if let known = formats.numberFormats[Paths.boostOverride] { return known }
        if let slot = try? await readActiveProfile(),
           let b = try? await readShort(Paths.profile(slot, .temp), maxLength: 4),
           let d = ValueCodec.profileTemp(b) {
            formats.numberFormats[Paths.boostOverride] = d.format
            return d.format
        }
        return formats.numberFormats[Paths.temp] ?? .f32
    }

    // MARK: - Live nudges (R16)

    /// A nudge needs a running cycle: the cached state first (no traffic when idle), then the
    /// device's own answer, so a cycle that just ended on the device is not nudged.
    private func checkNudgeAllowed(fresh: Bool) async throws {
        guard let s = machine.lastDeviceState ?? machine.lastState, s.isHeating else {
            throw TerpyError.interlock("this works only while a cycle is running")
        }
        if stopRequested { throw TerpyError.interlock("the cycle is stopping") }
        guard fresh else { return }
        guard let now = try? await readState(), now.isHeating else {
            throw TerpyError.interlock("the cycle has ended")
        }
    }

    private func liveSlot() async throws -> Int {
        do { return try await readActiveProfile() }
        catch { throw TerpyError.interlock("the device's active profile couldn't be read") }
    }

    /// `/p/app/tmpo` as a signed °C delta in the profile's own number format.
    private static func decodeTempOffsetC(_ b: [UInt8], format: NumberFormat) -> Double? {
        guard b.count >= 4 else { return nil }
        if LE.u32(b) == 0 { return 0 }
        switch format {
        case .f32:
            guard let f = LE.f32(b), f.isFinite, abs(f) <= 100 else { return nil }
            return Double(f)
        case .i32Scaled:
            guard let i = LE.i32(b), abs(Int(i)) <= 1000 else { return nil }
            return Double(i) / 10
        }
    }

    /// A nudge is undone when the device's target moves this much more or less than was asked.
    static let nudgeWildF: Double = 10

    /// Nudge the running cycle's temperature by `deltaF` (R16). Reads the active profile's own
    /// temperature, the offset the device holds and its current target; works out the new offset
    /// (`LiveNudge`), writes it and reads it back. The total never passes `ceilingF` or the device
    /// limit (a boost already applied counts), the offset never passes the policy limit, and
    /// nothing is written unless the device says a cycle is running. If the target then moves by a
    /// clearly different amount (wrong number encoding), the offset is zeroed and the call throws.
    @discardableResult
    public func nudgeTemperature(byF deltaF: Double, ceilingF: Double? = nil) async throws -> LiveNudgeOutcome {
        try await checkNudgeAllowed(fresh: true)
        let slot = try await liveSlot()
        let baseBytes = try await readShort(Paths.profile(slot, .temp), maxLength: 4, priority: .high)
        guard let base = ValueCodec.profileTemp(baseBytes) else {
            throw TerpyError.interlock("the profile's temperature couldn't be read")
        }
        let raw = try await readShort(Paths.boostOverride, maxLength: 4, priority: .high)
        guard let currentC = Self.decodeTempOffsetC(raw, format: base.format) else {
            throw TerpyError.protocolError(code: 22, context: "decode \(Paths.boostOverride)")
        }
        formats.numberFormats[Paths.boostOverride] = base.format
        let beforeC = (try? await readTargetC(priority: .high, attempts: 1)) ?? nil
        let baseF = Temperature.cToF(base.value)
        let cap = ceilingF.flatMap { $0.isFinite ? $0 : nil } ?? policy.limits.maxF
        let ceiling = min(cap, policy.limits.maxF)
        let currentF = currentC * 9 / 5
        var offsetF = LiveNudge.tempOffsetF(baseF: baseF, currentOffsetF: currentF, deltaF: deltaF,
                                            minF: policy.limits.minF, ceilingF: ceiling,
                                            maxOffsetF: policy.maxOverrideDeltaF)
        // The device's target can sit above profile + offset (a boost). An up-nudge gets only the
        // room that is really left under the ceiling.
        if offsetF > currentF, let beforeC {
            let room = max(0, ceiling - Temperature.cToF(beforeC))
            offsetF = min(offsetF, currentF + room)
        }
        let offsetC = offsetF * 5 / 9
        guard abs(offsetC - currentC) > 0.01 else {
            let total = beforeC.map(Temperature.cToF) ?? (baseF + currentF)
            return LiveNudgeOutcome(total: total, offset: currentF, previousOffset: currentF)
        }
        guard let bytes = ValueCodec.encodeTemp(celsius: offsetC, format: base.format) else {
            throw TerpyError.outOfRange("temperature offset")
        }
        try await checkNudgeAllowed(fresh: false)
        try await writeShort(Paths.boostOverride, bytes, priority: .high)
        let back = try await readShort(Paths.boostOverride, maxLength: 4, priority: .high)
        guard let got = Self.decodeTempOffsetC(back, format: base.format),
              abs(got - offsetC) <= config.tempReadbackToleranceC else {
            await undoTempOffset(reason: "the offset read back different")
            throw TerpyError.protocolError(code: 22, context: "read-back of \(Paths.boostOverride)")
        }
        if abs(got) < 0.01 { dirtyOffsets.remove(Paths.boostOverride) }
        let afterC = (try? await readTargetC(priority: .high, attempts: 1)) ?? nil
        if let beforeC, let afterC {
            let movedF = (afterC - beforeC) * 9 / 5
            let askedF = (got - currentC) * 9 / 5
            if abs(movedF - askedF) > Self.nudgeWildF || Temperature.cToF(afterC) > ceiling + 2 {
                await undoTempOffset(reason: "target moved \(String(format: "%+.1f", movedF)) °F for a \(String(format: "%+.1f", askedF)) °F nudge")
                throw TerpyError.interlock("the device didn't apply the change as sent, so it was undone")
            }
        }
        let total = afterC.map(Temperature.cToF) ?? (baseF + got * 9 / 5)
        log.log(.info, "nudge: temperature offset \(String(format: "%+.1f", got * 9 / 5)) °F, target \(Int(total.rounded())) °F")
        return LiveNudgeOutcome(total: total, offset: got * 9 / 5, previousOffset: currentF)
    }

    /// Zero the temperature offset after a nudge that did not behave. Zero bytes mean zero in
    /// every encoding, which is the point: the encoding is what is in doubt.
    private func undoTempOffset(reason: String) async {
        do {
            try await rawWrite(Paths.boostOverride, [0, 0, 0, 0], flags: [], priority: .high)
            dirtyOffsets.remove(Paths.boostOverride)
            log.log(.warning, "nudge undone (\(reason)); offset set back to zero")
        } catch {
            log.log(.error, "nudge could not be undone (\(reason)): \(error)")
        }
    }

    /// Nudge the running cycle's length by `deltaS` (R16), the same way through `/p/app/timo`.
    /// Needs the device's proven time unit; the total stays inside the policy's 15–120 s. On a
    /// device whose `timo` can't be read, the offset this session wrote is used instead and the
    /// write's own acknowledgement stands in for the read-back.
    @discardableResult
    public func nudgeTime(byS deltaS: Double) async throws -> LiveNudgeOutcome {
        try await checkNudgeAllowed(fresh: true)
        guard let unit = formats.timeUnit else {
            throw TerpyError.unsafeWrite("time unit for this device isn't proven yet")
        }
        let slot = try await liveSlot()
        let baseBytes = try await readShort(Paths.profile(slot, .time), maxLength: 4, priority: .high)
        guard let baseS = unit.decode(baseBytes), baseS.isFinite, baseS > 0 else {
            throw TerpyError.interlock("the profile's time couldn't be read")
        }
        var readable = true
        var current = trackedTimeOffsetS
        do {
            let raw = try await readShort(Paths.timeOverride, maxLength: 4, priority: .high)
            guard let d = unit.decodeSigned(raw), abs(d) <= 600 else {
                throw TerpyError.protocolError(code: 22, context: "decode \(Paths.timeOverride)")
            }
            current = d
        } catch let error as TerpyError {
            guard case .protocolError(let code, _) = error, code == DeviceStatus.pathNotFound.code else { throw error }
            readable = false
        }
        let offset = LiveNudge.timeOffsetS(baseS: baseS, currentOffsetS: current, deltaS: deltaS,
                                           minS: policy.minTimeS, maxS: policy.maxTimeS)
        guard abs(offset - current) > 0.01 else {
            return LiveNudgeOutcome(total: baseS + current, offset: current, previousOffset: current)
        }
        guard let bytes = unit.encodeSigned(seconds: offset) else { throw TerpyError.outOfRange("time offset") }
        try await checkNudgeAllowed(fresh: false)
        try await writeShort(Paths.timeOverride, bytes, priority: .high)
        var got = offset
        if readable {
            let back = try await readShort(Paths.timeOverride, maxLength: 4, priority: .high)
            guard let d = unit.decodeSigned(back), abs(d - offset) <= config.timeReadbackToleranceS else {
                throw TerpyError.protocolError(code: 22, context: "read-back of \(Paths.timeOverride)")
            }
            got = d
        }
        trackedTimeOffsetS = got
        if abs(got) < 0.01 { dirtyOffsets.remove(Paths.timeOverride) }
        log.log(.info, "nudge: time offset \(String(format: "%+.0f", got)) s, total \(Int((baseS + got).rounded())) s\(readable ? "" : " (not read back: write-only on this device)")")
        return LiveNudgeOutcome(total: baseS + got, offset: got, previousOffset: current)
    }

    /// R16: after a slot's values change, select it again if it is the active one, so the device
    /// reloads it (what the official app does at the end of a profile save). Never while heating,
    /// never switches to a different slot, and a failure is not an error: Start selects again.
    public func reselectIfActive(slot: Int) async {
        guard (0..<Paths.slotCount).contains(slot) else { return }
        if let s = machine.lastDeviceState ?? machine.lastState, s.isHeating { return }
        guard let active = try? await readActiveProfile(), active == slot else { return }
        do { try await writeShort(Paths.activeProfile, [UInt8(slot)]) }
        catch { log.log(.warning, "re-select of slot \(slot + 1) after an edit failed: \(error)") }
    }

    // MARK: Slot-select tracking (N1 S5)

    private var selectsInFlight = 0
    private var selectWaiters: [CheckedContinuation<Void, Never>] = []

    func beginSelect() { selectsInFlight += 1 }

    func endSelect() {
        selectsInFlight = max(0, selectsInFlight - 1)
        guard selectsInFlight == 0 else { return }
        let w = selectWaiters
        selectWaiters.removeAll()
        for c in w { c.resume() }
    }

    /// Returns once no slot select is in flight (immediately if none).
    public func waitForPendingSelects() async {
        guard selectsInFlight > 0 else { return }
        await withCheckedContinuation { selectWaiters.append($0) }
    }

    public var pendingSelectCount: Int { selectsInFlight }

    /// Stop: write `[8]` `stopBurstCount` times `stopBurstGapS` apart. The 2.5 s stop guard arms
    /// only once a write is acknowledged (N1 S4): a Stop that never reached the device is not
    /// recorded as stopped, so the cycle keeps its identity and the safety checks keep running.
    @discardableResult
    public func stopHeatCycle() async throws -> StopOutcome {
        var accepted = 0
        for i in 0..<max(1, config.stopBurstCount) {
            if i > 0 { try await clock.sleep(seconds: config.stopBurstGapS) }
            do {
                try await sendMode(.stop, priority: .high)
                if accepted == 0 { machine.noteStopSent(at: clock.now) }
                accepted += 1
            } catch {
                log.log(.warning, "stop write \(i + 1) failed: \(error)")
            }
        }
        return accepted > 0 ? .sent(acceptedWrites: accepted) : .failedPressDeviceButton
    }

    /// True between an acknowledged Stop and the device leaving its heating states (or the guard
    /// running out). Ramps and boosts must not act on a cycle the owner asked to stop.
    public var stopRequested: Bool { machine.stopPending(at: clock.now) }

    /// Boost: only while heating, and only if target + the active slot's boost delta stays within
    /// max and, when given, the user's warn limit (Â§6.9). Returns the resulting target Â°F.
    @discardableResult
    public func boost(warnLimitF: Double? = nil) async throws -> Double {
        guard let state = machine.lastState, state.isHeating else { throw TerpyError.interlock("boost works only while heating") }
        let slot = Int(try await readShort(Paths.activeProfile, maxLength: 1).first ?? 0)
        let deltaC = ValueCodec.dual(try await readShort(Paths.profile(min(slot, 3), .btmp), maxLength: 4),
                                     scale: 10, plausible: 0...60)?.value ?? 0
        guard let target = try await readTargetC() else { throw TerpyError.interlock("target temperature unknown") }
        let resultF = Temperature.cToF(target) + deltaC * 9 / 5
        let ceiling = min(policy.limits.maxF, warnLimitF.map { $0.isFinite ? $0 : policy.limits.maxF } ?? policy.limits.maxF)
        guard resultF <= ceiling else {
            throw TerpyError.interlock("boost would reach \(Int(resultF)) Â°F, over \(Int(ceiling)) Â°F")
        }
        try await sendMode(.boost, priority: .high)
        return resultF
    }

    /// The active slot's boost temperature delta in Â°F (nil if unreadable). For the Boost button's hint.
    public func readBoostDeltaF() async -> Double? {
        guard let slot = try? await readShort(Paths.activeProfile, maxLength: 1).first,
              let b = try? await readShort(Paths.profile(min(Int(slot), 3), .btmp), maxLength: 4),
              let c = ValueCodec.dual(b, scale: 10, plausible: 0...60)?.value else { return nil }
        return c * 9 / 5
    }

    /// The session clock (monotonic seconds; `TelemetrySample.time` uses it).
    public nonisolated var now: Double { clock.now }

    // MARK: - Verified writes

    /// Running-session target (no flash write): clamp â†’ encode in the detected format â†’ write â†’ read back.
    public func setLiveTarget(fahrenheit: Double) async throws {
        let f = try policy.clampTemperatureF(fahrenheit)
        try await writeVerifiedTemp(path: Paths.live(.temp), celsius: Temperature.fToC(f))
    }

    /// Profile slot temperature (interlocked: not heating, chamber â‰¤ 480 Â°F).
    public func setProfileTemperature(slot: Int, fahrenheit: Double) async throws {
        guard (0..<Paths.slotCount).contains(slot) else { throw TerpyError.outOfRange("slot \(slot)") }
        try Interlocks.checkProfileWrite(state: machine.lastDeviceState ?? machine.lastState, lastTempC: machine.lastTempC)
        let f = try policy.clampTemperatureF(fahrenheit)
        try await writeVerifiedTemp(path: Paths.profile(slot, .temp), celsius: Temperature.fToC(f))
        await reselectIfActive(slot: slot)
    }

    /// Profile slot duration â€” only in the proven time unit (Â§6.6).
    public func setProfileTime(slot: Int, seconds: Double) async throws {
        guard (0..<Paths.slotCount).contains(slot) else { throw TerpyError.outOfRange("slot \(slot)") }
        try Interlocks.checkProfileWrite(state: machine.lastDeviceState ?? machine.lastState, lastTempC: machine.lastTempC)
        guard let unit = formats.timeUnit else { throw TerpyError.unsafeWrite("time unit for this device isn't proven yet") }
        let s = try policy.clampTimeS(seconds)
        guard let bytes = unit.encode(seconds: s) else { throw TerpyError.outOfRange("time") }
        let path = Paths.profile(slot, .time)
        try await writeShort(path, bytes)
        guard let back = unit.decode(try await readShort(path, maxLength: 4)), abs(back - s) <= config.timeReadbackToleranceS else {
            throw TerpyError.protocolError(code: 22, context: "read-back of \(path)")
        }
        await reselectIfActive(slot: slot)
    }

    private func writeVerifiedTemp(path: String, celsius: Double) async throws {
        let current = try? await readShort(path, maxLength: 4)
        let format = current.flatMap { ValueCodec.profileTemp($0)?.format }
            ?? formats.numberFormats[path] ?? formats.numberFormats[Paths.temp] ?? .f32
        guard let bytes = ValueCodec.encodeTemp(celsius: celsius, format: format) else { throw TerpyError.outOfRange("temperature") }
        try await writeShort(path, bytes)
        formats.numberFormats[path] = format
        let back = try await readShort(path, maxLength: 4)
        guard let d = ValueCodec.profileTemp(back), abs(d.value - celsius) <= config.tempReadbackToleranceC else {
            throw TerpyError.protocolError(code: 22, context: "read-back of \(path)")
        }
    }
}

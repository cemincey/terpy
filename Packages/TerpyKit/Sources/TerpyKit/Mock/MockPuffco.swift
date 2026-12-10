import Foundation

/// Virtual Proxy for tests, Demo mode and screenshots (§10). Speaks the Lorax wire protocol,
/// requires the SEED/UNLOCK handshake with the key it was built with, keeps a path store,
/// and runs a heat cycle on a first-order thermal model. Its numbers are a plausible model,
/// not measured device behaviour (see docs/PROTOCOL_NOTES.md for what the real Proxy does).
///
/// Time only moves when `advance(by:)` is called, so runs are deterministic.
public actor MockPuffco {

    public struct ThermalModel: Sendable, Equatable {
        public var ambientC: Double = 22
        /// Time constant while the heater drives toward the setpoint (s).
        public var heatTauS: Double = 6
        /// Time constant while cooling (s).
        public var coolTauS: Double = 25
        /// °C/s removed at draw intensity 1.0.
        public var drawCoolingCPerS: Double = 18
        /// Preheat ends when the chamber is within this of the target (°C).
        public var readyBandC: Double = 3
        public var fadeS: Double = 3
        /// Cooldown ends below this (°C).
        public var cooldownEndC: Double = 150
        /// Battery % used per second of heater-on time.
        public var batteryDrainPctPerS: Double = 0.02
        /// Simulation step (s).
        public var stepS: Double = 0.05
        public init() {}
    }

    public struct Profile: Sendable, Equatable {
        public var name: String
        public var tempC: Double
        public var timeS: Double
        public var boostDeltaC: Double
        public var boostTimeS: Double
        public init(name: String, tempC: Double, timeS: Double, boostDeltaC: Double = 5, boostTimeS: Double = 15) {
            self.name = name
            self.tempC = tempC
            self.timeS = timeS
            self.boostDeltaC = boostDeltaC
            self.boostTimeS = boostTimeS
        }
    }

    /// Error injection (§10).
    public struct Faults: Sendable, Equatable {
        /// Silently drop this many upcoming replies (→ client timeouts).
        public var dropReplies = 0
        /// Reply to this many upcoming commands with a truncated (corrupt) frame.
        public var corruptReplies = 0
        /// Fail this many upcoming commands with this status.
        public var failNext = 0
        public var failStatus: UInt8 = 22
        /// Stop answering temperature reads (path not found) — stale-temperature scenario.
        public var temperatureSilent = false
        /// Heater runs away past the target by this many °C/s (over-temperature scenario).
        public var runawayCPerS: Double = 0
        public init() {}
    }

    public let model: ThermalModel
    public var faults = Faults()
    /// R7: realistic lighting refusals (a device that ignores CBOR, an unreadable colour, a uint32 timer…).
    public private(set) var lightingQuirks = LightingQuirks()
    public func setLightingQuirks(_ q: LightingQuirks) { lightingQuirks = q }
    /// When true, replies are held until `releaseHeldReply()` (queue tests).
    public var holdReplies = false

    private let key: AccessKey
    private var rng: SeededRNG
    private var sink: (@Sendable (PuffcoCharacteristic, [UInt8]) -> Void)?

    // Device state
    public private(set) var unlocked = false
    private var seed: [UInt8] = []
    public private(set) var state: OperatingState = .idle(5)
    public private(set) var tempC: Double
    public private(set) var batteryPct: Double = 80
    public var charging = false
    public private(set) var profiles: [Profile]
    public private(set) var activeSlot: UInt8 = 0
    /// R16: the values the heater will use, latched when a slot is selected (the official app,
    /// Emberline and puffsn0w all re-select after an edit, so the device is modelled the same way).
    private var working: Profile
    /// R16: when false the heater reads the slot at start instead (the pre-R16 mock behaviour).
    public private(set) var latchesProfileOnSelect = true
    /// R16: a selection outside the four slots (the device's own "Temp" selection), as `hcs` reports it.
    public private(set) var reportedSelection: UInt8?
    /// R16: refuse `hcs` writes (a device that will not switch slots right now).
    public private(set) var refusesSelect = false
    /// R16: the live temperature offset (°C) and time offset (s) the device holds (`tmpo`, `timo`).
    private var overrideC: Double = 0
    private var timeOverrideS: Double = 0
    /// R16: keep the offsets when a new cycle starts (worst case: another session's nudge lingers).
    public private(set) var keepsOverrideAcrossCycles = false
    /// R16: paths that answer "not found" to a read (a write-only offset) or refuse a write.
    public private(set) var unreadablePaths: Set<String> = []
    public private(set) var refusedWritePaths: Set<String> = []
    /// R16: how far the running target moves per °C of offset. Not 1 = the device read the offset
    /// in another number encoding than the one it was written in.
    public private(set) var overrideGain: Double = 1
    private var targetC: Double = 0
    private var totalS: Double = 0
    private var elapsedS: Double = 0
    private var fadeLeftS: Double = 0
    private var drawIntensity: Double = 0
    private var drawLeftS: Double = 0
    public private(set) var drawEncoding: NumberFormat = .f32
    public private(set) var now: Double = 0
    private var store: [String: [UInt8]] = [:]

    // Watches
    private var handles: [UInt16: String] = [:]
    private var watches: [UInt16: (periodS: Double, size: Int, nextAt: Double)] = [:]
    private var nextHandle: UInt16 = 1
    private var eventSeq = SequenceCounter()

    // Observability for tests
    public private(set) var received: [CommandFrame] = []
    public private(set) var receivedAt: [Double] = []
    public private(set) var modeHistory: [UInt8] = []
    public private(set) var blockedWriteAttempts: [String] = []
    private var held: [[UInt8]] = []

    public init(key: AccessKey, seed: UInt64 = 1, model: ThermalModel = ThermalModel(),
                profiles: [Profile]? = nil) {
        self.key = key
        self.rng = SeededRNG(seed: seed)
        self.model = model
        self.tempC = model.ambientC
        self.profiles = profiles ?? [
            Profile(name: "Low", tempC: Temperature.fToC(490), timeS: 30),
            Profile(name: "Medium", tempC: Temperature.fToC(510), timeS: 30),
            Profile(name: "High", tempC: Temperature.fToC(525), timeS: 30),
            Profile(name: "Peak", tempC: Temperature.fToC(560), timeS: 30),
        ]
        self.working = self.profiles[0]
        store[Paths.deviceName] = Array("Proxy Mock".utf8)
        store[Paths.firmware] = [UInt8(ValueCodec.revisionNumber("AV")!)]
        store[Paths.firmwareAPI] = LE.u32(UInt32(3) << 16 | 1)
        store[Paths.chamber] = [4]
        store[Paths.drawSensor] = LE.f32(0)
        store[Paths.stealth] = [0]
        store[LightingPaths.lanternCommand] = [0]
        store[LightingPaths.lanternTime] = LE.f32(7200)
        store[Paths.brightness] = [255, 255, 128, 255]
        store[Paths.chargeLimit] = LE.f32(100)
        store[Paths.boostOverride] = LE.f32(0)
        store[Paths.timeOverride] = LE.f32(0)
    }

    /// Wire the outbound notifications (MockTransport does this on connect).
    public func attach(_ sink: (@Sendable (PuffcoCharacteristic, [UInt8]) -> Void)?) { self.sink = sink }

    /// The device's own profile button: selects (and latches) a slot without the app knowing.
    public func setActiveSlot(_ slot: UInt8) {
        activeSlot = min(slot, 3)
        working = profiles[Int(activeSlot)]
        reportedSelection = nil
    }
    public func setLatchesProfileOnSelect(_ on: Bool) { latchesProfileOnSelect = on }
    public func setReportedSelection(_ raw: UInt8?) { reportedSelection = raw }
    public func setRefusesSelect(_ on: Bool) { refusesSelect = on }
    public func setKeepsOverrideAcrossCycles(_ on: Bool) { keepsOverrideAcrossCycles = on }
    public func setUnreadablePaths(_ paths: Set<String>) { unreadablePaths = paths }
    public func setRefusedWritePaths(_ paths: Set<String>) { refusedWritePaths = paths }
    public func setOverrideGain(_ gain: Double) { overrideGain = gain }
    public func setBattery(_ pct: Double) { batteryPct = pct }
    public func setTemperature(_ c: Double) { tempC = c }
    public func setFaults(_ f: Faults) { faults = f }
    public func setHoldReplies(_ on: Bool) { holdReplies = on }
    /// Encode the draw sensor as int32 ÷ 4096 instead of float32 (N1 §2.1 candidate A).
    public func setDrawEncoding(_ f: NumberFormat) { drawEncoding = f }

    /// Simulate an inhale of `intensity` (0…1+) for `seconds`.
    public func simulateDraw(intensity: Double, seconds: Double) {
        drawIntensity = max(0, intensity)
        drawLeftS = max(0, seconds)
    }

    /// Press the physical button (starts a cycle from idle, stops one while heating).
    public func pressButton() {
        if state.isHeating { stopCycle() } else if case .idle = state { startCycle() }
    }

    public func releaseHeldReply() {
        guard !held.isEmpty else { return }
        sink?(.reply, held.removeFirst())
    }

    public var heldCount: Int { held.count }

    // MARK: - Command handling

    public func handleCommand(_ bytes: [UInt8]) {
        guard let frame = CommandFrame.decode(bytes) else {
            if let seq = LE.u16(bytes) { reply(ReplyFrame(seq: seq, status: DeviceStatus.protocolError.code)) }
            return
        }
        received.append(frame)
        receivedAt.append(now)

        if faults.failNext > 0 {
            faults.failNext -= 1
            reply(ReplyFrame(seq: frame.seq, status: faults.failStatus))
            return
        }
        let (status, data) = execute(frame)
        reply(ReplyFrame(seq: frame.seq, status: status, data: data))
    }

    private func reply(_ f: ReplyFrame) {
        if faults.dropReplies > 0 { faults.dropReplies -= 1; return }
        var bytes = f.bytes
        if faults.corruptReplies > 0 { faults.corruptReplies -= 1; bytes = Array(bytes.prefix(2)) }
        if holdReplies { held.append(bytes); return }
        sink?(.reply, bytes)
    }

    private func execute(_ f: CommandFrame) -> (UInt8, [UInt8]) {
        let ok: UInt8 = 0
        switch f.opcode {
        case .seed:
            seed = rng.bytes(32)
            unlocked = false
            return (ok, seed)
        case .unlock:
            guard seed.count >= 16, let expected = PuffcoAuth.token(key: key, seed: seed), f.payload == expected else {
                return (DeviceStatus.permissionDenied.code, [])
            }
            unlocked = true
            return (ok, [])
        default:
            break
        }
        guard unlocked else { return (DeviceStatus.permissionDenied.code, []) }

        switch f.opcode {
        case .limits:
            return (ok, DeviceLimits(maxPayload: 240, maxOpenFiles: 8, maxInFlight: 4).bytes)
        case .ack, .prune:
            return (ok, [])
        case .readShort:
            guard let max = LE.u16(f.payload, at: 2) else { return (DeviceStatus.invalidValue.code, []) }
            let path = String(decoding: f.payload.dropFirst(4), as: UTF8.self)
            guard let v = readPath(path) else { return (DeviceStatus.pathNotFound.code, []) }
            return (ok, Array(v.prefix(Int(max))))
        case .writeShort:
            let body = Array(f.payload.dropFirst(3))
            guard let nul = body.firstIndex(of: 0) else { return (DeviceStatus.invalidValue.code, []) }
            let path = String(decoding: body[..<nul], as: UTF8.self)
            guard let value = Self.splicedWrite(existing: readPath(path), offset: LE.u16(f.payload) ?? 0,
                                                chunk: Array(body[(nul + 1)...])) else { return (DeviceStatus.invalidValue.code, []) }
            return (writePath(path, value), [])
        case .statShort:
            let path = String(decoding: f.payload, as: UTF8.self)
            guard let v = readPath(path) else { return (DeviceStatus.pathNotFound.code, []) }
            return (ok, LE.u32(UInt32(v.count)))
        case .open:
            let path = String(decoding: f.payload.dropFirst(1), as: UTF8.self)
            guard readPath(path) != nil else { return (DeviceStatus.pathNotFound.code, []) }
            let h = nextHandle
            nextHandle &+= 1
            handles[h] = path
            return (ok, LE.u16(h))
        case .watch:
            guard let h = LE.u16(f.payload, at: 0), let period = LE.u16(f.payload, at: 2),
                  let size = LE.u16(f.payload, at: 8), handles[h] != nil else { return (DeviceStatus.badFileHandle.code, []) }
            watches[h] = (Double(period) / 1000, Int(size), now)
            return (ok, [])
        case .unwatch:
            guard let h = LE.u16(f.payload) else { return (DeviceStatus.badFileHandle.code, []) }
            watches.removeValue(forKey: h)
            return (ok, [])
        case .close:
            guard let h = LE.u16(f.payload), handles.removeValue(forKey: h) != nil else { return (DeviceStatus.badFileHandle.code, []) }
            watches.removeValue(forKey: h)
            return (ok, [])
        case .read:
            guard let h = LE.u16(f.payload), let path = handles[h], let v = readPath(path) else { return (DeviceStatus.badFileHandle.code, []) }
            return (ok, v)
        case .write, .stat:
            return (DeviceStatus.notSupported.code, [])
        case .seed, .unlock:
            return (ok, [])
        }
    }

    // MARK: - Path store

    private func readPath(_ path: String) -> [UInt8]? {
        if unreadablePaths.contains(path) { return nil }
        switch path {
        case Paths.state: return [state.raw]
        case Paths.temp, Paths.tempFallback, Paths.heaterCommand:
            if faults.temperatureSilent { return nil }
            return LE.f32(Float(path == Paths.heaterCommand ? targetC : tempC))
        case Paths.target, Paths.live(.temp): return LE.f32(Float(state.isHeating ? targetC : profiles[Int(activeSlot)].tempC))
        case Paths.live(.time): return LE.f32(Float(state.isHeating ? totalS : profiles[Int(activeSlot)].timeS))
        case Paths.elapsed: return LE.f32(Float(elapsedS))
        case Paths.total: return LE.f32(Float(state.isHeating ? totalS : 0))
        case Paths.battery: return LE.f32(Float(batteryPct))
        case Paths.charging: return [charging ? 1 : 2]
        case Paths.activeProfile: return [reportedSelection ?? activeSlot]
        case Paths.drawSensor:
            let v = drawLeftS > 0 ? drawIntensity : 0
            return drawEncoding == .f32 ? LE.f32(Float(v)) : LE.i32(Int32((v * 4096).rounded()))
        case LightingPaths.lanternColor where !lightingQuirks.lanternColorReadable: return nil
        case LightingPaths.lanternCommand where !lightingQuirks.commandReadsBack, LightingPaths.stealth where !lightingQuirks.commandReadsBack:
            return [0]
        default: break
        }
        if let (slot, field) = Self.profilePath(path) {
            let p = profiles[slot]
            switch field {
            case .name: return Array(p.name.utf8)
            case .temp: return LE.f32(Float(p.tempC))
            case .time: return LE.f32(Float(p.timeS))
            case .btmp: return LE.f32(Float(p.boostDeltaC))
            case .btim: return LE.f32(Float(p.boostTimeS))
            case .colr: return store[path] ?? [0xA1, 0x61, 0x63, 0x00]  // written doc, else a tiny CBOR-looking map (Proxy detection)
            default: return store[path]
            }
        }
        return store[path]
    }

    private func writePath(_ path: String, _ v: [UInt8]) -> UInt8 {
        if SafetyPolicy.isHardBlocked(path) {
            blockedWriteAttempts.append(path)
            return DeviceStatus.permissionDenied.code
        }
        switch path {
        case Paths.mode:
            guard v.count == 1 else { return DeviceStatus.invalidValue.code }
            modeHistory.append(v[0])
            return applyMode(v[0])
        case Paths.activeProfile:
            guard let s = v.first, s < 4, !state.isHeating, !refusesSelect else { return DeviceStatus.invalidValue.code }
            activeSlot = s
            working = profiles[Int(s)]
            reportedSelection = nil
            return 0
        case Paths.live(.temp):
            guard state.isHeating, let f = LE.f32(v) else { return DeviceStatus.invalidValue.code }
            targetC = Double(f)
            return 0
        case Paths.live(.time):
            guard state.isHeating, let f = LE.f32(v) else { return DeviceStatus.invalidValue.code }
            totalS = Double(f)
            return 0
        case Paths.boostOverride:
            // A delta on top of the profile: the running target moves by the change in offset.
            if refusedWritePaths.contains(path) { return DeviceStatus.invalidValue.code }
            guard let f = LE.f32(v), f.isFinite else { return DeviceStatus.invalidValue.code }
            if state.isHeating { targetC += (Double(f) - overrideC) * overrideGain }
            overrideC = Double(f)
            store[path] = v
            return 0
        case Paths.timeOverride:
            if refusedWritePaths.contains(path) { return DeviceStatus.invalidValue.code }
            guard let f = LE.f32(v), f.isFinite else { return DeviceStatus.invalidValue.code }
            if state.isHeating { totalS += Double(f) - timeOverrideS }
            timeOverrideS = Double(f)
            store[path] = v
            return 0
        case LightingPaths.lanternColor:
            let behaviour = (v.first.map { (0xA0...0xBF).contains($0) } ?? false) ? lightingQuirks.cborLanternColor : lightingQuirks.legacyLanternColor
            switch behaviour {
            case .accept: store[path] = v; return 0
            case .refuse: return DeviceStatus.invalidValue.code
            case .ignore: return 0
            }
        case LightingPaths.lanternTime where lightingQuirks.timerIsScaledUInt32:
            // A device that stores uint32 seconds × 200 refuses a float32 bit pattern (it decodes to millions of seconds).
            guard let u = LE.u32(v), u <= 86400 * 200 else { return DeviceStatus.invalidValue.code }
            store[path] = v
            return 0
        default: break
        }
        if let (slot, field) = Self.profilePath(path) {
            switch field {
            case .name: profiles[slot].name = String(decoding: v.prefix(16), as: UTF8.self)
            case .temp: guard let f = LE.f32(v) else { return 22 }; profiles[slot].tempC = Double(f)
            case .time: guard let f = LE.f32(v) else { return 22 }; profiles[slot].timeS = Double(f)
            case .btmp: guard let f = LE.f32(v) else { return 22 }; profiles[slot].boostDeltaC = Double(f)
            case .btim: guard let f = LE.f32(v) else { return 22 }; profiles[slot].boostTimeS = Double(f)
            default: store[path] = v
            }
            return 0
        }
        store[path] = v
        return 0
    }

    private static func profilePath(_ path: String) -> (Int, ProfileField)? {
        let parts = path.split(separator: "/")
        guard parts.count == 5, parts[0] == "u", parts[1] == "app", parts[2] == "hc",
              let slot = Int(parts[3]), (0..<4).contains(slot), let field = ProfileField(rawValue: String(parts[4])) else { return nil }
        return (slot, field)
    }

    private func applyMode(_ code: UInt8) -> UInt8 {
        switch code {
        case 7:
            guard case .idle = state else { return DeviceStatus.permissionDenied.code }
            startCycle()
        case 8:
            if state.isHeating { stopCycle() }
        case 9:
            guard state.isHeating else { return DeviceStatus.permissionDenied.code }
            let p = profiles[Int(activeSlot)]
            targetC += p.boostDeltaC
            totalS += p.boostTimeS
        case 0: stopCycle(); state = .off
        case 1: stopCycle(); state = .sleep
        case 2: if !state.isHeating { state = .idle(5) }
        case 5: break
        default:
            // 10 (factory test), 11 (bonding) and anything else: refused and recorded.
            blockedWriteAttempts.append("\(Paths.mode)=\(code)")
            return DeviceStatus.permissionDenied.code
        }
        return 0
    }

    private func startCycle() {
        let p = latchesProfileOnSelect ? working : profiles[Int(activeSlot)]
        if !keepsOverrideAcrossCycles {
            overrideC = 0
            timeOverrideS = 0
            store[Paths.boostOverride] = LE.f32(0)
            store[Paths.timeOverride] = LE.f32(0)
        }
        targetC = p.tempC + overrideC * overrideGain
        totalS = p.timeS + timeOverrideS
        elapsedS = 0
        state = .preheat
    }

    private func stopCycle() {
        guard state.isHeating else { return }
        state = .cooldown
        elapsedS = 0
    }

    // MARK: - Simulation

    /// Advance virtual time, stepping the thermal model and emitting due watch events.
    public func advance(by seconds: Double) {
        var left = seconds
        while left > 1e-9 {
            let dt = min(model.stepS, left)
            step(dt)
            left -= dt
            now += dt
            emitWatches()
        }
    }

    private func step(_ dt: Double) {
        let heaterOn = state == .preheat || state == .active || state == .ready
        let setpoint = heaterOn ? targetC : model.ambientC
        let tau = heaterOn ? model.heatTauS : model.coolTauS
        tempC += (setpoint - tempC) * (1 - exp(-dt / tau))
        if heaterOn, faults.runawayCPerS > 0 { tempC += faults.runawayCPerS * dt }
        if drawLeftS > 0 {
            tempC -= drawIntensity * model.drawCoolingCPerS * dt
            drawLeftS -= dt
        }
        if heaterOn { batteryPct = max(0, batteryPct - model.batteryDrainPctPerS * dt) }

        switch state {
        case .preheat:
            if abs(tempC - targetC) <= model.readyBandC { state = .active; elapsedS = 0 }
        case .active:
            elapsedS += dt
            if elapsedS >= totalS { state = .fade; fadeLeftS = model.fadeS }
        case .fade:
            fadeLeftS -= dt
            if fadeLeftS <= 0 { state = .cooldown }
        case .cooldown:
            if tempC < model.cooldownEndC { state = .idle(5); elapsedS = 0 }
        default:
            break
        }
    }

    private func emitWatches() {
        guard let sink else { return }
        var values: [WatchValue] = []
        for (h, w) in watches where now + 1e-9 >= w.nextAt {
            watches[h]?.nextAt = now + max(0.05, w.periodS)
            if let path = handles[h], let v = readPath(path) { values.append(WatchValue(handle: h, value: Array(v.prefix(w.size)))) }
        }
        guard !values.isEmpty else { return }
        sink(.event, EventFrame(seq: eventSeq.next(), opcode: 0, body: .values(values.sorted { $0.handle < $1.handle })).bytes)
    }
}

/// `PuffcoTransport` backed by a `MockPuffco`. Supports scripted connect failures and disconnects.
public final class MockTransport: PuffcoTransport, @unchecked Sendable {
    public let device: MockPuffco
    /// Single live consumer (N1 S1); `streamsMade` counts sessions that attached.
    public let hub = TransportEventHub(buffering: 4096)
    private let lock = NSLock()
    /// What `discover()` reports (all characteristics by default; empty = legacy firmware).
    public var discoverResult: Set<PuffcoCharacteristic> = Set(PuffcoCharacteristic.allCases)
    private var connectFailuresLeft: Int
    private var failNoResponseWrites: Bool
    private var notifying: Set<PuffcoCharacteristic> = []
    private var linked = false
    public private(set) var writeLog: [(bytes: [UInt8], withResponse: Bool)] = []

    public init(device: MockPuffco, connectFailures: Int = 0, rejectWriteWithoutResponse: Bool = false) {
        self.device = device
        self.connectFailuresLeft = connectFailures
        self.failNoResponseWrites = rejectWriteWithoutResponse
    }

    public func makeEventStream() -> AsyncStream<TransportEvent> { hub.makeStream() }

    public func connect() async throws {
        let fail: Bool = lock.withLock {
            if connectFailuresLeft > 0 { connectFailuresLeft -= 1; return true }
            linked = true
            return false
        }
        if fail { throw TerpyError.transport("mock connect failure") }
        let hub = self.hub
        let me = self
        await device.attach { ch, bytes in
            guard me.isNotifying(ch) else { return }
            hub.yield(.notification(ch, bytes))
        }
    }

    private func isNotifying(_ ch: PuffcoCharacteristic) -> Bool { lock.withLock { notifying.contains(ch) } }

    public func disconnect() async {
        lock.withLock { linked = false; notifying.removeAll() }
        await device.attach(nil)
    }

    /// Simulate the link dropping (device out of range).
    public func dropLink() async {
        await disconnect()
        hub.yield(.disconnected(reason: "mock link drop"))
    }

    public func discover() async throws -> Set<PuffcoCharacteristic> {
        guard lock.withLock({ linked }) else { throw TerpyError.transport("not linked") }
        return discoverResult
    }

    public func write(_ bytes: [UInt8], to characteristic: PuffcoCharacteristic, withResponse: Bool) async throws {
        let (ok, reject): (Bool, Bool) = lock.withLock {
            writeLog.append((bytes, withResponse))
            return (linked, !withResponse && failNoResponseWrites)
        }
        guard ok else { throw TerpyError.transport("not linked") }
        if reject { throw TerpyError.transport("write without response not permitted") }
        guard characteristic == .command else { return }
        await device.handleCommand(bytes)
    }

    public func read(_ characteristic: PuffcoCharacteristic) async throws -> [UInt8] {
        characteristic == .version ? [0x01] : []
    }

    public func setNotify(_ enabled: Bool, for characteristic: PuffcoCharacteristic) async throws {
        // Like CoreBluetooth after a drop: the link is gone, not the characteristic (N1 S3).
        guard lock.withLock({ linked }) else { throw TerpyError.transport("disconnected: notify on a closed link") }
        lock.withLock { if enabled { notifying.insert(characteristic) } else { notifying.remove(characteristic) } }
    }

    public func maximumWriteLength() async -> Int { 244 }
}

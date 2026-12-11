import Foundation
import Observation
import SwiftUI
import TerpyKit

/// The one device surface the UI reads (§5.4), over TerpyKit's `DeviceSession`, whichever source is
/// active: Demo mode (`MockPuffco` + `MockTransport`, so Demo runs the real session code) or the
/// claimed Proxy (`CoreBluetoothTransport`). Screenshot mode shows a frozen snapshot and runs no session.
///
/// Safety (§12.1): heat starts only from `startHeat()`, which views call from a direct tap and which
/// builds the only `UserHeatRequest`. Reconnects, polling and background events never start heat.
///
/// API for later milestones (M4–M7): `session` (the live `DeviceSession`, nil when disconnected),
/// `dashboard`, `info`, `slots`, `link`, `log`, plus the user actions below.
///
/// M4: `heat` (`HeatStore`: optimistic Start/Stop, recorder, timers, toasts, notifications and the
/// heat-cycle event API for M9) and `sessions` (`SessionStore`: SwiftData cycle history) hang off
/// this store; every telemetry tick is forwarded to `heat.ingest`.
@MainActor
@Observable
final class DeviceStore {

    enum Source: Equatable {
        case none
        case demo
        case device(UUID)
    }

    // MARK: Published state

    private(set) var source: Source = .none
    private(set) var link: LinkStatus = .none
    private(set) var dashboard = DashboardState()
    private(set) var info: DeviceInfo?
    private(set) var slots: [ProfileSlotSummary] = []
    private(set) var timeUnit: TimeUnit?
    private(set) var timeUnitLearned = false
    private(set) var backupURL: URL?
    private(set) var backupNote: String?
    /// Last user-facing action error (plain language), cleared on the next action.
    var actionError: String?
    private(set) var nickname: String?

    // Values shown on Home (same surface as M2's DemoDeviceSource).
    private(set) var profiles: [ProfileChip] = DeviceStore.demoChips
    private(set) var activeProfileID = 1
    private(set) var signalRSSI: Int?
    var bestRipScore = 0
    /// Raw draw-sensor value from the last poll tick (`/p/app/led/dif` ÷ 4096) and when it was read.
    /// Published for Faceoffs (M10) so a live round needs no extra BLE reads. Not observed (5 Hz churn).
    @ObservationIgnored private(set) var latestDrawRaw: Double?
    @ObservationIgnored private(set) var latestDrawAt: Date?
    /// Fast draw sampler (R11): owns `led/dif` while a cycle runs. Direct 0-1 on the Proxy.
    @ObservationIgnored private var drawSamplerTask: Task<Void, Never>?
    @ObservationIgnored private var drawSamplerID = UUID()
    private(set) var drawSensorMode: DrawSensorMode = .adaptive
    /// True while a cycle runs and the draw sensor has given no value for more than 2 s (N1 §2.1):
    /// both meters show "No draw reading" instead of an empty bar. Changes rarely, so it's observed.
    private(set) var drawReadingMissing = false
    /// R6 F2: the draw value arrives but barely moves over a whole cycle (sensor not responding).
    private(set) var drawHealthFlat = false
    /// Raw draw samples of the running/last cycle, for Sensor check and the diagnostics export.
    @ObservationIgnored private(set) var drawMonitor = DrawSignalMonitor()
    /// Sensor check (N1 §2.1 candidate B): an optional WATCH on `led/dif` while that screen is open,
    /// to compare pushed values with direct reads. Diagnostics only; the meters still use reads.
    @ObservationIgnored var drawWatchHandle: UInt16?
    @ObservationIgnored private(set) var drawWatchLast: (bytes: [UInt8], at: Date)?
    @ObservationIgnored private(set) var drawWatchCount = 0
    /// Set by `FaceoffStore` while a match is in progress. `RampStore` reads it so a one-cycle arm
    /// can never run inside a Faceoff round. Not observed: no UI reads it, and it writes no device field.
    @ObservationIgnored var faceoffRoundActive = false
    var faceoffWins = 0
    var faceoffLosses = 0

    /// Frozen screenshot values (no session).
    private var frozen: (phase: DialPhase, heaterF: Double, remaining: Int, boosts: Int)?

    // MARK: Plumbing

    let log = DiagnosticsLog()
    /// Recorded cycles (device history on disk; Demo in memory).
    let sessions: SessionStore
    /// Heat-cycle coordinator (M4). Fed by the poll loop; never sends anything itself.
    let heat: HeatStore
    /// One clock shared with the session, so recorder timestamps line up with telemetry.
    private let clock = SystemClock()
    private let sink: AppLogSink
    private let connections: ConnectionManager
    private let key: AccessKey?
    private let defaults = UserDefaults.standard
    /// Last time each slot was started or selected (R8): Home orders presets by it.
    private(set) var lastUsedAt: [Int: Date] = [:]
    private static let lastUsedKey = "terpy.profiles.lastUsedAt"
    private(set) var session: DeviceSession?
    private var mock: MockPuffco?
    private var runTask: Task<Void, Never>?
    private var simTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var backoff = ReconnectBackoff()
    private var foreground = true
    private var generation = 0
    /// R16 direct control: the active slot's new temperature / time, shown at once and written a
    /// moment after the last tap (`commitPendingEdit`). Start and a slot select wait for it.
    private var pendingEdit: ProfileEdit?
    private var editDebounce: Task<Void, Never>?
    private var editWrite: Task<Bool, Never>?
    private var editWriteID = 0
    /// R16: called after a direct edit is written and verified (slot, new °F, new seconds), so the
    /// library profile bound to that slot stays in step. Set once at launch.
    @ObservationIgnored var onSlotValuesWritten: ((Int, Double?, Double?) -> Void)?
    /// R16: true while a ramp owns the temperature offset (set by the app shell); live ± is off then.
    @ObservationIgnored var rampIsRunning: (() -> Bool)?
    /// R16: a live nudge is being written; the ± buttons wait for it.
    private(set) var liveNudgeBusy = false
    private var watchTask: Task<Void, Never>?
    private var stateWatchHandle: UInt16?
    private var stateWatchWanted = false
    private var stopInFlight = false
    /// The disconnect of the previous session; the next connect waits for it (N1 S2).
    private var teardownTask: Task<Void, Never>?
    /// A slot select still being written; Start waits for it (N1 S5).
    private var pendingSelect: Task<Void, Never>?
    /// Slot selects not yet written. The Start confirmation waits (and says so) while this is > 0.
    private(set) var selectsPending = 0
    /// R16: when the owner last picked a slot here. The idle slot poll ignores the device's answer
    /// for a moment after, so the dial does not flip back while the select is still landing.
    private var lastLocalSelectAt = Date.distantPast
    /// R16: the device reports a selection outside its four slots (its own "Temp" selection).
    /// Start still heats the profile on screen, because Start selects it first.
    private(set) var deviceSelectionUnknown = false
    /// Bumped by every Stop tap: a Start still waiting for a slot select is dropped if Stop came
    /// first (review of N1 S5 — heat must never begin after the owner pressed Stop).
    private var startToken = 0
    /// Stop tapped while there was no session (reconnect backoff): sent as soon as the link is back,
    /// if the device is still heating within `queuedStopWindowS` (N1 S6).
    private var queuedStopAt: Date?
    static let queuedStopWindowS: TimeInterval = 60
    // Poll-loop bookkeeping (shared by the timed loop and background watch wake-ups).
    private var tickInFlight = false
    private var tickIndex = 0
    private var lastVitals = Date.distantPast
    private var lastRSSI = Date.distantPast
    private var consecutiveTimeouts = 0
    /// R7: whether the session was told reads are timing out (lengthens the stale-temperature limit).
    private var linkTroubleSent = false
    /// R7: the last time a cycle started (poll loop, or a Terpy Start). A queued Stop older than this is dropped.
    private var lastCycleStartAt: Date?
    private var linkLostTask: Task<Void, Never>?
    /// R7: read-only per-second clock capture of the running (or last) cycle, for Diagnostics.
    private(set) var timingCapture = CycleTimingCapture()

    /// Arm a `/p/app/stat/id` WATCH while backgrounded so state changes wake Terpy (§4) and the
    /// recorder / Ready–Done notifications keep working. [UNCONFIRMED on the Proxy — see M4 handoff.]
    static let backgroundStateWatch = true

    static let tempRangeF: ClosedRange<Double> = HeatLimits().minF...HeatLimits().maxF
    /// R16: the cycle length a profile may ask for (same 15–120 s the write gate enforces).
    static let timeRangeS: ClosedRange<Double> = ProfileLimits().minTimeS...ProfileLimits().maxTimeS
    static let editDebounceDelay = Duration.milliseconds(450)

    /// One direct edit waiting to be written: a slot and its new values (nil = unchanged).
    struct ProfileEdit: Equatable, Sendable {
        var slot: Int
        var tempF: Double?
        var seconds: Double?
    }

    /// R12: the draw sensor is sampled fast enough that a 0.35 s sip is several samples, not a
    /// coin flip. Each read is awaited, so the real period is the read plus this pause.
    static let drawSampleInterval = Duration.milliseconds(50)

    init(connections: ConnectionManager, key: AccessKey? = AccessKeyProvider.load()) {
        self.connections = connections
        self.key = key
        self.sink = AppLogSink(ring: log)
        let sessions = SessionStore()
        self.sessions = sessions
        self.heat = HeatStore(sessions: sessions)
        heat.logLine = { [weak self] line in self?.log.connectionEvent(line) }
        if let key { log.registerSecret(key) }
        connections.onUnsolicitedConnect = { [weak self] id in self?.deviceCameBack(id) }
        connections.onDisconnect = { [weak self] id, reason in self?.linkDropped(id, reason: reason) }
        connections.onBluetoothReady = { [weak self] in self?.bluetoothReady() }
        connections.onBluetoothLost = { [weak self] in self?.bluetoothLost() }
        var loaded: [Int: Date] = [:]
        for (k, v) in (defaults.dictionary(forKey: Self.lastUsedKey) as? [String: Double] ?? [:]) {
            if let id = Int(k) { loaded[id] = Date(timeIntervalSince1970: v) }
        }
        lastUsedAt = loaded
    }

    /// Presets in the order the owner actually uses them (R8): last started/selected first.
    var orderedProfiles: [ProfileChip] {
        profiles.sorted { a, b in
            let da = lastUsedAt[a.id] ?? .distantPast
            let db = lastUsedAt[b.id] ?? .distantPast
            if da != db { return da > db }
            return a.id < b.id
        }
    }

    /// "Enough for ~N more dabs" from the owner's own battery-per-cycle history (R8). nil when
    /// charging, disconnected, or there are too few recorded cycles to be honest about it.
    var dabsLeftEstimate: Int? {
        guard !isCharging, source != .none, let pct = dashboard.batteryPct else { return nil }
        return BatteryEstimate.dabsLeft(batteryPct: pct, cycles: sessions.recent)
    }

    private func noteProfileUsed(_ id: Int) {
        lastUsedAt[id] = Date()
        var map = (defaults.dictionary(forKey: Self.lastUsedKey) as? [String: Double]) ?? [:]
        map[String(id)] = Date().timeIntervalSince1970
        defaults.set(map, forKey: Self.lastUsedKey)
    }

    var hasAccessKey: Bool { key != nil }
    /// Bluetooth radio state for the connection check. Read-only; nil until CoreBluetooth has reported.
    var bluetoothIsOn: Bool? {
        switch connections.bluetooth {
        case .poweredOn: true
        case .notStarted, .unknown: nil
        default: false
        }
    }

    // MARK: Derived UI values

    var isConnected: Bool { frozen != nil || link.isConnected }
    var isDemo: Bool { source == .demo || frozen != nil }

    var deviceName: String {
        if frozen != nil || source == .demo { return "Proxy" }
        return nickname ?? info?.name ?? "Puffco"
    }

    var model: String {
        if isDemo { return "Puffco Proxy (Demo)" }
        if let c = info?.chamber { return c.isProxy ? "Puffco Proxy" : "Puffco (\(c.label) chamber)" }
        return "Puffco"
    }

    var phase: DialPhase {
        if let frozen { return frozen.phase }
        return DialPhase(rawValue: heat.displayPhase(dashboard.phase).rawValue) ?? .idle
    }

    /// Counted cycles today (§7.3 quality gate), from the recorder's history.
    var todayDabs: Int { sessions.todayCountedCount }

    /// The active profile as the recorder snapshots it.
    var profileSnapshot: RecordedCycle.ProfileSnapshot {
        let p = activeProfile
        return RecordedCycle.ProfileSnapshot(slot: p.id, name: p.name, tempF: Double(p.tempF),
                                             timeS: Double(p.seconds), colorHex: p.colorHex)
    }

    var heaterF: Double {
        if let frozen { return frozen.heaterF }
        return dashboard.tempC.map(Temperature.cToF) ?? 0
    }

    var targetF: Double {
        if frozen == nil, phase.isRunning, let t = dashboard.targetC { return Temperature.cToF(t) }
        return Double(activeProfile.tempF)
    }

    var timeRemaining: Int { frozen?.remaining ?? dashboard.timeRemainingS }
    /// R7: the link dropped mid-cycle; the device may still be heating and Terpy's hold clock keeps counting.
    var linkLostWhileHeating: Bool { frozen == nil && dashboard.linkLost }
    /// R7: the device's own `tott - elap`, only when it differs from Terpy's countdown by more than 5 s.
    var deviceRemainingDifference: Int? { frozen == nil && dashboard.timingDisagrees ? dashboard.deviceRemainingS : nil }
    var boostCount: Int { frozen?.boosts ?? dashboard.boostCount }

    var battery: Double { frozen != nil ? 0.78 : min(max((dashboard.batteryPct ?? 0) / 100, 0), 1) }
    var isCharging: Bool { frozen != nil ? false : (dashboard.charging ?? false) }

    var progress: Double {
        guard let frozen else { return dashboard.progress }
        let total = Double(max(activeProfile.seconds + frozen.boosts * 10, 1))
        return 0.25 + 0.75 * (1 - Double(frozen.remaining) / total)
    }

    var activeProfile: ProfileChip {
        profiles.first { $0.id == activeProfileID } ?? profiles.first ?? ProfileChip(id: 0, name: "Profile 1", tempF: 500, seconds: 30, colorHex: ProfileChip.slotColors[0])
    }

    /// R16: the dial and the ± buttons change the active slot directly, in Demo and on the device,
    /// while no cycle runs. Every value is clamped here and again by the session, which writes it
    /// with read-back and refuses while the chamber is hot.
    var canEditProfiles: Bool {
        guard !phase.isRunning else { return false }
        switch source {
        case .demo: return true
        case .device: return link.isConnected
        case .none: return false
        }
    }

    /// The time buttons also need the device's proven time unit.
    var canEditProfileTime: Bool { canEditProfiles && (frozen != nil || timeUnit != nil) }

    /// The highest temperature the owner may set: the device limit or the never-exceed cap.
    var tempCeilingF: Double { max(Self.tempRangeF.lowerBound, min(Self.tempRangeF.upperBound, heat.neverExceedF)) }

    // MARK: Source selection

    /// Demo mode: a virtual Proxy driven through the real `DeviceSession`.
    func useDemo() {
        guard source != .demo else { return }
        tearDown()
        source = .demo
        let mock = MockPuffco(key: DemoKey.key, seed: UInt64(Date().timeIntervalSince1970), profiles: Self.demoProfiles)
        self.mock = mock
        let transport = MockTransport(device: mock)
        sessions.use(demo: true)
        bestRipScore = 87; faceoffWins = 4; faceoffLosses = 2
        startSimulation(mock)
        start(transport: transport, key: DemoKey.key, deviceID: nil)
    }

    /// The claimed device. Never called for an unclaimed identifier (ConnectionManager refuses).
    func useDevice(_ id: UUID) {
        if source == .device(id), link != .none, !isFailed { return }
        tearDown()
        source = .device(id)
        nickname = connections.claimed.first { $0.id == id }?.nickname
        sessions.use(demo: false)
        bestRipScore = 0; faceoffWins = 0; faceoffLosses = 0
        connectDevice(id)
    }

    /// Stop everything (Demo off with no claimed device, or forgetting the device).
    func disconnectAll() {
        tearDown()
        source = .none
        link = .none
    }

    func forgetDevice() {
        guard case .device(let id) = source else { return }
        disconnectAll()
        connections.forget(id)
        nickname = nil
        info = nil
    }

    func rename(_ name: String) {
        guard case .device(let id) = source else { return }
        connections.rename(id, to: name)
        nickname = connections.claimed.first { $0.id == id }?.nickname
    }

    /// Retry now (after a failure, or the user tapping Retry).
    func retry() {
        switch source {
        case .device(let id):
            reconnectTask?.cancel()
            backoff.reset()
            tearDownSession()
            connectDevice(id)
        case .demo:
            source = .none
            useDemo()
        case .none:
            break
        }
    }

    private var isFailed: Bool { if case .failed = link { return true } else { return false } }

    // MARK: Screenshots

    /// A fixed, representative "mid-session" state for deterministic screenshots (no session runs).
    /// `prep` freezes the Dab idle state so the screenshot run can capture Prep and Live separately.
    func freezeForScreenshots(prep: Bool = false) {
        tearDown()
        source = .demo
        profiles = Self.demoChips
        activeProfileID = 2
        frozen = prep ? (.idle, 72, 0, 0) : (.active, 561, 24, 1)
        link = .connected
        heat.notificationsEnabled = false
        sessions.use(demo: true)
        bestRipScore = 87; faceoffWins = 4; faceoffLosses = 2
    }

    // MARK: Lifecycle

    func scenePhaseChanged(active: Bool) {
        foreground = active
        heat.setAppActive(active)
        if active {
            sessions.reload()   // the day may have changed while away
            if dashboard.phase.isRunning, let session {
                syncDrawSampler(session: session, gen: generation)
            }
        } else {
            stopDrawSampler()
        }
        guard case .device(let id) = source else { return }
        if Self.backgroundStateWatch, link.isConnected { setStateWatch(armed: !active) }
        if active {
            if !link.isConnected, link != .keyMissing { retry() }
        } else if !link.isConnected {
            // Backgrounded while down: no timers in the background (§4); leave a pending connect instead.
            reconnectTask?.cancel()
            connections.pendingConnect(id)
            link = .waitingForDevice
        }
    }

    private func bluetoothReady() {
        guard case .device(let id) = source, !link.isConnected else { return }
        switch link {
        case .connecting, .unlocking, .readingDevice, .keyMissing: return
        default: connectDevice(id)
        }
    }

    /// Bluetooth turned off / reset: the link is gone now, not after five poll timeouts (N1 S8).
    private func bluetoothLost() {
        guard case .device = source else { return }
        switch link {
        case .none, .keyMissing: return
        default: break
        }
        log.connectionEvent("Bluetooth went away: link down")
        reconnectTask?.cancel()
        dashboard.markLinkLost(at: clock.now)
        if dashboard.linkLost { startLinkLostTicker() }
        tearDownSession()
        link = .failed(connections.bluetooth.problem ?? "Bluetooth is unavailable. Terpy reconnects when it's back.")
    }

    private func deviceCameBack(_ id: UUID) {
        guard source == .device(id), !link.isConnected else { return }
        log.connectionEvent("device came back (pending connect / restore)")
        reconnectTask?.cancel()
        tearDownSession()
        connectDevice(id)
    }

    private func linkDropped(_ id: UUID, reason: String?) {
        guard source == .device(id) else { return }
        log.connectionEvent("link dropped: \(reason ?? "no reason")")
    }

    // MARK: Connect

    private func connectDevice(_ id: UUID) {
        guard let key else {
            link = .keyMissing
            log.connectionEvent("not connecting: no unlock key in this build")
            return
        }
        connections.activate()
        guard connections.bluetooth.isReady else {
            link = .failed(connections.bluetooth.problem ?? "Waiting for Bluetooth…")
            return   // bluetoothReady() resumes
        }
        guard let transport = connections.transport(for: id) else {
            link = .failed("Terpy can't find this device. Wake it (press the button) and tap Retry, or scan again.")
            return
        }
        start(transport: transport, key: key, deviceID: id)
    }

    private func start(transport: PuffcoTransport, key: AccessKey, deviceID: UUID?) {
        generation += 1
        let gen = generation
        let session = DeviceSession(transport: transport, clock: clock, log: sink)
        self.session = session
        link = .connecting
        log.connectionEvent(deviceID == nil ? "connecting to Demo device" : "connecting to \(deviceID!.uuidString.prefix(8))…")
        let previous = teardownTask
        runTask = Task { [weak self] in
            // N1 S2: the old session's disconnect finishes before this connect begins.
            await previous?.value
            await self?.run(session: session, key: key, deviceID: deviceID, transport: transport, gen: gen)
        }
    }

    private func run(session: DeviceSession, key: AccessKey, deviceID: UUID?, transport: PuffcoTransport, gen: Int) async {
        guard gen == generation, !Task.isCancelled else { return }
        do {
            // §6.9 ladder inside `start`: GATT connect (3 tries) → discover → version read → subscribe
            // → SEED/UNLOCK → state (silent-state retry) → LIMITS.
            link = .connecting
            _ = try await session.start(key: key)
            guard gen == generation else { return }
            await sendQueuedStop(session)   // N1 S6: first thing once unlocked
            heat.linkStarted()
            startWatchDrain(session, gen: gen, transport: transport)
            link = .readingDevice
            let info = await session.readDeviceInfo()
            self.info = info
            setDrawSensorMode(info.isProxy ? .direct01 : .adaptive)
            let enc = await session.prepareEncodings(info: info)
            timeUnit = enc.unit
            timeUnitLearned = enc.learned
            log.connectionEvent("unlocked · fw \(info.firmware?.display ?? "?") · chamber \(info.chamber?.label ?? "?") · time unit \(enc.unit?.rawValue ?? "unknown")\(enc.learned ? "" : " (default)")")
            _ = try? await session.readBattery()
            await refreshProfiles(session)
            if let deviceID { await backUpIfFirstConnect(session, info: info, deviceID: deviceID) }
            guard gen == generation else { return }
            backoff.reset()
            link = .connected
            log.connectionEvent("connected")
            await sendQueuedStop(session)   // a Stop tapped while device info was being read
            // N1 B5: a reconnect while backgrounded re-arms the background state watch.
            if Self.backgroundStateWatch, !foreground, case .device = source { setStateWatch(armed: true) }
            await pollLoop(session, gen: gen, transport: transport)
        } catch {
            guard gen == generation else { return }
            await handleFailure(error, session: session, gen: gen)
        }
    }

    /// §6.9 read loop: 200 ms while heating, 700 ms idle; target every 4th tick; vitals every 15 s idle.
    private func pollLoop(_ session: DeviceSession, gen: Int, transport: PuffcoTransport) async {
        tickIndex = 0
        lastVitals = .distantPast
        lastRSSI = .distantPast
        consecutiveTimeouts = 0
        while gen == generation, !Task.isCancelled {
            guard await pollTick(session, gen: gen, transport: transport) else { return }
            try? await Task.sleep(for: .milliseconds(dashboard.phase.isRunning ? 200 : 700))
        }
    }

    /// One read tick → dashboard → `heat.ingest`. Returns false when the link failed (handled).
    /// Also run on background WATCH wake-ups; skipped if a tick is already in flight.
    private func pollTick(_ session: DeviceSession, gen: Int, transport: PuffcoTransport) async -> Bool {
        guard !tickInFlight else { return true }
        tickInFlight = true
        defer { tickInFlight = false }
        let heating = dashboard.phase.isRunning
        let vitals = Date().timeIntervalSince(lastVitals) >= (heating ? 30 : 15)
        let fastDraw = drawSamplerTask != nil
        do {
            let (sample, events) = try await session.poll(includeTarget: tickIndex % 4 == 0,
                                                          includeBattery: vitals,
                                                          includeDraw: !fastDraw)
            guard gen == generation else { return false }
            if vitals { lastVitals = Date() }
            let hp = await session.machine.phase
            dashboard.holdDurationHintS = Double(activeProfile.seconds)
            let wasLinkLost = dashboard.linkLost
            dashboard.apply(sample, phase: hp, events: events)
            noteTimingSample(sample, events: events, resumedAfterLinkLoss: wasLinkLost)
            if events.contains(where: { if case .cycleStarted = $0 { return true } else { return false } }) {
                drawMonitor.reset()
                lastCycleStartAt = Date()
            }
            if let raw = sample.draw {
                noteRawDraw(raw, time: sample.time)
            }
            // Direct 0-1 keeps its own hit state; a pinned pull is not a "flat" sensor.
            let flat = dashboard.phase.isRunning && drawSensorMode == .adaptive
                && drawMonitor.health == .flat
            if flat != drawHealthFlat { drawHealthFlat = flat }
            let missing = dashboard.phase.isRunning
                && Date().timeIntervalSince(latestDrawAt ?? .distantPast) > 2
            if missing != drawReadingMissing { drawReadingMissing = missing }
            heat.ingest(sample, events: events, dashboard: dashboard,
                        context: CycleContext(profile: profileSnapshot, now: Date(),
                                              batteryPct: dashboard.batteryPct, isDemo: isDemo),
                        sessionNow: session.now)
            syncDrawSampler(session: session, gen: gen)
            if events.contains(where: { if case .cycleEnded = $0 { return true } else { return false } }) {
                // R16: a live nudge offset must not leak into the next cycle.
                _ = await session.clearLiveOffsets()
                await refreshProfiles(session)
            } else if !dashboard.phase.isRunning, tickIndex % Self.slotPollEveryTicks == 0 {
                await followDeviceSelection(session, gen: gen)
            }
            consecutiveTimeouts = 0
            if linkTroubleSent { linkTroubleSent = false; await session.setLinkTrouble(false) }
        } catch {
            if !(await session.isConnected) { await handleFailure(error, session: session, gen: gen); return false }
            consecutiveTimeouts += 1
            if !linkTroubleSent { linkTroubleSent = true; await session.setLinkTrouble(true) }
            if consecutiveTimeouts >= 5 {
                await handleFailure(TerpyError.timeout("device stopped answering"), session: session, gen: gen)
                return false
            }
        }
        if let t = transport as? CoreBluetoothTransport, Date().timeIntervalSince(lastRSSI) >= 5 {
            lastRSSI = Date()
            signalRSSI = await t.readRSSI()
        }
        tickIndex += 1
        return true
    }

    // MARK: - Device-side slot changes (R16)

    /// Idle ticks between reads of the device's active slot (700 ms ticks, so about every 2 s).
    static let slotPollEveryTicks = 3
    /// How long the device's answer is ignored after a slot pick made in Terpy.
    static let localSelectHoldS: TimeInterval = 1.5

    /// The profile can be changed with the device's own button, or by another app while Terpy was
    /// away. Terpy used to read the active slot on connect and after a cycle only, so the dial
    /// kept showing a profile the device had left. Read-only; one 1-byte read every ~2 s while idle.
    private func followDeviceSelection(_ session: DeviceSession, gen: Int) async {
        guard selectsPending == 0, Date().timeIntervalSince(lastLocalSelectAt) > Self.localSelectHoldS else { return }
        do {
            let active = try await session.readActiveProfile()
            guard gen == generation, selectsPending == 0,
                  Date().timeIntervalSince(lastLocalSelectAt) > Self.localSelectHoldS else { return }
            if deviceSelectionUnknown { deviceSelectionUnknown = false }
            guard active != activeProfileID else { return }
            log.connectionEvent("device moved to slot \(active + 1) (was \(activeProfileID + 1) here)")
            activeProfileID = active
            heat.setBoostDelta(await session.readBoostDeltaF())
        } catch let error as TerpyError {
            // A missed read is not a slot change; the next idle tick asks again.
            guard case .outOfRange = error, gen == generation, !deviceSelectionUnknown else { return }
            deviceSelectionUnknown = true
            log.connectionEvent("device is on a selection outside its four slots; Start will select slot \(activeProfileID + 1)")
        } catch {
            return
        }
    }

    // MARK: - Fast draw sampler (R11)

    /// `led/dif` is the only signal the meter needs, and it changes fast while a pull is happening.
    /// Own it from one task at ~5.5 Hz while a cycle runs, and let the main poll skip its draw
    /// read so the total request rate stays close to before.
    private func syncDrawSampler(session: DeviceSession, gen: Int) {
        guard dashboard.phase.isRunning, foreground else { stopDrawSampler(); return }
        guard drawSamplerTask == nil else { return }
        let id = UUID()
        drawSamplerID = id
        drawSamplerTask = Task { [weak self] in
            guard let self else { return }
            await self.runDrawSampler(session: session, gen: gen, id: id)
        }
    }

    private func stopDrawSampler() {
        drawSamplerID = UUID()
        drawSamplerTask?.cancel()
        drawSamplerTask = nil
    }

    private func runDrawSampler(session: DeviceSession, gen: Int, id: UUID) async {
        defer {
            if drawSamplerID == id { drawSamplerTask = nil }
        }
        while !Task.isCancelled, drawSamplerID == id, gen == generation,
              link.isConnected, dashboard.phase.isRunning {
            if let raw = try? await session.readDraw() {
                noteFastDraw(raw, time: session.now, live: drawLiveNow)
            }
            try? await Task.sleep(for: Self.drawSampleInterval)
        }
    }

    /// The Proxy's inhale reading is only meaningful once the chamber is at dab temperature.
    /// Phase labels alone are not enough: a Proxy can report `active` while it is still heating,
    /// which is what turned the first ~30 s into one hit. The temperature gate is independent of
    /// that label; a cycle joined at temperature is the only exception.
    private var drawLiveNow: Bool {
        switch dashboard.heatPhase {
        case .ready:
            return atDabTemperature
        case .active, .fading:
            return (dashboard.hold.isRunning || dashboard.joinedMidCycle) && atDabTemperature
        default:
            return false
        }
    }

    /// True when the chamber is within 15 °C of its target. Unknown readings fall back to the
    /// phase/hold decision rather than blocking the meter.
    private var atDabTemperature: Bool {
        guard let t = dashboard.tempC, let target = dashboard.targetC, target > 0 else { return true }
        return t >= target - 15
    }

    /// `led/dif` is read directly. R13: the app no longer uses `/p/app/led/dia` (the lighting
    /// "react to inhale" alpha) as a liveness gate — the sensor reading is taken at face value and
    /// a frozen value simply never rises into a pull. `dia` is still shown in Sensor check as a
    /// diagnostic.
    private func noteFastDraw(_ raw: Double, time: Double, live: Bool) {
        noteRawDraw(raw, time: time)
        _ = heat.noteDraw(raw: raw, time: time, live: live)
    }

    private func noteRawDraw(_ raw: Double, time: Double) {
        latestDrawRaw = raw
        latestDrawAt = Date()
        if dashboard.phase.isRunning { drawMonitor.record(raw: raw, time: time) }
        if drawReadingMissing { drawReadingMissing = false }
    }

    private func setDrawSensorMode(_ mode: DrawSensorMode) {
        drawSensorMode = mode
        heat.setDrawSensorMode(mode)
    }

    /// R7: feed the per-second timing capture from a tick that was already read. Read-only.
    private func noteTimingSample(_ sample: TelemetrySample, events: [HeatEvent], resumedAfterLinkLoss: Bool) {
        if events.contains(where: { if case .cycleStarted = $0 { return true } else { return false } }), !resumedAfterLinkLoss {
            timingCapture.begin(at: sample.time)
        }
        let state = sample.state.map { String(describing: $0) } ?? ""
        timingCapture.record(at: sample.time, state: state, elapsedS: sample.elapsedS, totalS: sample.totalS,
                             holdRemainingS: dashboard.hold.isRunning ? dashboard.timeRemainingS : nil, tempC: sample.tempC)
        if events.contains(where: { if case .cycleEnded = $0 { return true } else { return false } }) {
            timingCapture.stop()
        }
    }

    /// Drain WATCH pushes (an undrained AsyncStream would buffer forever). In the background each
    /// push is a wake-up (§4): use it for a read tick so cycles are recorded and notified.
    private func startWatchDrain(_ session: DeviceSession, gen: Int, transport: PuffcoTransport) {
        watchTask?.cancel()
        watchTask = Task { [weak self] in
            for await update in session.watchUpdates {
                guard let self, gen == self.generation else { return }
                if update.path == Paths.drawSensor {
                    self.drawWatchLast = (update.value, Date())
                    self.drawWatchCount += 1
                    // The fast sampler owns the meter while a cycle runs. If a WATCH is armed
                    // (Sensor check, or a background cycle), feed it too; never both.
                    if let raw = await session.noteDrawBytes(update.value) {
                        self.noteRawDraw(raw, time: session.now)
                        if self.drawSamplerTask == nil, self.dashboard.phase.isRunning {
                            _ = self.heat.noteDraw(raw: raw, time: session.now, live: self.drawLiveNow)
                        }
                    }
                    continue
                }
                if !self.foreground { _ = await self.pollTick(session, gen: gen, transport: transport) }
            }
        }
    }

    /// Arm (backgrounded) or disarm (foreground) the state WATCH. Failures are logged, not fatal.
    private func setStateWatch(armed: Bool) {
        guard let session else { return }
        stateWatchWanted = armed
        let gen = generation
        Task { [weak self] in
            guard let self else { return }
            if armed, self.stateWatchHandle == nil {
                do {
                    let h = try await session.watch(Paths.state, size: 1, periodMs: 1000)
                    guard gen == self.generation else { return }
                    // Foregrounded again while the arm was in flight: undo it.
                    guard self.stateWatchWanted else { try? await session.unwatch(handle: h); return }
                    self.stateWatchHandle = h
                    self.log.connectionEvent("background state watch armed")
                } catch {
                    self.log.connectionEvent("background state watch failed: \((error as? TerpyError)?.userMessage ?? "\(error)")")
                }
            } else if !armed, let h = self.stateWatchHandle {
                self.stateWatchHandle = nil
                try? await session.unwatch(handle: h)
            }
        }
    }

    /// R7: while the link is down mid-cycle, advance the display clock once a second until a
    /// reconnect adopts it or it expires. Display only; sends nothing.
    private func startLinkLostTicker() {
        linkLostTask?.cancel()
        linkLostTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.dashboard.linkLost else { return }
                if !self.dashboard.advance(to: self.clock.now) { return }
            }
        }
    }

    private func handleFailure(_ error: Error, session: DeviceSession, gen: Int) async {
        let terpy = error as? TerpyError
        // N1 S2: a stale session (a newer connect already started) must not touch the peripheral.
        guard gen == generation else { return }
        let unsupported = await session.discoveredUnsupported
        await session.disconnect()
        guard gen == generation else { return }
        heat.linkEnded()
        watchTask?.cancel()
        stateWatchHandle = nil
        // R7: mid-cycle the device may still be heating; keep the phase and hold clock, say so.
        dashboard.markLinkLost(at: clock.now)
        if dashboard.linkLost {
            log.connectionEvent("link lost during a cycle: the device may still be heating (hold clock keeps running)")
            startLinkLostTicker()
        }
        linkTroubleSent = false
        self.session = nil
        let message = terpy?.userMessage ?? error.localizedDescription
        log.connectionEvent("failed: \(message)")
        if case .auth = terpy {
            // Wrong key or rejected token: retrying won't help.
            link = .failed("The device refused Terpy's unlock key. Make sure this build has the current key, then tap Retry.")
            return
        }
        // N1 S3: only a completed discovery without the Lorax service is "unsupported"; a
        // characteristic that vanished because the link dropped is a reconnect like any other.
        if case .notSupported = terpy, unsupported {
            link = .failed("This device doesn't speak the modern Puffco protocol (legacy firmware?). Terpy supports the Proxy.")
            return
        }
        scheduleReconnect(reason: message)
    }

    /// Foreground: back off 1 → 2 → 5 → 15 s (§5.3). Background: a pending connect instead (§4).
    private func scheduleReconnect(reason: String) {
        guard case .device(let id) = source else {
            if source == .demo { link = .failed(reason) }
            return
        }
        guard foreground else {
            connections.pendingConnect(id)
            link = .waitingForDevice
            return
        }
        let delay = backoff.nextDelay()
        link = .reconnecting(inSeconds: Int(delay))
        log.connectionEvent("reconnect in \(Int(delay)) s (attempt \(backoff.failures))")
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            var left = Int(delay)
            while left > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                left -= 1
                self?.link = .reconnecting(inSeconds: left)
            }
            guard let self, !Task.isCancelled, self.source == .device(id) else { return }
            self.tearDownSession()
            self.connections.pendingConnect(id)   // also keeps iOS trying if this attempt times out
            self.connectDevice(id)
        }
    }

    private func refreshProfiles(_ session: DeviceSession) async {
        guard let slots = try? await session.readProfileSummaries() else { return }
        self.slots = slots
        profiles = slots.map { s in
            ProfileChip(id: s.slot, name: s.name,
                        tempF: Int((s.tempC.map(Temperature.cToF) ?? 0).rounded()),
                        seconds: Int((s.timeS ?? 0).rounded()),
                        colorHex: ProfileChip.slotColors[s.slot % ProfileChip.slotColors.count])
        }
        // R16: an edit not yet written stays on screen; the device still holds the old value.
        if let e = pendingEdit, let i = profiles.firstIndex(where: { $0.id == e.slot }) {
            if let f = e.tempF { profiles[i].tempF = Int(f.rounded()) }
            if let t = e.seconds { profiles[i].seconds = Int(t.rounded()) }
        }
        do {
            activeProfileID = try await session.readActiveProfile()
            deviceSelectionUnknown = false
        } catch let error as TerpyError {
            // Unreadable: keep what is on screen. Start selects it before heating.
            if case .outOfRange = error {
                deviceSelectionUnknown = true
                log.connectionEvent("device is on a selection outside its four slots; keeping slot \(activeProfileID + 1) on screen")
            }
        } catch {
            // Same: keep what is on screen.
        }
        heat.setBoostDelta(await session.readBoostDeltaF())
    }

    /// Retry the first-connect backup now (a write's own prerequisite). Read-only on the device.
    /// Returns true when a backup is on file afterwards.
    @discardableResult
    func ensureFirstConnectBackup() async -> Bool {
        if backupURL != nil { return true }
        guard !isDemo, let session, let info, case .device(let id) = source else { return false }
        await backUpIfFirstConnect(session, info: info, deviceID: id)
        return backupURL != nil
    }

    /// §7.1 step 3: byte-exact backup of all slots + settings, once per device, before any write.
    private func backUpIfFirstConnect(_ session: DeviceSession, info: DeviceInfo, deviceID: UUID) async {
        if let existing = BackupStore.firstConnectBackup(for: deviceID) {
            backupURL = existing
            backupNote = "First-connect backup on file."
            return
        }
        do {
            let backup = try await session.readBackup(deviceID: deviceID.uuidString, info: info)
            let url = try BackupStore.saveFirstConnect(backup, deviceID: deviceID)
            backupURL = url
            backupNote = "Backed up \(backup.capturedSlots) of 4 profile slots and \(backup.values.count) values."
            log.connectionEvent("first-connect backup saved (\(backup.values.count) values, \(backup.missing.count) missing, \(backup.possiblyTruncated.count) possibly truncated)")
        } catch {
            backupNote = "Backup failed: \((error as? TerpyError)?.userMessage ?? error.localizedDescription). Terpy will try again next connect."
            log.connectionEvent("first-connect backup failed")
        }
    }

    // MARK: Demo simulation

    private func startSimulation(_ mock: MockPuffco) {
        simTask?.cancel()
        simTask = Task {
            var last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                let now = Date()
                await mock.advance(by: min(now.timeIntervalSince(last), 0.5))
                last = now
            }
        }
    }

    private func tearDownSession() {
        generation += 1
        runTask?.cancel()
        runTask = nil
        watchTask?.cancel()
        watchTask = nil
        stateWatchHandle = nil
        drawWatchHandle = nil
        drawWatchLast = nil
        stopDrawSampler()
        drawSensorMode = .adaptive
        stopInFlight = false
        pendingSelect = nil
        editWrite = nil
        selectsPending = 0
        drawReadingMissing = false
        heat.linkEnded()
        if let s = session {
            // Awaited by the next `start` (N1 S2), chained so teardowns never overlap.
            let previous = teardownTask
            teardownTask = Task { await previous?.value; await s.disconnect() }
        }
        session = nil
        // R7: a reconnect attempt must not wipe the lost-link display of a cycle that may still be heating.
        if !dashboard.linkLost { dashboard = DashboardState() }
    }

    private func tearDown() {
        reconnectTask?.cancel()
        reconnectTask = nil
        editDebounce?.cancel()
        editDebounce = nil
        pendingEdit = nil
        liveNudgeBusy = false
        queuedStopAt = nil
        tearDownSession()
        linkLostTask?.cancel()
        dashboard = DashboardState()
        timingCapture = CycleTimingCapture()
        heat.sourceChanged()   // a parked cycle record belongs to the old source: close it
        if case .device(let id) = source { connections.cancelLink(id) }
        simTask?.cancel()
        simTask = nil
        mock = nil
        frozen = nil
        info = nil
        slots = []
        signalRSSI = nil
        backupURL = nil
        backupNote = nil
        link = .none
        profiles = Self.demoChips
    }

    // MARK: User actions (direct taps only)

    /// The ONLY place a `UserHeatRequest` is built (§12.1). Call it from a direct user action
    /// (the hold-to-start button). Optimistic: the dial shows preheat at once and reverts if refused.
    func startHeat() {
        actionError = nil
        guard frozen == nil, let session, link.isConnected else { return }
        queuedStopAt = nil          // R7: a new Start supersedes any Stop still queued from before
        let tappedAt = Date()
        lastCycleStartAt = Date()
        heat.willStart(at: session.now)
        let select = pendingSelect
        let edit = commitPendingEdit()   // R16: a temperature just dialled in is written first
        startToken += 1
        let token = startToken
        Task {
            if let edit, await edit.value == false {
                heat.startRefused("The change to this profile didn't save, so nothing was started.")
                return
            }
            // N1 S5: a slot select tapped just before Start lands first; then show what really heats.
            await select?.value
            // While we waited: Stop pressed, link changed or dropped → no Start, ever.
            guard token == startToken, self.session === session, link.isConnected else {
                heat.startRefused("Start was cancelled (Stop was pressed or the link changed).")
                return
            }
            do {
                // R16: Start names the slot on screen. The session selects it on the device, then
                // starts, so the temperature the owner is looking at is the one that heats.
                let shown = activeProfileID
                if let slot = try await session.startHeatCycle(UserHeatRequest(.tap), slot: shown), slot != activeProfileID {
                    log.connectionEvent("start: asked for slot \(shown + 1), device reports slot \(slot + 1)")
                    activeProfileID = slot
                }
                deviceSelectionUnknown = false
                noteProfileUsed(activeProfileID)
                let ms = Int(Date().timeIntervalSince(tappedAt) * 1000)
                log.connectionEvent("start: tap \u{2192} sent in \(ms) ms")
            } catch {
                heat.startRefused((error as? TerpyError)?.userMessage ?? error.localizedDescription)
            }
        }
    }

    /// Always reachable while a cycle runs, including cycles started from the device button.
    /// The session sends the 3× burst behind a 2.5 s guard; repeated taps during a burst are ignored.
    func stopHeat(source stopSource: StopSource = .other) {
        actionError = nil
        startToken += 1   // cancels a Start still waiting for a slot select
        guard frozen == nil, !stopInFlight else { return }
        guard let session else {
            // N1 S6: Stop always answers. No session (reconnect backoff): queue it for the reconnect.
            guard case .device = source else { return }
            queuedStopAt = Date()
            heat.stopQueued()
            log.connectionEvent("stop queued for the reconnect")
            return
        }
        // Connecting / unlocking: also queue it, so it's resent once the link is up (a Stop the
        // device never got is sent again; a second Stop to a stopped device does nothing).
        if !link.isConnected, case .device = source { queuedStopAt = Date() }
        stopInFlight = true
        heat.willStop(at: session.now, source: stopSource)
        Task {
            defer { stopInFlight = false }
            do {
                if case .failedPressDeviceButton = try await session.stopHeatCycle() { heat.stopFailed() }
            } catch {
                heat.stopFailed()
            }
        }
    }

    /// A Stop tapped while the link was down: send it now if the device is still heating and the
    /// tap was recent. Stop is always safe to send; it never starts anything.
    private func sendQueuedStop(_ session: DeviceSession) async {
        guard let at = queuedStopAt else { return }
        queuedStopAt = nil
        // R7: drop the replay when the device isn't heating, the tap is stale, or a cycle began after the tap.
        let state = try? await session.readState()
        var elap: Double?
        if state?.isHeating ?? false { elap = try? await session.readTimeS(Paths.elapsed) }
        let decision = QueuedStopPolicy.decide(
            sinceTapS: Date().timeIntervalSince(at), deviceIsHeating: state?.isHeating ?? false,
            cycleStartedAfterTap: (lastCycleStartAt ?? .distantPast) > at, deviceElapsedS: elap,
            windowS: Self.queuedStopWindowS)
        guard decision == .send else {
            log.connectionEvent("queued stop dropped: \(decision)")
            return
        }
        log.connectionEvent("sending the queued stop")
        heat.willStop(at: session.now, source: .queued)
        let outcome = (try? await session.stopHeatCycle()) ?? .failedPressDeviceButton
        if case .failedPressDeviceButton = outcome { heat.stopFailed() }
    }

    /// Boost: only while heating and only up to the warn limit (§6.9); the session re-checks on send.
    func boost() {
        actionError = nil
        guard frozen == nil, let session, link.isConnected else { return }
        let warn = heat.warnLimitF
        Task {
            do {
                try await session.boost(warnLimitF: warn)
                dashboard.noteBoostSent()
                heat.boostSent(at: session.now)
            } catch {
                heat.boostRefused((error as? TerpyError)?.userMessage ?? error.localizedDescription)
            }
        }
    }

    // MARK: M5 hooks (profile slots, ramps)

    /// Re-read the slots after a verified slot write (Home chips, boost hint).
    func reloadSlots() async {
        guard let session, link.isConnected else { return }
        await refreshProfiles(session)
    }

    /// A boost scheduled by a running ramp: same checks as the Boost button (heating, warn limit),
    /// counted by the recorder. Throws if it wasn't sent. Never starts heat.
    func rampBoost() async throws {
        guard frozen == nil, let session, link.isConnected else { throw TerpyError.notConnected }
        try await session.boost(warnLimitF: heat.warnLimitF)
        dashboard.noteBoostSent()
        heat.boostSent(at: session.now)
    }

    // MARK: Demo-only device simulation (the virtual Proxy's physical controls)

    /// Demo: press the virtual device's button (starts from idle / stops while heating), to try
    /// device-button cycles. The real device's button is the owner's finger, never Terpy.
    func demoPressDeviceButton() {
        guard source == .demo, let mock else { return }
        Task { await mock.pressButton() }
    }

    /// Demo: take a 2.5 s draw on the virtual device (draw indicator, puff count, temp dip).
    func demoTakeDraw() {
        guard source == .demo, let mock else { return }
        Task { await mock.simulateDraw(intensity: 0.9, seconds: 2.5) }
    }

    func selectProfile(_ id: Int) {
        actionError = nil
        guard !phase.isRunning else { return }
        noteProfileUsed(id)
        if frozen != nil { activeProfileID = id; return }
        guard let session, link.isConnected else { return }
        // R16: an edit of the slot being left is written before the select, so its own re-select
        // can't land after this one.
        let edit = commitPendingEdit()
        let previous = activeProfileID
        activeProfileID = id   // optimistic; reverted if refused
        lastLocalSelectAt = Date()
        let before = pendingSelect
        selectsPending += 1
        let gen = generation
        pendingSelect = Task {
            defer { if gen == generation { selectsPending = max(0, selectsPending - 1) } }
            _ = await edit?.value
            await before?.value
            do {
                try await session.selectProfile(id)
                lastLocalSelectAt = Date()
            } catch {
                activeProfileID = previous
                actionError = (error as? TerpyError)?.userMessage ?? error.localizedDescription
            }
        }
    }

    // MARK: R16 direct control (idle) and live nudges (running)

    /// Set the active slot's temperature (the dial, the ± buttons). Clamped to the device range and
    /// the owner's never-exceed cap, snapped to 5 °F, shown at once, written a moment later.
    func setActiveProfileTemp(_ f: Double) { setProfileTemp(slot: activeProfileID, f) }

    /// Set the active slot's cycle length, clamped to 15–120 s.
    func setActiveProfileSeconds(_ s: Double) { setProfileSeconds(slot: activeProfileID, s) }

    func stepActiveProfileTemp(byF delta: Double) { stepProfileTemp(slot: activeProfileID, byF: delta) }
    func stepActiveProfileSeconds(by delta: Double) { stepProfileSeconds(slot: activeProfileID, by: delta) }

    /// Any slot, selected or not: the value shows at once and is written to that slot a moment later
    /// (verified by read-back). Writing a slot never switches the device to it; the session only
    /// re-selects a slot that was already the active one.
    func setProfileTemp(slot: Int, _ f: Double) {
        guard canEditProfiles, f.isFinite, let i = profiles.firstIndex(where: { $0.id == slot }) else { return }
        let clamped = min(max(f, Self.tempRangeF.lowerBound), tempCeilingF)
        var snapped = (clamped / 5).rounded() * 5
        if snapped > tempCeilingF { snapped -= 5 }
        let value = Int(max(snapped, Self.tempRangeF.lowerBound))
        guard value != profiles[i].tempF else { return }
        actionError = nil
        profiles[i].tempF = value
        queueEdit(slot: slot, tempF: Double(value), seconds: nil)
    }

    func setProfileSeconds(slot: Int, _ s: Double) {
        guard canEditProfileTime, s.isFinite, let i = profiles.firstIndex(where: { $0.id == slot }) else { return }
        let value = Int(min(max(s, Self.timeRangeS.lowerBound), Self.timeRangeS.upperBound).rounded())
        guard value != profiles[i].seconds else { return }
        actionError = nil
        profiles[i].seconds = value
        queueEdit(slot: slot, tempF: nil, seconds: Double(value))
    }

    func stepProfileTemp(slot: Int, byF delta: Double) {
        guard let chip = profiles.first(where: { $0.id == slot }) else { return }
        setProfileTemp(slot: slot, Double(chip.tempF) + delta)
    }

    func stepProfileSeconds(slot: Int, by delta: Double) {
        guard let chip = profiles.first(where: { $0.id == slot }) else { return }
        setProfileSeconds(slot: slot, Double(chip.seconds) + delta)
    }

    /// A library profile saved while it is bound to a device slot: push its temperature and time to
    /// that slot straight away, no slot picking and no review sheet. False when the device can't
    /// take it right now (no link, a cycle running); the library copy is saved either way.
    @discardableResult
    func applyLibraryValues(slot: Int, tempF: Double, seconds: Double) -> Bool {
        guard canEditProfiles, profiles.contains(where: { $0.id == slot }) else { return false }
        setProfileTemp(slot: slot, tempF)
        setProfileSeconds(slot: slot, seconds)
        return true
    }

    private func queueEdit(slot: Int, tempF: Double?, seconds: Double?) {
        if let p = pendingEdit, p.slot != slot { commitPendingEdit() }
        var e = pendingEdit ?? ProfileEdit(slot: slot)
        if let tempF { e.tempF = tempF }
        if let seconds { e.seconds = seconds }
        pendingEdit = e
        editDebounce?.cancel()
        editDebounce = Task { [weak self] in
            try? await Task.sleep(for: DeviceStore.editDebounceDelay)
            guard !Task.isCancelled else { return }
            self?.commitPendingEdit()
        }
    }

    /// Hand the waiting edit to the device now (writes run one after another). Returns the write
    /// still running, if any; its value is false when the device did not take the change.
    @discardableResult
    private func commitPendingEdit() -> Task<Bool, Never>? {
        editDebounce?.cancel()
        editDebounce = nil
        guard let edit = pendingEdit else { return editWrite }
        pendingEdit = nil
        if frozen != nil { return editWrite }
        guard let session, link.isConnected else {
            actionError = "Not saved: the link dropped."
            return editWrite
        }
        let before = editWrite
        let gen = generation
        editWriteID += 1
        let id = editWriteID
        let task = Task { [weak self] () -> Bool in
            // An earlier write that failed still counts against this one.
            let prevOK = await before?.value ?? true
            guard let self, gen == self.generation else { return false }
            let ok = await self.writeProfileEdit(edit, session: session)
            // A finished write is forgotten, so an old failure can't refuse a later Start.
            if self.editWriteID == id { self.editWrite = nil }
            return prevOK && ok
        }
        editWrite = task
        return task
    }

    private func writeProfileEdit(_ edit: ProfileEdit, session: DeviceSession) async -> Bool {
        let gen = generation
        do {
            if let f = edit.tempF { try await session.setProfileTemperature(slot: edit.slot, fahrenheit: f) }
            if let s = edit.seconds { try await session.setProfileTime(slot: edit.slot, seconds: s) }
            lastLocalSelectAt = Date()   // the session re-selected the slot; let that settle
            // The device took it: show it, unless a newer edit for the slot is already waiting.
            if gen == generation, pendingEdit?.slot != edit.slot,
               let i = profiles.firstIndex(where: { $0.id == edit.slot }) {
                if let f = edit.tempF { profiles[i].tempF = Int(f.rounded()) }
                if let s = edit.seconds { profiles[i].seconds = Int(s.rounded()) }
            }
            onSlotValuesWritten?(edit.slot, edit.tempF, edit.seconds)
            var what: [String] = []
            if let f = edit.tempF { what.append("\(Int(f)) \u{00B0}F") }
            if let s = edit.seconds { what.append("\(Int(s)) s") }
            log.connectionEvent("direct edit: slot \(edit.slot + 1) set to \(what.joined(separator: ", ")), verified")
            return true
        } catch {
            // The link was torn down and rebuilt meanwhile: this write belongs to the old session.
            guard gen == generation else { return false }
            let reason = (error as? TerpyError)?.userMessage ?? error.localizedDescription
            log.connectionEvent("direct edit: slot \(edit.slot + 1) not saved: \(reason)")
            actionError = "Not saved: \(reason)"
            // Show what the device really holds; refreshProfiles keeps any newer waiting edit on top.
            await refreshProfiles(session)
            return false
        }
    }

    /// Why the live ± buttons are off (plain language), or nil when they work.
    var liveNudgeBlockReason: String? {
        if frozen != nil { return nil }   // screenshot mode: the nudge functions no-op without a session
        guard session != nil, link.isConnected else { return "Reconnect to adjust the running cycle." }
        guard phase == .preheat || phase == .ready || phase == .active else { return "Works only while a cycle is heating." }
        if stopInFlight { return "The cycle is stopping." }
        if rampIsRunning?() == true { return "A ramp is setting the temperature." }
        return nil
    }

    /// ±5 °F on the running cycle. The session clamps the total to `tempCeilingF` and the device
    /// limit, writes the offset with read-back and refuses when no cycle is running.
    func nudgeLiveTemperature(byF delta: Double) {
        guard liveNudgeBlockReason == nil, !liveNudgeBusy, let session else { return }
        actionError = nil
        let ceiling = tempCeilingF
        liveNudgeBusy = true
        Task {
            defer { liveNudgeBusy = false }
            do {
                let r = try await session.nudgeTemperature(byF: delta, ceilingF: ceiling)
                if !r.changed {
                    heat.showToast(.info, "At the limit", "The cycle stays at \(Int(r.total.rounded())) \u{00B0}F.")
                } else {
                    FeedbackCenter.send(.confirmed, heat: heat)
                }
                log.connectionEvent("live nudge: target \(Int(r.total.rounded())) \u{00B0}F (offset \(Int(r.offset.rounded())) \u{00B0}F)")
            } catch {
                actionError = (error as? TerpyError)?.userMessage ?? error.localizedDescription
            }
        }
    }

    /// ±10 s on the running cycle, total kept inside 15–120 s.
    func nudgeLiveTime(byS delta: Double) {
        guard liveNudgeBlockReason == nil, !liveNudgeBusy, let session else { return }
        actionError = nil
        liveNudgeBusy = true
        Task {
            defer { liveNudgeBusy = false }
            do {
                let r = try await session.nudgeTime(byS: delta)
                if !r.changed {
                    heat.showToast(.info, "At the limit", "The cycle stays at \(Int(r.total.rounded())) s.")
                } else {
                    FeedbackCenter.send(.confirmed, heat: heat)
                }
                log.connectionEvent("live nudge: cycle length \(Int(r.total.rounded())) s (offset \(Int(r.offset.rounded())) s)")
            } catch {
                actionError = (error as? TerpyError)?.userMessage ?? error.localizedDescription
            }
        }
    }

    // MARK: Diagnostics

    func diagnosticsHeader() async -> [String] {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        var h = ["App \(version) (\(build)) · \(Date().formatted(.iso8601))",
                 "Source: \(sourceLabel) · Link: \(link.label)",
                 "Unlock key present: \(hasAccessKey ? "yes" : "no")",
                 "Firmware: \(info?.firmware?.display ?? "?") raw=\(info?.firmware.map { Hex.string($0.raw) } ?? "?")",
                 "Chamber: \(info?.chamber.map { "\($0.label) (\($0.raw))" } ?? "?") · Proxy: \(info?.isProxy ?? false)",
                 "Time unit: \(timeUnit?.rawValue ?? "unknown") (\(timeUnitLearned ? "learned" : "default"))",
                 "RSSI: \(signalRSSI.map { "\($0) dBm" } ?? "?")"]
        if let session {
            let d = await session.diagnostics
            let mtu = await session.limits
            h.append("Session: sent \(d.sent) · timeouts \(d.timeouts) · retries \(d.retries) · late \(d.lateReplies) · corrupt \(d.corruptFrames) · emergency stops \(d.emergencyStops) · stale confirms \(d.staleConfirms) (cleared \(d.staleConfirmsCleared))")
            if let mtu { h.append("Device limits: payload \(mtu.maxPayload) · open files \(mtu.maxOpenFiles) · in flight \(mtu.maxInFlight)") }
        }
        if let s = dashboard.operatingState { h.append("Operating state raw: \(s.raw)") }
        if let r = heat.lastFinished {
            h.append("Last cycle: \(r.endReason.rawValue) · stopped by \(r.stopSource?.label ?? "nobody from Terpy") · \(Int(r.durationS)) s")
        }
        return h
    }

    var sourceLabel: String {
        switch source {
        case .none: "none"
        case .demo: "Demo (MockPuffco)"
        case .device(let id): "Device \(id.uuidString.prefix(8))"
        }
    }

    // MARK: Demo content

    static let demoProfiles: [MockPuffco.Profile] = [
        MockPuffco.Profile(name: "Flavor", tempC: Temperature.fToC(485), timeS: 45),
        MockPuffco.Profile(name: "Balanced", tempC: Temperature.fToC(525), timeS: 40),
        MockPuffco.Profile(name: "Max Vapor", tempC: Temperature.fToC(565), timeS: 35),
        MockPuffco.Profile(name: "Care", tempC: Temperature.fToC(410), timeS: 60),
    ]

    static let demoChips: [ProfileChip] = [
        ProfileChip(id: 0, name: "Flavor", tempF: 485, seconds: 45, colorHex: 0x7FE3FF),
        ProfileChip(id: 1, name: "Balanced", tempF: 525, seconds: 40, colorHex: 0xFFC46B),
        ProfileChip(id: 2, name: "Max Vapor", tempF: 565, seconds: 35, colorHex: 0xFF8A3D),
        ProfileChip(id: 3, name: "Care", tempF: 410, seconds: 60, colorHex: 0x9B8CFF),
    ]
}

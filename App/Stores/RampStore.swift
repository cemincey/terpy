import Foundation
import Observation
import TerpyKit

/// Runs temperature ramps (§7.5) on cycles the owner started — from Terpy or the device button.
///
/// "Ramp follows the slot": when a cycle starts on a slot that holds a library profile with a
/// ramp (written there through Device Slots), the ramp runs on that cycle. It steps TerpyKit's
/// `RampEngine` (via `RampCycleDriver`) on every `HeatStore` cycle event, writing only the running
/// session's target (`/p/app/thc/temp`), falling back to the boost offset (`/p/app/tmpo`) — never
/// profile memory, never Start (§12.1). A link drop mid-ramp is logged as "ramp interrupted"; the
/// device finishes its base cycle. Governor memory (fallback mode, learned caps, safe pacing) is
/// kept per device.
@MainActor
@Observable
final class RampStore {

    struct RunSummary: Identifiable, Equatable {
        let id = UUID()
        let profileName: String
        let startedAt: Date
        let outcome: String
        let mode: String
        let writes: Int
        let interrupted: Bool
    }

    struct ActiveRamp: Equatable {
        let profileID: String
        let profileName: String
        let curve: RampCurve
        var status: String
        var mode: String
        var writes: Int
    }

    private(set) var active: ActiveRamp?
    private(set) var history: [RunSummary] = []
    var lastRun: RunSummary? { history.first }
    /// R15 M6: a ramp armed for exactly one cycle. Cleared when that cycle ends, dropped when a
    /// Faceoff round starts or when it expires. Nil = nothing armed.
    private(set) var oneCycleArm: OneCycleRampArm?
    /// Bumped when a built-in ramp preset is armed or disarmed (the armed record lives in defaults).
    var armRevision = 0

    /// Owner switch (Heat screen). Off = cycles run on the device's own profile only.
    var enabled: Bool {
        didSet { defaults.set(enabled, forKey: Self.enabledKey) }
    }

    @ObservationIgnored private let device: DeviceStore
    @ObservationIgnored private let profiles: ProfileStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var driver: RampCycleDriver?
    @ObservationIgnored private var deviceKey: String?
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var runID = 0
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var pendingEnd: RecordedCycle.EndReason?
    @ObservationIgnored private var token: UUID?
    /// The tick in flight; Stop ramp waits for it before clearing (N1 B8).
    @ObservationIgnored private var stepTask: Task<Void, Never>?
    /// The session the ramp was armed on. A reconnect (even one that resumes the cycle record,
    /// N1 B6) ends the ramp as "interrupted"; the device finishes its base cycle.
    @ObservationIgnored private var rampSession: ObjectIdentifier?
    /// True while the running ramp came from a one-cycle arm, so ending it clears the arm.
    @ObservationIgnored private var consumedArm = false

    private static let enabledKey = "terpy.ramp.enabled"
    private static let oneCycleKey = "terpy.ramp.oneCycleArm"
    private static func memoryKey(_ device: String) -> String { "terpy.ramp.memory." + device }

    init(device: DeviceStore, profiles: ProfileStore, defaults: UserDefaults = .standard) {
        self.device = device
        self.profiles = profiles
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.oneCycleKey),
           let arm = try? JSONDecoder().decode(OneCycleRampArm.self, from: data) {
            oneCycleArm = arm.isExpired() ? nil : arm
        }
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        token = device.heat.subscribe { [weak self] e in self?.handle(e) }
    }

    // MARK: What would run

    /// The library profile with a ramp bound to `slot` on this device, if any.
    func rampProfile(slot: Int) -> Profile? {
        guard let p = profiles.boundProfile(slot: slot), p.ramp != nil else { return nil }
        return p
    }

    /// The ramp the next cycle on the active slot would run.
    var nextRamp: Profile? { enabled ? rampProfile(slot: device.activeProfileID) : nil }

    // MARK: Heat events

    private func handle(_ e: HeatCycleEvent) {
        switch e {
        case .started: begin()
        case .ready, .updated: step()
        case .ended(let r): end(r.endReason)
        case .emergencyStop: end(.emergencyStop)
        }
    }

    private func begin() {
        guard enabled, driver == nil, !starting, let session = device.session, let key = device.profileDeviceKey else { return }
        // R15 M6: a one-cycle arm runs once and clears; a Faceoff round drops it so it can't leak.
        let decision = OneCycleArmPolicy.decide(arm: oneCycleArm, now: Date(),
                                                isFaceoff: device.heat.cycle?.source == .faceoff || device.faceoffRoundActive,
                                                slot: device.activeProfileID)
        var run: (id: String, name: String, curve: RampCurve)?
        var fromArm = false
        switch decision {
        case .run(let arm):
            run = (arm.profileID, arm.profileName, arm.curve)
            fromArm = true
        case .dropFaceoff:
            clearOneCycleArm(log: "one-cycle arm dropped: a Faceoff round started")
        case .dropExpired:
            clearOneCycleArm(log: "one-cycle arm expired before a cycle started")
        case .waitForSlot, .none:
            break
        }
        if run == nil, let profile = nextRamp, let ramp = profile.ramp {
            run = (profile.id, profile.name, ramp)
        }
        guard let run else { return }
        // Immutable copies for the Task: Swift 6 refuses a captured `var` in concurrently-executing code.
        let runIDValue = run.id
        let runName = run.name
        let runCurve = run.curve
        let runFromArm = fromArm
        starting = true
        runID += 1
        let id = runID
        let cycleStartedAt = device.heat.cycle?.startedAt
        Task { [weak self] in
            // The cycle's own starting target, read once before the first write (base for offsets).
            let baseC = try? await session.readTargetC()
            let stopping = await session.stopRequested
            guard let self else { return }
            self.starting = false
            // N1 B7: re-check after the await — still the same session, still heating (cooldown
            // counts as "running" for the dial but not here), still the cycle that started. N1 S4:
            // never arm on a cycle the owner has asked to stop.
            guard id == self.runID, !stopping, self.device.session === session,
                  self.device.dashboard.operatingState?.isHeating ?? false,
                  self.device.heat.cycle?.startedAt == cycleStartedAt else { return }
            let memory = self.loadMemory(key)
            var config = RampEngineConfig()
            config.deviceBoostDeltaF = self.device.heat.boostDeltaF
            self.driver = RampCycleDriver(profileId: runIDValue, profileName: runName, source: .curve(runCurve),
                                          sessionTargetF: baseC.map(Temperature.cToF),
                                          limits: self.profiles.limits, config: config, memory: memory)
            self.deviceKey = key
            self.rampSession = ObjectIdentifier(session)
            self.startedAt = Date()
            self.pendingEnd = nil
            self.consumedArm = runFromArm
            self.active = ActiveRamp(profileID: runIDValue, profileName: runName, curve: runCurve,
                                     status: "Waiting for Ready", mode: memory.preferredMode.rawValue, writes: 0)
            let suffix = runFromArm ? " (one cycle)" : ""
            self.device.log.connectionEvent("ramp armed: \(runName)\(suffix) (mode \(memory.preferredMode.rawValue)\(memory.safeMode ? ", safe pacing" : ""))")
        }
    }

    private func step() {
        guard let d = driver, !inFlight, let session = device.session else { return }
        if rampSession != ObjectIdentifier(session) { end(.linkLost); return }
        inFlight = true
        let id = runID
        let dash = device.dashboard
        let heating = (dash.operatingState?.isHeating ?? false) || dash.phase == .preheat || dash.phase == .active || dash.phase == .ready
        let preheating = dash.phase == .preheat
        let sink = makeSink(session)
        stepTask = Task { [weak self] in
            var dd = d
            // N1 S4: the owner pressed Stop — no more target writes on this cycle.
            if await session.stopRequested {
                guard let self, id == self.runID else { return }
                self.inFlight = false
                if let r = self.pendingEnd { self.end(r) }
                return
            }
            await dd.tick(heating: heating, preheating: preheating, elapsedS: dash.elapsedS, totalS: dash.totalS,
                          nowS: session.now, sink: sink)
            guard let self, id == self.runID else { return }
            self.driver = dd
            self.inFlight = false
            self.refreshActive()
            if let reason = self.pendingEnd { self.end(reason) }
            else if dd.status.isTerminal { self.finish() }
        }
    }

    private func end(_ reason: RecordedCycle.EndReason) {
        guard let current = driver else { return }
        if inFlight { pendingEnd = reason; return }
        pendingEnd = nil
        if reason == .linkLost || device.session == nil {
            var d = current
            d.linkLost(atS: device.session?.now ?? 0)
            device.log.connectionEvent("ramp interrupted: \(d.profileName) (link lost; the device finishes its base cycle)")
            driver = d
            finish()
            return
        }
        guard let session = device.session else { return }
        inFlight = true
        let id = runID
        let sink = makeSink(session)
        let emergency = reason == .emergencyStop
        Task { [weak self] in
            var d = current
            if emergency { await d.cancel(atS: session.now, sink: sink) }
            else { await d.tick(heating: false, preheating: false, elapsedS: nil, totalS: nil, nowS: session.now, sink: sink) }
            guard let self, id == self.runID else { return }
            self.inFlight = false
            self.driver = d
            self.finish()
        }
    }

    /// Owner tapped "Stop ramp": the session continues on the device's own target.
    /// N1 B8: waits for a tick in flight (its write lands first), then always clears the boost
    /// offset and reads it back, so `/p/app/tmpo` can't stay on for the rest of the cycle.
    func cancel() {
        guard let d = driver, let session = device.session else { return }
        runID += 1   // drop any tick in flight's result
        let id = runID
        inFlight = true
        let prior = stepTask
        let sink = makeSink(session)
        let log = device.log
        Task { [weak self] in
            await prior?.value
            var dd = d
            await dd.cancel(atS: session.now, sink: sink)
            if d.mode == .boostOffset || dd.mode == .boostOffset {
                for attempt in 1...2 {
                    try? await sink.writeBoostOffset(0)
                    if let back = await sink.readBoostOffsetF(), abs(back) < 0.5 { break }
                    log.connectionEvent("ramp stop: boost offset still set after clear (attempt \(attempt))")
                }
            }
            guard let self, id == self.runID else { return }
            self.inFlight = false
            self.driver = dd
            self.finish()
        }
    }

    private func finish() {
        guard let d = driver else { return }
        if let key = deviceKey { saveMemory(d.memory, key) }
        let summary = RunSummary(profileName: d.profileName, startedAt: startedAt, outcome: Self.describe(d.status),
                                 mode: d.mode.rawValue, writes: d.writes, interrupted: d.interrupted)
        history.insert(summary, at: 0)
        if history.count > 20 { history.removeLast(history.count - 20) }
        for line in d.engine.log.suffix(40) {
            device.log.connectionEvent("ramp t=\(String(format: "%.1f", line.atS)) \(line.message)")
        }
        device.log.connectionEvent("ramp ended: \(d.profileName) · \(summary.outcome) · \(d.writes) writes")
        driver = nil
        active = nil
        inFlight = false
        pendingEnd = nil
        runID += 1
        if consumedArm {
            consumedArm = false
            clearOneCycleArm(log: "one-cycle arm cleared after its cycle")
        }
    }

    private func refreshActive() {
        guard let d = driver, var a = active else { return }
        a.status = Self.describe(d.status)
        a.mode = d.mode.rawValue
        a.writes = d.writes
        active = a
    }

    private func makeSink(_ session: DeviceSession) -> SessionRampSink {
        let device = self.device
        return SessionRampSink(session: session, limits: profiles.limits, boostHook: { try await device.rampBoost() })
    }

    // MARK: One-cycle arm (R15 M6)

    /// Arms `preset` for exactly the next cycle on the active slot. Nothing is written to the device
    /// and no library profile is edited: the curve lives in the arm and is dropped when the cycle ends.
    @discardableResult
    func armForOneCycle(_ preset: RampPreset, intensity: Double) -> Bool {
        guard !device.phase.isRunning, device.profileDeviceKey != nil else { return false }
        let slot = device.activeProfileID
        let chip = device.activeProfile
        let base = profiles.boundProfile(slot: slot)
            ?? Profile(name: chip.name, tempF: Double(chip.tempF), timeS: Double(chip.seconds), createdAt: Date())
        let k = RampPreset.clampIntensity(intensity)
        let curve = preset.curve(baseF: base.tempF, durationS: base.timeS, intensity: k, limits: profiles.limits)
        guard curve.isValid else { return false }
        let arm = OneCycleRampArm(profileID: base.id, profileName: base.name, presetID: preset.id,
                                  curve: curve, slot: slot)
        oneCycleArm = arm
        if let data = try? JSONEncoder().encode(arm) { defaults.set(data, forKey: Self.oneCycleKey) }
        armRevision += 1
        device.log.connectionEvent("one-cycle arm set: \(base.name) · clears when the cycle ends")
        return true
    }

    func clearOneCycleArm(log: String? = nil) {
        guard oneCycleArm != nil || defaults.data(forKey: Self.oneCycleKey) != nil else { return }
        oneCycleArm = nil
        defaults.removeObject(forKey: Self.oneCycleKey)
        armRevision += 1
        if let log { device.log.connectionEvent(log) }
    }

    // MARK: Per-device memory

    private func loadMemory(_ key: String) -> RampGovernorMemory {
        guard let data = defaults.data(forKey: Self.memoryKey(key)),
              let m = try? JSONDecoder().decode(RampGovernorMemory.self, from: data) else { return RampGovernorMemory() }
        return m
    }

    private func saveMemory(_ m: RampGovernorMemory, _ key: String) {
        if let data = try? JSONEncoder().encode(m) { defaults.set(data, forKey: Self.memoryKey(key)) }
    }

    /// Settings-style reset (the next ramp probes the live path again at normal pacing).
    /// Returns false (and does nothing) when no device is known yet, so the UI can say so.
    @discardableResult
    func resetMemory() -> Bool {
        guard let key = device.profileDeviceKey else { return false }
        defaults.removeObject(forKey: Self.memoryKey(key))
        return true
    }

    static func describe(_ s: RampStatus) -> String {
        switch s {
        case .waitingForCycle: return "Waiting for Ready"
        case .running(let m):
            switch m {
            case .live: return "Following the curve"
            case .boostOffset: return "Following the curve (offset path)"
            case .none: return "Stopped"
            }
        case .finished: return "Finished with the cycle"
        case .stopped(let r):
            switch r {
            case .linkLost: return "Ramp interrupted (link lost)"
            case .cancelled: return "Stopped by you"
            case .verificationFailed: return "The device didn't follow; ramp stopped, cycle continued"
            case .noTarget: return "No target to ramp from"
            }
        }
    }
}

// MARK: - Built-in ramp presets (Heat tab "Temperature ramps")

extension RampStore {
    struct ArmedPreset: Codable, Equatable {
        var presetID: String
        var intensity: Double
        var profileID: String
    }

    private func armedKey(_ slot: Int) -> String? {
        guard let key = device.profileDeviceKey else { return nil }
        return "terpy.ramp.armedPreset." + key + "." + String(slot)
    }

    /// The built-in ramp preset armed on `slot`, if its profile still carries that ramp.
    func armedPreset(slot: Int) -> ArmedPreset? {
        _ = armRevision
        guard let k = armedKey(slot), let data = defaults.data(forKey: k),
              let a = try? JSONDecoder().decode(ArmedPreset.self, from: data),
              let bound = profiles.boundProfile(slot: slot), bound.id == a.profileID, bound.ramp != nil else { return nil }
        return a
    }

    /// Arms a built-in ramp preset on the active slot: sets the ramp on the library profile bound to
    /// that slot (or a new library profile mirroring the slot's own temp/time, then binds it).
    /// Nothing is written to the device and heat is never started — the ramp runs only inside the
    /// next cycle the owner starts (§12.1), clamped to the device limits.
    @discardableResult
    func arm(_ preset: RampPreset, intensity: Double) -> Profile? {
        guard !device.phase.isRunning, device.profileDeviceKey != nil else { return nil }
        let slot = device.activeProfileID
        let chip = device.activeProfile
        var p = profiles.boundProfile(slot: slot)
            ?? Profile(name: chip.name, tempF: Double(chip.tempF), timeS: Double(chip.seconds), createdAt: Date())
        let k = RampPreset.clampIntensity(intensity)
        p.ramp = preset.curve(baseF: p.tempF, durationS: p.timeS, intensity: k, limits: profiles.limits)
        let v = profiles.save(p)
        guard v.isValid, let saved = profiles.profile(id: v.profile.id), saved.ramp != nil else { return nil }
        profiles.bind(slot: slot, to: saved.id)
        enabled = true
        if let key = armedKey(slot),
           let data = try? JSONEncoder().encode(ArmedPreset(presetID: preset.id, intensity: k, profileID: saved.id)) {
            defaults.set(data, forKey: key)
        }
        armRevision += 1
        return saved
    }

    /// Forgets the built-in-preset record for `profileID` on every slot. Call it after the profile's
    /// ramp is edited or restored by hand, so "Armed: <preset>" never describes a different curve.
    func clearArmedRecord(forProfile profileID: String) {
        guard device.profileDeviceKey != nil else { return }
        for slot in 0..<profiles.limits.slotCount {
            guard let k = armedKey(slot), let data = defaults.data(forKey: k),
                  let a = try? JSONDecoder().decode(ArmedPreset.self, from: data), a.profileID == profileID else { continue }
            defaults.removeObject(forKey: k)
        }
        armRevision += 1
    }

    /// Removes the ramp from the active slot's profile (the slot itself is untouched).
    func disarm() {
        guard !device.phase.isRunning else { return }
        let slot = device.activeProfileID
        if var p = profiles.boundProfile(slot: slot), p.ramp != nil {
            p.ramp = nil
            profiles.save(p)
        }
        if let key = armedKey(slot) { defaults.removeObject(forKey: key) }
        armRevision += 1
    }
}

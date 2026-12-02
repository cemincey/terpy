import Foundation
import Observation
import TerpyKit
import UIKit

/// The Lighting Studio's state and the only place lighting reaches the device (M6, §7.7; R7).
///
/// Every device change goes through TerpyKit's `LanternService`: it re-reads the lantern, stealth,
/// brightness and timer from the device before each write, writes the colour through a format ladder
/// (CBOR → legacy 8-byte → the device's own profile format), and records every read and write in a
/// ledger the Lights screen and the diagnostics export show. Writes are serialized on one chain so a
/// slider drag can never interleave with a lantern toggle.
///
/// Picking a colour or look writes the lantern (debounced). Whether the device *kept* it is a separate
/// fact: `colorTruth` says confirmed (the device read it back), sent-but-unconfirmed, or unknown.
///
/// No host-timed animation (§7.7): moods run on the device. The only timers are the edit debounce
/// (one write per settled change) and the sunset fade's 30 s steps. Nothing here starts heat and
/// nothing writes `/p/app/mc`; lighting writes during a cycle are limited to per-phase lighting.
@MainActor
@Observable
final class LightingStore {

    enum EditorKind: String, CaseIterable, Sendable {
        case still, mood
        var label: String { self == .still ? "Still" : "Mood" }
    }

    /// The state of the last lantern write, for the hero's "applying / confirmed / failed" line.
    enum ApplyState: Equatable {
        case idle
        case applying
        case confirmed
        case sentUnconfirmed
        case failed(String)
    }

    /// What the big colour display can honestly claim.
    enum ColorTruth: Equatable {
        /// The device reported (or read back) this colour.
        case confirmed
        /// We sent it and the device accepted it, but it can't be read back.
        case sentUnconfirmed
        /// Nothing known about the lantern colour.
        case unknown
    }

    struct SunsetRun: Equatable {
        var startedAt: Date
        var minutes: Int
        var startPercent: Int
        var currentPercent: Int
        var endsAt: Date { startedAt.addingTimeInterval(Double(minutes) * 60) }
    }

    // MARK: Editor

    var kind: EditorKind = .still { didSet { kindChanged() } }
    var colors: [LightColor] = LightingLook.ember.colors { didSet { editorChanged() } }
    var selectedColor = 0
    var mood: LightingMood = .disco { didSet { moodChanged(from: oldValue) } }
    /// 0…1 (shown as %).
    var tempo: Double = 0.5 { didSet { editorChanged() } }
    var density: Double = 2 { didSet { editorChanged() } }
    var inhaleReactive = false { didSet { editorChanged() } }
    var legacyMode: LegacyLanternMode = .staticColor { didSet { editorChanged() } }
    private(set) var lookID: String? = LightingLook.ember.id

    // MARK: Device-facing state

    private(set) var brightness: Double = 70
    private(set) var lantern = LanternStealthState()
    /// nil until the device has answered; false when it can't be read.
    private(set) var lanternReadable: Bool?
    var autoOffMinutes = 120 { didSet { defaults.set(autoOffMinutes, forKey: Key.autoOff) } }
    var sunsetMinutes = 30
    private(set) var sunset: SunsetRun?
    private(set) var sunsetNote: String?
    private(set) var synced = false
    private(set) var busy = false
    /// Plain-language problem from the last action (cleared on the next success).
    var error: String?
    /// Short confirmation for the last action.
    private(set) var note: String?

    // Colour truth (R7): what the device showed vs what we sent.
    private(set) var applyState: ApplyState = .idle
    private(set) var colorTruth: ColorTruth = .unknown
    /// The colours the big display shows: the device's reading or the last send.
    private(set) var shownColors: [LightColor] = []
    private(set) var lastOutcome: LanternOutcome?
    /// Warnings from the last write (stealth turned off, timer refused…).
    private(set) var warnings: [String] = []
    private(set) var selfTest: SelfTestState = .idle

    enum SelfTestState: Equatable {
        case idle, running
        case done(LanternSelfTestReport)
    }

    // MARK: Colours shelf

    private(set) var shelf = ColorShelf()

    // MARK: Phases + presets

    var editingPhase: LightingPhase = .idle
    private(set) var slotLighting: [Int: (enabled: Bool, phases: PhaseLighting)] = [:]
    private(set) var savedPresets: [LightingPreset] = []

    static let autoOffChoices = [15, 30, 60, 120, 240]

    // MARK: Ledger

    let ledger = LightingLedger()
    /// Bumped after every device operation so views re-read the (non-observable) ledger.
    private(set) var ledgerVersion = 0
    var ledgerEntries: [LightingLedgerEntry] { _ = ledgerVersion; return ledger.entries.reversed() }
    func noteLedgerChanged() { ledgerVersion += 1 }

    /// Set at launch: the library profile's `lightingPresetId` for a device slot (nil = none).
    @ObservationIgnored var profilePresetID: ((Int) -> String?)?

    // MARK: Plumbing

    private let device: DeviceStore
    private let persistence: LightingPersistence
    private let defaults: UserDefaults
    private var chain: Task<Void, Never>?
    private var applyTask: Task<Void, Never>?
    private var brightnessTask: Task<Void, Never>?
    private var sunsetTask: Task<Void, Never>?
    private var service: LanternService?
    private var sessionID: ObjectIdentifier?
    private var lastPhase: LightingPhase?
    private var lastSlot: Int?
    private var loadingEffect = false
    private var restorePoint: LanternRestorePoint?
    private var foregroundObserver: NSObjectProtocol?

    private enum Key {
        static let autoOff = "terpy.lighting.autoOffMinutes"
        static let shelf = "terpy.lighting.colorShelf"
        static let memory = "terpy.lighting.formatMemory"
    }

    private static var instance: LightingStore?

    /// One store for the app, bound to the app's `DeviceStore` (see `DeviceStore.lighting`).
    static func shared(for device: DeviceStore) -> LightingStore {
        if let s = instance { return s }
        let shots = ProcessInfo.processInfo.arguments.contains("-screenshotMode")
        let s = LightingStore(device: device, persistence: LightingPersistence(inMemory: shots),
                              defaults: shots ? UserDefaults(suiteName: "terpy.screenshots") ?? .standard : .standard)
        instance = s
        return s
    }

    init(device: DeviceStore, persistence: LightingPersistence, defaults: UserDefaults) {
        self.device = device
        self.persistence = persistence
        self.defaults = defaults
        if let m = defaults.object(forKey: Key.autoOff) as? Int, Self.autoOffChoices.contains(m) { autoOffMinutes = m }
        if let s = defaults.stringArray(forKey: Key.shelf) { shelf = ColorShelf(encodedStrings: s) }
        savedPresets = persistence.presets()
        slotLighting = persistence.slotLighting()
        observeDevice()
        deviceChanged()
        // Re-read the device whenever the app comes back: the lantern may have been changed with the button.
        foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                                    object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    // MARK: Derived

    var capability: LightingCapability { device.lightingCapability }
    var isProxy: Bool { capability == .proxyCBOR }
    var canWrite: Bool { device.lightingSession != nil }
    var heating: Bool { device.phase.isRunning }
    var activeSlot: Int { device.activeProfileID }
    var activeProfileName: String { device.activeProfile.name }
    var deviceLabel: String { device.isDemo ? "Demo Proxy" : device.deviceName }

    /// What the editor currently describes, in the device's capability.
    var currentEffect: LightingEffect {
        let first = colors.first ?? .white
        guard isProxy else { return .legacy(color: first, mode: legacyMode) }
        let cs = Array(colors.prefix(capability.maxColors))
        switch kind {
        case .still: return .solid(colors: cs, inhaleReactive: inhaleReactive)
        case .mood:
            return .mood(MoodSettings(mood: mood, colors: cs, tempo: tempo,
                                      density: mood.isParticle ? density : nil, inhaleReactive: inhaleReactive))
        }
    }

    var phasesEnabled: Bool { slotLighting[activeSlot]?.enabled ?? false }
    var phases: PhaseLighting { slotLighting[activeSlot]?.phases ?? PhaseLighting() }

    /// The colour the editor's selected slot holds.
    var selectedLightColor: LightColor { colors.indices.contains(selectedColor) ? colors[selectedColor] : (colors.first ?? .white) }

    // MARK: Editor actions (every settled change writes the lantern)

    func selectLook(_ look: LightingLook) {
        loadingEffect = true
        colors = Array(look.colors.prefix(capability.maxColors))
        if kind == .mood, colors.count < mood.minimumColors { colors.append(.white) }
        selectedColor = 0
        loadingEffect = false
        lookID = look.id
        editorChanged()
    }

    func setColor(_ c: LightColor, at index: Int) {
        guard colors.indices.contains(index), colors[index] != c else { return }
        colors[index] = c
        lookID = nil
    }

    func addColor() {
        guard colors.count < capability.maxColors else { return }
        colors.append(colors.last ?? .white)
        selectedColor = colors.count - 1
        lookID = nil
    }

    func removeColor(at index: Int) {
        let minimum = kind == .mood ? mood.minimumColors : 1
        guard colors.count > minimum, colors.indices.contains(index) else { return }
        colors.remove(at: index)
        selectedColor = min(selectedColor, colors.count - 1)
        lookID = nil
    }

    func togglePinned(_ c: LightColor) {
        shelf.setPinned(c, !shelf.isPinned(c))
        saveShelf()
    }

    func removeFromShelf(_ c: LightColor) { shelf.remove(c); saveShelf() }

    private func saveShelf() { defaults.set(shelf.encodedStrings, forKey: Key.shelf) }

    /// Loads an effect (from a preset or a phase) into the editor. `apply` writes it to the lantern.
    func load(_ effect: LightingEffect, apply: Bool = true) {
        loadingEffect = true
        switch effect {
        case .off: break
        case .solid(let c, let inhale):
            kind = .still; colors = c.isEmpty ? [.white] : c; inhaleReactive = inhale
        case .mood(let m):
            mood = m.mood; kind = .mood; colors = m.colors; tempo = m.tempo
            density = m.density ?? m.mood.defaultDensity ?? density; inhaleReactive = m.inhaleReactive
        case .legacy(let c, let mode):
            colors = [c]; legacyMode = mode; kind = .still
        }
        selectedColor = 0
        lookID = nil
        loadingEffect = false
        if apply { editorChanged() }
    }

    private func moodChanged(from old: LightingMood) {
        if let range = mood.densityRange, old.densityRange != range { density = mood.defaultDensity ?? range.lowerBound }
        if kind == .mood, colors.count < mood.minimumColors {
            colors.append(colors.first == .white ? LightColor(hex: "#ff8a3d")! : .white)
        }
        editorChanged()
    }

    private func kindChanged() {
        if kind == .mood, !loadingEffect, colors.count < mood.minimumColors {
            colors.append(colors.first == .white ? LightColor(hex: "#ff8a3d")! : .white)
        }
        editorChanged()
    }

    private func editorChanged() {
        guard !loadingEffect else { return }
        note = nil
        scheduleApply()
    }

    // MARK: Writing the lantern (debounced; one write per settled change)

    private func scheduleApply() {
        applyTask?.cancel()
        guard canWrite else { return }
        guard !heating else { note = "Shown on the lantern after the heat cycle."; return }
        applyTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled else { return }
            guard !self.heating else { return }   // a cycle may have started during the debounce
            self.showOnLantern()
        }
    }

    /// Writes the editor's effect to the lantern (turning it on, with the auto-off timer, if off).
    /// `advanceFormat` is the manual retry: try the next colour format after the one that was last used.
    func showOnLantern(advanceFormat: Bool = false) {
        guard canWrite else { error = "Connect your device (or turn on Demo mode) to change its lighting."; return }
        guard !heating else { error = "Wait for the heat cycle to finish before changing the lantern."; return }
        cancelSunset(note: nil)
        let effect = currentEffect
        let req = LanternShowRequest(effect: effect, capability: capability, timeoutSeconds: Double(autoOffMinutes) * 60,
                                     turnOn: true, profileSlot: activeSlot, advanceFormat: advanceFormat)
        applyState = .applying
        error = nil
        if case .solid(let c, _) = effect, c.count == 1 { shelf.use(c[0]); saveShelf() }
        perform { service in
            let o = try await service.show(req)
            self.finish(o)
            self.lantern = await service.readState().state
        } onFailure: { message in self.applyState = .failed(message) }
    }

    private func finish(_ o: LanternOutcome) {
        lastOutcome = o
        warnings = o.warnings
        switch o.confirmation {
        case .confirmed:
            applyState = .confirmed; colorTruth = .confirmed; shownColors = o.colors
            note = "On the lantern" + (o.degraded ? " (first colour only)" : "")
            error = nil
        case .sentUnconfirmed:
            applyState = .sentUnconfirmed; colorTruth = .sentUnconfirmed; shownColors = o.colors
            note = nil; error = nil
        case .failed:
            applyState = .failed(o.failure ?? "The device didn't take the colour.")
        }
    }

    func setLantern(_ on: Bool) {
        cancelSunset(note: nil)
        applyTask?.cancel()
        if on { showOnLantern(); return }
        perform { service in
            let r = try await service.setLanternOff()
            self.lantern = r.state
            self.note = "Lantern off"
        }
    }

    func setStealth(_ on: Bool) {
        cancelSunset(note: nil)
        applyTask?.cancel()
        perform { service in
            let r = try await service.setStealth(on)
            self.lantern = r.state
            self.note = on ? "Stealth on" : "Stealth off"
        }
    }

    /// Slider: shows the value now, writes once it settles. A manual change cancels the sunset fade.
    func setBrightness(_ pct: Double) {
        guard pct.isFinite else { return }
        brightness = min(max((pct / 5).rounded() * 5, 5), 100)
        if sunset != nil { cancelSunset(note: "Sunset fade cancelled: brightness changed by hand.") }
        brightnessTask?.cancel()
        let value = brightness
        brightnessTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            self.writeBrightness(value)
        }
    }

    private func writeBrightness(_ pct: Double) {
        perform { service in
            let written = try await service.setBrightness(percent: pct)
            if self.sunset == nil { self.note = "Brightness \(written)%" }
        }
    }

    // MARK: Test lantern

    func runSelfTest() {
        guard canWrite, !heating, selfTest != .running else { return }
        cancelSunset(note: nil)
        applyTask?.cancel()
        selfTest = .running
        error = nil
        let cap = capability, slot = activeSlot
        enqueue { [weak self] in
            guard let self, let service = self.service else { return }
            let report = await service.selfTest(capability: cap, profileSlot: slot)
            self.selfTest = .done(report)
            await self.syncNow(service)
        }
    }

    func dismissSelfTest() { selfTest = .idle }

    // MARK: Sunset fade (30 s steps; cancelled on disconnect or any manual change)

    func startSunset() {
        guard canWrite, lantern.lanternOn else {
            error = "Turn the lantern on first; the sunset fade dims it, then turns it off."
            return
        }
        cancelSunset(note: nil)
        brightnessTask?.cancel()
        let planner: SunsetFadePlanner
        do { planner = try SunsetFadePlanner(startPercent: brightness, minutes: Double(sunsetMinutes)) } catch {
            self.error = Self.message(error); return
        }
        let start = Date()
        sunset = SunsetRun(startedAt: start, minutes: sunsetMinutes, startPercent: Int(brightness), currentPercent: Int(brightness))
        sunsetNote = nil
        let steps = planner.schedule()
        sunsetTask = Task { [weak self] in
            for step in steps {
                let wait = start.addingTimeInterval(step.offsetSeconds).timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard let self, !Task.isCancelled, self.sunset != nil else { return }
                switch step.action {
                case .brightness(let pct):
                    guard Double(pct) != self.brightness else { continue }
                    self.brightness = Double(pct)
                    self.sunset?.currentPercent = pct
                    self.writeBrightness(Double(pct))
                case .lanternOff:
                    self.perform { service in
                        let r = try await service.setLanternOff()
                        self.lantern = r.state
                    }
                    self.sunset = nil
                    self.sunsetNote = "Sunset fade finished: lantern off."
                }
            }
        }
    }

    func cancelSunset(note: String?) {
        guard sunset != nil || sunsetTask != nil else { return }
        sunsetTask?.cancel()
        sunsetTask = nil
        if sunset != nil, let note { sunsetNote = note }
        sunset = nil
    }

    // MARK: Per-phase lighting (saved per profile slot)

    func setPhasesEnabled(_ on: Bool) {
        saveSlot(enabled: on, phases: phases)
        if on { applyPhase(device.lightingPhase, from: nil) }
    }

    /// nil = "same as idle" (or, for idle, leave the device alone).
    func setPhaseEffect(_ effect: LightingEffect?, for phase: LightingPhase) {
        var p = phases
        p.effects[phase] = effect
        saveSlot(enabled: phasesEnabled, phases: p)
        if phasesEnabled, phase == device.lightingPhase { applyPhase(phase, from: nil) }
    }

    private func saveSlot(enabled: Bool, phases: PhaseLighting) {
        slotLighting[activeSlot] = (enabled, phases)
        do { try persistence.saveSlot(activeSlot, enabled: enabled, phases: phases) }
        catch { self.error = "Couldn't save phase lighting: \(error.localizedDescription)" }
    }

    /// Entering a phase writes that phase's colour (as before). The first phase write of a cycle takes a
    /// restore point; returning to idle puts the lantern back (or applies the idle look the owner chose).
    private func applyPhase(_ phase: LightingPhase, from previous: LightingPhase?) {
        guard phasesEnabled, canWrite, sunset == nil, !lantern.stealthOn else { return }
        let cap = capability
        let configured = phases.adapted(to: cap)
        if phase == .idle, restorePoint != nil, configured.effects[.idle] == nil {
            let point = restorePoint
            restorePoint = nil
            guard let point else { return }
            perform(quiet: true) { service in
                let text = try await service.restore(point)
                self.note = text
            }
            return
        }
        do {
            guard try configured.write(entering: phase, from: previous, capability: cap) != nil,
                  let effect = configured.effect(for: phase) else { return }
            if phase == .idle { restorePoint = nil }
            let needsRestorePoint = phase != .idle && restorePoint == nil
            let req = LanternShowRequest(effect: effect, capability: cap, turnOn: false, profileSlot: activeSlot)
            perform(quiet: true) { service in
                if needsRestorePoint { self.restorePoint = await service.captureRestorePoint() }
                let o = try await service.show(req)
                if o.confirmation == .failed { self.error = o.failure }
            }
        } catch {
            self.error = Self.message(error)
        }
    }

    /// Writes the editor's still colours as the active profile's color (`/u/app/hc/N/colr`). Not mid-cycle.
    func writeProfileColor() {
        guard capability.supportsProfileColor else { error = "Profile colors need a Proxy."; return }
        guard !heating else { error = "Wait for the heat cycle to finish before changing the profile color."; return }
        let slot = activeSlot
        do {
            let bytes = try ProxyLightingEncoder.staticColors(Array(colors.prefix(6)))
            guard let path = LightingPaths.profileColor(slot: slot) else { throw LightingError.invalidSlot(slot) }
            let session = device.lightingSession
            perform { service in
                guard let session else { return }
                let r = try await session.applyLighting([LightingWrite(path: path, value: bytes, truncate: true)], ledger: service.ledger)
                let ok = r.contains { $0.verification == .matched }
                self.note = "Profile \(slot + 1) color saved" + (ok ? " · verified on device" : "")
            }
        } catch {
            self.error = Self.message(error)
        }
    }

    // MARK: Presets

    var builtInPresets: [LightingPreset] { LightingPreset.builtIns }

    func saveCurrentAsPreset(named raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var p = PhaseLighting.uniform(currentEffect)
        if phasesEnabled { for (ph, e) in phases.effects { p.effects[ph] = e } }
        let preset = LightingPreset(id: "user-\(UUID().uuidString)", name: String(name.prefix(32)), phases: p,
                                    brightnessPercent: brightness, stealth: lantern.stealthOn)
        do {
            try persistence.save(preset)
            savedPresets = persistence.presets()
            note = "Saved “\(preset.name)”"
        } catch {
            self.error = "Couldn't save the preset: \(error.localizedDescription)"
        }
    }

    func deletePreset(_ preset: LightingPreset) {
        do {
            try persistence.deletePreset(id: preset.id)
            savedPresets = persistence.presets()
        } catch {
            self.error = "Couldn't delete the preset: \(error.localizedDescription)"
        }
    }

    /// Loads a preset into the editor and (if connected) shows it: brightness, stealth or lantern colour,
    /// and the per-phase set for the active profile when the preset varies by phase.
    func apply(_ preset: LightingPreset) {
        let adapted = preset.phases.adapted(to: capability)
        let distinct = Set(LightingPhase.allCases.compactMap { adapted.effect(for: $0) })
        if distinct.count > 1 { saveSlot(enabled: true, phases: adapted) }
        guard canWrite, !heating else {
            if let idle = adapted.effect(for: .idle) { load(idle, apply: false) }
            note = "Loaded “\(preset.name)”. " + (heating ? "It shows on the lantern after the cycle." : "Connect to show it on the device.")
            return
        }
        if preset.stealth {
            if let idle = adapted.effect(for: .idle) { load(idle, apply: false) }
            if let b = preset.brightnessPercent { setBrightness(b) }
            setStealth(true)
        } else {
            if let b = preset.brightnessPercent { setBrightness(b) }
            if let idle = adapted.effect(for: .idle) { load(idle) } else { showOnLantern() }
        }
        note = "Loaded “\(preset.name)”"
    }

    /// A library profile's `lightingPresetId` was switched to (R7): its preset loads into the studio.
    /// The lantern is only rewritten if it is already on; Terpy never turns it on just for a profile switch.
    private func profileSlotChanged(to slot: Int) {
        guard let id = profilePresetID?(slot), !id.isEmpty else { return }
        guard let preset = LightingPreset.resolve(id: id, saved: savedPresets) else {
            note = "This profile names lighting “\(id)”, which doesn't exist, so nothing changed."
            return
        }
        guard let idle = preset.phases.adapted(to: capability).effect(for: .idle) else { return }
        load(idle, apply: false)
        if canWrite, !heating, lantern.lanternOn {
            let req = LanternShowRequest(effect: currentEffect, capability: capability, turnOn: false, profileSlot: slot)
            perform(quiet: true) { service in
                let o = try await service.show(req)
                self.finish(o)
            }
            note = "Profile lighting “\(preset.name)” is on the lantern"
        } else {
            note = "Profile lighting “\(preset.name)” is loaded. It shows when the lantern is on."
        }
    }

    // MARK: Device observation

    private func observeDevice() {
        withObservationTracking {
            _ = device.lightingSession.map { ObjectIdentifier($0) }
            _ = device.phase
            _ = device.info
            _ = device.activeProfileID
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.deviceChanged()
                self?.observeDevice()
            }
        }
    }

    private func deviceChanged() {
        let sid = device.lightingSession.map { ObjectIdentifier($0) }
        if sid != sessionID {
            if sessionID != nil {
                cancelSunset(note: "Sunset fade stopped: the device disconnected.")
                applyTask?.cancel()
                brightnessTask?.cancel()
            }
            sessionID = sid
            synced = false
            lastPhase = nil
            lastSlot = nil
            restorePoint = nil
            colorTruth = .unknown
            shownColors = []
            applyState = .idle
            if let s = device.lightingSession {
                service = LanternService(session: s, deviceKey: device.sourceLabel, ledger: ledger, memory: loadMemory())
                sync()
            } else {
                service = nil
            }
        }
        let ph = device.lightingPhase
        if ph != lastPhase {
            let prev = lastPhase
            lastPhase = ph
            if sid != nil, prev != nil { applyPhase(ph, from: prev) }
            if ph != .idle { applyTask?.cancel() }
        }
        let slot = device.activeProfileID
        if slot != lastSlot {
            let prev = lastSlot
            lastSlot = slot
            if sid != nil, prev != nil, ph == .idle { profileSlotChanged(to: slot) }
        }
    }

    /// Re-read the device's lighting (on connect, on foreground, when the Lights screen opens).
    func refresh() {
        guard canWrite, !busy, applyState != .applying else { return }
        sync()
    }

    /// "Try again" after an error (N1 U5): a failed colour retries with the next format; anything else
    /// clears the error and reads the device again.
    func retry() {
        error = nil
        switch applyState {
        case .failed, .sentUnconfirmed:
            let advance = applyState == .sentUnconfirmed
            showOnLantern(advanceFormat: advance)
        default:
            sync()
        }
    }

    /// Fresh read of everything the lantern shows so the UI starts truthful.
    private func sync() {
        perform(quiet: true) { service in await self.syncNow(service) }
    }

    private func syncNow(_ service: LanternService) async {
        apply(reading: await service.read())
    }

    private func apply(reading r: LanternReading) {
        lantern = r.state
        lanternReadable = r.lanternOn != nil
        // First read of a session: the picker starts from what the lantern really shows.
        if !synced, let first = r.colors.first {
            loadingEffect = true
            kind = .still
            colors = [first]
            selectedColor = 0
            lookID = nil
            loadingEffect = false
        }
        if let b = r.brightnessPercent { brightness = Double(b) }
        if !r.colors.isEmpty {
            colorTruth = .confirmed
            shownColors = r.colors
        }
        synced = true
        ledgerVersion += 1
    }

    // MARK: Write chain

    /// Runs `op` after every earlier lighting op, only if the same session is still connected.
    private func perform(quiet: Bool = false, _ op: @escaping @MainActor @Sendable (LanternService) async throws -> Void,
                         onFailure: (@MainActor @Sendable (String) -> Void)? = nil) {
        guard device.lightingSession != nil, service != nil else {
            if !quiet { error = "Connect your device (or turn on Demo mode) to change its lighting." }
            return
        }
        if !quiet { error = nil }
        let session = device.lightingSession
        enqueue { [weak self] in
            guard let self, let service = self.service, self.device.lightingSession === session else { return }
            do {
                try await op(service)
            } catch {
                let message = Self.message(error)
                self.error = message
                onFailure?(message)
                // Re-read what the device really shows after a failed change.
                self.apply(reading: await service.read())
            }
        }
    }

    private func enqueue(_ body: @escaping @MainActor @Sendable () async -> Void) {
        let previous = chain
        chain = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            self.busy = true
            await body()
            if let service = self.service { self.saveMemory(await service.memory) }
            self.ledgerVersion += 1
            self.busy = false
        }
    }

    private func loadMemory() -> LanternFormatMemory {
        guard let data = defaults.data(forKey: Key.memory), let m = try? JSONDecoder().decode(LanternFormatMemory.self, from: data) else {
            return LanternFormatMemory()
        }
        return m
    }

    private func saveMemory(_ m: LanternFormatMemory) {
        if let data = try? JSONEncoder().encode(m) { defaults.set(data, forKey: Key.memory) }
    }

    /// Per-device note for the Lights screen: which colour format this device took.
    var rememberedFormat: LanternColorFormat? { loadMemory().colorFormat[device.sourceLabel] }

    static func message(_ error: Error) -> String {
        if let e = error as? LightingIOError { return e.userMessage }
        if let e = error as? TerpyError { return e.userMessage }
        if let e = error as? LightingError {
            switch e {
            case .noColors: return "Pick at least one color."
            case .notEnoughColors(let m, let needed, _): return "\(m.displayName) needs at least \(needed) colors."
            case .notANumber(let what): return "That \(what) value isn't a number."
            case .unsupportedOnDevice(let what): return "This device can't show \(what)."
            case .unreadableBrightnessFormat: return "Terpy doesn't recognise this device's brightness format, so it left it alone."
            case .invalidSlot: return "That profile slot doesn't exist."
            }
        }
        return error.localizedDescription
    }
}

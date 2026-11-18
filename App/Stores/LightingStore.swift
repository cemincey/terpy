import Foundation
import Observation
import TerpyKit

/// The Lighting Studio's state and the only place lighting reaches the device (M6, §7.7).
///
/// Every device change is a TerpyKit plan (`LightingWrite`s from `LanternStealthState`,
/// `LightingBrightness`, `LanternControl`, `PhaseLighting`, `SunsetFadePlanner`) routed through
/// `DeviceSession.applyLighting` — guarded writes, truncate flag from the plan, byte-exact read-back.
/// Writes are serialized on one chain so a slider drag can never interleave with a lantern toggle.
///
/// No host-timed animation (§7.7): moods run on the device. The only timers are the edit debounce
/// (one write per settled change) and the sunset fade's 30 s steps.
@MainActor
@Observable
final class LightingStore {

    enum EditorKind: String, CaseIterable, Sendable {
        case still, mood
        var label: String { self == .still ? "Still" : "Mood" }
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
    /// Mirror editor changes to `/p/app/led/pclr` (Proxy only, not while heating).
    var livePreview = true { didSet { defaults.set(livePreview, forKey: Key.preview) } }

    // MARK: Device-facing state

    private(set) var brightness: Double = 70
    private var brightnessRaw: Data?
    private(set) var lantern = LanternStealthState()
    var autoOffMinutes = 120 { didSet { defaults.set(autoOffMinutes, forKey: Key.autoOff) } }
    var sunsetMinutes = 30
    private(set) var sunset: SunsetRun?
    private(set) var sunsetNote: String?
    private(set) var synced = false
    private(set) var busy = false
    /// Plain-language problem from the last action (cleared on the next success).
    var error: String?
    /// Short confirmation for the last action ("Verified on device").
    private(set) var note: String?

    // MARK: Phases + presets

    var editingPhase: LightingPhase = .idle
    private(set) var slotLighting: [Int: (enabled: Bool, phases: PhaseLighting)] = [:]
    private(set) var savedPresets: [LightingPreset] = []

    static let autoOffChoices = [15, 30, 60, 120, 240]

    // MARK: Plumbing

    private let device: DeviceStore
    private let persistence: LightingPersistence
    private let defaults: UserDefaults
    private var chain: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var brightnessTask: Task<Void, Never>?
    private var sunsetTask: Task<Void, Never>?
    private var sessionID: ObjectIdentifier?
    private var lastPhase: LightingPhase?
    private var loadingEffect = false

    private enum Key {
        static let autoOff = "terpy.lighting.autoOffMinutes", preview = "terpy.lighting.livePreview"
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
        if defaults.object(forKey: Key.preview) != nil { livePreview = defaults.bool(forKey: Key.preview) }
        savedPresets = persistence.presets()
        slotLighting = persistence.slotLighting()
        observeDevice()
        deviceChanged()
    }

    // MARK: Derived

    var capability: LightingCapability { device.lightingCapability }
    var isProxy: Bool { capability == .proxyCBOR }
    var canWrite: Bool { device.lightingSession != nil }
    var heating: Bool { device.phase.isRunning }
    var activeSlot: Int { device.activeProfileID }
    var activeProfileName: String { device.activeProfile.name }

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

    // MARK: Editor actions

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
        guard colors.indices.contains(index) else { return }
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

    /// Loads an effect (from a preset or a phase) into the editor.
    func load(_ effect: LightingEffect) {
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
        editorChanged()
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
        schedulePreview()
    }

    // MARK: Live preview (debounced, one write per settled change)

    private func schedulePreview() {
        previewTask?.cancel()
        guard livePreview, capability.supportsPreview, canWrite, !heating else { return }
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            guard !self.heating else { return }   // a cycle may have started during the debounce (§5.4: looks only write when idle)
            guard let bytes = try? self.capability.encode(self.currentEffect) else { return }
            self.perform(quiet: true) { session in
                try await session.applyLighting([LanternControl.preview(bytes)], verify: false)
            }
        }
    }

    // MARK: Lantern / stealth / brightness

    func setLantern(_ on: Bool) {
        cancelSunset(note: nil)
        if on { showOnLantern() } else {
            var st = lantern
            let writes = st.disableLantern()
            let next = st
            perform { session in
                try await session.applyLighting(writes)
                self.lantern = next
                self.note = "Lantern off"
            }
        }
    }

    /// Writes the editor's effect to the lantern (turning it on, with the auto-off timer, if off).
    func showOnLantern() {
        do {
            guard let bytes = try capability.encode(currentEffect) else { return }
            var st = lantern
            let writes = try st.enableLantern(color: bytes, timeoutSeconds: Double(autoOffMinutes) * 60)
            let next = st
            perform { session in
                let r = try await session.applyLighting(writes)
                self.lantern = next
                self.note = Self.verifiedNote(r, "Lantern on")
            }
        } catch {
            self.error = Self.message(error)
        }
    }

    func setStealth(_ on: Bool) {
        cancelSunset(note: nil)
        var st = lantern
        let writes = on ? st.enableStealth() : st.disableStealth()
        let next = st
        perform { session in
            let r = try await session.applyLighting(writes)
            self.lantern = next
            self.note = Self.verifiedNote(r, on ? "Stealth on" : "Stealth off")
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
        perform { session in
            let cached = self.brightnessRaw
            let raw: Data
            if let cached { raw = cached } else { raw = try await session.readBrightnessRaw() }
            let w = try LightingBrightness.write(current: raw, percent: pct)
            let r = try await session.applyLighting([w])
            self.brightnessRaw = w.value
            if self.sunset == nil { self.note = Self.verifiedNote(r, "Brightness \(Int(pct))%") }
        }
    }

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
                    var st = self.lantern
                    let writes = st.disableLantern()
                    let next = st
                    self.perform { session in
                        try await session.applyLighting(writes)
                        self.lantern = next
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

    private func applyPhase(_ phase: LightingPhase, from previous: LightingPhase?) {
        guard phasesEnabled, canWrite, sunset == nil, !lantern.stealthOn else { return }
        let cap = capability
        do {
            guard let w = try phases.adapted(to: cap).write(entering: phase, from: previous, capability: cap) else { return }
            perform(quiet: true) { session in try await session.applyLighting([w]) }
        } catch {
            self.error = Self.message(error)
        }
    }

    /// Writes the editor's still colors as the active profile's color (`/u/app/hc/N/colr`). Not mid-cycle.
    func writeProfileColor() {
        guard capability.supportsProfileColor else { error = "Profile colors need a Proxy."; return }
        guard !heating else { error = "Wait for the heat cycle to finish before changing the profile color."; return }
        let slot = activeSlot
        do {
            let bytes = try ProxyLightingEncoder.staticColors(Array(colors.prefix(6)))
            guard let path = LightingPaths.profileColor(slot: slot) else { throw LightingError.invalidSlot(slot) }
            perform { session in
                let r = try await session.applyLighting([LightingWrite(path: path, value: bytes, truncate: true)])
                self.note = Self.verifiedNote(r, "Profile \(slot + 1) color saved")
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

    /// Loads a preset into the editor and (if connected) shows it: brightness, stealth or lantern color,
    /// and the per-phase set for the active profile when the preset varies by phase.
    func apply(_ preset: LightingPreset) {
        let adapted = preset.phases.adapted(to: capability)
        if let idle = adapted.effect(for: .idle) { load(idle) }
        let distinct = Set(LightingPhase.allCases.compactMap { adapted.effect(for: $0) })
        if distinct.count > 1 { saveSlot(enabled: true, phases: adapted) }
        guard canWrite else { note = "Loaded “\(preset.name)”. Connect to show it on the device."; return }
        if let b = preset.brightnessPercent { setBrightness(b) }
        if preset.stealth { setStealth(true) } else if lantern.lanternOn { showOnLantern() }
        note = "Loaded “\(preset.name)”"
    }

    // MARK: Device observation

    private func observeDevice() {
        withObservationTracking {
            _ = device.lightingSession.map { ObjectIdentifier($0) }
            _ = device.phase
            _ = device.info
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
                previewTask?.cancel()
                brightnessTask?.cancel()
            }
            sessionID = sid
            synced = false
            lastPhase = nil
            brightnessRaw = nil
            if sid != nil { sync() }
        }
        let ph = device.lightingPhase
        if ph != lastPhase {
            let prev = lastPhase
            lastPhase = ph
            if sid != nil, prev != nil { applyPhase(ph, from: prev) }
            if ph != .idle { previewTask?.cancel() }
        }
    }

    /// "Try again" after an error (N1 U5): clear it and read the device's lighting state again.
    func retry() {
        error = nil
        sync()
    }

    /// On connect: read brightness and the lantern/stealth state so the UI starts truthful.
    private func sync() {
        perform(quiet: true) { session in
            if let raw = try? await session.readBrightnessRaw(), let b = LightingBrightness.read(raw) {
                self.brightnessRaw = raw
                self.brightness = Double(LightingBrightness.percent(fromByte: b))
            }
            self.lantern = await session.readLanternStealth()
            self.synced = true
        }
    }

    // MARK: Write chain

    /// Runs `op` after every earlier lighting op, only if the same session is still connected.
    private func perform(quiet: Bool = false, _ op: @escaping @MainActor @Sendable (DeviceSession) async throws -> Void) {
        guard let session = device.lightingSession else {
            if !quiet { error = "Connect your device (or turn on Demo mode) to change its lighting." }
            return
        }
        if !quiet { error = nil }
        let previous = chain
        chain = Task { [weak self] in
            await previous?.value
            guard let self, self.device.lightingSession === session else { return }
            self.busy = true
            defer { self.busy = false }
            do {
                try await op(session)
            } catch {
                self.error = Self.message(error)
                // Re-read what the device really shows after a failed change.
                self.lantern = await session.readLanternStealth()
                self.brightnessRaw = nil
            }
        }
    }

    private static func verifiedNote(_ results: [LightingWriteResult], _ what: String) -> String {
        let checked = results.filter { $0.verification == .matched }.count
        return checked > 0 ? "\(what) · verified on device" : what
    }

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

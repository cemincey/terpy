import Foundation
import Observation
import SwiftUI
import UIKit
import TerpyKit

/// M9 coordinator (§4, §7.11): watches `DeviceStore` (read-only) and drives the widget snapshot,
/// Live Activities, cycle logging, the persistent background log, signing-expiry reminders and the
/// App Intents. Installed once from `TerpyApp.init` (`BackgroundServices.install(model)`).
///
/// Background model (on top of M3's restoration + pending connect):
/// - iOS relaunches Terpy for BLE events (restore identifier `com.terpy.central`); `AppModel.init`
///   re-activates the claimed device, and this class logs the launch and every link change.
/// - When Terpy goes to the background mid-cycle, or a cycle/reconnect starts while backgrounded
///   (woken by the device), it holds a short `beginBackgroundTask` so polling can finish the cycle
///   and log it. iOS caps that at ~30 s; longer cycles continue on BLE wakes. `[UNCONFIRMED]`
/// - Nothing here starts heat (§12.1). Preheat requests only open a confirmation; Stop/Boost reuse
///   `DeviceStore.stopHeat()` / `boost()`.
@MainActor
@Observable
final class BackgroundServices: TerpyIntentHandler {
    static private(set) var shared: BackgroundServices?

    /// Call once from `TerpyApp.init`. Screenshot mode installs an inert instance (no files, no activities).
    static func install(_ model: AppModel) {
        guard shared == nil else { return }
        let services = BackgroundServices(model: model)
        shared = services
        guard !model.screenshotMode else { return }
        TerpyRuntime.handler = services
        // Defer UIKit/ActivityKit work until the app object and run loop are up.
        Task { @MainActor in services.start() }
    }

    // MARK: Observable UI state (Settings section, preheat overlay)

    /// "Preheat in Terpy" asked for a confirmation (Control / Shortcut). Never starts heat by itself.
    var pendingPreheat = false
    private(set) var sessionActivityOn = false
    private(set) var lastCycle: CycleRecord?
    private(set) var started = false

    // MARK: Parts

    let model: AppModel
    let log: BackgroundLog
    let recorder = BackgroundCycleLog()
    let snapshots = SnapshotWriter()
    let activities: LiveActivityController
    let signing = SigningExpiry()

    @ObservationIgnored private var foreground = true
    @ObservationIgnored private var bgTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var lastPhase: DialPhase = .idle
    @ObservationIgnored private var lastLink: LinkStatus = .none
    @ObservationIgnored private var lastBatteryPct: Int?
    /// Last widget palette written (theme changes force a widget reload).
    @ObservationIgnored private var lastWidgetPalette: WidgetPalette?
    /// The root can publish its exact resolved palette, including system appearance changes.
    /// Keys prevent a stale SwiftUI render from masking a subsequent theme/variant setting change.
    @ObservationIgnored private var rootWidgetPalette: WidgetPalette?
    @ObservationIgnored private var rootWidgetTheme: ThemeID?
    @ObservationIgnored private var rootWidgetVariant: String?
    @ObservationIgnored private var rootWidgetAppearance: AppearanceMode?
    @ObservationIgnored private var pendingPreheatAt: Date?
    /// Slot (0-based) a "Start <flavor>" request wants selected before its confirmation shows.
    @ObservationIgnored private var pendingPreheatSlot: Int?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var reminderScheduledOn: Date?
    @ObservationIgnored private var heatToken: UUID?
    /// One-shot flags from M4's heat events, consumed by the next `deviceChanged()`.
    @ObservationIgnored private var heatStartedPending: HeatCycleSnapshot?
    @ObservationIgnored private var heatEndedPending = false
    @ObservationIgnored private var cycleStartedInForeground = true

    private init(model: AppModel) {
        self.model = model
        let log = BackgroundLog()
        self.log = log
        activities = LiveActivityController { message in
            log.note(message, appState: BackgroundServices.appStateLabel)
        }
        lastCycle = recorder.last
        sessionActivityOn = activities.sessionWanted
    }

    static var appStateLabel: String {
        switch UIApplication.shared.applicationState {
        case .active: "fg"
        case .inactive: "inactive"
        case .background: "bg"
        @unknown default: "?"
        }
    }

    private func note(_ message: String) { log.note(message, appState: Self.appStateLabel) }

    // MARK: Start

    private func start() {
        guard !started else { return }
        started = true
        let state = UIApplication.shared.applicationState
        foreground = state != .background
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        note("launch v\(version)\(state == .background ? " in the BACKGROUND (BLE restore / intent wake)" : "") · app group \(AppGroup.resolvedID ?? "missing") · signing \(signing.summary())")

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enteredBackground() }
        })
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.becameActive() }
        })
        observers.append(nc.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.note("will terminate")
                self?.log.flush()
            }
        })

        if foreground { scheduleReminderIfNeeded() }
        if state == .background { beginBackgroundTask("background launch") }
        // M10: cycles come from M4's HeatStore events (source-aware), not phase-stream inference.
        heatToken = model.device.heat.subscribe { [weak self] event in self?.heatEvent(event) }
        model.device.sessions.onRipScore = { [weak self] cycle in self?.ripScoreAttached(cycle) }
        observe()
        deviceChanged()
    }

    // MARK: M4 heat events

    private func heatEvent(_ event: HeatCycleEvent) {
        switch event {
        case .started(let snap):
            heatStartedPending = snap
            cycleStartedInForeground = foreground
            let target = snap.targetF.map { "\(Int($0.rounded()))°F" } ?? "?"
            let source = snap.source?.rawValue ?? "unknown"
            note("cycle started (\(source),\(foreground ? "foreground" : "background")) · \(snap.profileName) → \(target)")
            if !foreground { beginBackgroundTask("cycle") }
            deviceChanged()
        case .ended(let r):
            let rec = recorder.append(r, startedInForeground: cycleStartedInForeground)
            if rec.counted { lastCycle = rec }
            heatEndedPending = true
            note("cycle ended · \(rec.durationS) s · peak \(rec.peakF)°F · boosts \(rec.boosts) · \(r.endReason.rawValue) · \(rec.counted ? "logged" : "too short, not counted")")
            deviceChanged()
        case .emergencyStop(let reason):
            note("EMERGENCY STOP · \(reason.rawValue)")
        case .ready, .updated:
            break   // DeviceStore observation already pushes the live values
        }
    }

    private func ripScoreAttached(_ cycle: RecordedCycle) {
        guard let score = cycle.ripScore else { return }
        let faceoff = FaceoffHub.existing
        recorder.attachRipScore(Int(score.rounded()), cycleID: cycle.id)
        noteRipScore(Int(score.rounded()), rankName: faceoff?.rating.rank.displayName,
                     rating: faceoff.map { Int($0.rating.rating.rounded()) }, attached: true)
    }

    // MARK: Observation of DeviceStore (read-only; DeviceStore is not modified by M9)

    private func observe() {
        withObservationTracking {
            self.readTracked()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.deviceChanged()
                self?.observe()
            }
        }
    }

    /// Touches every value M9 reacts to so `withObservationTracking` registers them.
    private func readTracked() {
        let d = model.device
        _ = d.phase
        _ = d.heaterF
        _ = d.targetF
        _ = d.timeRemaining
        _ = d.boostCount
        _ = d.dashboard
        _ = d.isCharging
        _ = d.link
        _ = d.activeProfile
        _ = d.deviceName
        _ = d.isDemo
        _ = d.source
        _ = model.themeID   // widget palette (v1.1 N2)
        _ = model.themeVariant   // …and its sub-palette (v2 R3)
        _ = model.appearance     // light Albedo must not silently become a dark widget palette
        _ = model.units
    }

    private func deviceChanged() {
        applyPendingPreheatSlot()
        let d = model.device
        let now = Date()
        let connected = d.link.isConnected
        let available = d.source != .none
        if let b = d.dashboard.batteryPct { lastBatteryPct = Int(b.rounded()) }

        if d.link != lastLink {
            note("link: \(lastLink.label) → \(d.link.label)")
            if !foreground, case .connecting = d.link { beginBackgroundTask("reconnect") }
            lastLink = d.link
        }

        // App-started cycles (and device-button cycles while Terpy is open) get a Heat Cycle activity.
        let started = heatStartedPending.map { $0.source == .terpy || foreground } ?? false
        let ended = heatEndedPending
        heatStartedPending = nil
        heatEndedPending = false
        if connected, d.phase != lastPhase {
            note("phase: \(lastPhase.rawValue) → \(d.phase.rawValue) · \(Int(d.heaterF))°F")
            lastPhase = d.phase
        }

        let palette = resolvedWidgetPalette()
        activities.setWidgetPalette(palette)
        activities.deviceChanged(activityState(d, now: now, palette: palette), deviceName: d.deviceName, available: available,
                                 foreground: foreground, cycleStarted: started,
                                 cycleEnded: ended)
        // A theme change alters only the palette, which SnapshotWriter's reload fingerprint doesn't
        // cover, so force the write + timeline reload when it changes.
        let snap = snapshot(d, now: now, available: available, palette: palette)
        let paletteChanged = snap.palette != lastWidgetPalette
        lastWidgetPalette = snap.palette
        snapshots.update(snap, force: paletteChanged)

        // Release the background assertion once the cycle is logged and the link has settled.
        if bgTask != .invalid, !foreground, d.heat.cycle == nil, connected || d.link == .waitingForDevice {
            endBackgroundTask("settled")
        }
    }

    /// Called by the root's `onChange(of: theme.widget, initial: true)`. This is the authoritative
    /// path for system light/dark changes while idle; UIKit resolution below is only a launch fallback.
    func updateWidgetPalette(_ palette: WidgetPalette) {
        guard !model.screenshotMode else { return }
        guard rootWidgetPalette != palette || rootWidgetTheme != model.themeID
            || rootWidgetVariant != model.themeVariant || rootWidgetAppearance != model.appearance else { return }
        rootWidgetPalette = palette
        rootWidgetTheme = model.themeID
        rootWidgetVariant = model.themeVariant
        rootWidgetAppearance = model.appearance
        if started { deviceChanged() }
    }

    /// Preserve the original five themes' dark widget palettes. Plate themes resolve against the
    /// actual app appearance, not ThemeCatalog's deliberately dark cache (Albedo must survive).
    private func resolvedWidgetPalette() -> WidgetPalette {
        if let p = rootWidgetPalette, p.usesPlate,
           rootWidgetTheme == model.themeID, rootWidgetVariant == model.themeVariant,
           rootWidgetAppearance == model.appearance { return p }
        let original = ThemeCatalog.widgetPalette(model.themeID, variant: model.themeVariant)
        guard original.usesPlate else { return original }
        let systemStyle = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: { $0.isKeyWindow })?.traitCollection.userInterfaceStyle
            ?? UITraitCollection.current.userInterfaceStyle
        var context = ThemeContext(dark: model.forcedScheme.map { $0 == .dark } ?? (systemStyle != .light))
        context.variant = model.themeVariant
        return Theme.make(model.themeID, context).widget
    }

    private func activityState(_ d: DeviceStore, now: Date, palette: WidgetPalette) -> TerpyActivityAttributes.ContentState {
        let counting = (d.phase == .active || d.phase == .ready) && d.timeRemaining > 0
        let endsAt = counting
            ? Date(timeIntervalSince1970: now.addingTimeInterval(Double(d.timeRemaining)).timeIntervalSince1970.rounded())
            : nil
        return .init(phase: d.phase.rawValue, tempF: Int(d.heaterF.rounded()), targetF: Int(d.targetF.rounded()),
                     progress: d.progress, endsAt: endsAt, profileName: d.activeProfile.name,
                     profileColorHex: d.activeProfile.colorHex, batteryPct: lastBatteryPct,
                     connected: d.link.isConnected, statusText: d.link.label, boosts: d.boostCount,
                     celsius: model.units == .celsius, palette: palette)
    }

    private func snapshot(_ d: DeviceStore, now: Date, available: Bool, palette: WidgetPalette) -> WidgetSnapshot {
        let status: String
        if !available { status = "No device" }
        else if d.link.isConnected { status = d.phase == .idle ? "Connected" : d.phase.label }
        else { status = d.link.label }
        let shown = recorder.last(demo: d.isDemo)   // N1 B12: no Demo cycles in the real widgets
        let last = shown.map {
            WidgetSnapshot.LastSession(endedAt: $0.endedAt, profileName: $0.profileName, colorHex: $0.colorHex,
                                       peakF: $0.peakF, durationS: $0.durationS, ripScore: $0.ripScore)
        }
        let rip = shown?.ripScore ?? (d.isDemo && d.bestRipScore > 0 ? d.bestRipScore : nil)
        return WidgetSnapshot(updatedAt: now, deviceName: d.deviceName, isDemo: d.isDemo,
                              connected: d.link.isConnected, statusText: status, phase: d.phase.rawValue,
                              batteryPct: lastBatteryPct, charging: d.isCharging, lastSession: last,
                              lastRipScore: rip, rankName: nil, rating: nil,
                              todayCycles: recorder.todayCount(now: now, demo: d.isDemo),
                              palette: palette,
                              celsius: model.units == .celsius)
    }

    // MARK: App lifecycle

    private func enteredBackground() {
        foreground = false
        note("entered background · link \(model.device.link.label) · phase \(model.device.phase.rawValue)")
        if model.device.heat.cycle != nil { beginBackgroundTask("cycle in progress") }
        deviceChanged()
        log.flush()
    }

    private func becameActive() {
        foreground = true
        endBackgroundTask("foreground")
        note("foreground · link \(model.device.link.label)")
        if let req = SnapshotStore.takePendingLaunch() {
            switch req.kind {
            case .preheat: intentRequestPreheat(slot: req.slot)
            case .faceoff: intentOpenFaceoff()
            }
        }
        if let at = pendingPreheatAt, Date().timeIntervalSince(at) > 120 { cancelPreheat() }
        scheduleReminderIfNeeded()
        deviceChanged()
    }

    private func scheduleReminderIfNeeded() {
        let today = Calendar.current.startOfDay(for: Date())
        guard reminderScheduledOn != today else { return }
        reminderScheduledOn = today
        signing.scheduleReminder()
    }

    private func beginBackgroundTask(_ why: String) {
        guard bgTask == .invalid else { return }
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "terpy.\(why)") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask("expired") }
        }
        if bgTask != .invalid {
            note("background time requested (\(why)); ~\(Int(min(UIApplication.shared.backgroundTimeRemaining, 999))) s")
        }
    }

    private func endBackgroundTask(_ why: String) {
        guard bgTask != .invalid else { return }
        note("background time released (\(why))")
        log.flush()
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    // MARK: Settings actions

    func setSessionActivity(_ on: Bool) {
        sessionActivityOn = on
        activities.setSessionWanted(on)
        deviceChanged()
    }

    var liveActivitiesAllowed: Bool { activities.activitiesEnabled }
    var cyclesLogged: Int { recorder.records.count }

    /// Settings → Export background log (flushes first so the share sheet gets the latest lines).
    func exportLogURL() -> URL {
        log.flush()
        return log.url
    }

    // MARK: Hook points for later integrations (see docs/handoff/M9.md)

    /// M7: attach the Rip Score of the cycle that just ended and the current rank. Called by
    /// `SessionStore.onRipScore` once the score is on the stored cycle (`attached: true`).
    func noteRipScore(_ score: Int, rankName: String?, rating: Int?, attached: Bool = false) {
        if !attached { recorder.attachRipScore(score) }
        lastCycle = recorder.last
        snapshots.ripScoreOverride = score
        snapshots.rankName = rankName
        snapshots.rating = rating
        deviceChanged()
    }

    // MARK: TerpyIntentHandler (runs in the app process)

    func intentStopHeat() async -> String {
        note("intent: Stop heat")
        await waitForConnection(seconds: 8)
        let d = model.device
        guard d.session != nil else {
            return "Terpy can't reach your Puffco right now. Press the device button to stop."
        }
        d.stopHeat(source: .liveActivity)   // stop works in any phase; DeviceStore reports failures in actionError
        return d.phase.isRunning ? "Stopping heat." : "Your Puffco isn't heating."
    }

    func intentBoost() async -> String {
        note("intent: Boost")
        let d = model.device
        guard d.link.isConnected, d.phase == .active || d.phase == .ready else {
            return "Boost works while a cycle is heating."
        }
        d.boost()
        return "Boost sent."
    }

    func intentBatteryText() -> String? {
        let d = model.device
        guard d.link.isConnected, let pct = d.dashboard.batteryPct else { return nil }
        return "\(d.deviceName) battery: \(Int(pct.rounded()))%\(d.isCharging ? ", charging" : "")."
    }

    func intentRequestPreheat(slot: Int?) {
        note("intent: Preheat in Terpy\(slot.map { " (slot \($0 + 1))" } ?? "") → confirmation shown")
        pendingPreheat = true
        pendingPreheatAt = Date()
        pendingPreheatSlot = slot
        applyPendingPreheatSlot()
    }

    func intentOpenFaceoff() {
        note("intent: Start a faceoff → 1v1 tab")
        model.selectedTab = .faceoff
    }

    /// Selects the slot a "Start <flavor>" request asked for, once the device is connected and idle
    /// (the app may still be connecting when the intent runs). Selecting a slot starts nothing; the
    /// confirmation sheet shows the resulting profile and heat starts only from its Start tap.
    private func applyPendingPreheatSlot() {
        guard pendingPreheat, let slot = pendingPreheatSlot else { return }
        let d = model.device
        guard d.isConnected, !d.phase.isRunning else { return }
        pendingPreheatSlot = nil
        guard d.activeProfileID != slot, d.profiles.contains(where: { $0.id == slot }) else { return }
        d.selectProfile(slot)
    }

    /// Confirmation sheet's Start button — a direct tap (§12.1), routed through DeviceStore.
    func confirmPreheat() {
        pendingPreheat = false
        pendingPreheatAt = nil
        pendingPreheatSlot = nil
        note("preheat confirmed by tap")
        model.device.startHeat()
    }

    func cancelPreheat() {
        pendingPreheat = false
        pendingPreheatAt = nil
        pendingPreheatSlot = nil
    }

    private func waitForConnection(seconds: Double) async {
        let deadline = Date().addingTimeInterval(seconds)
        while !model.device.link.isConnected, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}

import Foundation
import Observation
import TerpyKit
import UIKit
import UserNotifications

/// Heat-cycle coordinator (M4, §7.3): optimistic Start/Stop with revert, interlock and boost hints,
/// live telemetry for the Heat screen, the session recorder (every cycle, including device-button
/// cycles), reload countdown, multi-dab session timer, emergency-stop toasts + haptics, and the
/// "Ready" / "Cycle done" local notifications while backgrounded.
///
/// It never sends anything to the device. `DeviceStore` feeds it every telemetry tick and tells it
/// about each command it sends; Start is still built only in `DeviceStore.startHeat()` (§12.1).
///
/// ## Heat-cycle API for M9 (Live Activity / widgets)
/// - `cycle`: the running cycle as a `HeatCycleSnapshot` (nil when idle). `@Observable`.
/// - `subscribe(_:)` → token; the handler gets every `HeatCycleEvent` on the main actor, in order:
///   `.started` → `.ready` → `.updated`… → `.ended(RecordedCycle)`, plus `.emergencyStop`.
///   `unsubscribe(_:)` with the token. Stop/Boost from a Live Activity intent go through
///   `DeviceStore.stopHeat()` / `boost()` (never Start without the app's confirmation, §7.11).
@MainActor
@Observable
final class HeatStore {

    struct Toast: Identifiable, Equatable {
        enum Kind: Equatable { case emergency, warning, info, success }
        let id = UUID()
        let kind: Kind
        let title: String
        let message: String
    }

    /// N3 "Ready" moment: the Home dial blooms once per moment (`ReadyBloom`).
    struct ReadyMoment: Equatable {
        let id = UUID()
        let at: Date
    }

    // MARK: Published state

    /// The running cycle (nil when idle). Read this from a Live Activity / widget writer.
    private(set) var cycle: HeatCycleSnapshot?
    /// Live temperature series of the running (or just-finished) cycle, seconds from start.
    private(set) var livePoints: [CyclePoint] = []
    private(set) var liveTargetF: Double?
    /// Normalized draw 0…1 right now.
    private(set) var drawLevel: Double = 0
    /// Live hit time while a pull is in progress (0 when not pulling).
    private(set) var drawSeconds: Double = 0
    /// True while the draw sensor says a pull is happening.
    private(set) var isDrawing = false
    private(set) var liveDrawCount = 0
    /// R12: how many pulls the detector discarded as a stuck sensor, and the last corrected hit.
    var drawDiscardedCount: Int { recorder.drawDiscardedCount }
    var lastDirectPullS: Double { recorder.lastDirectPullS }
    /// R13: the pearl size the direct detector is calibrated for.
    var terpPearls: TerpPearlSize { recorder.terpPearls }
    private(set) var elapsedS: Double?
    /// R7: the link dropped mid-cycle. The cycle stays on screen (the device may still be heating).
    private(set) var linkLostDuringCycle = false
    /// R7: one line per finished cycle (end reason + stop source) for the connection log.
    @ObservationIgnored var logLine: ((String) -> Void)?
    private(set) var toast: Toast?
    /// Why Start is unavailable right now (nil = it can be sent).
    private(set) var startBlockReason: String? = "Not connected."
    /// Why Boost is unavailable right now (nil = it can be sent).
    private(set) var boostBlockReason: String? = "Boost works only while heating."
    private(set) var boostDeltaF: Double?
    private(set) var pendingIntent: OptimisticHeat.Intent?
    private(set) var lastFinished: RecordedCycle?
    private(set) var appActive = true

    /// True when a haptic may play: the owner's switch is on and the app is in front. The banner
    /// host does not depend on this; an emergency still shows when haptics are off.
    var feedbackAllowed: Bool { hapticsOn && appActive }

    /// N3 §4.1 moments. `readyMoment` is set each time the chamber reaches temperature while the
    /// app is active; `recap` is the cycle-complete card (stays until dismissed or the next cycle).
    private(set) var readyMoment: ReadyMoment?
    private(set) var recap: CycleRecap?

    /// Timers beyond the device cycle. Times are `Self.timerNow()`; views tick with a TimelineView.
    private(set) var reload = ReloadCountdown()
    private(set) var multiDab = MultiDabSession()

    var reloadEnabled: Bool {
        didSet { defaults.set(reloadEnabled, forKey: Key.reloadOn); if !reloadEnabled { reload.cancel() } }
    }
    var reloadDurationS: Double {
        didSet {
            let c = ReloadCountdown.clamp(reloadDurationS)
            if c != reloadDurationS { reloadDurationS = c }   // no re-entry: didSet doesn't fire for its own write
            reload.durationS = c
            defaults.set(c, forKey: Key.reloadS)
        }
    }

    /// Display settings mirrored from `AppModel` by the Heat/Home views.
    var useCelsius = false
    var hapticsOn = true
    /// The user's "warn above" cap (§7.10, default 560 °F; Settings wiring is M8). Boost may not pass it.
    var warnLimitF = HeatControlRules.defaultWarnLimitF
    /// The owner's never-exceed cap (Settings → Device, ≤ 590 °F). Profile limits (M5) and the dial clamp to it.
    var neverExceedF = ProfileLimits.absoluteMaxF
    /// Off in screenshot mode.
    var notificationsEnabled = true
    /// M8 Settings → Notifications: which kinds may post ("Heater stopped" always stays on).
    var allowedNotices: Set<HeatNotice.Kind> = [.ready, .cycleDone, .emergencyStop]

    // MARK: Plumbing

    let sessions: SessionStore
    private let defaults: UserDefaults
    @ObservationIgnored private var recorder = CycleRecorder()
    @ObservationIgnored private var optimistic = OptimisticHeat()
    @ObservationIgnored private var planner = HeatNoticePlanner()
    private let notifier = HeatNotifier()
    @ObservationIgnored private var observers: [UUID: @MainActor (HeatCycleEvent) -> Void] = [:]
    @ObservationIgnored private var cycleStartedAt: Date?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var lastContext: CycleContext?
    /// Closes a parked cycle record if no reconnect resumes it in time (N1 B6).
    @ObservationIgnored private var parkTask: Task<Void, Never>?
    @ObservationIgnored private var recapTask: Task<Void, Never>?
    /// Bests from earlier real cycles, for the recap's "new best" line. Demo cycles keep their own
    /// in-memory bests so they never touch the owner's real records.
    @ObservationIgnored private var recapBests = CycleRecapBests()
    @ObservationIgnored private var demoRecapBests = CycleRecapBests()

    /// The recap card's life on screen.
    static let recapSeconds: Double = 8
    /// Shorter cycles (a mis-press) get no recap.
    static let recapMinDurationS: Double = 5

    private enum Key {
        static let reloadOn = "terpy.heat.reloadOn", reloadS = "terpy.heat.reloadS"
        static let recapBests = "terpy.heat.recapBests"
    }

    init(sessions: SessionStore, defaults: UserDefaults = .standard) {
        self.sessions = sessions
        self.defaults = defaults
        reloadEnabled = defaults.bool(forKey: Key.reloadOn)
        let s = defaults.double(forKey: Key.reloadS)
        reloadDurationS = s > 0 ? ReloadCountdown.clamp(s) : 60
        reload = ReloadCountdown(durationS: reloadDurationS)
        if let data = defaults.data(forKey: Key.recapBests),
           let bests = try? JSONDecoder().decode(CycleRecapBests.self, from: data) {
            recapBests = bests
        }
    }

    /// Clock for the reload/session timers (wall time survives backgrounding).
    static func timerNow(_ date: Date = Date()) -> Double { date.timeIntervalSinceReferenceDate }

    // MARK: Event API (M9)

    @discardableResult
    func subscribe(_ handler: @escaping @MainActor (HeatCycleEvent) -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    func unsubscribe(_ token: UUID) { observers.removeValue(forKey: token) }

    private func broadcast(_ e: HeatCycleEvent) {
        for h in observers.values { h(e) }
    }

    // MARK: Fed by DeviceStore

    /// A new connection is up (Demo or device).
    func linkStarted() {
        recorder.linkStarted()
        optimistic = OptimisticHeat()
        pendingIntent = nil
        drawSeconds = 0
        isDrawing = false
    }

    /// Pick the draw detector for this device. Direct 0-1 for the Proxy, adaptive otherwise.
    func setDrawSensorMode(_ mode: DrawSensorMode) {
        recorder.setDrawSensorMode(mode)
        drawLevel = 0
        drawSeconds = 0
        isDrawing = false
        liveDrawCount = 0
    }

    /// Feed a draw reading from the fast sampler. Returns the display level.
    @discardableResult
    func noteDraw(raw: Double, time: Double, live: Bool = true) -> Double {
        let level = recorder.ingestDraw(raw: raw, time: time, live: live)
        if drawLevel != level { drawLevel = level }
        let secs = recorder.drawSeconds
        if drawSeconds != secs { drawSeconds = secs }
        let drawing = recorder.isDrawing
        if isDrawing != drawing { isDrawing = drawing }
        let count = recorder.liveDrawCount
        if liveDrawCount != count { liveDrawCount = count }
        return level
    }

    /// Accessory calibration: change the pearl size the draw detector is tuned for. Read-only for
    /// the device; heat, temperature and time are untouched.
    func setTerpPearls(_ size: TerpPearlSize) {
        recorder.setTerpPearls(size)
    }

    /// R15 M6: the whole chamber (pearl, glass, cap). Detector windows only; heat is untouched.
    var chamberSetup: ChamberSetup { recorder.chamber }

    func setChamber(_ setup: ChamberSetup) {
        recorder.setChamber(setup)
    }

    /// The link went away. A cycle in progress is parked: a reconnect that finds the device still
    /// heating resumes the same record (N1 B6); otherwise it is saved as `linkLost` once the resume
    /// window has passed (or the next link shows it ended).
    func linkEnded() {
        let wasRecording = recorder.isRecording
        recorder.suspend()
        if wasRecording && recorder.hasParkedCycle {
            parkTask?.cancel()
            let window = CycleRecorder.Config().resumeWindowS
            parkTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(window + 1))
                guard !Task.isCancelled, let self else { return }
                if let r = self.recorder.closeParked() { self.finish(r) }
                self.linkLostDuringCycle = false
                self.cycle = nil
                self.elapsedS = nil
            }
        }
        optimistic = OptimisticHeat()
        pendingIntent = nil
        // R7: a cycle that was running stays on screen as "link lost"; the dial and timers keep going.
        if wasRecording || linkLostDuringCycle {
            linkLostDuringCycle = true
        } else {
            cycle = nil
            elapsedS = nil
        }
        drawLevel = 0
        drawSeconds = 0
        isDrawing = false
        startBlockReason = "Not connected."
        boostBlockReason = "Boost works only while heating."
    }

    /// The source changed (Demo ⇄ device, forget): close everything, parked records included.
    func sourceChanged() {
        parkTask?.cancel()
        linkLostDuringCycle = false
        cycle = nil
        elapsedS = nil
        drawLevel = 0
        drawSeconds = 0
        isDrawing = false
        for r in recorder.abandonAll() { finish(r) }
    }

    func setBoostDelta(_ f: Double?) { boostDeltaF = f }

    /// One telemetry tick: `events` from the session's state machine, `dashboard` already updated.
    func ingest(_ sample: TelemetrySample, events: [HeatEvent], dashboard: DashboardState,
                context: CycleContext, sessionNow: Double) {
        lastContext = context
        linkLostDuringCycle = false   // a sample arrived: the link is back

        // 1. Optimistic Start/Stop: confirm from telemetry, or revert after a timeout.
        switch optimistic.observe(state: sample.state, at: sessionNow) {
        case .reverted(_, let reason):
            FeedbackCenter.send(.refused, title: "Didn't take", detail: reason, heat: self)
        case .confirmed, .none: break
        }
        pendingIntent = optimistic.pending?.intent

        // 2. Recorder.
        let finished = recorder.ingest(sample, events: events, context: context)
        let resumed = recorder.resumedLastTick
        if resumed { parkTask?.cancel() }
        if !recorder.hasParkedCycle { parkTask?.cancel() }
        // A resumed record is the same physical cycle: no second "started" / "Ready" toast,
        // notification or Live Activity start.
        let events = resumed ? events.filter {
            switch $0 {
            case .cycleStarted, .reachedTemperature: false
            default: true
            }
        } : events

        // 3. Events → toasts, haptics, timers, broadcasts.
        for e in events {
            switch e {
            case .cycleStarted:
                cycleStartedAt = context.now
                lastFinished = nil
                reload.cancel()
                multiDab.noteCycleStarted(at: Self.timerNow(context.now))
                dismissRecap()
                if recorder.liveSource == .deviceButton {
                    showToast(.info, "Cycle started on the device", "Terpy is recording it. Stop is right here.")
                }
                FeedbackCenter.send(.startConfirmed, heat: self)
            case .reachedTemperature:
                multiDab.noteHoldStarted(at: Self.timerNow(context.now))
                if appActive {
                    showToast(.success, "Ready", "\(context.profile.name) is up to temperature.")
                    readyMoment = ReadyMoment(at: Date())
                }
                FeedbackCenter.send(.ready, heat: self)
            case .emergencyStop(let reason):
                FeedbackCenter.send(.emergencyStop,
                                   detail: "Terpy stopped the heater: \(HeatNoticePlanner.describe(reason)). Check the device.",
                                   heat: self)
                broadcast(.emergencyStop(reason))
            default:
                break
            }
        }

        // 4. Notifications (only while backgrounded; the planner dedupes per cycle).
        if notificationsEnabled {
            for n in planner.notices(for: events, appActive: appActive, profileName: context.profile.name,
                                     useCelsius: useCelsius, finished: finished) where allowedNotices.contains(n.kind) {
                notifier.post(n)
            }
        }

        // 5. Live values.
        drawLevel = recorder.lastDrawLevel
        drawSeconds = recorder.drawSeconds
        isDrawing = recorder.isDrawing
        if recorder.isRecording {
            livePoints = recorder.livePoints
            liveDrawCount = recorder.liveDrawCount
            elapsedS = recorder.elapsed(at: sample.time)
            if let t = dashboard.targetC { liveTargetF = Temperature.cToF(t) }
        } else {
            elapsedS = nil
        }
        startBlockReason = HeatControlRules.startBlockReason(StartConditions(
            state: dashboard.operatingState, lastTempC: dashboard.tempC,
            batteryPct: dashboard.batteryPct, charging: dashboard.charging ?? false))
        boostBlockReason = HeatControlRules.boostBlockReason(
            state: dashboard.operatingState, targetF: dashboard.targetC.map(Temperature.cToF),
            boostDeltaF: boostDeltaF, warnLimitF: warnLimitF)

        let phase = displayPhase(dashboard.phase)
        if recorder.isRecording || phase.isRunning {
            let snap = HeatCycleSnapshot(
                phase: HeatCycleSnapshot.phase(phase), tempF: dashboard.tempC.map(Temperature.cToF),
                targetF: dashboard.targetC.map(Temperature.cToF), progress: dashboard.progress,
                elapsedS: elapsedS, remainingS: dashboard.timeRemainingS, boostCount: dashboard.boostCount,
                drawLevel: drawLevel, profileName: context.profile.name, profileColorHex: context.profile.colorHex,
                startedAt: cycleStartedAt, source: recorder.liveSource, isDemo: context.isDemo, updatedAt: context.now)
            let first = cycle == nil
            cycle = snap
            for e in events {
                if case .cycleStarted = e { broadcast(.started(snap)) }
                if case .reachedTemperature = e { broadcast(.ready(snap)) }
            }
            if !first || !events.isEmpty { broadcast(.updated(snap)) }
        } else {
            cycle = nil
        }

        // 6. A finished cycle: save, timers, broadcast.
        if let finished { finish(finished) }
    }

    private func finish(_ r: RecordedCycle) {
        let r = sessions.save(r)   // as stored (carries a faceoff Rip Score when one was pending)
        lastFinished = r
        logLine?("cycle ended: \(r.endReason.rawValue)\(r.emergencyReason.map { " (\($0))" } ?? "") · stopped by \(r.stopSource?.label ?? "none from Terpy") · \(Int(r.durationS)) s")
        cycleStartedAt = nil
        multiDab.noteCycleEnded(at: Self.timerNow(r.endedAt), counted: r.counted)
        if reloadEnabled { reload.start(at: Self.timerNow()) }
        if r.endReason != .emergencyStop, let why = r.notCountedText, appActive {
            showToast(.info, "Cycle logged", "\(why).")
        }
        showRecap(for: r)
        broadcast(.ended(r))
    }

    // MARK: Cycle recap (N3 §4.1)

    /// Information only: a solo cycle never pays XP or Terps. Neutral wording, no daily totals.
    /// Only while the app is active, and only for a cycle that ran its course or was stopped from
    /// Terpy (not an emergency stop, a lost link or a source change).
    private func showRecap(for r: RecordedCycle) {
        guard appActive, r.endReason == .completed || r.endReason == .stoppedFromTerpy,
              r.durationS >= Self.recapMinDurationS else { return }
        var bests = r.isDemo ? demoRecapBests : recapBests
        // Only steadiness (technique) can be a "new best". "Highest peak" and "Longest time at
        // temperature" are never called out: a hotter or longer cycle is not a better one (v1.1 §7).
        var input = bests
        input.peakTempF = nil
        input.timeAtTempS = nil
        let made = CycleRecap.make(from: r, bests: input)
        bests.absorb(made)
        if r.isDemo {
            demoRecapBests = bests
        } else {
            recapBests = bests
            if let data = try? JSONEncoder().encode(bests) { defaults.set(data, forKey: Key.recapBests) }
        }
        recap = made
        FeedbackCenter.send(.cycleSaved, heat: self)
        // R8: the recap stays until the owner dismisses it or the next cycle ends. The old 8 s
        // auto-dismiss hid the only actionable moment in the app.
        recapTask?.cancel()
        recapTask = nil
    }

    /// One tap on the recap card, or a new cycle starting.
    func dismissRecap() {
        recapTask?.cancel()
        recapTask = nil
        recap = nil
    }

    // MARK: Commands (DeviceStore calls these around each send)

    func willStart(at sessionNow: Double) {
        recorder.noteTerpyStart(at: sessionNow)
        optimistic.begin(.start, at: sessionNow)
        pendingIntent = .start
        FeedbackCenter.send(.startSent, heat: self)
        if notificationsEnabled { Task { await notifier.requestAuthorizationIfNeeded() } }
    }

    func startRefused(_ message: String) {
        _ = optimistic.refused(reason: message)
        pendingIntent = nil
        FeedbackCenter.send(.refused, title: "Start refused", detail: message, heat: self)
    }

    func willStop(at sessionNow: Double, source: StopSource = .other) {
        recorder.noteTerpyStop(at: sessionNow, source: source)
        optimistic.begin(.stop, at: sessionNow)
        pendingIntent = .stop
        FeedbackCenter.send(.stop, heat: self)
    }

    /// Stop tapped while the link is down (N1 S6): it goes out on reconnect.
    func stopQueued() {
        showToast(.emergency, "Reconnecting — Stop is queued",
                  "Terpy sends Stop as soon as the link is back. Press the device button to stop it now.")
        FeedbackCenter.send(.linkLost)
    }

    func stopFailed() {
        _ = optimistic.refused(reason: "")
        pendingIntent = nil
        FeedbackCenter.send(.emergencyStop, title: "Stop didn't reach the device",
                            detail: "Press the device button to stop.", heat: self)
    }

    func boostSent(at sessionNow: Double) {
        recorder.noteBoost(at: sessionNow)
        FeedbackCenter.send(.boost, heat: self)
    }

    func boostRefused(_ message: String) {
        FeedbackCenter.send(.refused, title: "No boost", detail: message, heat: self)
    }

    func setAppActive(_ active: Bool) { appActive = active }

    /// What the dial shows (optimistic while a Start/Stop is pending).
    func displayPhase(_ actual: DashboardState.Phase) -> DashboardState.Phase { optimistic.displayPhase(actual: actual) }

    func endMultiDabSession() { multiDab.end() }
    func cancelReload() { reload.cancel() }

    // MARK: Toasts + haptics

    func showToast(_ kind: Toast.Kind, _ title: String, _ message: String) {
        let t = Toast(kind: kind, title: title, message: message)
        toast = t
        if appActive { UIAccessibility.post(notification: .announcement, argument: "\(title). \(message)") }
        toastTask?.cancel()
        let seconds: Double = kind == .emergency ? 12 : 5
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.toast?.id == t.id else { return }
            self.toast = nil
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }
}

/// Local notifications for heat cycles (§7.3, §7.11). Permission is requested the first time the
/// owner starts heat from Terpy (contextual), never at launch.
@MainActor
final class HeatNotifier {
    private var asked = false

    func requestAuthorizationIfNeeded() async {
        guard !asked else { return }
        asked = true
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func post(_ n: HeatNotice) {
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.body = n.body
        content.sound = .default
        content.threadIdentifier = "terpy.heat"
        let request = UNNotificationRequest(identifier: n.id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}

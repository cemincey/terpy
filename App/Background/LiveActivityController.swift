import ActivityKit
import Foundation

/// Starts, updates and ends Terpy's Live Activities (§4, §7.11).
///
/// Rules:
/// - **Heat Cycle**: requested when a cycle begins while Terpy is in the foreground (iOS only lets
///   apps *start* activities from the foreground). Until M4's cycle-event API is merged, "app-started"
///   means "began while Terpy was foreground" — see docs/handoff/M9.md, Hook points.
/// - **Session** ("Proxy connected"): opt-in from Settings, started in the foreground while
///   connected; then mirrors every cycle, including device-button cycles while Terpy is backgrounded.
///   While a Session activity runs, cycles show in it instead of a second Heat Cycle activity.
/// - **Faceoff**: M7's integration calls `startFaceoff` / `updateFaceoff` / `endFaceoff`.
///
/// Only activity IDs are held; each update looks the activity up and runs off the main actor, so no
/// ActivityKit object crosses isolation domains (Swift 6).
@MainActor
final class LiveActivityController {
    typealias State = TerpyActivityAttributes.ContentState

    private(set) var heatID: String?
    private(set) var sessionID: String?
    private(set) var faceoffID: String?

    /// Set from the same resolved palette used by snapshots, before any activity updates.
    private var widgetPalette: WidgetPalette?

    func setWidgetPalette(_ palette: WidgetPalette) {
        guard widgetPalette != palette else { return }
        widgetPalette = palette
        // Faceoff does not otherwise observe appearance changes. Refresh its current payload too.
        if let id = faceoffID,
           let activity = Activity<FaceoffActivityAttributes>.activities.first(where: { $0.id == id }) {
            updateFaceoff(activity.content.state)
        }
    }

    private var lastPushed: State?
    /// A Heat Cycle activity adopted at launch is kept only if the device turns out to still be
    /// heating; otherwise it's an orphan from a kill mid-cycle and is ended (N1 B11).
    private var adoptedHeatAt: Date?
    /// Connected and idle since… (a reconnect reports idle before its first poll, so one idle
    /// sample isn't proof; a steady 5 s of it is).
    private var adoptedIdleSince: Date?
    static let adoptGraceS: TimeInterval = 45
    private var lastPushAt = Date.distantPast
    private let log: @MainActor (String) -> Void
    private let defaults: UserDefaults

    static let sessionKey = "terpy.sessionActivity"
    /// Local updates are cheap but not free; one per second is plenty for a 200 ms poll.
    static let minUpdateInterval: TimeInterval = 1

    init(defaults: UserDefaults = .standard, log: @escaping @MainActor (String) -> Void) {
        self.defaults = defaults
        self.log = log
        adoptExisting()
    }

    var activitiesEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Settings toggle: keep a Session activity on the Lock Screen while connected.
    var sessionWanted: Bool {
        get { defaults.bool(forKey: Self.sessionKey) }
        set { defaults.set(newValue, forKey: Self.sessionKey) }
    }

    var sessionRunning: Bool { sessionID != nil }
    var heatRunning: Bool { heatID != nil }

    /// Re-attach to activities that survived a relaunch (iOS keeps them; we only lost the IDs).
    private func adoptExisting() {
        for a in Activity<TerpyActivityAttributes>.activities where a.activityState == .active || a.activityState == .stale {
            switch a.attributes.kind {
            case .heatCycle where heatID == nil: heatID = a.id; adoptedHeatAt = Date()
            case .session where sessionID == nil: sessionID = a.id
            default: Self.end(id: a.id, state: nil, after: 0)   // duplicate: tidy up
            }
        }
        // N1 B11: a match never survives a relaunch (matches live in memory), so any Faceoff
        // activity found at launch is an orphan from a kill mid-match.
        for a in Activity<FaceoffActivityAttributes>.activities where a.activityState == .active || a.activityState == .stale {
            Self.endFaceoff(id: a.id, state: nil, immediately: true)
            log("live activity: ended an orphaned faceoff activity")
        }
        faceoffID = nil
        if heatID != nil || sessionID != nil { log("live activity: re-attached (heat \(heatID != nil), session \(sessionID != nil))") }
    }

    /// Drop IDs whose activity the system or the owner ended (swiped away, duration limit).
    private func pruneEnded() {
        let live = Set(Activity<TerpyActivityAttributes>.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }.map(\.id))
        if let id = heatID, !live.contains(id) { heatID = nil; log("live activity: heat cycle ended by the system/owner") }
        if let id = sessionID, !live.contains(id) { sessionID = nil; log("live activity: session ended by the system/owner") }
        if let id = faceoffID, !Activity<FaceoffActivityAttributes>.activities.contains(where: { $0.id == id && $0.activityState == .active }) {
            faceoffID = nil
        }
    }

    // MARK: Heat + Session

    /// Called on every device-state change (BackgroundServices throttles nothing; we do).
    /// - Parameters:
    ///   - cycleStarted: a cycle began on this sample.
    ///   - cycleEnded: the cycle just ended.
    func deviceChanged(_ state: State, deviceName: String, available: Bool, foreground: Bool,
                       cycleStarted: Bool, cycleEnded: Bool) {
        pruneEnded()
        guard available else {
            // Demo off with no device, or the device was forgotten: nothing to show.
            endAll(reason: "no device source")
            return
        }

        // N1 B11: an adopted Heat Cycle activity stays only if a cycle is really running.
        if let at = adoptedHeatAt {
            let idleFor: TimeInterval
            if state.connected, !state.isRunning {
                if adoptedIdleSince == nil { adoptedIdleSince = Date() }
                idleFor = Date().timeIntervalSince(adoptedIdleSince ?? Date())
            } else {
                adoptedIdleSince = nil
                idleFor = 0
            }
            if state.connected, state.isRunning {
                adoptedHeatAt = nil
            } else if idleFor >= 5 || Date().timeIntervalSince(at) > Self.adoptGraceS, let id = heatID {
                Self.end(id: id, state: state, after: 0)
                heatID = nil
                adoptedHeatAt = nil; adoptedIdleSince = nil
                log("live activity: ended an orphaned heat cycle activity (no cycle running)")
            }
        }

        // Session activity: start in the foreground when wanted and connected.
        if sessionWanted, sessionID == nil, foreground, state.connected {
            sessionID = request(kind: .session, deviceName: deviceName, state: state)
        } else if !sessionWanted, let id = sessionID {
            Self.end(id: id, state: state, after: 0)
            sessionID = nil
            log("live activity: session turned off")
        }

        // Heat Cycle activity: an app-started (foreground) cycle without a Session activity.
        if cycleStarted, sessionID == nil, heatID == nil {
            if foreground {
                heatID = request(kind: .heatCycle, deviceName: deviceName, state: state)
            } else {
                // §4 says background starts are refused; try once and log, to confirm on device.
                heatID = request(kind: .heatCycle, deviceName: deviceName, state: state, note: "background start attempt")
            }
        }

        if cycleEnded, let id = heatID {
            Self.end(id: id, state: state, after: 90)
            heatID = nil
            log("live activity: heat cycle ended (dismiss in 90 s)")
        }

        // Push updates (throttled, except on phase/connection changes).
        let changed = state != lastPushed
        let important = state.phase != lastPushed?.phase || state.connected != lastPushed?.connected
            || state.boosts != lastPushed?.boosts || state.palette != lastPushed?.palette
            || state.celsius != lastPushed?.celsius || cycleStarted || cycleEnded
        guard changed, important || Date().timeIntervalSince(lastPushAt) >= Self.minUpdateInterval else { return }
        lastPushed = state
        lastPushAt = Date()
        let stale = Date().addingTimeInterval(state.isRunning ? 30 : 15 * 60)
        for id in [heatID, sessionID].compactMap({ $0 }) {
            Self.update(id: id, state: state, staleDate: stale)
        }
    }

    func setSessionWanted(_ on: Bool) {
        sessionWanted = on
        log("live activity: session \(on ? "on" : "off") (owner)")
    }

    func endAll(reason: String) {
        guard heatID != nil || sessionID != nil else { return }
        for id in [heatID, sessionID].compactMap({ $0 }) { Self.end(id: id, state: nil, after: 0) }
        heatID = nil
        sessionID = nil
        lastPushed = nil
        log("live activity: ended all (\(reason))")
    }

    private func request(kind: TerpyActivityAttributes.Kind, deviceName: String, state: State, note: String? = nil) -> String? {
        guard activitiesEnabled else {
            log("live activity: \(kind.rawValue) not started — Live Activities are off for Terpy in iOS Settings")
            return nil
        }
        do {
            let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(state.isRunning ? 30 : 15 * 60))
            let a = try Activity.request(attributes: TerpyActivityAttributes(kind: kind, deviceName: deviceName),
                                         content: content, pushType: nil)
            log("live activity: \(kind.rawValue) started\(note.map { " (\($0))" } ?? "")")
            lastPushed = state
            lastPushAt = Date()
            return a.id
        } catch {
            log("live activity: \(kind.rawValue) refused\(note.map { " (\($0))" } ?? ""): \(error.localizedDescription)")
            return nil
        }
    }

    nonisolated private static func update(id: String, state: State, staleDate: Date) {
        Task.detached {
            guard let a = Activity<TerpyActivityAttributes>.activities.first(where: { $0.id == id }) else { return }
            await a.update(ActivityContent(state: state, staleDate: staleDate))
        }
    }

    nonisolated private static func end(id: String, state: State?, after seconds: TimeInterval) {
        Task.detached {
            guard let a = Activity<TerpyActivityAttributes>.activities.first(where: { $0.id == id }) else { return }
            let content = state.map { ActivityContent(state: $0, staleDate: nil) }
            await a.end(content, dismissalPolicy: seconds > 0 ? .after(Date().addingTimeInterval(seconds)) : .immediate)
        }
    }

    // MARK: Faceoff (M7 hook)

    func startFaceoff(botName: String, mode: String, botColorHex: UInt32, state: FaceoffActivityAttributes.ContentState) {
        var state = state
        state.palette = widgetPalette ?? SnapshotStore.read()?.palette
        pruneEnded()
        if let id = faceoffID { Self.endFaceoff(id: id, state: nil) }
        guard activitiesEnabled else { return }
        do {
            let a = try Activity.request(
                attributes: FaceoffActivityAttributes(botName: botName, mode: mode, botColorHex: botColorHex),
                content: ActivityContent(state: state, staleDate: nil), pushType: nil)
            faceoffID = a.id
            log("live activity: faceoff started vs \(botName)")
        } catch {
            log("live activity: faceoff refused: \(error.localizedDescription)")
        }
    }

    func updateFaceoff(_ state: FaceoffActivityAttributes.ContentState) {
        var state = state
        state.palette = widgetPalette ?? SnapshotStore.read()?.palette
        guard let id = faceoffID else { return }
        Task.detached { [state] in
            guard let a = Activity<FaceoffActivityAttributes>.activities.first(where: { $0.id == id }) else { return }
            await a.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    func endFaceoff(final state: FaceoffActivityAttributes.ContentState?) {
        guard let id = faceoffID else { return }
        faceoffID = nil
        var final = state
        final?.palette = widgetPalette ?? SnapshotStore.read()?.palette
        Self.endFaceoff(id: id, state: final)
    }

    nonisolated private static func endFaceoff(id: String, state: FaceoffActivityAttributes.ContentState?,
                                               immediately: Bool = false) {
        Task.detached {
            guard let a = Activity<FaceoffActivityAttributes>.activities.first(where: { $0.id == id }) else { return }
            await a.end(state.map { ActivityContent(state: $0, staleDate: nil) },
                        dismissalPolicy: immediately ? .immediate : .after(Date().addingTimeInterval(120)))
        }
    }
}

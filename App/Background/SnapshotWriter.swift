import Foundation
import WidgetKit

/// Writes the widget snapshot (Extensions/Shared/WidgetSnapshot.swift) into the App Group and
/// reloads widget timelines (§5.5). WidgetKit budgets reloads (a few dozen a day), so the file is
/// rewritten whenever its content changes but timelines reload only when something a widget shows
/// changed meaningfully, at most once a minute.
@MainActor
final class SnapshotWriter {
    static let minReloadInterval: TimeInterval = 60
    /// While the app is running it rewrites the snapshot (fresh `updatedAt`) and reloads at least this
    /// often even if nothing changed, so a widget that gates "Connected" / "Heating" on freshness
    /// (`WidgetSnapshot.staleAfter`, 120 s) doesn't call a live, idle app "last seen" minutes ago.
    static let heartbeat: TimeInterval = 90

    private var lastWritten: WidgetSnapshot?
    private var lastFingerprint: String?
    private var lastReload = Date.distantPast
    private var reloadTask: Task<Void, Never>?

    /// False when no App Group container resolved (sideload rewrote/dropped it); widgets then show
    /// their "App Group missing" placeholder and the app carries on.
    var groupAvailable: Bool { AppGroup.isAvailable }

    // Set by BackgroundServices.noteRipScore (M7 → M9 wiring); nil = use the snapshot values.
    var ripScoreOverride: Int?
    var rankName: String?
    var rating: Int?

    func update(_ snapshot: WidgetSnapshot, force: Bool = false) {
        var snap = snapshot
        if let r = ripScoreOverride { snap.lastRipScore = r }
        if let n = rankName { snap.rankName = n }
        if let r = rating { snap.rating = r }

        var comparable = snap
        comparable.updatedAt = lastWritten?.updatedAt ?? snap.updatedAt
        let heartbeatDue = lastWritten.map { snap.updatedAt.timeIntervalSince($0.updatedAt) >= Self.heartbeat } ?? false
        guard force || heartbeatDue || comparable != lastWritten else { return }
        guard groupAvailable, SnapshotStore.write(snap) else { return }
        lastWritten = snap

        let fp = Self.fingerprint(snap)
        guard force || heartbeatDue || fp != lastFingerprint else { return }
        lastFingerprint = fp
        scheduleReload()
    }

    private func scheduleReload() {
        let wait = Self.minReloadInterval - Date().timeIntervalSince(lastReload)
        if wait <= 0 {
            reloadNow()
            return
        }
        guard reloadTask == nil else { return }
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.reloadTask = nil
            self?.reloadNow()
        }
    }

    private func reloadNow() {
        reloadTask?.cancel()
        reloadTask = nil
        lastReload = Date()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// What the widgets visibly depend on (battery in 5 % steps; temperature is not shown).
    private static func fingerprint(_ s: WidgetSnapshot) -> String {
        [s.deviceName, "\(s.isDemo)", "\(s.connected)", s.statusText, s.phase,
         "\((s.batteryPct ?? -5) / 5)", "\(s.charging)", "\(s.celsius ?? false)",
         "\(s.lastSession?.endedAt.timeIntervalSince1970 ?? 0)", "\(s.lastRipScore ?? -1)",
         s.rankName ?? "", "\(s.rating ?? -1)", "\(s.todayCycles)"].joined(separator: "|")
    }
}

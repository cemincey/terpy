import Foundation
import TerpyKit

/// Faceoff's read-mostly window onto the device (M7). Kept out of `DeviceStore.swift` so parallel
/// milestones don't collide. Safety (§12.1): nothing here starts heat; the only write is the
/// owner-confirmed Bot's Rules profile load, which goes through `DeviceSession`'s clamped,
/// read-back-verified slot writes.
extension DeviceStore {

    /// The round engine's view of the current heat state; `nil` while disconnected or unknown,
    /// so the round skips the sample instead of ending.
    var faceoffHeatState: FaceoffHeatState? {
        guard link.isConnected else { return nil }
        return FaceoffHeatState.from(dashboard.heatPhase)
    }

    /// The draw value the dashboard poll read within `maxAge` seconds (the poll runs at 5 Hz while
    /// heating), else one direct read. Live rounds use this, so they add no BLE traffic while heating.
    func faceoffDraw(maxAge: Double = 0.45) async -> Double? {
        if link.isConnected, let raw = latestDrawRaw, let at = latestDrawAt, Date().timeIntervalSince(at) <= maxAge {
            return raw
        }
        return await readFaceoffDraw()
    }

    /// One raw draw-sensor read (`/p/app/led/dif`, decoded ÷4096), or nil if it failed.
    func readFaceoffDraw() async -> Double? {
        guard let session, link.isConnected else { return nil }
        return try? await session.readDraw()
    }

    /// Bot's Rules can write the active slot only when connected and idle. The first-connect
    /// backup is taken on demand by `loadFaceoffProfile`, so this screen never sends the owner
    /// elsewhere for it.
    var canLoadFaceoffPreset: Bool {
        session != nil && link.isConnected && !phase.isRunning
    }

    /// Why Bot's Rules can't load right now (plain language), or nil if it can.
    var faceoffPresetBlocker: String? {
        if session == nil || !link.isConnected { return "Connect your device (or turn on Demo mode) first." }
        if phase.isRunning { return "Wait for the current heat cycle to finish." }
        return nil
    }

    /// Write temperature and time to a profile slot (clamped, verified by read-back). Defaults to the
    /// active slot for a round; a restore passes the slot it is restoring, so it never needs the
    /// owner to change the active profile on another screen.
    func loadFaceoffProfile(tempF: Double, seconds: Double,
                            slot requestedSlot: Int? = nil) async throws -> (slot: Int, tempF: Double, seconds: Double) {
        guard canLoadFaceoffPreset, let session else {
            throw TerpyError.notConnected
        }
        // R14: the backup is this action's own prerequisite, so it is taken here instead of asking
        // the owner to reconnect or visit another screen.
        if !isDemo, backupURL == nil {
            await ensureFirstConnectBackup()
            guard backupURL != nil else {
                throw TerpyError.interlock("the first-connect backup couldn't be saved; nothing was written")
            }
        }
        let slot = requestedSlot ?? activeProfileID
        let limits = HeatLimits()
        let capped = min(limits.clamp(tempF), max(limits.minF, heat.neverExceedF))   // never-exceed (M8)
        let appliedSeconds: Double
        try await session.setProfileTemperature(slot: slot, fahrenheit: capped)
        if timeUnit != nil {
            appliedSeconds = min(max(seconds, 10), 120)
            try await session.setProfileTime(slot: slot, seconds: appliedSeconds)
        } else {
            appliedSeconds = Double(activeProfile.seconds)
        }
        return (slot, capped, appliedSeconds)
    }
}

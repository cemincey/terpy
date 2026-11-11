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

    /// One raw draw-sensor read (`/p/app/led/dif`, decoded ÷4096), or nil if it failed.
    func readFaceoffDraw() async -> Double? {
        guard let session, link.isConnected else { return nil }
        return try? await session.readDraw()
    }

    /// Bot's Rules can write the active slot only when connected, idle, and (on a real device)
    /// after the first-connect backup exists, so the owner's profile can always be restored.
    var canLoadFaceoffPreset: Bool {
        guard session != nil, link.isConnected, !phase.isRunning else { return false }
        return isDemo || backupURL != nil
    }

    /// Why Bot's Rules can't load right now (plain language), or nil if it can.
    var faceoffPresetBlocker: String? {
        if session == nil || !link.isConnected { return "Connect your device (or turn on Demo mode) first." }
        if phase.isRunning { return "Wait for the current heat cycle to finish." }
        if !isDemo && backupURL == nil { return "Terpy needs the first-connect backup before it changes a profile. Reconnect once and try again." }
        return nil
    }

    /// Write temperature and time to the active profile slot (clamped, verified by read-back).
    /// Called only after the owner confirms the Bot's Rules load (or a restore).
    func loadFaceoffProfile(tempF: Double, seconds: Double) async throws -> Int {
        guard canLoadFaceoffPreset, let session else {
            throw TerpyError.notConnected
        }
        let slot = activeProfileID
        let limits = HeatLimits()
        try await session.setProfileTemperature(slot: slot, fahrenheit: limits.clamp(tempF))
        if timeUnit != nil {
            try await session.setProfileTime(slot: slot, seconds: min(max(seconds, 10), 120))
        }
        return slot
    }
}

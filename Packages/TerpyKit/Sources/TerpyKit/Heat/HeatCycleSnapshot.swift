import Foundation

/// The running heat cycle as one small value: what the Heat screen, a Live Activity (M9) or a
/// widget snapshot needs. Produced by the app's `HeatStore` on every telemetry tick.
public struct HeatCycleSnapshot: Codable, Sendable, Equatable {
    public enum Phase: String, Codable, Sendable { case idle, preheat, ready, active, cooldown }

    public var phase: Phase
    public var tempF: Double?
    public var targetF: Double?
    /// 0…1 (preheat fills the first quarter by temperature, active the rest by time).
    public var progress: Double
    public var elapsedS: Double?
    public var remainingS: Int
    public var boostCount: Int
    public var drawLevel: Double
    public var profileName: String
    public var profileColorHex: UInt32?
    /// Wall-clock cycle start (nil when idle).
    public var startedAt: Date?
    public var source: RecordedCycle.Source?
    public var isDemo: Bool
    public var updatedAt: Date

    public init(phase: Phase, tempF: Double?, targetF: Double?, progress: Double, elapsedS: Double?, remainingS: Int,
                boostCount: Int, drawLevel: Double, profileName: String, profileColorHex: UInt32?, startedAt: Date?,
                source: RecordedCycle.Source?, isDemo: Bool, updatedAt: Date) {
        self.phase = phase
        self.tempF = tempF
        self.targetF = targetF
        self.progress = progress
        self.elapsedS = elapsedS
        self.remainingS = remainingS
        self.boostCount = boostCount
        self.drawLevel = drawLevel
        self.profileName = profileName
        self.profileColorHex = profileColorHex
        self.startedAt = startedAt
        self.source = source
        self.isDemo = isDemo
        self.updatedAt = updatedAt
    }

    public var isRunning: Bool { phase != .idle }

    public static func phase(_ p: DashboardState.Phase) -> Phase { Phase(rawValue: p.rawValue) ?? .idle }
}

/// Heat-cycle events the app's `HeatStore` broadcasts (for M9's Live Activity and anything else
/// that reacts to cycles). Delivered on the main actor, in order.
public enum HeatCycleEvent: Sendable, Equatable {
    /// A cycle began (from Terpy or the device button).
    case started(HeatCycleSnapshot)
    /// Preheat finished.
    case ready(HeatCycleSnapshot)
    /// Telemetry tick while a cycle runs (≤ 5 Hz).
    case updated(HeatCycleSnapshot)
    /// The cycle ended; the record has been saved.
    case ended(RecordedCycle)
    /// Terpy stopped the heater on its own (§7.3 emergency stop).
    case emergencyStop(EmergencyReason)
}

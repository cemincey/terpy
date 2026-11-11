import Foundation

/// Heat phase the shell UI draws (dial ring, badges). `DeviceStore` maps TerpyKit's
/// `DashboardState.Phase` onto it (same raw values).
enum DialPhase: String, CaseIterable, Sendable {
    case idle, preheat, ready, active, cooldown

    var label: String {
        switch self {
        case .idle: "Idle"
        case .preheat: "Preheat"
        case .ready: "Ready"
        case .active: "Active"
        case .cooldown: "Cooldown"
        }
    }

    /// Ring segments drawn on the dial (idle has none).
    static let ring: [DialPhase] = [.preheat, .ready, .active, .cooldown]

    var isRunning: Bool { self != .idle }
}

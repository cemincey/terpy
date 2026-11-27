import ActivityKit
import Foundation

// Compiled into BOTH the app and the TerpyWidgets extension (project.yml). The app requests and
// updates these activities; the extension draws them. Field changes must stay Codable-compatible.

/// Heat Cycle and Session Live Activities (§4, §7.11) share one attribute type.
/// - `.heatCycle`: started when a cycle begins while Terpy is in the foreground; ends with the cycle.
/// - `.session`: "Proxy connected", started from Settings in the foreground; then mirrors every
///   cycle (including device-button cycles while Terpy is backgrounded) until it is turned off or
///   the system's duration limit ends it.
struct TerpyActivityAttributes: ActivityAttributes {
    enum Kind: String, Codable, Hashable, Sendable {
        case heatCycle, session
    }

    struct ContentState: Codable, Hashable, Sendable {
        /// `DialPhase` raw value: idle, preheat, ready, active, cooldown.
        var phase: String
        var tempF: Int
        var targetF: Int
        /// 0…1, same as the in-app dial (preheat fills the first quarter).
        var progress: Double
        /// When the active/ready countdown reaches zero (drives a self-updating timer), or nil.
        var endsAt: Date?
        var profileName: String
        var profileColorHex: UInt32
        var batteryPct: Int?
        var connected: Bool
        var statusText: String
        var boosts: Int
        /// The owner's temperature unit. Optional so activities started by an older build still decode
        /// (nil = Fahrenheit, which is what they were drawn in). `tempF` / `targetF` stay °F; the
        /// extension converts for display with `WidgetTemp`.
        var celsius: Bool? = nil
        /// Resolved presentation travels with the activity; no dependence on extension file timing.
        var palette: WidgetPalette? = nil

        var isRunning: Bool { phase != "idle" }

        var phaseLabel: String {
            switch phase {
            case "preheat": "Preheating"
            case "ready": "Ready"
            case "active": "Heating"
            case "cooldown": "Cooling down"
            default: connected ? "Idle" : statusText
            }
        }
    }

    var kind: Kind
    var deviceName: String
}

/// Faceoff round Live Activity (§7.11): round, scores and the bot's line. Driven by M7's
/// integration through `LiveActivityController.startFaceoff / updateFaceoff / endFaceoff`.
struct FaceoffActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var round: Int
        var bestOf: Int
        var playerScore: Int
        var botScore: Int
        /// Short status: "Your rip", "Bot's turn", "You win the round", …
        var status: String
        /// The bot's latest line (original parody text from TerpyKit's personas).
        var botLine: String
        var lastRipScore: Int?
        /// Optional for activities created before R4.
        var palette: WidgetPalette? = nil
    }

    var botName: String
    var mode: String
    var botColorHex: UInt32
}

/// Temperature text for widgets and Live Activities in the owner's unit. Values travel as °F.
enum WidgetTemp {
    static func value(_ f: Int, celsius: Bool?) -> Int {
        celsius == true ? Int((Double(f - 32) * 5 / 9).rounded()) : f
    }

    /// "512°" (no unit letter; used where the unit is shown elsewhere or space is tight).
    static func degrees(_ f: Int, celsius: Bool?) -> String { "\(value(f, celsius: celsius))°" }

    /// "512°F" / "267°C".
    static func full(_ f: Int, celsius: Bool?) -> String { degrees(f, celsius: celsius) + (celsius == true ? "C" : "F") }

    /// Spoken unit for VoiceOver.
    static func unitWord(celsius: Bool?) -> String { celsius == true ? "Celsius" : "Fahrenheit" }
}

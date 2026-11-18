import Foundation

/// One haptic event. The app maps these to Core Haptics events (N3 §4.2).
public struct HapticEvent: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        /// A short tap (`CHHapticEvent.hapticTransient`).
        case transient
        /// A sustained buzz of `durationS` (`CHHapticEvent.hapticContinuous`).
        case continuous
    }

    public var kind: Kind
    /// Seconds from the start of the pattern.
    public var time: Double
    /// Only meaningful for `.continuous`; 0 for transients.
    public var durationS: Double
    /// 0…1.
    public var intensity: Double
    /// 0…1 (soft to crisp).
    public var sharpness: Double

    public init(kind: Kind, time: Double, durationS: Double = 0, intensity: Double, sharpness: Double) {
        self.kind = kind
        self.time = Swift.max(0, time)
        self.durationS = kind == .continuous ? Swift.max(0, durationS) : 0
        self.intensity = Swift.min(Swift.max(intensity, 0), 1)
        self.sharpness = Swift.min(Swift.max(sharpness, 0), 1)
    }

    public static func tap(_ time: Double, _ intensity: Double, _ sharpness: Double) -> HapticEvent {
        HapticEvent(kind: .transient, time: time, intensity: intensity, sharpness: sharpness)
    }

    public static func buzz(_ time: Double, _ durationS: Double, _ intensity: Double, _ sharpness: Double) -> HapticEvent {
        HapticEvent(kind: .continuous, time: time, durationS: durationS, intensity: intensity, sharpness: sharpness)
    }

    public var endTime: Double { time + durationS }
}

/// A named, framework-free haptic pattern. Events are sorted by time; nothing is longer than
/// `maxDurationS`.
public struct HapticPattern: Codable, Sendable, Equatable {
    public var name: String
    public var events: [HapticEvent]

    public static let maxDurationS: Double = 2.0

    public init(name: String, events: [HapticEvent]) {
        self.name = name
        self.events = events.sorted { $0.time < $1.time }
    }

    public var durationS: Double { events.map(\.endTime).max() ?? 0 }

    // MARK: Library

    /// Chamber reached temperature: a firm tap that blooms into a soft settle.
    public static let ready = HapticPattern(name: "ready", events: [
        .tap(0, 0.9, 0.7), .buzz(0.05, 0.25, 0.35, 0.2), .tap(0.32, 0.5, 0.5),
    ])
    /// One tick of the score count-up.
    public static let scoreTick = HapticPattern(name: "scoreTick", events: [.tap(0, 0.4, 0.8)])
    /// Round or match won: three rising taps and a swell.
    public static let win = HapticPattern(name: "win", events: [
        .tap(0, 0.6, 0.6), .tap(0.1, 0.75, 0.7), .tap(0.2, 0.9, 0.8), .buzz(0.25, 0.4, 0.6, 0.3),
    ])
    /// Rank up: a rising swell with a punctuating double tap.
    public static let rankUp = HapticPattern(name: "rankUp", events: [
        .buzz(0, 0.6, 0.5, 0.3), .tap(0.6, 1.0, 0.9), .tap(0.72, 0.8, 0.8), .buzz(0.8, 0.35, 0.4, 0.2),
    ])
    /// Capsule cracks open.
    public static let capsuleOpen = HapticPattern(name: "capsuleOpen", events: [
        .tap(0, 0.5, 0.9), .tap(0.08, 0.6, 0.9), .buzz(0.16, 0.2, 0.45, 0.3), .tap(0.4, 1.0, 0.7),
    ])
    /// A slot reel lands.
    public static let reelStop = HapticPattern(name: "reelStop", events: [.tap(0, 0.8, 0.6), .tap(0.04, 0.4, 0.3)])
    /// Jackpot: a long run of taps under a continuous rumble.
    public static let jackpot = HapticPattern(name: "jackpot", events: {
        var e: [HapticEvent] = [.buzz(0, 1.2, 0.45, 0.3)]
        for i in 0..<8 { e.append(.tap(Double(i) * 0.14, 0.6 + Double(i) * 0.05, 0.8)) }
        e.append(.tap(1.25, 1.0, 1.0))
        return e
    }())

    public static let all: [HapticPattern] = [ready, scoreTick, win, rankUp, capsuleOpen, reelStop, jackpot]
}

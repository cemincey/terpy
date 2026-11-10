// SunsetFade.swift — pure planner for the sunset-fade effect (§7.7, report 03 §A.5 / MinceWare `fi`).
// Brightness ramps from the start level down over 15/30/60 min, one step every 30 s
// (floor 5 %), then the lantern turns off. The caller owns the timer; this only says what to write when.
import Foundation

public enum SunsetFadeAction: Equatable, Sendable {
    case brightness(percent: Int)
    case lanternOff
}

public struct SunsetFadeStep: Equatable, Sendable {
    public var offsetSeconds: Double
    public var action: SunsetFadeAction
}

public struct SunsetFadePlanner: Equatable, Sendable {
    public static let allowedMinutes: [Int] = [15, 30, 60]
    public static let defaultStepSeconds: Double = 30
    public static let floorPercent = 5

    public let startPercent: Double
    public let durationSeconds: Double
    public let stepSeconds: Double

    /// `minutes` is clamped to 1…240 (UI offers 15/30/60); `startPercent` to 5…100; NaN throws.
    public init(startPercent: Double, minutes: Double, stepSeconds: Double = defaultStepSeconds) throws {
        self.startPercent = try LightingMath.checked(startPercent, 5, 100, name: "start brightness")
        self.durationSeconds = try LightingMath.checked(minutes, 1, 240, name: "sunset minutes") * 60
        self.stepSeconds = try LightingMath.checked(stepSeconds, 5, 600, name: "sunset step")
    }

    /// What to do at `elapsed` seconds since the start.
    public func action(atElapsed elapsed: Double) -> SunsetFadeAction {
        let progress = elapsed / durationSeconds
        if progress >= 1 { return .lanternOff }
        let pct = LightingMath.jsRound(startPercent * (1 - max(0, progress)))
        return .brightness(percent: Int(max(Int64(Self.floorPercent), pct)))
    }

    /// Every tick from the first step until the lantern goes off (MinceWare fires at k·step, k ≥ 1).
    public func schedule() -> [SunsetFadeStep] {
        var out: [SunsetFadeStep] = []
        var k = 1.0
        while true {
            let t = k * stepSeconds
            let a = action(atElapsed: t)
            out.append(SunsetFadeStep(offsetSeconds: t, action: a))
            if a == .lanternOff { break }
            k += 1
        }
        return out
    }
}

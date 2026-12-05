import Foundation

/// Every moment the app confirms, refuses or warns about (R9). Screens and stores send one of
/// these; `FeedbackPlanner` decides the haptic, the sound and whether a banner is warranted, and
/// the app has exactly one place that touches `Haptics` / `SoundService` for them.
///
/// Framework-free and pure, so the mapping is tested on Linux/Windows (`R9FeedbackTests`).
public enum FeedbackEvent: Sendable, Equatable {
    /// A control was touched (selection tick).
    case touchDown
    /// A moment in a themed control: a dial step, a slider detent, a primary press.
    case dialStep
    /// A destructive control was touched (firm tap).
    case firmTouch
    /// Hold-to-start progress, 0…1. Four detents; 1 is the commit.
    case holdProgress(Double)
    /// A local edit was saved or an action completed. No banner, no cue.
    case confirmed
    /// The Start request left the app (optimistic preheat).
    case startSent
    /// The device accepted the start.
    case startConfirmed
    /// The chamber reached its target.
    case ready
    /// The owner stopped the cycle.
    case stop
    /// Something other than the owner stopped the heater.
    case emergencyStop
    /// A boost was sent.
    case boost
    /// A command was refused; the caller supplies the reason as the banner detail.
    case refused
    /// The link dropped (the device may still be heating).
    case linkLost
    /// A finished cycle was saved and its recap is up.
    case cycleSaved
    /// A 1v1 round is starting.
    case matchRoundStart
    case matchWin
    case matchLoss
    /// Any other failure.
    case error
}

/// What the hand should feel. Implemented by the app's feedback layer; no UIKit here.
public enum FeedbackHaptic: Sendable, Equatable {
    case none
    case selection
    case tick
    case firm
    case doubleSoft
    case ready
    case thud
    case urgentTriple
    case crispDouble
    case warningDouble
    case urgent
    case softTick
    case threeTicks
    case win
    case loss
}

/// How loud the moment is visually. `nil` = no banner.
public enum FeedbackTone: Sendable, Equatable {
    case info
    case warning
    case emergency
}

/// The complete plan for one event: what to feel, what to hear, what to show.
public struct FeedbackPlan: Sendable, Equatable {
    public var haptic: FeedbackHaptic
    /// Reuse an existing synthesized cue; `nil` = silent.
    public var sound: SoundCue?
    public var tone: FeedbackTone?
    public var title: String?
    public var message: String?

    public init(haptic: FeedbackHaptic, sound: SoundCue? = nil, tone: FeedbackTone? = nil,
                title: String? = nil, message: String? = nil) {
        self.haptic = haptic
        self.sound = sound
        self.tone = tone
        self.title = title
        self.message = message
    }
}

/// The one event → plan table. Kept in TerpyKit so it can be tested without a device or UIKit.
public enum FeedbackPlanner {
    /// Detents for hold-to-start. Keep in step with `HoldToStartButton`'s progress ticks.
    public static let holdDetents = 4

    public static func plan(for event: FeedbackEvent) -> FeedbackPlan {
        switch event {
        case .touchDown:
            return FeedbackPlan(haptic: .selection)

        case .dialStep:
            return FeedbackPlan(haptic: .tick)

        case .firmTouch:
            return FeedbackPlan(haptic: .firm)

        case .confirmed:
            return FeedbackPlan(haptic: .softTick)

        case .holdProgress(let p):
            // A tick on each detent, and a firmer one at the commit. The caller is responsible for
            // only sending the event when the step actually changes.
            let step = Int((min(max(p, 0), 1) * Double(holdDetents)).rounded(.up))
            return FeedbackPlan(haptic: step >= holdDetents ? .firm : .tick)

        case .startSent:
            return FeedbackPlan(haptic: .firm)

        case .startConfirmed:
            return FeedbackPlan(haptic: .doubleSoft)

        case .ready:
            return FeedbackPlan(haptic: .ready, sound: .readyChime)

        case .stop:
            return FeedbackPlan(haptic: .thud)

        case .emergencyStop:
            return FeedbackPlan(haptic: .urgentTriple, tone: .emergency,
                         title: "Heater stopped",
                         message: "The device stopped the cycle. Check it before starting again.")

        case .boost:
            return FeedbackPlan(haptic: .crispDouble)

        case .refused:
            return FeedbackPlan(haptic: .warningDouble, tone: .warning,
                         title: "Not sent",
                         message: "The device did not accept that.")

        case .linkLost:
            return FeedbackPlan(haptic: .urgent, tone: .warning,
                         title: "Link lost",
                         message: "The device may still be heating. Press its button to stop it.")

        case .cycleSaved:
            return FeedbackPlan(haptic: .softTick, sound: .cycleDone)

        case .matchRoundStart:
            return FeedbackPlan(haptic: .threeTicks, sound: .countdownTick)

        case .matchWin:
            return FeedbackPlan(haptic: .win, sound: .matchWin)

        case .matchLoss:
            return FeedbackPlan(haptic: .loss, sound: .roundLoss)

        case .error:
            return FeedbackPlan(haptic: .warningDouble, tone: .warning,
                         title: "Something went wrong",
                         message: "Try again. If it keeps happening, open Diagnostics.")
        }
    }

    /// True when the plan alerts the owner with more than a haptic.
    public static func isBanner(_ plan: FeedbackPlan) -> Bool { plan.tone != nil }
}

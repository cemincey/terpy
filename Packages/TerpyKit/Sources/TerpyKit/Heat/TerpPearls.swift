import Foundation

/// Chamber pearls change the airflow the draw sensor sees.
///
/// A pearl rattles and displaces air, so the 0-1 inhale reading picks up one-sample spikes and
/// short mid-pull dips that a bare chamber does not show. This is an accessory calibration, not a
/// heat setting: it only widens the detector's confirmation and merge windows and slightly lowers
/// the rise a pull needs. It never changes temperature, time or any heat path.
public enum TerpPearlSize: String, Sendable, Equatable, CaseIterable, Codable {
    case none
    case mm3
    case mm4
    case mm5
    case mm6

    public var label: String {
        switch self {
        case .none: "None"
        case .mm3: "3 mm"
        case .mm4: "4 mm"
        case .mm5: "5 mm"
        case .mm6: "6 mm"
        }
    }

    /// Short spoken/label form for the segmented control.
    public var shortLabel: String {
        switch self {
        case .none: "None"
        case .mm3: "3"
        case .mm4: "4"
        case .mm5: "5"
        case .mm6: "6"
        }
    }

    public var isPearl: Bool { self != .none }

    /// A start must hold this long before it can count. Pearls rattle the reading, so the window
    /// grows with the pearl: a one-sample knock is never a pull.
    public var startConfirmS: Double {
        switch self {
        case .none: 0.12
        case .mm3: 0.14
        case .mm4: 0.16
        case .mm5: 0.18
        case .mm6: 0.20
        }
    }

    /// A dip shorter than this is the same rip. Pearl chatter can dip the reading mid-pull; a
    /// longer merge window keeps one rip one pull.
    public var mergeGapS: Double {
        switch self {
        case .none: 0.7
        case .mm3: 0.8
        case .mm4: 0.9
        case .mm5: 1.0
        case .mm6: 1.1
        }
    }

    /// A bigger pearl blocks part of the air path, so a real pull peaks a little lower. The
    /// absolute floor (`minStartLevel`) still rejects the idle wobble.
    public var startRise: Double {
        switch self {
        case .none: 0.10
        case .mm3: 0.09
        case .mm4: 0.08
        case .mm5: 0.08
        case .mm6: 0.07
        }
    }
}

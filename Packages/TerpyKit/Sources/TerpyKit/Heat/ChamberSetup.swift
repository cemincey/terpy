import Foundation

/// R15 M6 "Accessory model": pearls generalize to the whole chamber — pearl, glass and cap. Every
/// choice only moves the draw detector's windows. Heat, temperature, time and every device path are
/// untouched, and each value is clamped so no combination can blind the sensor.
public enum ChamberGlass: String, Codable, Sendable, Equatable, CaseIterable {
    case stock
    case xl
    case dry

    public var label: String {
        switch self {
        case .stock: "Stock glass"
        case .xl: "XL bubbler"
        case .dry: "Dry (no water)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .stock: "Stock"
        case .xl: "XL"
        case .dry: "Dry"
        }
    }

    /// More air volume means a pull takes slightly longer to show.
    var confirmScale: Double {
        switch self {
        case .stock: 1
        case .xl: 1.15
        case .dry: 0.90
        }
    }

    var mergeScale: Double {
        switch self {
        case .stock: 1
        case .xl: 1.10
        case .dry: 0.95
        }
    }

    var riseScale: Double {
        switch self {
        case .stock: 1
        case .xl: 0.95
        case .dry: 1.05
        }
    }
}

public enum ChamberCap: String, Codable, Sendable, Equatable, CaseIterable {
    case stock
    case ball
    case spinner

    public var label: String {
        switch self {
        case .stock: "Stock cap"
        case .ball: "Ball cap"
        case .spinner: "Spinner cap"
        }
    }

    public var shortLabel: String {
        switch self {
        case .stock: "Stock"
        case .ball: "Ball"
        case .spinner: "Spinner"
        }
    }

    /// A looser cap leaks a little air, so the reading moves around more.
    var confirmScale: Double {
        switch self {
        case .stock: 1
        case .ball: 1.05
        case .spinner: 1.12
        }
    }

    var mergeScale: Double {
        switch self {
        case .stock: 1
        case .ball: 1.05
        case .spinner: 1.12
        }
    }

    var riseScale: Double {
        switch self {
        case .stock: 1
        case .ball: 0.98
        case .spinner: 0.94
        }
    }
}

public struct ChamberSetup: Codable, Sendable, Equatable {
    public var pearls: TerpPearlSize
    public var glass: ChamberGlass
    public var cap: ChamberCap

    public init(pearls: TerpPearlSize = .none, glass: ChamberGlass = .stock, cap: ChamberCap = .stock) {
        self.pearls = pearls
        self.glass = glass
        self.cap = cap
    }

    public var isDefault: Bool { pearls == .none && glass == .stock && cap == .stock }

    /// "4 mm pearl · XL bubbler · ball cap"
    public var label: String {
        var parts: [String] = []
        if pearls.isPearl { parts.append("\(pearls.label) pearl") }
        if glass != .stock { parts.append(glass.label.lowercased()) }
        if cap != .stock { parts.append(cap.label.lowercased()) }
        return parts.isEmpty ? "Bare chamber" : parts.joined(separator: " · ")
    }

    /// Every accessory combination lands inside these, so no setup can stop pulls registering.
    public static let confirmRange: ClosedRange<Double> = 0.10...0.40
    public static let mergeRange: ClosedRange<Double> = 0.70...1.60
    public static let riseRange: ClosedRange<Double> = 0.05...0.15

    /// The detector windows this chamber implies, before clamping.
    public var startConfirmS: Double {
        pearls.startConfirmS * glass.confirmScale * cap.confirmScale
    }

    public var mergeGapS: Double {
        pearls.mergeGapS * glass.mergeScale * cap.mergeScale
    }

    public var startRise: Double {
        pearls.startRise * glass.riseScale * cap.riseScale
    }
}

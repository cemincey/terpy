import Foundation

/// A field a device profile slot stores (`/u/app/hc/N/<deviceKey>`, §6.7).
public enum SlotField: String, Sendable, Codable, CaseIterable, CodingKeyRepresentable {
    case name, temp, time, color, boostTemp, boostTime

    /// Path leaf on the device; matches the protocol layer's profile-field names.
    public var deviceKey: String {
        switch self {
        case .name: return "name"
        case .temp: return "temp"
        case .time: return "time"
        case .color: return "colr"
        case .boostTemp: return "btmp"
        case .boostTime: return "btim"
        }
    }

    /// The protocol's required write order (§6.9 "Write profile"): temp → time → name → color → boost.
    public static let writeOrder: [SlotField] = [.temp, .time, .name, .color, .boostTemp, .boostTime]

    /// The read-back rule for a logical write of this field.
    public var verifyRule: SlotVerifyRule {
        switch self {
        case .temp, .boostTemp: return .withinCelsius(0.6)
        case .time, .boostTime: return .withinSeconds(0.5)
        case .name, .color: return .exact
        }
    }
}

/// A logical slot value. Temperatures are °F (the wire is °C; the protocol layer converts).
public enum SlotFieldValue: Sendable, Equatable, Codable {
    case text(String)
    case tempF(Double)
    /// A temperature difference (°F), used for boost temp.
    case tempDeltaF(Double)
    case seconds(Double)
    case bytes([UInt8])
}

/// What a slot holds, decoded.
public struct SlotValues: Sendable, Equatable, Codable {
    public var name: String
    public var tempF: Double
    public var timeS: Double
    public var colorBytes: [UInt8]
    public var boostTempF: Double
    public var boostTimeS: Double

    public init(name: String, tempF: Double, timeS: Double, colorBytes: [UInt8] = [],
                boostTempF: Double = 0, boostTimeS: Double = 0) {
        self.name = name
        self.tempF = tempF
        self.timeS = timeS
        self.colorBytes = colorBytes
        self.boostTempF = boostTempF
        self.boostTimeS = boostTimeS
    }

    public func value(for field: SlotField) -> SlotFieldValue {
        switch field {
        case .name: return .text(name)
        case .temp: return .tempF(tempF)
        case .time: return .seconds(timeS)
        case .color: return .bytes(colorBytes)
        case .boostTemp: return .tempDeltaF(boostTempF)
        case .boostTime: return .seconds(boostTimeS)
        }
    }
}

/// A slot as read from the device: decoded values plus the raw bytes per field (byte-exact backup).
public struct SlotSnapshot: Sendable, Equatable, Codable {
    public let slot: Int
    public let values: SlotValues
    public let raw: [SlotField: [UInt8]]
    public let capturedAt: Date

    public init(slot: Int, values: SlotValues, raw: [SlotField: [UInt8]] = [:], capturedAt: Date = Date(timeIntervalSince1970: 0)) {
        self.slot = slot
        self.values = values
        self.raw = raw
        self.capturedAt = capturedAt
    }
}

/// How a read-back is compared with what was written (§6.9).
public enum SlotVerifyRule: Sendable, Equatable {
    case withinCelsius(Double)
    case withinSeconds(Double)
    case exact

    public func accepts(expected: SlotFieldValue, actual: SlotFieldValue) -> Bool {
        switch (self, expected, actual) {
        case let (.withinCelsius(tol), .tempF(e), .tempF(a)):
            return e.isFinite && a.isFinite && abs(M5Units.fToC(e) - M5Units.fToC(a)) <= tol + 1e-9
        case let (.withinCelsius(tol), .tempDeltaF(e), .tempDeltaF(a)):
            return e.isFinite && a.isFinite && abs(M5Units.deltaFToC(e) - M5Units.deltaFToC(a)) <= tol + 1e-9
        case let (.withinSeconds(tol), .seconds(e), .seconds(a)):
            return e.isFinite && a.isFinite && abs(e - a) <= tol + 1e-9
        case (.exact, _, _):
            return expected == actual
        default:
            return false
        }
    }
}

/// What a step writes: a logical value (encoded by the protocol layer in the detected format) or
/// raw bytes (byte-exact restore of a backup).
public enum SlotWriteValue: Sendable, Equatable {
    case logical(SlotFieldValue)
    case raw([UInt8])
}

public struct SlotWriteStep: Sendable, Equatable {
    public let slot: Int
    public let field: SlotField
    public let value: SlotWriteValue
    public let verify: SlotVerifyRule

    public init(slot: Int, field: SlotField, value: SlotWriteValue, verify: SlotVerifyRule) {
        self.slot = slot
        self.field = field
        self.value = value
        self.verify = verify
    }

    /// The value the read-back must match (raw steps compare raw bytes exactly).
    public var expected: SlotFieldValue {
        switch value {
        case .logical(let v): return v
        case .raw(let b): return .bytes(b)
        }
    }

    public var readsRaw: Bool { if case .raw = value { return true } else { return false } }
}

/// One row of the diff preview: old → new for a field the device stores.
public struct SlotChange: Sendable, Equatable {
    public let slot: Int
    public let field: SlotField
    public let old: SlotFieldValue
    public let new: SlotFieldValue
}

/// Why a slot write cannot run now.
public enum SlotWriteBlocker: Sendable, Equatable {
    case inSession
    case chamberTooHot(chamberF: Double, limitF: Double)
    case chamberTemperatureUnknown
    case slotOutOfRange(Int)
    case invalidProfile([ProfileError])
}

/// Device state the interlocks need (§6.9: not in a session; chamber ≤ 480 °F).
public struct SlotWriteContext: Sendable, Equatable {
    public var isHeating: Bool
    public var chamberF: Double?
    public init(isHeating: Bool, chamberF: Double?) {
        self.isHeating = isHeating
        self.chamberF = chamberF
    }
    public static let idleCool = SlotWriteContext(isHeating: false, chamberF: 80)
}

/// Everything needed to write one slot safely: diff, backup, ordered steps, rollback.
public struct SlotWritePlan: Sendable, Equatable {
    public let slot: Int
    public let profileId: String?
    /// The slot as it was before the write. Persist this before executing (§12.1).
    public let backup: SlotSnapshot
    /// Diff preview rows, in write order. Only fields that actually change.
    public let changes: [SlotChange]
    public let steps: [SlotWriteStep]
    /// Steps that restore `backup` for every changed field (raw bytes when the backup has them).
    public let rollbackSteps: [SlotWriteStep]
    public let adjustments: [ProfileAdjustment]
    public let warnings: [ProfileWarning]
    public let blockers: [SlotWriteBlocker]

    public var isNoOp: Bool { steps.isEmpty }
    public var canExecute: Bool { blockers.isEmpty }
}

public enum SlotSyncPlanner {
    /// Plans writing `profile` into the slot described by `current`.
    /// The profile is validated and clamped first; clamps come back in `adjustments`.
    public static func plan(profile: Profile, current: SlotSnapshot, limits: ProfileLimits = .default,
                            context: SlotWriteContext) -> SlotWritePlan {
        let v = ProfileValidator.validate(profile, limits: limits)
        var target = v.profile.slotValues
        if target.colorBytes.isEmpty { target.colorBytes = current.values.colorBytes } // keep device color
        var blockers = interlocks(slot: current.slot, limits: limits, context: context)
        if !v.isValid { blockers.append(.invalidProfile(v.errors)) }
        return build(slot: current.slot, profileId: profile.id, current: current, target: target,
                     adjustments: v.adjustments, warnings: v.warnings, blockers: blockers)
    }

    /// Plans "restore originals": writes the backup back (raw bytes where available) with verify.
    public static func restorePlan(backup: SlotSnapshot, current: SlotSnapshot, limits: ProfileLimits = .default,
                                   context: SlotWriteContext) -> SlotWritePlan {
        let blockers = interlocks(slot: backup.slot, limits: limits, context: context)
        var changes: [SlotChange] = []
        var steps: [SlotWriteStep] = []
        var rollback: [SlotWriteStep] = []
        for f in SlotField.writeOrder {
            let rawSame = backup.raw[f] != nil && backup.raw[f] == current.raw[f]
            let valueSame = equivalent(f, current.values.value(for: f), backup.values.value(for: f))
            if rawSame || (backup.raw[f] == nil && valueSame) { continue }
            changes.append(SlotChange(slot: backup.slot, field: f, old: current.values.value(for: f), new: backup.values.value(for: f)))
            steps.append(step(slot: backup.slot, field: f, snapshot: backup))
            rollback.append(step(slot: backup.slot, field: f, snapshot: current))
        }
        return SlotWritePlan(slot: backup.slot, profileId: nil, backup: current, changes: changes, steps: steps,
                             rollbackSteps: rollback, adjustments: [], warnings: [], blockers: blockers)
    }

    static func build(slot: Int, profileId: String?, current: SlotSnapshot, target: SlotValues,
                      adjustments: [ProfileAdjustment], warnings: [ProfileWarning],
                      blockers: [SlotWriteBlocker]) -> SlotWritePlan {
        var changes: [SlotChange] = []
        var steps: [SlotWriteStep] = []
        var rollback: [SlotWriteStep] = []
        for f in SlotField.writeOrder {
            let old = current.values.value(for: f), new = target.value(for: f)
            if equivalent(f, old, new) { continue }   // skip: no needless flash writes
            changes.append(SlotChange(slot: slot, field: f, old: old, new: new))
            steps.append(SlotWriteStep(slot: slot, field: f, value: .logical(new), verify: f.verifyRule))
            rollback.append(step(slot: slot, field: f, snapshot: current))
        }
        return SlotWritePlan(slot: slot, profileId: profileId, backup: current, changes: changes, steps: steps,
                             rollbackSteps: rollback, adjustments: adjustments, warnings: warnings, blockers: blockers)
    }

    /// A step restoring `field` from `snapshot`: raw bytes if captured, else the decoded value.
    static func step(slot: Int, field: SlotField, snapshot: SlotSnapshot) -> SlotWriteStep {
        if let raw = snapshot.raw[field] {
            return SlotWriteStep(slot: slot, field: field, value: .raw(raw), verify: .exact)
        }
        return SlotWriteStep(slot: slot, field: field, value: .logical(snapshot.values.value(for: field)), verify: field.verifyRule)
    }

    /// Two values are "the same" for diffing if the read-back rule would accept one as the other.
    static func equivalent(_ f: SlotField, _ a: SlotFieldValue, _ b: SlotFieldValue) -> Bool {
        f.verifyRule.accepts(expected: a, actual: b)
    }

    static func interlocks(slot: Int, limits: ProfileLimits, context: SlotWriteContext) -> [SlotWriteBlocker] {
        var b: [SlotWriteBlocker] = []
        if slot < 0 || slot >= limits.slotCount { b.append(.slotOutOfRange(slot)) }
        if context.isHeating { b.append(.inSession) }
        if let c = context.chamberF, c.isFinite {
            if c > limits.hotChamberF { b.append(.chamberTooHot(chamberF: c, limitF: limits.hotChamberF)) }
        } else {
            b.append(.chamberTemperatureUnknown)
        }
        return b
    }
}

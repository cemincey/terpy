import Foundation

/// Which value a validation note is about.
public enum ProfileValueField: String, Sendable, Codable, CaseIterable {
    case name, temp, time, color, boostTemp, boostTime, ramp
}

/// One value Terpy changed to fit the device, so the UI can show "clamped" (§7.4, §12.1).
public struct ProfileAdjustment: Sendable, Equatable {
    public enum Reason: String, Sendable, Equatable {
        case belowMinimum, aboveMaximum, truncated, boostExceedsMax, snapped, reordered, droppedDuplicate
    }
    public let field: ProfileValueField
    public let reason: Reason
    public let requested: String
    public let applied: String

    public init(field: ProfileValueField, reason: Reason, requested: String, applied: String) {
        self.field = field
        self.reason = reason
        self.requested = requested
        self.applied = applied
    }
}

/// A value Terpy refuses to use at all (NaN, empty name, malformed color …). Blocks device writes.
public struct ProfileError: Sendable, Equatable, CustomStringConvertible {
    public let field: ProfileValueField
    public let message: String
    public var description: String { "\(field.rawValue): \(message)" }
}

/// A legal but noteworthy value (e.g. above the warn temperature — the UI asks to confirm).
public struct ProfileWarning: Sendable, Equatable {
    public let field: ProfileValueField
    public let message: String
}

public struct ProfileValidation: Sendable, Equatable {
    /// The profile with every value clamped into the device limits. Rejected values are replaced by
    /// a safe fallback (the minimum), but `errors` is non-empty so callers must not write it.
    public let profile: Profile
    public let adjustments: [ProfileAdjustment]
    public let warnings: [ProfileWarning]
    public let errors: [ProfileError]

    public var isValid: Bool { errors.isEmpty }
    public var wasClamped: Bool { !adjustments.isEmpty }
    public func adjusted(_ field: ProfileValueField) -> Bool { adjustments.contains { $0.field == field } }
}

public enum ProfileValidator {
    /// Validates and clamps a profile to `limits`. Pure; never throws.
    public static func validate(_ input: Profile, limits: ProfileLimits = .default) -> ProfileValidation {
        var p = input
        var adj: [ProfileAdjustment] = []
        var warn: [ProfileWarning] = []
        var err: [ProfileError] = []

        // Name: ≤ 16 UTF-8 bytes for write, no control characters, not empty.
        let name = ProfileName.sanitizedForWrite(input.name, maxBytes: limits.nameWriteMaxBytes)
        if name.isEmpty {
            err.append(ProfileError(field: .name, message: "Name is empty."))
        } else if name != input.name {
            adj.append(ProfileAdjustment(field: .name, reason: .truncated, requested: input.name, applied: name))
        }
        p.name = name

        // Temperature.
        p.tempF = clampValue(input.tempF, lo: limits.minTempF, hi: limits.maxTempF, field: .temp,
                             unit: "°F", adj: &adj, err: &err)
        if p.tempF > limits.warnTempF {
            warn.append(ProfileWarning(field: .temp, message: "Above the warn temperature (\(fmt(limits.warnTempF)) °F); confirm before use."))
        }

        // Time.
        p.timeS = clampValue(input.timeS, lo: limits.minTimeS, hi: limits.maxTimeS, field: .time,
                             unit: "s", adj: &adj, err: &err)

        // Boost: 0–40 °F, 0–60 s, and target + boost ≤ max.
        var boost = clampValue(input.boostTempF, lo: 0, hi: limits.maxBoostTempF, field: .boostTemp,
                               unit: "°F", adj: &adj, err: &err)
        let boostRoom = Swift.max(0, limits.maxTempF - p.tempF)
        if boost > boostRoom {
            adj.append(ProfileAdjustment(field: .boostTemp, reason: .boostExceedsMax,
                                         requested: fmt(boost) + " °F", applied: fmt(boostRoom) + " °F"))
            boost = boostRoom
        }
        p.boostTempF = boost
        if p.tempF + boost > limits.warnTempF && boost > 0 {
            warn.append(ProfileWarning(field: .boostTemp, message: "Target plus boost is above the warn temperature; the device boost will be refused."))
        }
        p.boostTimeS = clampValue(input.boostTimeS, lo: 0, hi: limits.maxBoostTimeS, field: .boostTime,
                                  unit: "s", adj: &adj, err: &err)

        // Color bytes: empty (leave device color alone), Proxy CBOR map header, or legacy 8 bytes.
        if let msg = colorProblem(input.colorBytes) {
            err.append(ProfileError(field: .color, message: msg))
        }

        // Ramp curve.
        if let ramp = input.ramp {
            let r = ramp.validated(limits: limits)
            p.ramp = r.curve
            adj += r.adjustments
            err += r.errors
        }

        return ProfileValidation(profile: p, adjustments: adj, warnings: warn, errors: err)
    }

    /// nil when the color payload is acceptable.
    public static func colorProblem(_ bytes: [UInt8]) -> String? {
        if bytes.isEmpty { return nil }
        if bytes.count > 255 { return "Color payload is too long (\(bytes.count) bytes)." }
        if (0xA0...0xBF).contains(bytes[0]) { return nil }   // Proxy CBOR map
        if bytes.count == 8 { return nil }                   // legacy 8-byte color
        return "Color bytes are neither a Proxy CBOR map nor an 8-byte legacy color."
    }

    static func clampValue(_ v: Double, lo: Double, hi: Double, field: ProfileValueField, unit: String,
                           adj: inout [ProfileAdjustment], err: inout [ProfileError]) -> Double {
        guard v.isFinite else {
            err.append(ProfileError(field: field, message: "Value is not a number."))
            return lo
        }
        if v < lo {
            adj.append(ProfileAdjustment(field: field, reason: .belowMinimum, requested: fmt(v) + " " + unit, applied: fmt(lo) + " " + unit))
            return lo
        }
        if v > hi {
            adj.append(ProfileAdjustment(field: field, reason: .aboveMaximum, requested: fmt(v) + " " + unit, applied: fmt(hi) + " " + unit))
            return hi
        }
        return v
    }

    static func fmt(_ v: Double) -> String {
        guard v.isFinite, abs(v) < 1e9 else { return String(v) }   // Int(v) would trap
        return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}

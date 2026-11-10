// LanternControl.swift — brightness array, lantern cmd/colr/time, stealth (pure planners).
// Paths and rules: master prompt §6.7/§7.7, report 02 §4, report 03 §A.5.
// Nothing here touches heat: lighting writes never include /p/app/mc (§12.1).
import Foundation

// MARK: - Brightness (/u/app/ui/lbrt)

public enum LightingBrightness {
    /// The device floor and ceiling for the brightness byte (report 02 §4: range 5–255).
    public static let minByte: UInt8 = 5
    public static let maxByte: UInt8 = 255
    /// The official app reads brightness from index [2] of the uint8 array.
    public static let significantIndex = 2

    /// UI percent (5…100) → device byte, `clamp(round(pct/100·255), 5, 255)`. NaN throws.
    public static func byte(fromPercent pct: Double) throws -> UInt8 {
        let p = try LightingMath.checked(pct, 0, 100, name: "brightness")
        return UInt8(max(Int64(minByte), min(Int64(maxByte), LightingMath.jsRound(p / 100 * 255))))
    }

    /// Device byte → UI percent (rounded).
    public static func percent(fromByte b: UInt8) -> Int { Int(LightingMath.jsRound(Double(b) / 255 * 100)) }

    /// Reads the brightness byte from a raw `lbrt` value: index [2] for arrays of ≥3 bytes (official
    /// app), index [0] for the 1-byte single variant. nil for any other length.
    public static func read(_ raw: Data) -> UInt8? {
        let b = [UInt8](raw)
        if b.count >= 3 { return b[significantIndex] }
        if b.count == 1 { return b[0] }
        return nil
    }

    /// Read-modify-write: returns the full array with only the significant byte replaced, so the
    /// other bytes round-trip untouched. Refuses unknown lengths (0 or 2 bytes) rather than guess.
    /// [UNCONFIRMED] on the Proxy: whether other bytes must be mirrored too.
    public static func modified(_ raw: Data, percent: Double) throws -> Data {
        var b = [UInt8](raw)
        let v = try byte(fromPercent: percent)
        if b.count >= 3 { b[significantIndex] = v }
        else if b.count == 1 { b[0] = v }
        else { throw LightingError.unreadableBrightnessFormat(length: b.count) }
        return Data(b)
    }

    /// The write for a brightness change, given the bytes just read. Verify by byte-exact read-back.
    public static func write(current raw: Data, percent: Double) throws -> LightingWrite {
        LightingWrite(path: LightingPaths.brightness, value: try modified(raw, percent: percent), truncate: false)
    }
}

// MARK: - Lantern

public enum LanternTimerEncoding: Equatable, Sendable {
    /// float32 seconds (official current firmware).
    case float32Seconds
    /// uint32 of seconds × scale (MinceWare's `t5` = ×200). [UNCONFIRMED] on the Proxy.
    case uint32Scaled(UInt32)
}

public enum LanternControl {
    /// MinceWare and the official app both set 7200 s on enable; the official max is 86400 s.
    public static let defaultTimeoutSeconds: Double = 7200
    public static let maxTimeoutSeconds: Double = 86400

    public static func command(on: Bool) -> LightingWrite {
        LightingWrite(path: LightingPaths.lanternCommand, value: Data([on ? 1 : 0]), truncate: false)
    }

    /// Encodes the auto-off timer, clamped to 0…86400 s. NaN throws.
    public static func timer(seconds: Double, encoding: LanternTimerEncoding = .float32Seconds) throws -> LightingWrite {
        let s = try LightingMath.checked(seconds, 0, maxTimeoutSeconds, name: "lantern timer")
        var out = Data(count: 4)
        switch encoding {
        case .float32Seconds:
            let bits = Float(s).bitPattern
            for k in 0..<4 { out[k] = UInt8((bits >> UInt32(8 * k)) & 0xFF) }
        case .uint32Scaled(let scale):
            let v = UInt32(clamping: LightingMath.jsRound(s * Double(scale)))
            for k in 0..<4 { out[k] = UInt8((v >> UInt32(8 * k)) & 0xFF) }
        }
        return LightingWrite(path: LightingPaths.lanternTime, value: out, truncate: false)
    }

    /// The lantern color/mood write (always truncate: the value length varies).
    public static func color(_ encoded: Data) -> LightingWrite {
        LightingWrite(path: LightingPaths.lanternColor, value: encoded, truncate: true)
    }

    /// Live preview color for the editor (Proxy only; CBOR, truncate).
    public static func preview(_ encoded: Data) -> LightingWrite {
        LightingWrite(path: LightingPaths.previewColor, value: encoded, truncate: true)
    }
}

// MARK: - Lantern + stealth (mutually exclusive)

/// What the LEDs are doing outside a heat cycle. Stealth and lantern can never both be on.
public struct LanternStealthState: Equatable, Codable, Sendable {
    public private(set) var lanternOn: Bool
    public private(set) var stealthOn: Bool

    public init(lanternOn: Bool = false, stealthOn: Bool = false) {
        // Normalize an impossible state: stealth wins (it is the conservative choice).
        self.lanternOn = stealthOn ? false : lanternOn
        self.stealthOn = stealthOn
    }

    public static func stealthWrite(_ on: Bool) -> LightingWrite {
        LightingWrite(path: LightingPaths.stealth, value: Data([on ? 1 : 0]), truncate: false)
    }

    /// Turns the lantern on: stealth off first (if on), then `cmd [1]`, the timer, then the color.
    /// Mirrors MinceWare's `Z(patch)` order. Returns the writes in order.
    public mutating func enableLantern(color: Data, timeoutSeconds: Double = LanternControl.defaultTimeoutSeconds,
                                       timerEncoding: LanternTimerEncoding = .float32Seconds) throws -> [LightingWrite] {
        var w: [LightingWrite] = []
        let timer = try LanternControl.timer(seconds: timeoutSeconds, encoding: timerEncoding)
        if stealthOn { w.append(Self.stealthWrite(false)); stealthOn = false }
        if !lanternOn { w.append(LanternControl.command(on: true)); w.append(timer); lanternOn = true }
        w.append(LanternControl.color(color))
        return w
    }

    public mutating func disableLantern() -> [LightingWrite] {
        guard lanternOn else { return [] }
        lanternOn = false
        return [LanternControl.command(on: false)]
    }

    /// Turns stealth on: the lantern goes off first.
    public mutating func enableStealth() -> [LightingWrite] {
        var w: [LightingWrite] = []
        if lanternOn { w.append(LanternControl.command(on: false)); lanternOn = false }
        if !stealthOn { w.append(Self.stealthWrite(true)); stealthOn = true }
        return w
    }

    public mutating func disableStealth() -> [LightingWrite] {
        guard stealthOn else { return [] }
        stealthOn = false
        return [Self.stealthWrite(false)]
    }
}

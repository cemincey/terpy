import Foundation

/// Mode commands on `/p/app/mc` that Terpy may send (§6.7, report 02). Factory test (10) and
/// bonding (11) are deliberately absent, so they cannot be expressed. Start (7) is only sent by
/// `DeviceSession.startHeatCycle`, which requires an explicit user action.
public enum ModeCommand: UInt8, Sendable, CaseIterable {
    case powerOff = 0
    case sleep = 1
    case idle = 2
    case batterySweep = 5
    case start = 7
    case stop = 8
    case boost = 9
}

/// The device-safety floor (§12.1). Every write passes `validateWrite` before it reaches the
/// queue; nothing in the app can bypass it.
public struct SafetyPolicy: Sendable, Equatable {
    public var limits: HeatLimits
    public var minTimeS: Double = 15
    public var maxTimeS: Double = 120
    /// Boost temperature delta cap (°F) and boost time cap (s) — MinceWare's profile-boost limits.
    public var maxBoostDeltaF: Double = 40
    public var maxBoostTimeS: Double = 60
    /// Live override `/p/app/tmpo` cap (°F, ±) — the reference clients clamp ±60 °F.
    public var maxOverrideDeltaF: Double = 60

    public init(limits: HeatLimits = HeatLimits()) { self.limits = limits }

    public var minC: Double { Temperature.fToC(limits.minF) }
    public var maxC: Double { Temperature.fToC(limits.maxF) }

    // MARK: Hard-blocked paths

    /// Prefixes no write may ever touch: factory reset, heater tuning, heater model params.
    public static let blockedPrefixes = ["/p/app/facr", "/p/htr/tun/", "/p/htn/"]
    /// Paths that are part of a blocked tree even without the trailing slash.
    public static let blockedExact: Set<String> = ["/p/app/facr", "/p/htr/tun", "/p/htn"]

    public static func isHardBlocked(_ path: String) -> Bool {
        let p = normalize(path)
        return blockedExact.contains(p) || blockedPrefixes.contains { p.hasPrefix($0) }
    }

    /// Collapse duplicate slashes and a trailing slash, lowercase, so "/p//htn/x" and
    /// "/P/HTN/x" can't sneak past the prefix check.
    static func normalize(_ path: String) -> String {
        var s = path.lowercased()
        while s.contains("//") { s = s.replacingOccurrences(of: "//", with: "/") }
        if s.count > 1, s.hasSuffix("/") { s.removeLast() }
        return s
    }

    // MARK: Clamps (UI-originated values → device limits)

    /// Clamp °F into `[minF, maxF]`. NaN/∞ are rejected, not clamped.
    public func clampTemperatureF(_ f: Double) throws -> Double {
        guard f.isFinite else { throw TerpyError.outOfRange("temperature is not a number") }
        return limits.clamp(f)
    }

    public func clampTimeS(_ s: Double) throws -> Double {
        guard s.isFinite else { throw TerpyError.outOfRange("time is not a number") }
        return min(max(s, minTimeS), maxTimeS)
    }

    // MARK: Raw frames from outside the session (M10)

    /// Opcodes a caller outside `DeviceSession` may send as a raw frame.
    public static let externalOpcodes: Set<Opcode> = [.limits, .readShort, .writeShort, .statShort, .open, .read, .stat, .close]

    /// Gate for `DeviceSession.request` (raw frames). Refuses auth, handle writes, watch/ack/prune,
    /// offset writes, and any WriteShort whose path/value fails `validateWrite` (mode writes included).
    public func validateRawFrame(_ op: Opcode, _ payload: [UInt8], timeUnit: TimeUnit?) throws {
        guard Self.externalOpcodes.contains(op) else {
            throw TerpyError.unsafeWrite("opcode \(op) can't be sent as a raw frame")
        }
        switch op {
        case .readShort where payload.count > 4:
            let path = String(decoding: payload.dropFirst(4), as: UTF8.self)
            if Self.isHardBlocked(path) { throw TerpyError.unsafeWrite("\(path) is a factory/heater-calibration path") }
        case .open where payload.count > 1:
            let path = String(decoding: payload.dropFirst(1), as: UTF8.self)
            if Self.isHardBlocked(path) { throw TerpyError.unsafeWrite("\(path) is a factory/heater-calibration path") }
        case .statShort:
            let path = String(decoding: payload, as: UTF8.self)
            if Self.isHardBlocked(path) { throw TerpyError.unsafeWrite("\(path) is a factory/heater-calibration path") }
        case .writeShort:
            guard payload.count > 4, let nul = payload.dropFirst(3).firstIndex(of: 0) else {
                throw TerpyError.unsafeWrite("malformed WriteShort frame")
            }
            guard payload[0] == 0, payload[1] == 0 else { throw TerpyError.unsafeWrite("offset writes can't be sent as a raw frame") }
            let path = String(decoding: payload[3..<nul], as: UTF8.self)
            try validateWrite(path: path, value: Array(payload[(nul + 1)...]), timeUnit: timeUnit)
        default:
            break
        }
    }

    // MARK: Final gate before the queue

    /// Rejects hard-blocked paths, raw mode writes, and temperature/time values outside limits.
    /// `timeUnit` is the proven unit for this device; time writes without one are refused.
    public func validateWrite(path: String, value: [UInt8], timeUnit: TimeUnit?, allowModeWrite: Bool = false) throws {
        let p = Self.normalize(path)
        if Self.isHardBlocked(p) { throw TerpyError.unsafeWrite("\(path) is a factory/heater-calibration path") }

        if p == Paths.mode {
            guard allowModeWrite else { throw TerpyError.unsafeWrite("mode commands go through the heat API only") }
            guard value.count == 1, ModeCommand(rawValue: value[0]) != nil else {
                throw TerpyError.unsafeWrite("mode code \(value.first.map(String.init) ?? "∅") is not allowed")
            }
            return
        }

        if isTemperaturePath(p) {
            guard let d = ValueCodec.profileTemp(value) ?? ValueCodec.chamberTemp(value) else {
                throw TerpyError.outOfRange("unrecognised temperature encoding for \(path)")
            }
            try checkC(d.value, path: path)
            return
        }

        if isTimePath(p) {
            guard let unit = timeUnit else { throw TerpyError.unsafeWrite("time unit for this device isn't proven yet") }
            guard let s = unit.decode(value), s.isFinite else { throw TerpyError.outOfRange("bad time encoding for \(path)") }
            guard s >= minTimeS - 0.01, s <= maxTimeS + 0.01 else {
                throw TerpyError.outOfRange("\(Int(s)) s is outside \(Int(minTimeS))–\(Int(maxTimeS)) s")
            }
            return
        }

        if p.hasSuffix("/btmp") {
            guard let d = ValueCodec.dual(value, scale: 10, plausible: 0...60) ?? zeroOK(value) else {
                throw TerpyError.outOfRange("boost temperature")
            }
            guard d.value * 9 / 5 <= maxBoostDeltaF + 0.01 else {
                throw TerpyError.outOfRange("boost over +\(Int(maxBoostDeltaF)) °F")
            }
            return
        }

        if p.hasSuffix("/btim") {
            guard let d = ValueCodec.dual(value, scale: 200, plausible: 0...120) ?? zeroOK(value),
                  d.value <= maxBoostTimeS + 0.01 else {
                throw TerpyError.outOfRange("boost time over \(Int(maxBoostTimeS)) s")
            }
            return
        }

        if p == Paths.boostOverride {
            // A °C delta, float32 or int32 tenths (a Proxy uses the scaled integer). R16: the gate
            // used to read float32 only, so an integer write was never range-checked.
            let capC = maxOverrideDeltaF * 5 / 9 + 0.01
            guard ValueCodec.dual(value, scale: 10, plausible: -capC...capC) != nil else {
                throw TerpyError.outOfRange("temperature override over ±\(Int(maxOverrideDeltaF)) °F")
            }
            return
        }

        if p == Paths.timeOverride {
            // Seconds added to the profile's time, in the device's proven unit; may be negative.
            guard let unit = timeUnit else { throw TerpyError.unsafeWrite("time unit for this device isn't proven yet") }
            guard let s = unit.decodeSigned(value), s.isFinite, abs(s) <= maxTimeS - minTimeS + 0.01 else {
                throw TerpyError.outOfRange("time override over ±\(Int(maxTimeS - minTimeS)) s")
            }
            return
        }

        if p == Paths.chargeLimit {
            guard let f = LE.f32(value), f.isFinite, (50...100).contains(Double(f)) else {
                throw TerpyError.outOfRange("charge limit must be 50–100 %")
            }
        }
    }

    private func zeroOK(_ b: [UInt8]) -> Decoded? { LE.u32(b) == 0 ? Decoded(value: 0, format: .i32Scaled) : nil }

    private func checkC(_ c: Double, path: String) throws {
        let f = Temperature.cToF(c)
        // 0.05 °F margin: float32 round-trips put 600 °F at 599.9999 °F, which must still count as the cutoff.
        guard f < HeatLimits.hardCutoffF - 0.05 else { throw TerpyError.unsafeWrite("\(Int(f)) °F is at or above the 600 °F cutoff") }
        guard f >= limits.minF - 0.5, f <= limits.maxF + 0.5 else {
            throw TerpyError.outOfRange("\(Int(f.rounded())) °F is outside \(Int(limits.minF))–\(Int(limits.maxF)) °F")
        }
    }

    private func isTemperaturePath(_ p: String) -> Bool {
        p == Paths.live(.temp) || (p.hasPrefix("/u/app/hc/") && p.hasSuffix("/temp"))
    }

    private func isTimePath(_ p: String) -> Bool {
        p == Paths.live(.time) || (p.hasPrefix("/u/app/hc/") && p.hasSuffix("/time"))
    }
}

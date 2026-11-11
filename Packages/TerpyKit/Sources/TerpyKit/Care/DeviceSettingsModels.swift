import Foundation

/// A validated device-setting write: path, wire bytes and how to check the read-back (§12.1:
/// verify every write). The app hands these to the write queue; nothing here talks to hardware.
public struct DeviceSettingWrite: Sendable, Equatable {
    public enum Verify: Sendable, Equatable {
        /// Read back and compare bytes exactly.
        case exactBytes
        /// Read back as float32 and accept within ± tolerance.
        case float32Within(Double)
        /// Read back as u32 and accept within ± tolerance (clock).
        case u32Within(UInt32)
    }

    public var path: String
    public var bytes: [UInt8]
    public var flags: WriteFlags
    public var verify: Verify

    public init(path: String, bytes: [UInt8], flags: WriteFlags = [], verify: Verify) {
        self.path = path
        self.bytes = bytes
        self.flags = flags
        self.verify = verify
    }

    /// Whether `readBack` satisfies the verify rule.
    public func accepts(readBack: [UInt8]) -> Bool {
        switch verify {
        case .exactBytes:
            return readBack == bytes
        case .float32Within(let tol):
            guard let want = LE.f32(bytes), let got = LE.f32(readBack), got.isFinite else { return false }
            return abs(Double(want) - Double(got)) <= tol
        case .u32Within(let tol):
            guard let want = LE.u32(bytes), let got = LE.u32(readBack) else { return false }
            return (want > got ? want - got : got - want) <= tol
        }
    }
}

public enum DeviceSettingError: Error, Sendable, Equatable, CustomStringConvertible {
    case notAnOption(Double)
    case emptyName
    case clockOutOfRange
    case unsupportedByFirmware(String)

    public var description: String {
        switch self {
        case .notAnOption(let v): return "\(v) isn't one of the allowed values."
        case .emptyName: return "The device name can't be empty."
        case .clockOutOfRange: return "The phone's clock is outside the range the device can store."
        case .unsupportedByFirmware(let s): return "Needs firmware \(s) or newer."
        }
    }
}

// MARK: - Charge limit (`/u/bat/msoc`, float32 %)

public enum ChargeLimitSetting: Int, Codable, Sendable, CaseIterable {
    case eighty = 80, ninety = 90, full = 100

    public var percent: Double { Double(rawValue) }

    public init(percent: Double) throws {
        guard percent.isFinite, let v = Self.allCases.first(where: { abs($0.percent - percent) < 0.5 }) else {
            throw DeviceSettingError.notAnOption(percent)
        }
        self = v
    }

    public var write: DeviceSettingWrite {
        DeviceSettingWrite(path: Paths.chargeLimit, bytes: LE.f32(Float(percent)), verify: .float32Within(0.5))
    }

    /// Decode the device value. The device accepts 50–100 (research 02), so a value set by the
    /// official app may not be one of Terpy's three options: `nearest` is the option to show.
    public static func decode(_ bytes: [UInt8]) -> (percent: Double, option: ChargeLimitSetting?, nearest: ChargeLimitSetting)? {
        guard bytes.count >= 4, let f = LE.f32(bytes), f.isFinite, f >= 0, f <= 100 else { return nil }
        let p = Double(f)
        let exact = try? ChargeLimitSetting(percent: p)
        let nearest = allCases.min { abs($0.percent - p) < abs($1.percent - p) } ?? .full
        return (p, exact, nearest)
    }
}

// MARK: - Low-battery warning (`/u/app/lbws`, float32 %, firmware ≥ "AV")

public enum LowBatteryWarningSetting: Int, Codable, Sendable, CaseIterable {
    case ten = 10, fifteen = 15, twenty = 20

    /// The official app gates this path on api series `AV` (research 02 §6).
    public static let minimumSeries = "AV"

    public var percent: Double { Double(rawValue) }

    public init(percent: Double) throws {
        guard percent.isFinite, let v = Self.allCases.first(where: { abs($0.percent - percent) < 0.5 }) else {
            throw DeviceSettingError.notAnOption(percent)
        }
        self = v
    }

    public var write: DeviceSettingWrite {
        DeviceSettingWrite(path: Paths.lowBatteryWarning, bytes: LE.f32(Float(percent)), verify: .float32Within(0.5))
    }

    public static func decode(_ bytes: [UInt8]) -> (percent: Double, option: LowBatteryWarningSetting?)? {
        guard bytes.count >= 4, let f = LE.f32(bytes), f.isFinite, f >= 0, f <= 100 else { return nil }
        return (Double(f), try? LowBatteryWarningSetting(percent: Double(f)))
    }

    /// Whether the firmware api series supports the setting (hide the row otherwise — §7.10).
    public static func isSupported(apiSeries: String?) -> Bool {
        guard let s = apiSeries else { return false }
        return FirmwareSeriesOrder.isAtLeast(s, minimumSeries)
    }
}

/// Puffco firmware api-series letter codes ("AB", "AV", …) compare by length, then letters.
public enum FirmwareSeriesOrder {
    public static func isAtLeast(_ series: String, _ minimum: String) -> Bool {
        let a = series.uppercased().filter { $0.isLetter }
        let b = minimum.uppercased().filter { $0.isLetter }
        guard !a.isEmpty else { return false }
        if a.count != b.count { return a.count > b.count }
        return a >= b
    }
}

// MARK: - Clock sync (`/p/sys/time`, u32 epoch s)

/// Sync the device clock on connect when it is off by ≥ 60 s (§7.10).
public struct ClockSyncPolicy: Sendable, Equatable {
    public enum Decision: Sendable, Equatable {
        case inSync(driftSeconds: Double)
        /// Write `write`; `driftSeconds` = device − phone (negative = device behind).
        case sync(driftSeconds: Double?, write: DeviceSettingWrite)
    }

    public var thresholdSeconds: Double

    public init(thresholdSeconds: Double = 60) { self.thresholdSeconds = Swift.max(1, thresholdSeconds) }

    /// - Parameters:
    ///   - deviceBytes: what `/p/sys/time` returned (nil/short = unreadable → sync).
    ///   - phoneNow: the phone's wall clock.
    public func decide(deviceBytes: [UInt8]?, phoneNow: Date) throws -> Decision {
        let write = try Self.write(for: phoneNow)
        guard let b = deviceBytes, b.count >= 4, let dev = LE.u32(b) else {
            return .sync(driftSeconds: nil, write: write)
        }
        let drift = Double(dev) - phoneNow.timeIntervalSince1970.rounded(.down)
        return abs(drift) >= thresholdSeconds ? .sync(driftSeconds: drift, write: write) : .inSync(driftSeconds: drift)
    }

    /// Encode the phone time. Refuses times before 2020 (a phone with a broken clock) or past u32.
    public static func write(for date: Date) throws -> DeviceSettingWrite {
        let t = date.timeIntervalSince1970.rounded(.down)
        guard t >= 1_577_836_800, t <= Double(UInt32.max) else { throw DeviceSettingError.clockOutOfRange }
        return DeviceSettingWrite(path: Paths.clock, bytes: LE.u32(UInt32(t)), verify: .u32Within(5))
    }
}

// MARK: - Device name (`/u/sys/name`, ≤ 16 bytes)

public enum DeviceNameRule {
    public static let maxBytes = 16

    /// Trim, drop control characters, and truncate to ≤ 16 UTF-8 bytes on a character boundary
    /// (never splits an emoji or accented letter).
    public static func sanitize(_ raw: String) -> String {
        let cleaned = String(String.UnicodeScalarView(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        var used = 0
        for ch in cleaned {
            let n = String(ch).utf8.count
            if used + n > maxBytes { break }
            out.append(ch)
            used += n
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Sanitized name and its write (truncate flag, exact read-back). Throws on empty.
    public static func write(for raw: String) throws -> (name: String, write: DeviceSettingWrite) {
        let name = sanitize(raw)
        guard !name.isEmpty else { throw DeviceSettingError.emptyName }
        return (name, DeviceSettingWrite(path: Paths.deviceName, bytes: Array(name.utf8), flags: [.truncate], verify: .exactBytes))
    }

    /// Whether `raw` would be changed by sanitizing (so the UI can show "will be saved as …").
    public static func wouldChange(_ raw: String) -> Bool { sanitize(raw) != raw }
}

// MARK: - Odometer and trip counter (`/p/app/odom/{0,1}/{nc,tm}`, u32)

/// Lifetime and trip counters read from the device, shown next to Terpy's own counts.
public struct OdometerReading: Codable, Sendable, Equatable {
    public var lifetimeDabs: Int?
    public var lifetimeHeatSeconds: Int?
    public var tripDabs: Int?
    public var tripHeatSeconds: Int?

    public init(lifetimeDabs: Int? = nil, lifetimeHeatSeconds: Int? = nil, tripDabs: Int? = nil, tripHeatSeconds: Int? = nil) {
        self.lifetimeDabs = lifetimeDabs
        self.lifetimeHeatSeconds = lifetimeHeatSeconds
        self.tripDabs = tripDabs
        self.tripHeatSeconds = tripHeatSeconds
    }

    /// Decode one counter. Official app: uint32. §6.7 notes some firmware reports dabs as float32,
    /// so a u32 that is implausibly large but a sane float32 is read as the float.
    public static func decodeCounter(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 4, let u = LE.u32(bytes) else { return nil }
        if u <= 10_000_000 { return Int(u) }
        if let f = LE.f32(bytes), f.isFinite, f >= 0, f <= 10_000_000 { return Int(f.rounded()) }
        return nil
    }

    /// Writes that zero the trip counter (both values; each verified exact).
    public static var tripResetWrites: [DeviceSettingWrite] {
        [DeviceSettingWrite(path: Paths.tripDabs, bytes: LE.u32(0), verify: .exactBytes),
         DeviceSettingWrite(path: Paths.tripTime, bytes: LE.u32(0), verify: .exactBytes)]
    }
}

/// A snapshot of the device settings Terpy manages, for backup and restore previews.
public struct DeviceSettingsSnapshot: Codable, Sendable, Equatable {
    public var deviceName: String?
    public var chargeLimit: ChargeLimitSetting?
    public var lowBatteryWarning: LowBatteryWarningSetting?
    public var stealth: Bool?
    public var autoClockSync: Bool

    public init(deviceName: String? = nil, chargeLimit: ChargeLimitSetting? = nil,
                lowBatteryWarning: LowBatteryWarningSetting? = nil, stealth: Bool? = nil, autoClockSync: Bool = true) {
        self.deviceName = deviceName
        self.chargeLimit = chargeLimit
        self.lowBatteryWarning = lowBatteryWarning
        self.stealth = stealth
        self.autoClockSync = autoClockSync
    }
}

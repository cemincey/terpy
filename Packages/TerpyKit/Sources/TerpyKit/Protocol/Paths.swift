import Foundation

/// How a path's value is encoded on the wire (research 03 §A.4.4; 02 §3.8).
public enum PathEncoding: Sendable, Equatable {
    case u8
    case u8Enum
    case u32
    case float32
    /// Chamber/session temperature: °C float32 or int32 tenths, detected per device.
    case tempC
    /// Profile/live target temperature: f32 150…400 or i32/10 1500…4000.
    case profileTempC
    /// Seconds in the device's time unit (learned or known per firmware).
    case time
    /// Dual-format `G(bytes, scale, plausible)`.
    case dual(scale: Double, range: ClosedRange<Double>)
    case battery
    case dabs
    case utf8(maxLength: Int)
    case cbor
    case uint8Array
    case raw
}

public struct PathAccess: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let read = PathAccess(rawValue: 1)
    public static let write = PathAccess(rawValue: 2)
    public static let watch = PathAccess(rawValue: 4)
    public static let readWrite: PathAccess = [.read, .write]
}

public struct PathSpec: Sendable, Equatable {
    public let name: String
    public let path: String
    public let encoding: PathEncoding
    public let access: PathAccess
    public let meaning: String
    /// Writes use the truncate flag (variable-length values).
    public var truncateOnWrite: Bool {
        switch encoding {
        case .utf8, .cbor, .uint8Array, .raw: true
        default: false
        }
    }
}

/// Profile slot fields under `/u/app/hc/N/…`.
public enum ProfileField: String, Sendable, CaseIterable {
    case name, temp, time, colr, btmp, btim, intn, accl, phcl
}

/// Live-session mirror fields under `/p/app/thc/…` (no flash write).
public enum LiveField: String, Sendable, CaseIterable {
    case temp, time, colr, accl, phcl, btmp, btim, intn, name, scpd
}

/// The path table (research 03 §A.4.4, plus the official-app paths from 02 §3.8).
public enum Paths {
    public static let state = "/p/app/stat/id"
    public static let temp = "/p/app/htr/temp"
    public static let tempFallback = "/p/htr/temp"
    public static let target = "/p/app/htr/ttag"
    public static let heaterCommand = "/p/app/htr/tcmd"
    public static let elapsed = "/p/app/stat/elap"
    public static let total = "/p/app/stat/tott"
    public static let battery = "/p/bat/soc"
    public static let charging = "/p/bat/chg/stat"
    public static let dabs = "/p/app/odom/0/nc"
    public static let dabsFallback = "/p/app/info/dtot"
    public static let mode = "/p/app/mc"
    public static let activeProfile = "/p/app/hcs"
    public static let deviceName = "/u/sys/name"
    public static let firmware = "/p/sys/fw/ver"
    public static let firmwareAPI = "/p/sys/fw/api"
    public static let boostOverride = "/p/app/tmpo"
    public static let timeOverride = "/p/app/timo"
    public static let lanternCommand = "/p/app/ltrn/cmd"
    public static let lanternColor = "/p/app/ltrn/colr"
    public static let lanternTime = "/p/app/ltrn/time"
    public static let brightness = "/u/app/ui/lbrt"
    public static let stealth = "/u/app/ui/stlm"
    public static let previewColor = "/p/app/led/pclr"
    public static let drawSensor = "/p/app/led/dif"
    public static let drawAlpha = "/p/app/led/dia"
    public static let chamber = "/p/htr/chmt"
    public static let coilOhms = "/p/htr/res"
    public static let coilBaseOhms = "/p/htr/bres"
    public static let heaterPower = "/p/htr/pwr"
    public static let batteryTemp = "/p/bat/temp"
    public static let batteryCapacity = "/p/bat/cap"
    public static let batteryImpedance = "/p/bat/imp"
    public static let batteryVoltage = "/p/bat/volt"
    public static let chargeETA = "/p/bat/chg/etf"
    public static let chargeLimit = "/u/bat/msoc"
    public static let lowBatteryWarning = "/u/app/lbws"
    public static let dabsPerDay = "/p/app/info/dpd"
    public static let dabsLeft = "/p/app/info/drem"
    public static let tripDabs = "/p/app/odom/1/nc"
    public static let tripTime = "/p/app/odom/1/tm"
    public static let totalHeatTime = "/p/app/odom/0/tm"
    public static let clock = "/p/sys/time"
    public static let uptime = "/p/sys/uptm"
    public static let mfgDate = "/p/sys/mfgd"
    public static let birthday = "/u/sys/bday"
    public static let modelCode = "/p/sys/hw/mdcd"
    public static let hwRevision = "/p/sys/hw/ver"
    public static let serial = "/p/sys/hw/ser"
    public static let deleteBonds = "/p/app/bt/delb"
    public static let faultBegin = "/p/logv/flt/begn"
    public static let faultEnd = "/p/logv/flt/end"
    public static let faultSelect = "/p/logv/flt/sel"
    public static let faultCurrent = "/p/logv/flt/curr"
    public static let faultEntry = "/p/logv/flt/entr"
    public static let magnetField = "/p/magm/bfld"
    public static let profileCount = "/p/app/nhc"

    // Hard-blocked (§12.1) — named so tests and the guard can refer to them.
    public static let factoryReset = "/p/app/facr"

    public static let slotCount = 4

    public static func profile(_ slot: Int, _ field: ProfileField) -> String { "/u/app/hc/\(slot)/\(field.rawValue)" }
    public static func live(_ field: LiveField) -> String { "/p/app/thc/\(field.rawValue)" }

    public static let table: [PathSpec] = {
        func s(_ n: String, _ p: String, _ e: PathEncoding, _ a: PathAccess, _ m: String) -> PathSpec {
            PathSpec(name: n, path: p, encoding: e, access: a, meaning: m)
        }
        var t: [PathSpec] = [
            s("state", state, .u8Enum, [.read, .watch], "operating state"),
            s("temp", temp, .tempC, [.read, .watch], "chamber temperature (fallback /p/htr/temp)"),
            s("tempFallback", tempFallback, .tempC, .read, "chamber temperature, older firmware"),
            s("target", target, .profileTempC, .read, "session target"),
            s("heaterCmd", heaterCommand, .tempC, .read, "what the heater is aiming for (base + boost)"),
            s("elapsed", elapsed, .time, [.read, .watch], "session clock"),
            s("total", total, .time, [.read, .watch], "session length"),
            s("battery", battery, .battery, [.read, .watch], "state of charge %"),
            s("charging", charging, .u8, .read, "charge status (≤1 = charging)"),
            s("dabs", dabs, .dabs, .read, "lifetime dabs (12 B)"),
            s("dabsFallback", dabsFallback, .dabs, .read, "lifetime dabs (4 B)"),
            s("mode", mode, .u8, .write, "mode command: 0 off,1 sleep,2 idle,5 sweep,7 start,8 stop,9 boost"),
            s("profile", activeProfile, .u8, .readWrite, "active profile slot 0–3"),
            s("name", deviceName, .utf8(maxLength: 16), .readWrite, "device name (≤16 written, 32 read)"),
            s("fw", firmware, .u8, .read, "firmware letter code"),
            s("fwApi", firmwareAPI, .u32, .read, "api word: series >> 16, version & 0xFFFF"),
            s("boostOverride", boostOverride, .float32, .readWrite, "live temperature override (°C delta)"),
            s("timeOverride", timeOverride, .float32, .write, "live time override (s)"),
            s("lantern", lanternCommand, .u8, .readWrite, "lantern on/off"),
            s("lanternColor", lanternColor, .cbor, .write, "lantern color/mood (Proxy: CBOR)"),
            s("lanternTime", lanternTime, .time, .readWrite, "lantern auto-off timer"),
            s("brightness", brightness, .uint8Array, .readWrite, "LED brightness, value at index [2]"),
            s("stealth", stealth, .u8, .readWrite, "LEDs dark while heating"),
            s("previewColor", previewColor, .cbor, .write, "live color preview (Proxy)"),
            s("drawSensor", drawSensor, .dual(scale: 4096, range: -0.5...8), [.read, .watch], "draw/inhale sensor"),
            s("drawAlpha", drawAlpha, .raw, .read, "declared, unused"),
            s("chamber", chamber, .u8, .read, "chamber type: 0 none,1 std,2 3DXL,3 3D,4/5 Proxy"),
            s("coilOhm", coilOhms, .dual(scale: 1e4, range: 0.05...5), .read, "coil resistance now (Ω)"),
            s("coilBaseOhm", coilBaseOhms, .dual(scale: 1e4, range: 0.05...5), .read, "coil resistance baseline (Ω)"),
            s("heaterW", heaterPower, .float32, .read, "heater power"),
            s("battTemp", batteryTemp, .dual(scale: 10, range: -20...80), .read, "battery temperature °C"),
            s("battCap", batteryCapacity, .dual(scale: 1e3, range: 0...20), .read, "battery capacity"),
            s("battImp", batteryImpedance, .dual(scale: 1e4, range: 0...2), .read, "battery impedance Ω"),
            s("battVolt", batteryVoltage, .dual(scale: 1e3, range: 2.5...4.5), .read, "battery voltage V"),
            s("chargeEta", chargeETA, .dual(scale: 200, range: 0...21600), .read, "time to full s (-1 none)"),
            s("chargeLimit", chargeLimit, .float32, .readWrite, "max state of charge % (50–100)"),
            s("lowBattWarn", lowBatteryWarning, .float32, .readWrite, "low-battery warning %"),
            s("dabsPerDay", dabsPerDay, .dual(scale: 256, range: 0...1000), .read, "device estimate"),
            s("dabsLeft", dabsLeft, .dual(scale: 256, range: 0...1000), .read, "device estimate"),
            s("tripDabs", tripDabs, .u32, .readWrite, "trip odometer dabs (reset with 0)"),
            s("tripTime", tripTime, .u32, .readWrite, "trip odometer seconds (reset with 0)"),
            s("totalTime", totalHeatTime, .u32, .read, "lifetime heat time s"),
            s("clock", clock, .u32, .readWrite, "device clock, epoch s"),
            s("uptime", uptime, .u32, .read, "uptime s"),
            s("mfgDate", mfgDate, .u32, .read, "manufacture date epoch s"),
            s("birthday", birthday, .u32, .read, "first-use date epoch s"),
            s("model", modelCode, .u32, .read, "model code"),
            s("hwRev", hwRevision, .u32, .read, "hardware revision"),
            s("serial", serial, .utf8(maxLength: 32), .read, "serial"),
            s("delBonds", deleteBonds, .u8, .write, "forget all pairings (confirm first)"),
            s("faultBegin", faultBegin, .u32, .read, "fault log first index"),
            s("faultEnd", faultEnd, .u32, .read, "fault log end index"),
            s("faultSel", faultSelect, .u32, .readWrite, "fault log select index"),
            s("faultCurr", faultCurrent, .raw, .read, "current fault"),
            s("faultEntry", faultEntry, .raw, .read, "64 B: [epoch u32][code u8]…"),
            s("magnet", magnetField, .float32, .read, "magnet field (Proxy)"),
            s("profileCount", profileCount, .u8, .read, "profile count"),
        ]
        for slot in 0..<slotCount {
            t += [
                s("prflName\(slot)", profile(slot, .name), .utf8(maxLength: 16), .readWrite, "profile name"),
                s("prflTemp\(slot)", profile(slot, .temp), .profileTempC, .readWrite, "profile temperature"),
                s("prflTime\(slot)", profile(slot, .time), .time, .readWrite, "profile duration"),
                s("prflColor\(slot)", profile(slot, .colr), .cbor, .readWrite, "profile LED color"),
                s("prflBoostTemp\(slot)", profile(slot, .btmp), .dual(scale: 10, range: 0...60), .readWrite, "boost °C delta"),
                s("prflBoostTime\(slot)", profile(slot, .btim), .dual(scale: 200, range: 0...120), .readWrite, "boost seconds"),
                s("prflIntensity\(slot)", profile(slot, .intn), .float32, .readWrite, "intensity 0/0.5/1/1.5"),
            ]
        }
        t += [
            s("liveTarget", live(.temp), .profileTempC, .readWrite, "running-session target (no flash)"),
            s("liveTime", live(.time), .time, .readWrite, "running-session duration"),
            s("liveColor", live(.colr), .cbor, .write, "running-session color"),
        ]
        return t
    }()

    private static let byPath: [String: PathSpec] = Dictionary(table.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })

    public static func spec(for path: String) -> PathSpec? { byPath[path] }
}

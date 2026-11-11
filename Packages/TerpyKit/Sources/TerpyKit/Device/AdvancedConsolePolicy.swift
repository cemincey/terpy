import Foundation

/// Rules for Settings → Advanced (§7.10): the path browser, read/watch, allowlisted writes and the
/// raw frame console. Pure logic so it is tested on Windows; the app only executes what passes.
///
/// Safety (§12.1): hard-blocked paths (factory reset, heater tuning, heater model) are hidden,
/// unreadable and unwritable here, even with "Unsafe writes" unlocked. Mode writes (`/p/app/mc`,
/// which includes start and factory test) and "forget pairings" are never possible from the
/// console; they have their own confirmed buttons.
public enum AdvancedConsolePolicy {
    public enum Refusal: Error, Sendable, Equatable, CustomStringConvertible {
        case hardBlocked(String)
        case notAllowlisted(String)
        case modePath
        case opcodeNotAllowed(String)
        case malformed(String)
        case offsetWrite
        case unsafe(String)

        public var description: String {
            switch self {
            case .hardBlocked(let p): return "\(p) is a factory/heater-calibration path. Terpy never touches it."
            case .notAllowlisted(let p): return "\(p) isn't on the write allowlist. Unlock Unsafe writes to use the raw console."
            case .modePath: return "Mode commands (start, sleep, power-off…) only go through their own buttons."
            case .opcodeNotAllowed(let o): return "Opcode \(o) isn't available in the console."
            case .malformed(let why): return "Malformed frame: \(why)"
            case .offsetWrite: return "Offset writes aren't allowed from the console (write the whole value)."
            case .unsafe(let why): return why
            }
        }
    }

    /// The word the owner types to unlock raw frames (it re-locks on every launch).
    public static let unlockWord = "TERPY"

    public static func unlockAccepted(_ typed: String) -> Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines) == unlockWord
    }

    /// Paths the browser shows: the documented table minus anything hard-blocked.
    public static var browsablePaths: [PathSpec] {
        Paths.table.filter { !SafetyPolicy.isHardBlocked($0.path) }
    }

    /// Writable from the path browser without unlocking: user settings with a read-back.
    public static let writeAllowlist: Set<String> = {
        var s: Set<String> = [
            Paths.stealth, Paths.brightness, Paths.chargeLimit, Paths.lowBatteryWarning, Paths.deviceName,
            Paths.lanternCommand, Paths.lanternTime, Paths.tripDabs, Paths.tripTime, Paths.clock, Paths.faultSelect,
        ]
        for slot in 0..<Paths.slotCount {
            for f in [ProfileField.name, .temp, .time, .btmp, .btim] { s.insert(Paths.profile(slot, f)) }
        }
        return s
    }()

    /// Paths no console write may target, even unlocked.
    public static func isNeverWritable(_ path: String) -> Bool {
        let p = SafetyPolicy.normalize(path)
        return SafetyPolicy.isHardBlocked(p) || p == Paths.mode || p == Paths.deleteBonds
    }

    public static func checkRead(_ path: String) throws {
        let p = path.trimmingCharacters(in: .whitespaces)
        guard p.hasPrefix("/"), !p.isEmpty else { throw Refusal.malformed("paths start with /") }
        if SafetyPolicy.isHardBlocked(p) { throw Refusal.hardBlocked(p) }
    }

    /// Path-browser write: allowlist + the device-safety floor.
    public static func checkWrite(path: String, value: [UInt8], timeUnit: TimeUnit?, policy: SafetyPolicy = SafetyPolicy()) throws {
        if SafetyPolicy.isHardBlocked(path) { throw Refusal.hardBlocked(path) }
        if SafetyPolicy.normalize(path) == Paths.mode { throw Refusal.modePath }
        guard writeAllowlist.contains(SafetyPolicy.normalize(path)) else { throw Refusal.notAllowlisted(path) }
        try floor(path: path, value: value, timeUnit: timeUnit, policy: policy)
    }

    /// Opcodes the raw console can send. No auth (seed/unlock), no handle writes (the path behind a
    /// handle can't be checked), no watch/ack/prune (they'd fight the app's own watches).
    public static let rawOpcodes: [Opcode] = [.limits, .readShort, .writeShort, .statShort, .open, .read, .stat, .close]

    /// Validate a raw frame (opcode + payload, the console adds the sequence number).
    /// Returns the opcode to send.
    public static func checkRaw(opcode raw: UInt8, payload: [UInt8], timeUnit: TimeUnit?,
                                policy: SafetyPolicy = SafetyPolicy()) throws -> Opcode {
        guard let op = Opcode(rawValue: raw) else { throw Refusal.opcodeNotAllowed(hex(raw)) }
        guard rawOpcodes.contains(op) else { throw Refusal.opcodeNotAllowed("\(hex(raw)) (\(op))") }
        switch op {
        case .readShort:
            guard payload.count > 4 else { throw Refusal.malformed("readShort needs [offset u16][maxLen u16][path]") }
            try checkRead(String(decoding: payload.dropFirst(4), as: UTF8.self))
        case .statShort:
            try checkRead(String(decoding: payload, as: UTF8.self))
        case .open:
            guard payload.count > 1 else { throw Refusal.malformed("open needs [flags u8][path]") }
            try checkRead(String(decoding: payload.dropFirst(1), as: UTF8.self))
        case .writeShort:
            guard payload.count > 4, let nul = payload.dropFirst(3).firstIndex(of: 0) else {
                throw Refusal.malformed("writeShort needs [offset u16][flags u8][path][00][value]")
            }
            guard payload[0] == 0, payload[1] == 0 else { throw Refusal.offsetWrite }
            let path = String(decoding: payload[3..<nul], as: UTF8.self)
            let value = Array(payload[(nul + 1)...])
            if SafetyPolicy.isHardBlocked(path) { throw Refusal.hardBlocked(path) }
            if isNeverWritable(path) { throw Refusal.modePath }
            try floor(path: path, value: value, timeUnit: timeUnit, policy: policy)
        case .read, .close:
            guard payload.count >= 2 else { throw Refusal.malformed("needs a u16 handle") }
        case .stat:
            guard payload.count >= 2 else { throw Refusal.malformed("needs a u16 handle") }
        case .limits:
            break
        default:
            throw Refusal.opcodeNotAllowed(hex(raw))
        }
        return op
    }

    private static func floor(path: String, value: [UInt8], timeUnit: TimeUnit?, policy: SafetyPolicy) throws {
        do {
            try policy.validateWrite(path: path, value: value, timeUnit: timeUnit)
        } catch let e as TerpyError {
            throw Refusal.unsafe(e.userMessage)
        }
    }

    // MARK: Hex helpers for the console

    public static func hex(_ b: UInt8) -> String {
        let digits = Array("0123456789abcdef")
        return "0x" + String(digits[Int(b >> 4)]) + String(digits[Int(b & 0x0F)])
    }

    public static func hexString(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef")
        var out = ""
        for (i, b) in bytes.enumerated() {
            if i > 0 { out.append(" ") }
            out.append(digits[Int(b >> 4)])
            out.append(digits[Int(b & 0x0F)])
        }
        return out
    }

    /// Parse "01 2a ff" / "012aff" / "0x01,0x2a". nil on any bad digit or odd length.
    public static func parseHex(_ text: String) -> [UInt8]? {
        var s = text.lowercased().replacingOccurrences(of: "0x", with: "")
        s = String(s.filter { !" ,:\n\t".contains($0) })
        guard s.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            guard let b = UInt8(s[i..<j], radix: 16) else { return nil }
            out.append(b)
            i = j
        }
        return out
    }

    /// Human-readable guesses for a value, for the path browser.
    public static func interpretations(_ b: [UInt8]) -> [String] {
        var out: [String] = ["hex: " + (b.isEmpty ? "(empty)" : hexString(b))]
        if b.count == 1 { out.append("u8: \(b[0])") }
        if b.count >= 4 {
            if let u = LE.u32(b) { out.append("u32: \(u)") }
            if let f = LE.f32(b), f.isFinite { out.append("f32: \(f)") }
        }
        if !b.isEmpty, b.allSatisfy({ $0 == 0 || (0x20...0x7E).contains($0) }) {
            let text = String(decoding: b.filter { $0 != 0 }, as: UTF8.self)
            if !text.isEmpty { out.append("text: \"\(text)\"") }
        }
        return out
    }
}

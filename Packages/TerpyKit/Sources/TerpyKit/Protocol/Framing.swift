import Foundation

// Lorax framing (§6.3, §6.4; research 02 §3.5). Implemented from the documented wire format.

/// GATT identities of the Lorax service (§6.1). Strings, so TerpyKit needs no CoreBluetooth.
public enum PuffcoUUID {
    public static let loraxService = "e276967f-ea8a-478a-a92e-d78f5dd15dd5"
    public static let command = "60133d5c-5727-4f2c-9697-d842c5292a3c"
    public static let reply = "8dc5ec05-8f7d-45ad-99db-3fbde65dbd9c"
    public static let version = "05434bca-cc7f-4ef6-bbb3-b1c520b9800c"
    public static let event = "43312cd1-7d34-46ce-a7d3-0a98fd9b4cb8"
    /// Legacy "Flat" generation (firmware < "AB"). Out of scope for the Proxy.
    public static let pikachuService = "06caf9c0-74d3-454f-9be9-e30cd999c17a"
    /// Bluetooth SIG company identifier seen in the official app's scan filter.
    public static let manufacturerID: UInt16 = 0x0C03
    /// Name prefixes to match when the service UUID isn't advertised (§6.2).
    public static let namePrefixes = ["Puffco", "Peak", "PEAK", "Proxy", "PROXY", "Pivot", "PIVOT"]
}

/// The characteristics TerpyKit talks to.
public enum PuffcoCharacteristic: String, Sendable, CaseIterable {
    case command, reply, version, event

    public var uuid: String {
        switch self {
        case .command: PuffcoUUID.command
        case .reply: PuffcoUUID.reply
        case .version: PuffcoUUID.version
        case .event: PuffcoUUID.event
        }
    }
}

/// Lorax opcodes — the authoritative map confirmed in the official app (§6.4).
public enum Opcode: UInt8, Sendable, CaseIterable {
    case seed = 0x00
    case unlock = 0x01
    case limits = 0x02
    case ack = 0x03
    case readShort = 0x10
    case writeShort = 0x11
    case statShort = 0x12
    case open = 0x20
    case read = 0x21
    case write = 0x22
    case watch = 0x23
    case unwatch = 0x24
    case stat = 0x25
    case close = 0x26
    case prune = 0x27

    /// Safe to resend after a timeout (reads/stats). Writes and mode commands never auto-retry.
    public var isIdempotent: Bool {
        switch self {
        case .readShort, .statShort, .read, .stat, .limits: true
        default: false
        }
    }
}

/// WriteShort / Open flags. `truncate` must be set for every variable-length value (§6.4).
public struct WriteFlags: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let create = WriteFlags(rawValue: 1)
    public static let exclude = WriteFlags(rawValue: 2)
    public static let truncate = WriteFlags(rawValue: 4)
}

/// 16-bit sequence counter: increments, wraps at 16 bits and skips 0 (§6.3).
public struct SequenceCounter: Sendable {
    public private(set) var last: UInt16

    public init(last: UInt16 = 0) { self.last = last }

    public mutating func next() -> UInt16 {
        last = last &+ 1
        if last == 0 { last = 1 }
        return last
    }
}

/// `[seq u16 LE][opcode u8][payload…]`, written to the command characteristic.
public struct CommandFrame: Sendable, Equatable {
    public let seq: UInt16
    public let opcode: Opcode
    public let payload: [UInt8]

    public init(seq: UInt16, opcode: Opcode, payload: [UInt8] = []) {
        self.seq = seq
        self.opcode = opcode
        self.payload = payload
    }

    public var bytes: [UInt8] { LE.u16(seq) + [opcode.rawValue] + payload }

    public static func decode(_ b: [UInt8]) -> CommandFrame? {
        guard b.count >= 3, let seq = LE.u16(b), let op = Opcode(rawValue: b[2]) else { return nil }
        return CommandFrame(seq: seq, opcode: op, payload: Array(b[3...]))
    }
}

/// `[seq u16 LE][status u8][data…]`, notified on the reply characteristic. Status 0 = OK.
public struct ReplyFrame: Sendable, Equatable {
    public let seq: UInt16
    public let status: UInt8
    public let data: [UInt8]

    public init(seq: UInt16, status: UInt8, data: [UInt8] = []) {
        self.seq = seq
        self.status = status
        self.data = data
    }

    public var isOK: Bool { status == 0 }
    public var bytes: [UInt8] { LE.u16(seq) + [status] + data }

    /// Nil for a frame shorter than the 3-byte header (a corrupt notification).
    public static func decode(_ b: [UInt8]) -> ReplyFrame? {
        guard b.count >= 3, let seq = LE.u16(b) else { return nil }
        return ReplyFrame(seq: seq, status: b[2], data: Array(b[3...]))
    }
}

/// One watched value inside an event notification.
public struct WatchValue: Sendable, Equatable {
    public let handle: UInt16
    public let value: [UInt8]
    public init(handle: UInt16, value: [UInt8]) { self.handle = handle; self.value = value }
}

/// `[seq u16][opcode u8][body]` on the event characteristic. Opcode 0 carries repeated
/// `{handle u16, len u8, value[len]}`; opcodes 1/2 carry pruned handles (u16 each).
public struct EventFrame: Sendable, Equatable {
    public enum Body: Sendable, Equatable {
        case values([WatchValue])
        case pruned([UInt16])
        case unknown([UInt8])
    }

    public let seq: UInt16
    public let opcode: UInt8
    public let body: Body
    /// True if a watch entry claimed more bytes than the frame had (official app warns on this).
    public let truncated: Bool

    public init(seq: UInt16, opcode: UInt8, body: Body, truncated: Bool = false) {
        self.seq = seq
        self.opcode = opcode
        self.body = body
        self.truncated = truncated
    }

    public static func decode(_ b: [UInt8]) -> EventFrame? {
        guard b.count >= 3, let seq = LE.u16(b) else { return nil }
        let op = b[2]
        let rest = Array(b[3...])
        switch op {
        case 0:
            var values: [WatchValue] = []
            var i = 0
            var truncated = false
            while i + 3 <= rest.count {
                let handle = LE.u16(rest, at: i)!
                let len = Int(rest[i + 2])
                let start = i + 3
                let end = min(start + len, rest.count)
                if end - start != len { truncated = true }
                values.append(WatchValue(handle: handle, value: Array(rest[start..<end])))
                i = start + len
            }
            return EventFrame(seq: seq, opcode: op, body: .values(values), truncated: truncated)
        case 1, 2:
            let handles = stride(from: 0, to: rest.count - 1, by: 2).compactMap { LE.u16(rest, at: $0) }
            return EventFrame(seq: seq, opcode: op, body: .pruned(handles))
        default:
            return EventFrame(seq: seq, opcode: op, body: .unknown(rest))
        }
    }

    public var bytes: [UInt8] {
        var out = LE.u16(seq) + [opcode]
        switch body {
        case .values(let vs):
            for v in vs { out += LE.u16(v.handle) + [UInt8(min(v.value.count, 255))] + v.value.prefix(255) }
        case .pruned(let hs):
            for h in hs { out += LE.u16(h) }
        case .unknown(let raw):
            out += raw
        }
        return out
    }
}

/// Payload builders for each opcode (§6.4, research 02 §3.5).
public enum Payload {
    /// ReadShort: `[offset u16][maxLen u16][path UTF-8]` (no terminator).
    public static func readShort(path: String, maxLength: UInt16, offset: UInt16 = 0) -> [UInt8] {
        LE.u16(offset) + LE.u16(maxLength) + Array(path.utf8)
    }

    /// WriteShort: `[offset u16][flags u8][path UTF-8][0x00][value…]`.
    public static func writeShort(path: String, value: [UInt8], flags: WriteFlags = [], offset: UInt16 = 0) -> [UInt8] {
        LE.u16(offset) + [flags.rawValue] + Array(path.utf8) + [0x00] + value
    }

    /// StatShort: `[path UTF-8]` → u32 size.
    public static func statShort(path: String) -> [UInt8] { Array(path.utf8) }

    /// Open: `[flags u8][path UTF-8]` → `[handle u16]`.
    public static func open(path: String, flags: WriteFlags = []) -> [UInt8] { [flags.rawValue] + Array(path.utf8) }

    /// Read (handle): `[handle u16][offset u16][maxLen u8]`.
    public static func read(handle: UInt16, offset: UInt16 = 0, maxLength: UInt8) -> [UInt8] {
        LE.u16(handle) + LE.u16(offset) + [maxLength]
    }

    /// Write (handle): `[handle u16][offset u16][value…]`.
    public static func write(handle: UInt16, value: [UInt8], offset: UInt16 = 0) -> [UInt8] {
        LE.u16(handle) + LE.u16(offset) + value
    }

    /// Watch: `[handle][period][round(ackTimeoutMs/1.25)][offset][size]`, five u16 LE (10 bytes).
    /// `size` ≤ 255. Nil if out of range.
    public static func watch(handle: UInt16, periodMs: UInt16 = 250, ackTimeoutMs: Double = 500,
                             offset: UInt16 = 0, size: UInt16) -> [UInt8]? {
        guard size <= 255, ackTimeoutMs >= 0, ackTimeoutMs / 1.25 <= Double(UInt16.max) else { return nil }
        let ticks = UInt16((ackTimeoutMs / 1.25).rounded())
        return LE.u16(handle) + LE.u16(periodMs) + LE.u16(ticks) + LE.u16(offset) + LE.u16(size)
    }

    /// Unwatch / Stat / Close: `[handle u16]`.
    public static func handle(_ h: UInt16) -> [UInt8] { LE.u16(h) }

    /// Ack events: repeated `[seq u16][opcode u8]`.
    public static func ack(_ events: [(seq: UInt16, opcode: UInt8)]) -> [UInt8] {
        events.flatMap { LE.u16($0.seq) + [$0.opcode] }
    }

    /// PruneFileHandles: `[sticky u8][round(timeoutMs/1.25) u16]`.
    public static func prune(sticky: Bool, timeoutMs: Double) -> [UInt8] {
        [sticky ? 1 : 0] + LE.u16(UInt16(min(Double(UInt16.max), max(0, (timeoutMs / 1.25).rounded()))))
    }
}

/// GetLimits reply: `[maxPayload u16][maxOpenFiles u16][maxInFlight u16]`.
public struct DeviceLimits: Sendable, Equatable {
    public let maxPayload: UInt16
    public let maxOpenFiles: UInt16
    public let maxInFlight: UInt16

    public init(maxPayload: UInt16, maxOpenFiles: UInt16, maxInFlight: UInt16) {
        self.maxPayload = maxPayload
        self.maxOpenFiles = maxOpenFiles
        self.maxInFlight = maxInFlight
    }

    public static func decode(_ b: [UInt8]) -> DeviceLimits? {
        guard let a = LE.u16(b, at: 0), let c = LE.u16(b, at: 2), let d = LE.u16(b, at: 4) else { return nil }
        return DeviceLimits(maxPayload: a, maxOpenFiles: c, maxInFlight: d)
    }

    public var bytes: [UInt8] { LE.u16(maxPayload) + LE.u16(maxOpenFiles) + LE.u16(maxInFlight) }
}

/// Hex rendering of frames for the diagnostics log, with auth bytes redacted (§5.6, §12.3).
public enum FrameLog {
    public static func describe(command f: CommandFrame) -> String {
        let body = f.opcode == .unlock ? "<redacted \(f.payload.count) B>" : Hex.string(f.payload)
        return "TX seq=\(f.seq) op=\(f.opcode) \(body)"
    }

    /// `requestOpcode` is what the reply answers; SEED replies are redacted too.
    public static func describe(reply f: ReplyFrame, requestOpcode: Opcode?) -> String {
        let redact = requestOpcode == .seed || requestOpcode == .unlock
        let body = redact ? "<redacted \(f.data.count) B>" : Hex.string(f.data)
        return "RX seq=\(f.seq) status=\(f.status) \(body)"
    }
}

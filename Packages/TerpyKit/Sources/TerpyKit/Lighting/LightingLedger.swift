// LightingLedger.swift — the last-writes diagnostics ledger for lighting (R7).
// Every lighting read and write is recorded: path, bytes (hex), result, device status code
// (errno), what the read-back said and which colour format was used. Nothing is swallowed:
// a refused or failed write is an entry, not a silent `try?`.
import Foundation

public struct LightingLedgerEntry: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case write, read }
    public enum Result: String, Sendable { case ok, warning, failed }

    public var id: Int
    public var time: Date
    public var kind: Kind
    public var path: String
    /// Hex of the value (first 48 bytes; `byteCount` has the true length).
    public var bytesHex: String
    public var byteCount: Int
    public var result: Result
    /// Device status code when the device refused (e.g. 22 invalid value, 2 path not found).
    public var errno: UInt8?
    /// "matched", "differs: <hex>", "unreadable (status 2)", "skipped" — nil for reads.
    public var readBack: String?
    /// Colour format used for lantern colour writes ("cbor", "legacy8", "mirror").
    public var format: String?
    public var note: String?

    public var summary: String {
        var s = "\(kind == .write ? "W" : "R") \(path) [\(byteCount) B] \(bytesHex.isEmpty ? "-" : bytesHex) → \(result.rawValue)"
        if let errno { s += " errno \(errno)" }
        if let readBack { s += " · read-back \(readBack)" }
        if let format { s += " · format \(format)" }
        if let note { s += " · \(note)" }
        return s
    }
}

public final class LightingLedger: @unchecked Sendable {
    public static let capacity = 80
    private let lock = NSLock()
    private var items: [LightingLedgerEntry] = []
    private var next = 1
    private let now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = { Date() }) { self.now = now }

    public static func hex(_ bytes: [UInt8], limit: Int = 48) -> String {
        let digits = Array("0123456789abcdef")
        let head = bytes.prefix(limit).map { String([digits[Int($0 >> 4)], digits[Int($0 & 0xF)]]) }.joined()
        return bytes.count > limit ? head + "…" : head
    }

    /// Status code carried by a device refusal, if the error is one.
    public static func errno(of error: Error) -> UInt8? {
        if case TerpyError.protocolError(let code, _) = error { return code }
        return nil
    }

    @discardableResult
    public func record(kind: LightingLedgerEntry.Kind, path: String, bytes: [UInt8], result: LightingLedgerEntry.Result,
                       errno: UInt8? = nil, readBack: String? = nil, format: String? = nil, note: String? = nil) -> LightingLedgerEntry {
        lock.lock(); defer { lock.unlock() }
        let e = LightingLedgerEntry(id: next, time: now(), kind: kind, path: path, bytesHex: Self.hex(bytes),
                                    byteCount: bytes.count, result: result, errno: errno, readBack: readBack,
                                    format: format, note: note)
        next += 1
        items.append(e)
        if items.count > Self.capacity { items.removeFirst(items.count - Self.capacity) }
        return e
    }

    /// Oldest first.
    public var entries: [LightingLedgerEntry] { lock.lock(); defer { lock.unlock() }; return items }

    public func clear() { lock.lock(); items.removeAll(); lock.unlock() }

    /// Lines for the diagnostics export (oldest first).
    public func exportLines() -> [String] {
        let f = ISO8601DateFormatter()
        let list = entries
        if list.isEmpty { return ["No lighting writes yet."] }
        return list.map { "\(f.string(from: $0.time))  \($0.summary)" }
    }
}

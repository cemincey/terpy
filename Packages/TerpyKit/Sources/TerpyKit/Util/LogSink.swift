import Foundation

public enum LogLevel: Int, Sendable, Comparable {
    case debug, info, warning, error
    public static func < (a: LogLevel, b: LogLevel) -> Bool { a.rawValue < b.rawValue }
}

/// Where TerpyKit logs go. The app bridges this to `os.Logger` (§5.6).
/// Callers must already have redacted auth bytes (see `FrameLog.describe`).
public protocol LogSink: Sendable {
    func log(_ level: LogLevel, _ message: String)
}

/// Discards everything.
public struct NullLogSink: LogSink {
    public init() {}
    public func log(_ level: LogLevel, _ message: String) {}
}

/// Keeps the last `capacity` lines in memory — the diagnostics ring buffer (§5.6) and a test helper.
public final class RingBufferLogSink: LogSink, @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    public let capacity: Int

    public init(capacity: Int = 5000) { self.capacity = capacity }

    public func log(_ level: LogLevel, _ message: String) {
        lock.withLock {
            lines.append("[\(level)] \(message)")
            if lines.count > capacity { lines.removeFirst(lines.count - capacity) }
        }
    }

    public var snapshot: [String] { lock.withLock { lines } }
}

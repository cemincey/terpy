import Foundation
import os

/// Persistent, line-based log of background behaviour (launches, wakes, link changes, cycles,
/// Live Activity starts/refusals). The diagnostics ring buffer lives in memory and is lost when iOS
/// terminates Terpy in the background; this file survives, so the M9 locked-phone test can be
/// read afterwards (Settings → Background → Export background log). No device bytes, no secrets.
@MainActor
final class BackgroundLog {
    static let maxLines = 1500

    let url: URL
    private var lines: [String]
    private let logger = Logger(subsystem: "com.terpy.app", category: "background")
    private let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private var dirty = false
    private var flushTask: Task<Void, Never>?

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Terpy", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("background-log.txt")
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        lines = existing.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }

    var count: Int { lines.count }

    func note(_ message: String, appState: String) {
        let line = "\(stamp.string(from: Date())) [\(appState)] \(message)"
        logger.info("\(line, privacy: .public)")
        lines.append(line)
        if lines.count > Self.maxLines { lines.removeFirst(lines.count - Self.maxLines) }
        dirty = true
        // In the background a deferred write may never run (the app can be suspended any moment).
        if appState == "fg" { scheduleFlush() } else { flush() }
    }

    /// Writes now (used when entering the background, where a deferred write may never run).
    func flush() {
        flushTask?.cancel()
        flushTask = nil
        guard dirty else { return }
        dirty = false
        let text = lines.joined(separator: "\n") + "\n"
        try? Data(text.utf8).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.flushTask = nil
            self?.flush()
        }
    }
}

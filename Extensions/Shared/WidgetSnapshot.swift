import Foundation
import SwiftUI

// Compiled into BOTH the app and the TerpyWidgets extension (project.yml).

/// What the app shares with widgets (§5.5): a small JSON file in the App Group container.
/// Widgets never touch Bluetooth; they render the last snapshot the app wrote.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct LastSession: Codable, Equatable, Sendable {
        var endedAt: Date
        var profileName: String
        var colorHex: UInt32
        var peakF: Int
        var durationS: Int
        var ripScore: Int?
    }

    var updatedAt: Date
    var deviceName: String
    var isDemo: Bool
    var connected: Bool
    /// "Connected", "Waiting for device", "Heating · 512°F", …
    var statusText: String
    /// `DialPhase` raw value (idle, preheat, ready, active, cooldown).
    var phase: String
    var batteryPct: Int?
    var charging: Bool
    var lastSession: LastSession?
    /// Latest Rip Score (from the last scored faceoff cycle; Demo shows its best score).
    var lastRipScore: Int?
    /// Faceoff rank name and rating (M7 fills these).
    var rankName: String?
    var rating: Int?
    var todayCycles: Int

    static let placeholder = WidgetSnapshot(
        updatedAt: Date(), deviceName: "Proxy", isDemo: true, connected: true,
        statusText: "Connected", phase: "idle", batteryPct: 78, charging: false,
        lastSession: LastSession(endedAt: Date().addingTimeInterval(-1800), profileName: "Balanced",
                                 colorHex: 0xFFC46B, peakF: 525, durationS: 42, ripScore: 87),
        lastRipScore: 87, rankName: "Gold II", rating: 1420, todayCycles: 3)
}

/// Reads and writes the snapshot file. Missing group container → reads return nil, writes no-op.
enum SnapshotStore {
    static let fileName = "widget-snapshot.json"
    static let pendingPreheatFile = "pending-preheat.json"

    static var url: URL? { AppGroup.containerURL?.appendingPathComponent(fileName) }

    static func read() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(WidgetSnapshot.self, from: data)
    }

    @discardableResult
    static func write(_ snapshot: WidgetSnapshot) -> Bool {
        guard let url else { return false }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(snapshot) else { return false }
        return (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    // MARK: Pending "Preheat in Terpy" request (Control / Shortcut → app confirmation, §12.1)

    /// Written when the Control's intent runs outside the app process; the app shows its
    /// confirmation the next time it becomes active (within 2 minutes). It never starts heat itself.
    static func markPendingPreheat(now: Date = Date()) {
        guard let url = AppGroup.containerURL?.appendingPathComponent(pendingPreheatFile) else { return }
        try? Data(ISO8601DateFormatter().string(from: now).utf8).write(to: url, options: .atomic)
    }

    /// Returns true (and clears the flag) when a request newer than `maxAge` is waiting.
    static func takePendingPreheat(now: Date = Date(), maxAge: TimeInterval = 120) -> Bool {
        guard let url = AppGroup.containerURL?.appendingPathComponent(pendingPreheatFile),
              let data = try? Data(contentsOf: url) else { return false }
        try? FileManager.default.removeItem(at: url)
        guard let s = String(data: data, encoding: .utf8),
              let at = ISO8601DateFormatter().date(from: s) else { return false }
        return now.timeIntervalSince(at) <= maxAge && now >= at.addingTimeInterval(-5)
    }
}

extension Color {
    /// 0xRRGGBB → Color (the app's `Color(hex:)` lives in App/Theme, which the extension doesn't compile).
    init(terpyHex hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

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
    /// The chosen theme's widget palette (v1.1 N2). Optional so snapshots written by older builds
    /// still decode; nil → the extension uses `WidgetPalette.fallback` (the pre-v1.1 colours).
    var palette: WidgetPalette? = nil
    /// The owner's temperature unit (nil = Fahrenheit, for snapshots written by older builds).
    var celsius: Bool? = nil

    /// After this long without a write from the app, a widget stops claiming a live state.
    static let staleAfter: TimeInterval = 120

    func isStale(at date: Date) -> Bool { date.timeIntervalSince(updatedAt) > Self.staleAfter }

    /// "Last seen 5 minutes ago": what a widget shows instead of "Connected" / "Heating" once the
    /// snapshot is older than `staleAfter` (the app may have been closed or killed since).
    func lastSeenText(at date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return "Last seen " + f.localizedString(for: updatedAt, relativeTo: date)
    }

    /// The status line to show: the snapshot's own while fresh, else when it was last seen.
    func statusLine(at date: Date) -> String { isStale(at: date) ? lastSeenText(at: date) : statusText }

    static let placeholder = WidgetSnapshot(
        updatedAt: Date(), deviceName: "Proxy", isDemo: true, connected: true,
        statusText: "Connected", phase: "idle", batteryPct: 78, charging: false,
        lastSession: LastSession(endedAt: Date().addingTimeInterval(-1800), profileName: "Balanced",
                                 colorHex: 0xFFC46B, peakF: 525, durationS: 42, ripScore: 87),
        lastRipScore: 87, rankName: "Gold II", rating: 1420, todayCycles: 3)
}

/// Which face a plate widget draws with. A capability written by the app, never a theme id.
enum WidgetFace: String, Codable, Equatable, Hashable, Sendable {
    case mono, condensed, serif, system
}

/// Theme colours the widgets and Live Activities draw with, as 0xRRGGBB. The app writes the
/// chosen theme's resolved values into the snapshot, including light palettes; the extension can't compile App/Theme.
struct WidgetPalette: Codable, Equatable, Hashable, Sendable {
    var background: UInt32
    var text: UInt32
    var accent: UInt32
    var accent2: UInt32
    /// Drawing capabilities, not theme identifiers. Nil preserves all pre-R4 rendering.
    var plateStyle: Bool? = nil
    /// Reserved for destructive actions, always accompanied by △ and a plain-text label.
    var alarm: UInt32? = nil
    /// The resolved sub-palette, including Albedo (not a drawing switch).
    var variantID: String? = nil
    /// Plate typeface. Nil = the historical IBM Plex Mono.
    var face: WidgetFace? = nil
    /// Registration marks in the corners of a plate. Nil = on (the pre-R10 plate).
    var marks: Bool? = nil
    /// Ruled-paper rules (a bottom rule and a left margin). Nil = off.
    var rules: Bool? = nil

    var usesPlate: Bool { plateStyle == true }

    /// Pure, extension-local meter maths: never show completion before 1; tolerate bad data.
    static func filledCells(progress: Double, count: Int) -> Int {
        guard count > 0, progress.isFinite else { return 0 }
        if progress >= 1 { return count }
        return Int((max(0, progress) * Double(count)).rounded(.down))
    }

    /// Today's (pre-v1.1) fixed widget colours: dark plum/ember background, white text, Ember, Ice.
    static let fallback = WidgetPalette(background: 0x1A1420, text: 0xFFFFFF, accent: 0xFF8A3D, accent2: 0x7FE3FF)
}

/// Reads and writes the snapshot file. Missing group container → reads return nil, writes no-op.
enum SnapshotStore {
    static let fileName = "widget-snapshot.json"
    static let pendingLaunchFile = "pending-launch.json"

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

    // MARK: Pending launch request (Control / Shortcut running outside the app → app, §12.1)

    /// What a Shortcut or Control asked for while it ran outside the app process.
    /// Nothing here starts heat: `.preheat` only makes the app show its confirmation sheet.
    struct PendingLaunch: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case preheat, faceoff }
        var kind: Kind
        /// Slot to select before the confirmation shows (0-based, like `ProfileChip.id`); preheat only.
        var slot: Int?
        var at: Date
    }

    static func markPendingLaunch(_ kind: PendingLaunch.Kind, slot: Int? = nil, now: Date = Date()) {
        guard let url = AppGroup.containerURL?.appendingPathComponent(pendingLaunchFile) else { return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(PendingLaunch(kind: kind, slot: slot, at: now)) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Returns (and clears) a request newer than `maxAge`, else nil.
    static func takePendingLaunch(now: Date = Date(), maxAge: TimeInterval = 120) -> PendingLaunch? {
        guard let url = AppGroup.containerURL?.appendingPathComponent(pendingLaunchFile),
              let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let req = try? dec.decode(PendingLaunch.self, from: data) else { return nil }
        return now.timeIntervalSince(req.at) <= maxAge && now >= req.at.addingTimeInterval(-5) ? req : nil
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

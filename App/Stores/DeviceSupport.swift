import Foundation
import os
import SwiftUI
import TerpyKit

/// The BLE access key, read at runtime from the `TerpyAccessKeyHex` Info.plist key, which the build
/// fills from `PUFFCO_ACCESS_KEY_HEX` (Config/Terpy.xcconfig → optional Config/Secrets.xcconfig,
/// written in CI from the PUFFCO_ACCESS_KEY secret). Never logged, never shown (§12.3).
enum AccessKeyProvider {
    static func load(bundle: Bundle = .main) -> AccessKey? {
        guard let hex = bundle.object(forInfoDictionaryKey: "TerpyAccessKeyHex") as? String,
              !hex.isEmpty, !hex.hasPrefix("$(") else { return nil }
        return AccessKey(hex: hex)
    }
}

/// Fixed fixture key for Demo mode's virtual Proxy (bytes 00…0f, same as the TerpyKit tests).
/// It only unlocks `MockPuffco`; it is not, and never becomes, a real device key.
enum DemoKey {
    static let key = AccessKey(bytes: Array(0..<16))!
}

/// First-connect backups on disk: Application Support/Terpy/Backups/<device-id>/first-connect-<time>.json.
enum BackupStore {
    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Terpy/Backups", isDirectory: true)
    }

    static func folder(for deviceID: UUID) -> URL {
        root.appendingPathComponent(deviceID.uuidString, isDirectory: true)
    }

    static func firstConnectBackup(for deviceID: UUID) -> URL? {
        let dir = folder(for: deviceID)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("first-connect-") }.sorted { $0.path < $1.path }.first
    }

    @discardableResult
    static func saveFirstConnect(_ backup: DeviceBackup, deviceID: UUID) throws -> URL {
        let dir = folder(for: deviceID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: backup.capturedAt).replacingOccurrences(of: ":", with: "-")
        let url = dir.appendingPathComponent("first-connect-\(stamp).json")
        try backup.encoded().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }

    static func allBackups() -> [URL] {
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.flatMap { (try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "json" }
            .sorted { $0.path < $1.path }
    }
}

/// Bridges TerpyKit's `LogSink` to `os.Logger` (§5.6) and the diagnostics ring buffer.
/// Debug lines (frames) go only to the ring buffer; everything else also to os_log as private text.
final class AppLogSink: LogSink, @unchecked Sendable {
    let ring: DiagnosticsLog
    private let logger = Logger(subsystem: "com.terpy.app", category: "ble")

    init(ring: DiagnosticsLog) { self.ring = ring }

    func log(_ level: LogLevel, _ message: String) {
        ring.log(level, message)
        switch level {
        case .debug: break
        case .info: logger.info("\(message, privacy: .private)")
        case .warning: logger.warning("\(message, privacy: .private)")
        case .error: logger.error("\(message, privacy: .private)")
        }
    }
}

/// A profile slot as the shell UI shows it (Home chips, picker, Heat segment).
struct ProfileChip: Identifiable, Hashable, Sendable {
    var id: Int
    var name: String
    var tempF: Int
    var seconds: Int
    var colorHex: UInt32

    var color: Color { Color(hex: colorHex) }

    /// Slot colors until M6 decodes the Proxy's CBOR colors.
    static let slotColors: [UInt32] = [0x7FE3FF, 0xFFC46B, 0xFF8A3D, 0x9B8CFF]
}

/// Connection status the UI shows (status rail, onboarding connect step, Diagnostics).
enum LinkStatus: Equatable, Sendable {
    case none
    case connecting
    case unlocking
    case readingDevice
    case connected
    case reconnecting(inSeconds: Int)
    case waitingForDevice           // pending connect while backgrounded / out of range
    case keyMissing
    case failed(String)

    var isConnected: Bool { self == .connected }

    var label: String {
        switch self {
        case .none: "Not connected"
        case .connecting: "Connecting…"
        case .unlocking: "Unlocking…"
        case .readingDevice: "Reading device…"
        case .connected: "Connected"
        case .reconnecting(let s): s > 0 ? "Reconnecting in \(s)s" : "Reconnecting…"
        case .waitingForDevice: "Waiting for device"
        case .keyMissing: "Unlock key missing"
        case .failed: "Connection failed"
        }
    }

    /// Plain-language detail + next step for the UI.
    var detail: String? {
        switch self {
        case .keyMissing:
            "This build has no Puffco unlock key, so Terpy can't talk to a real device. Demo mode still works. Rebuild the IPA after the PUFFCO_ACCESS_KEY secret is set."
        case .failed(let why): why
        case .waitingForDevice: "Terpy reconnects automatically when the device is awake and in range. Don't force-quit Terpy."
        default: nil
        }
    }
}

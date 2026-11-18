@preconcurrency import CoreBluetooth
import Foundation
import Observation
import TerpyKit

/// A Puffco seen in the current scan (onboarding list).
struct DiscoveredDevice: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var model: String
    var rssi: Int
    var tested: Bool
    var lastSeen: Date
}

/// A device the owner claimed in onboarding. Only claimed devices are ever connected (§5.3, §12.1).
struct ClaimedDevice: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var nickname: String
    var advertisedName: String
    let claimedAt: Date
}

/// App-facing Bluetooth layer (§5.3): Bluetooth state, the onboarding scan, the claimed-device
/// list and transports for claimed devices. It never connects to anything by itself except a
/// pending connect to a claimed device; `DeviceStore` drives sessions.
///
/// API for later milestones: `transport(for:)` (claimed only), `pendingConnect(_:)`,
/// `onUnsolicitedConnect`, `onDisconnect`, `claimed`, `bluetooth`.
@MainActor
@Observable
final class ConnectionManager {

    enum Bluetooth: Equatable {
        case notStarted, unknown, resetting, unsupported, unauthorized, poweredOff, poweredOn

        var isReady: Bool { self == .poweredOn }

        /// Plain-language problem + next step, nil when fine.
        var problem: String? {
            switch self {
            case .unauthorized: "Terpy isn't allowed to use Bluetooth. Turn it on in Settings → Privacy & Security → Bluetooth → Terpy."
            case .poweredOff: "Bluetooth is off. Turn it on in Control Center."
            case .unsupported: "This device doesn't support Bluetooth LE."
            case .resetting: "Bluetooth is restarting. Try again in a moment."
            default: nil
            }
        }
    }

    private(set) var bluetooth: Bluetooth = .notStarted
    private(set) var isScanning = false
    private(set) var discovered: [DiscoveredDevice] = []
    private(set) var claimed: [ClaimedDevice] = []

    /// A claimed device connected on its own (restore / pending connect) → reconnect the session.
    var onUnsolicitedConnect: ((UUID) -> Void)?
    var onDisconnect: ((UUID, String?) -> Void)?
    var onBluetoothReady: (() -> Void)?
    /// Bluetooth went from on to off/resetting/unauthorized: links are gone now (N1 S8).
    var onBluetoothLost: (() -> Void)?

    private var central: BLECentral?
    private var wantsScan = false
    private let defaults: UserDefaults
    private let persist: Bool
    private static let claimedKey = "terpy.claimedDevices"

    init(defaults: UserDefaults = .standard, persist: Bool = true) {
        self.defaults = defaults
        self.persist = persist
        if persist, let data = defaults.data(forKey: Self.claimedKey),
           let list = try? JSONDecoder().decode([ClaimedDevice].self, from: data) {
            claimed = list
        }
    }

    var isActive: Bool { central != nil }
    var primary: ClaimedDevice? { claimed.first }

    /// Create the central (shows the permission prompt the first time). Idempotent.
    func activate() {
        guard central == nil else { return }
        bluetooth = .unknown
        let sink = BLECentral.Sink(
            state: { [weak self] s in Task { @MainActor in self?.update(state: s) } },
            advertisement: { [weak self] ad in Task { @MainActor in self?.saw(ad) } },
            unsolicitedConnect: { [weak self] id in Task { @MainActor in self?.unsolicited(id) } },
            disconnected: { [weak self] id, reason in Task { @MainActor in self?.onDisconnect?(id, reason) } },
            restored: { _ in }   // restored links reconnect through unsolicitedConnect / DeviceStore.resume()
        )
        central = BLECentral(sink: sink)
    }

    // MARK: Scan (onboarding, foreground)

    func startScan() {
        activate()
        wantsScan = true
        discovered.removeAll()
        guard bluetooth.isReady else { return }   // starts in update(state:) once powered on
        central?.startScan()
        isScanning = true
    }

    func stopScan() {
        wantsScan = false
        central?.stopScan()
        isScanning = false
    }

    private func saw(_ ad: Advertisement) {
        let name = ad.name ?? "Puffco"
        if let i = discovered.firstIndex(where: { $0.id == ad.id }) {
            discovered[i].rssi = ad.rssi
            discovered[i].name = name
            discovered[i].lastSeen = Date()
        } else {
            discovered.append(DiscoveredDevice(id: ad.id, name: name, model: PuffcoScanFilter.modelGuess(name: ad.name),
                                               rssi: ad.rssi, tested: PuffcoScanFilter.isTestedModel(name: ad.name), lastSeen: Date()))
        }
        discovered.sort { $0.rssi > $1.rssi }
    }

    private func update(state: CBManagerState) {
        let wasReady = bluetooth.isReady
        bluetooth = switch state {
        case .poweredOn: .poweredOn
        case .poweredOff: .poweredOff
        case .unauthorized: .unauthorized
        case .unsupported: .unsupported
        case .resetting: .resetting
        default: .unknown
        }
        if bluetooth.isReady {
            if wantsScan { central?.startScan(); isScanning = true }
            onBluetoothReady?()
        } else {
            isScanning = false
            if wasReady { onBluetoothLost?() }
        }
    }

    private func unsolicited(_ id: UUID) {
        guard isClaimed(id) else {
            // Never keep a link to an unclaimed device (§5.3).
            central?.cancel(id: id)
            return
        }
        onUnsolicitedConnect?(id)
    }

    // MARK: Claiming

    func isClaimed(_ id: UUID) -> Bool { claimed.contains { $0.id == id } }

    @discardableResult
    func claim(_ device: DiscoveredDevice) -> ClaimedDevice {
        if let existing = claimed.first(where: { $0.id == device.id }) { return existing }
        let c = ClaimedDevice(id: device.id, nickname: device.name, advertisedName: device.name, claimedAt: Date())
        claimed.insert(c, at: 0)
        save()
        return c
    }

    func rename(_ id: UUID, to nickname: String) {
        guard let i = claimed.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        claimed[i].nickname = trimmed.isEmpty ? claimed[i].advertisedName : String(trimmed.prefix(32))
        save()
    }

    func forget(_ id: UUID) {
        central?.cancel(id: id)
        claimed.removeAll { $0.id == id }
        save()
    }

    private func save() {
        guard persist, let data = try? JSONEncoder().encode(claimed) else { return }
        defaults.set(data, forKey: Self.claimedKey)
    }

    // MARK: Transports (claimed devices only)

    func transport(for id: UUID) -> CoreBluetoothTransport? {
        guard isClaimed(id) else { return nil }
        activate()
        return central?.transport(for: id)
    }

    func pendingConnect(_ id: UUID) {
        guard isClaimed(id) else { return }
        central?.pendingConnect(id)
    }

    func cancelLink(_ id: UUID) { central?.cancel(id: id) }
}

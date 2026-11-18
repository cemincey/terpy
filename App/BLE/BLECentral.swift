@preconcurrency import CoreBluetooth
import Foundation
import TerpyKit

/// One advertisement that passed `PuffcoScanFilter`.
struct Advertisement: Sendable, Equatable {
    let id: UUID
    let name: String?
    let rssi: Int
    let match: PuffcoScanFilter.Match
}

/// Owns the single `CBCentralManager` (§5.3), created with a restore identifier so iOS can
/// relaunch Terpy for BLE events and hand back the peripherals it was connected/connecting to.
/// Runs entirely on `BLEQueue.queue`; reports to `ConnectionManager` through `sink` closures.
final class BLECentral: NSObject, CBCentralManagerDelegate, @unchecked Sendable {

    struct Sink: Sendable {
        var state: @Sendable (CBManagerState) -> Void = { _ in }
        var advertisement: @Sendable (Advertisement) -> Void = { _ in }
        /// A claimed peripheral connected without a parked connect() (restored / pending connect).
        var unsolicitedConnect: @Sendable (UUID) -> Void = { _ in }
        var disconnected: @Sendable (UUID, String?) -> Void = { _, _ in }
        var restored: @Sendable ([UUID]) -> Void = { _ in }
    }

    static let restoreIdentifier = "com.terpy.central"

    private var manager: CBCentralManager!
    private let sink: Sink
    // BLEQueue only.
    private var transports: [UUID: CoreBluetoothTransport] = [:]
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var awaitingConnect: Set<UUID> = []
    /// Pending connects asked for while the old link was still `.disconnecting` (N1 B4): armed
    /// from `didDisconnect`, because `connect` on a disconnecting peripheral arms nothing.
    private var connectAfterDisconnect: Set<UUID> = []

    /// Creating the manager is what shows the Bluetooth permission prompt, so this happens only
    /// when the owner continues past the Bluetooth onboarding step or a device is already claimed.
    init(sink: Sink) {
        self.sink = sink
        super.init()
        manager = CBCentralManager(delegate: self, queue: BLEQueue.queue, options: [
            CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier,
            CBCentralManagerOptionShowPowerAlertKey: true,
        ])
    }

    // MARK: Scan

    /// Broad scan, filtered in software (§6.2): whether the Proxy advertises the Lorax service UUID is
    /// unknown (§13 #1), and a UUID-filtered scan would hide it if it doesn't. Foreground only.
    func startScan() {
        BLEQueue.queue.async { [self] in
            guard manager.state == .poweredOn else { return }
            manager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
    }

    func stopScan() {
        BLEQueue.queue.async { [self] in if manager.isScanning { manager.stopScan() } }
    }

    // MARK: Peripherals

    /// Transport for a known identifier (from a scan, restoration or `retrievePeripherals`).
    func transport(for id: UUID) -> CoreBluetoothTransport? {
        BLEQueue.queue.sync {
            if let t = transports[id] { return t }
            guard let p = peripherals[id] ?? manager.retrievePeripherals(withIdentifiers: [id]).first else { return nil }
            peripherals[id] = p
            let t = CoreBluetoothTransport(peripheral: p, central: self)
            transports[id] = t
            return t
        }
    }

    /// Parked connect from a transport (BLEQueue).
    func connect(_ p: CBPeripheral) {
        awaitingConnect.insert(p.identifier)
        manager.connect(p, options: nil)
    }

    /// Pending connect with no timeout: iOS completes it whenever the device comes back in range,
    /// waking Terpy in the background (§4). `unsolicitedConnect` fires when it does.
    func pendingConnect(_ id: UUID) {
        BLEQueue.queue.async { [self] in
            guard manager.state == .poweredOn else { return }
            guard let p = peripherals[id] ?? manager.retrievePeripherals(withIdentifiers: [id]).first else { return }
            peripherals[id] = p
            if transports[id] == nil { transports[id] = CoreBluetoothTransport(peripheral: p, central: self) }
            switch p.state {
            case .disconnected: manager.connect(p, options: nil)
            case .disconnecting: connectAfterDisconnect.insert(id)
            default: break
            }
        }
    }

    /// BLEQueue.
    func cancel(_ p: CBPeripheral) {
        awaitingConnect.remove(p.identifier)
        manager.cancelPeripheralConnection(p)
    }

    /// Forget / Demo switch: no pending connect may survive the cancel.
    private func cancelAll(_ p: CBPeripheral) {
        connectAfterDisconnect.remove(p.identifier)
        cancel(p)
    }

    /// Cancels any link or pending connect to `id` (forget / Demo switch).
    func cancel(id: UUID) {
        BLEQueue.queue.async { [self] in
            if let p = peripherals[id] { cancelAll(p) }
        }
    }

    var state: CBManagerState { BLEQueue.queue.sync { manager.state } }

    // MARK: CBCentralManagerDelegate (BLEQueue)

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn {
            // Power off / reset / unauthorized: CoreBluetooth sends no didDisconnect for the links it
            // just dropped, so close every transport now (N1 S8) — sessions see the link go down at once.
            awaitingConnect.removeAll()
            for t in transports.values { t.centralDidDisconnect(nil, reason: "Bluetooth \(Self.describe(central.state))") }
        }
        sink.state(central.state)
    }

    static func describe(_ s: CBManagerState) -> String {
        switch s {
        case .poweredOff: "turned off"
        case .resetting: "resetting"
        case .unauthorized: "not allowed"
        case .unsupported: "unsupported"
        default: "unavailable"
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        for p in restored {
            peripherals[p.identifier] = p
            if transports[p.identifier] == nil { transports[p.identifier] = CoreBluetoothTransport(peripheral: p, central: self) }
        }
        sink.restored(restored.map(\.identifier))
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let services = ((advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []).map(\.uuidString)
        let mfg = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data).map { [UInt8]($0) }
        guard let match = PuffcoScanFilter.match(name: name, serviceUUIDs: services, manufacturerData: mfg) else { return }
        let rssi = RSSI.intValue
        guard rssi != 127 else { return }   // 127 = "not available"
        peripherals[peripheral.identifier] = peripheral
        sink.advertisement(Advertisement(id: peripheral.identifier, name: name, rssi: rssi, match: match))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let id = peripheral.identifier
        let parked = awaitingConnect.remove(id) != nil
        transports[id]?.centralDidConnect()
        if !parked { sink.unsolicitedConnect(id) }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        awaitingConnect.remove(peripheral.identifier)
        transports[peripheral.identifier]?.centralDidFailToConnect(error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier
        if awaitingConnect.remove(id) != nil {
            transports[id]?.centralDidFailToConnect(error)
        }
        transports[id]?.centralDidDisconnect(error)
        sink.disconnected(id, error?.localizedDescription)
        if connectAfterDisconnect.remove(id) != nil, manager.state == .poweredOn {
            manager.connect(peripheral, options: nil)   // the pending connect asked for while disconnecting
        }
    }
}

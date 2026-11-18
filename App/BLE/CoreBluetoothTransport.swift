@preconcurrency import CoreBluetooth
import Foundation
import TerpyKit

/// The one serial queue all CoreBluetooth work runs on (central + every peripheral).
enum BLEQueue {
    static let queue = DispatchQueue(label: "com.terpy.ble", qos: .userInitiated)
}

extension PuffcoCharacteristic {
    var cbuuid: CBUUID { CBUUID(string: uuid) }

    init?(_ uuid: CBUUID) {
        guard let c = PuffcoCharacteristic.allCases.first(where: { CBUUID(string: $0.uuid) == uuid }) else { return nil }
        self = c
    }
}

/// `PuffcoTransport` over one CoreBluetooth peripheral (§5.3). Every delegate callback and every
/// piece of mutable state lives on `BLEQueue.queue`; async calls hop onto it and park a
/// continuation that the matching delegate callback (or a timeout, or a disconnect) resumes.
///
/// Created only by `BLECentral` and only for a claimed device (`ConnectionManager` guards that).
final class CoreBluetoothTransport: NSObject, PuffcoTransport, CBPeripheralDelegate, @unchecked Sendable {

    let peripheral: CBPeripheral
    let identifier: UUID
    /// One live consumer: each new `DeviceSession` gets a fresh stream and the old one finishes (N1 S1).
    private let hub = TransportEventHub(buffering: 512)
    private weak var central: BLECentral?

    // All below: BLEQueue only.
    private typealias Waiter = (id: Int, cont: CheckedContinuation<[UInt8], Error>)
    private var waiters: [String: [Waiter]] = [:]
    private var nextWaiterID = 0
    private var characteristics: [PuffcoCharacteristic: CBCharacteristic] = [:]
    private var lastRSSI: Int?

    static let connectTimeoutS: Double = 10
    static let opTimeoutS: Double = 6

    init(peripheral: CBPeripheral, central: BLECentral) {
        self.peripheral = peripheral
        self.identifier = peripheral.identifier
        self.central = central
        super.init()
        peripheral.delegate = self
    }

    // MARK: PuffcoTransport

    func makeEventStream() -> AsyncStream<TransportEvent> { hub.makeStream() }

    /// A characteristic we can't find: on a live, discovered link it really is missing
    /// (unsupported); after a drop it is only the link that's gone (N1 S3). BLEQueue.
    private func missing(_ c: PuffcoCharacteristic) -> TerpyError {
        if peripheral.state != .connected || characteristics.isEmpty {
            return TerpyError.transport("disconnected: \(c) unavailable (link lost)")
        }
        return TerpyError.notSupported("\(c) missing")
    }

    func connect() async throws {
        _ = try await park("connect", timeout: Self.connectTimeoutS, onTimeout: { [weak self] in
            guard let self else { return }
            self.central?.cancel(self.peripheral)
        }) { [weak self] in
            guard let self else { return }
            if self.peripheral.state == .connected {
                self.resumeFirst("connect", .success([]))
            } else {
                guard let central = self.central else {
                    self.resumeFirst("connect", .failure(TerpyError.transport("Bluetooth is not ready")))
                    return
                }
                central.connect(self.peripheral)
            }
        }
    }

    /// Cancel the link and wait (≤ 3 s) for CoreBluetooth to report it closed, so the next
    /// connect never races the old link's didDisconnect (N1 S2).
    func disconnect() async {
        let linked = BLEQueue.queue.sync { peripheral.state != .disconnected }
        guard linked else { return }
        _ = try? await park("disconnect", timeout: 3) { [weak self] in
            guard let self else { return }
            if self.peripheral.state == .disconnected { self.resumeFirst("disconnect", .success([])); return }
            self.central?.cancel(self.peripheral)
        }
    }

    func discover() async throws -> Set<PuffcoCharacteristic> {
        _ = try await park("services", timeout: Self.opTimeoutS) { [weak self] in
            guard let self else { return }
            self.characteristics.removeAll()
            self.peripheral.discoverServices([CBUUID(string: PuffcoUUID.loraxService)])
        }
        return BLEQueue.queue.sync { Set(characteristics.keys) }
    }

    func write(_ bytes: [UInt8], to characteristic: PuffcoCharacteristic, withResponse: Bool) async throws {
        if withResponse {
            _ = try await park("write.\(characteristic.rawValue)", timeout: Self.opTimeoutS) { [weak self] in
                guard let self else { return }
                guard let ch = self.characteristics[characteristic] else {
                    self.resumeFirst("write.\(characteristic.rawValue)", .failure(self.missing(characteristic)))
                    return
                }
                guard self.fits(bytes, .withResponse) else {
                    self.resumeFirst("write.\(characteristic.rawValue)", .failure(TerpyError.outOfRange("frame of \(bytes.count) B exceeds the link MTU")))
                    return
                }
                self.peripheral.writeValue(Data(bytes), for: ch, type: .withResponse)
            }
        } else {
            // No-response writes have no callback; failing synchronously lets DeviceSession fall back (§6.1).
            try BLEQueue.queue.sync {
                guard peripheral.state == .connected else { throw TerpyError.transport("not connected") }
                guard let ch = characteristics[characteristic] else { throw missing(characteristic) }
                guard ch.properties.contains(.writeWithoutResponse) else {
                    throw TerpyError.transport("write without response not permitted")
                }
                guard fits(bytes, .withoutResponse) else { throw TerpyError.outOfRange("frame of \(bytes.count) B exceeds the link MTU") }
                peripheral.writeValue(Data(bytes), for: ch, type: .withoutResponse)
            }
        }
    }

    func read(_ characteristic: PuffcoCharacteristic) async throws -> [UInt8] {
        try await park("read.\(characteristic.rawValue)", timeout: Self.opTimeoutS) { [weak self] in
            guard let self else { return }
            guard let ch = self.characteristics[characteristic] else {
                self.resumeFirst("read.\(characteristic.rawValue)", .failure(self.missing(characteristic)))
                return
            }
            self.peripheral.readValue(for: ch)
        }
    }

    func setNotify(_ enabled: Bool, for characteristic: PuffcoCharacteristic) async throws {
        _ = try await park("notify.\(characteristic.rawValue)", timeout: Self.opTimeoutS) { [weak self] in
            guard let self else { return }
            guard let ch = self.characteristics[characteristic] else {
                self.resumeFirst("notify.\(characteristic.rawValue)", .failure(self.missing(characteristic)))
                return
            }
            if ch.isNotifying == enabled { self.resumeFirst("notify.\(characteristic.rawValue)", .success([])); return }
            self.peripheral.setNotifyValue(enabled, for: ch)
        }
    }

    func maximumWriteLength() async -> Int {
        BLEQueue.queue.sync { peripheral.maximumWriteValueLength(for: .withoutResponse) }
    }

    // MARK: Extras for Diagnostics

    /// Current RSSI in dBm (the last good reading if this one fails).
    func readRSSI() async -> Int? {
        _ = try? await park("rssi", timeout: 3) { [weak self] in self?.peripheral.readRSSI() }
        return BLEQueue.queue.sync { lastRSSI }
    }

    var isLinked: Bool { BLEQueue.queue.sync { peripheral.state == .connected } }

    // MARK: Called by BLECentral (BLEQueue)

    func centralDidConnect() {
        resumeFirst("connect", .success([]))
    }

    func centralDidFailToConnect(_ error: Error?) {
        resumeFirst("connect", .failure(TerpyError.transport(error?.localizedDescription ?? "connection failed")))
        resumeFirst("disconnect", .success([]))   // a cancelled pending connect is closed too
    }

    func centralDidDisconnect(_ error: Error?, reason override: String? = nil) {
        let reason = override ?? error?.localizedDescription ?? "link closed"
        characteristics.removeAll()
        // A parked disconnect() is waiting for exactly this; everything else failed as link lost.
        resumeFirst("disconnect", .success([]))
        failAll(TerpyError.transport("disconnected: \(reason)"))
        hub.yield(.disconnected(reason: reason))
    }

    // MARK: CBPeripheralDelegate (BLEQueue)

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { resumeFirst("services", .failure(TerpyError.transport(error.localizedDescription))); return }
        guard let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: PuffcoUUID.loraxService) }) else {
            // No Lorax service: legacy Flat ("Pikachu") firmware or not a Puffco. DeviceSession reports it.
            resumeFirst("services", .success([]))
            return
        }
        peripheral.discoverCharacteristics(PuffcoCharacteristic.allCases.map(\.cbuuid), for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error { resumeFirst("services", .failure(TerpyError.transport(error.localizedDescription))); return }
        for ch in service.characteristics ?? [] {
            if let kind = PuffcoCharacteristic(ch.uuid) { characteristics[kind] = ch }
        }
        resumeFirst("services", .success([]))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let kind = PuffcoCharacteristic(characteristic.uuid) else { return }
        let key = "read.\(kind.rawValue)"
        if hasWaiter(key) {
            if let error { resumeFirst(key, .failure(TerpyError.transport(error.localizedDescription))) }
            else { resumeFirst(key, .success(characteristic.value.map { [UInt8]($0) } ?? [])) }
            return
        }
        guard error == nil, let v = characteristic.value else { return }
        hub.yield(.notification(kind, [UInt8](v)))
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let kind = PuffcoCharacteristic(characteristic.uuid) else { return }
        let key = "write.\(kind.rawValue)"
        if let error { resumeFirst(key, .failure(TerpyError.transport(error.localizedDescription))) }
        else { resumeFirst(key, .success([])) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard let kind = PuffcoCharacteristic(characteristic.uuid) else { return }
        let key = "notify.\(kind.rawValue)"
        if let error { resumeFirst(key, .failure(TerpyError.transport(error.localizedDescription))) }
        else { resumeFirst(key, .success([])) }
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        if error == nil { lastRSSI = RSSI.intValue }
        resumeFirst("rssi", error == nil ? .success([]) : .failure(TerpyError.transport("rssi")))
    }

    // MARK: Waiters (BLEQueue)

    private func fits(_ bytes: [UInt8], _ type: CBCharacteristicWriteType) -> Bool {
        bytes.count <= max(20, peripheral.maximumWriteValueLength(for: type))
    }

    /// Park a continuation under `key`, run `start` on the BLE queue, fail after `timeout`.
    private func park(_ key: String, timeout: Double, onTimeout: (@Sendable () -> Void)? = nil,
                      start: @escaping @Sendable () -> Void) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[UInt8], Error>) in
            BLEQueue.queue.async { [weak self] in
                guard let self else { cont.resume(throwing: TerpyError.transport("transport released")); return }
                let id = self.nextWaiterID
                self.nextWaiterID += 1
                self.waiters[key, default: []].append((id, cont))
                BLEQueue.queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                    guard let self, var list = self.waiters[key], let i = list.firstIndex(where: { $0.id == id }) else { return }
                    let w = list.remove(at: i)
                    self.waiters[key] = list
                    onTimeout?()
                    w.cont.resume(throwing: TerpyError.timeout(key))
                }
                start()
            }
        }
    }

    private func hasWaiter(_ key: String) -> Bool { !(waiters[key]?.isEmpty ?? true) }

    private func resumeFirst(_ key: String, _ result: Result<[UInt8], Error>) {
        guard var list = waiters[key], !list.isEmpty else { return }
        let w = list.removeFirst()
        waiters[key] = list
        w.cont.resume(with: result)
    }

    private func failAll(_ error: Error) {
        let all = waiters
        waiters.removeAll()
        for (_, list) in all { for w in list { w.cont.resume(throwing: error) } }
    }
}

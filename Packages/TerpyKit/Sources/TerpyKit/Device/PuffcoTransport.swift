import Foundation

/// What the transport reports back.
public enum TransportEvent: Sendable, Equatable {
    case notification(PuffcoCharacteristic, [UInt8])
    case disconnected(reason: String?)
}

/// The only way TerpyKit reaches hardware (§5.2). The app implements it with CoreBluetooth;
/// tests and Demo mode use `MockTransport`.
public protocol PuffcoTransport: Sendable {
    /// Connect to the already-claimed peripheral (claiming is the app's job, §5.3).
    func connect() async throws
    func disconnect() async
    /// Discover the Lorax service; returns the characteristics found.
    func discover() async throws -> Set<PuffcoCharacteristic>
    func write(_ bytes: [UInt8], to characteristic: PuffcoCharacteristic, withResponse: Bool) async throws
    func read(_ characteristic: PuffcoCharacteristic) async throws -> [UInt8]
    func setNotify(_ enabled: Bool, for characteristic: PuffcoCharacteristic) async throws
    /// Largest write the link accepts (CoreBluetooth `maximumWriteValueLength(for:)`).
    func maximumWriteLength() async -> Int
    /// Notifications and link events. One consumer (the `DeviceSession`).
    var events: AsyncStream<TransportEvent> { get }
}

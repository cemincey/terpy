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
    /// Notifications and link events for the one live consumer (the current `DeviceSession`).
    /// Each call starts a new stream and finishes the previous one, so a stale session can never
    /// take replies meant for its successor on the same transport (N1 S1). Use `TransportEventHub`.
    func makeEventStream() -> AsyncStream<TransportEvent>
}

/// Single-consumer fan-out for a transport's events (N1 S1). `makeStream()` hands the new consumer
/// a fresh stream and finishes the old one; `yield` delivers only to the current consumer.
public final class TransportEventHub: @unchecked Sendable {
    private let lock = NSLock()
    private var current: AsyncStream<TransportEvent>.Continuation?
    private let buffering: Int
    /// How many consumers have been handed a stream (tests, diagnostics).
    public private(set) var streamsMade = 0

    public init(buffering: Int = 512) { self.buffering = buffering }

    public func makeStream() -> AsyncStream<TransportEvent> {
        let (stream, cont) = AsyncStream.makeStream(of: TransportEvent.self, bufferingPolicy: .bufferingNewest(buffering))
        let old: AsyncStream<TransportEvent>.Continuation? = lock.withLock {
            let o = current
            current = cont
            streamsMade += 1
            return o
        }
        old?.finish()
        return stream
    }

    public func yield(_ event: TransportEvent) {
        let c = lock.withLock { current }
        c?.yield(event)
    }
}

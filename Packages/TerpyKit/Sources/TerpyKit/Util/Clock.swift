import Foundation

/// Injected time source (§5.2). Everything in TerpyKit that waits or timestamps goes
/// through this, so tests run on virtual time and are reproducible.
///
/// `now` is monotonic seconds from an arbitrary origin — not wall-clock time.
public protocol TerpyClock: Sendable {
    var now: Double { get }
    /// Suspend for `seconds` of this clock's time. Throws `CancellationError` if the task is cancelled.
    func sleep(seconds: Double) async throws
}

/// Real time, for the app.
public struct SystemClock: TerpyClock {
    private let origin = ContinuousClock.now

    public init() {}

    public var now: Double {
        let d = ContinuousClock.now - origin
        return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    public func sleep(seconds: Double) async throws {
        guard seconds > 0 else { return }
        try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }
}

/// Virtual time for tests. Time moves only when `advance(by:)` is called; sleepers whose
/// deadline has passed are resumed then. Cancelling a sleeping task resumes it with
/// `CancellationError` and removes it.
public final class ManualClock: TerpyClock, @unchecked Sendable {
    private struct Sleeper {
        let deadline: Double
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var current: Double
    private var sleepers: [UInt64: Sleeper] = [:]
    private var nextID: UInt64 = 0

    public init(start: Double = 0) { current = start }

    public var now: Double { lock.withLock { current } }

    /// Number of tasks currently suspended in `sleep`. Lets tests wait until a timer is armed.
    public var sleeperCount: Int { lock.withLock { sleepers.count } }

    /// Deadlines of the current sleepers, earliest first.
    public var pendingDeadlines: [Double] { lock.withLock { sleepers.values.map(\.deadline).sorted() } }

    public func sleep(seconds: Double) async throws {
        let id: UInt64 = lock.withLock { nextID += 1; return nextID }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                let immediate: Result<Void, Error>? = lock.withLock {
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if seconds <= 0 { return .success(()) }
                    sleepers[id] = Sleeper(deadline: current + seconds, continuation: cont)
                    return nil
                }
                if let immediate { cont.resume(with: immediate) }
            }
        } onCancel: {
            let s = lock.withLock { sleepers.removeValue(forKey: id) }
            s?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Move time forward and wake every sleeper whose deadline is now due (earliest first).
    public func advance(by seconds: Double) {
        let due: [Sleeper] = lock.withLock {
            current += max(0, seconds)
            let ready = sleepers.filter { $0.value.deadline <= current }
            for key in ready.keys { sleepers.removeValue(forKey: key) }
            return ready.values.sorted { $0.deadline < $1.deadline }
        }
        for s in due { s.continuation.resume() }
    }
}

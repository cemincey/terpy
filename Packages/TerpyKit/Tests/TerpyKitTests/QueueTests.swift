import XCTest
@testable import TerpyKit

/// The serialized request queue in DeviceSession (§5.3): one in flight, FIFO, Stop jumps the
/// line, 2 s timeouts, ≤ 2 retries for idempotent reads only, failures surface as typed errors.
final class QueueTests: XCTestCase {

    func testOnlyOneRequestInFlight() async throws {
        let rig = try await makeRig()
        let base = await rig.mock.received.count
        await rig.mock.setHoldReplies(true)

        let session = rig.session
        let tasks = (0..<5).map { _ in Task { try await session.readState() } }

        await eventually("first frame") { await rig.mock.received.count == base + 1 }
        await eventually("4 queued") { await session.queuedCount == 4 }
        let stillOne = await rig.mock.received.count
        XCTAssertEqual(stillOne, base + 1, "a second frame was sent before the first reply")

        for i in 1...5 {
            await rig.mock.releaseHeldReply()
            if i < 5 { await eventually("frame \(i + 1)") { await rig.mock.received.count == base + 1 + i } }
        }
        for t in tasks { _ = try await t.value }
        let diag = await session.diagnostics
        XCTAssertEqual(diag.maxInFlight, 1)
    }

    func testStopJumpsTheQueue() async throws {
        var cfg = testConfig()
        cfg.stopBurstCount = 1
        let rig = try await makeRig(config: cfg)
        let session = rig.session
        let base = await rig.mock.received.count
        await rig.mock.setHoldReplies(true)

        let a = Task { try await session.readState() }
        await eventually("A sent") { await rig.mock.received.count == base + 1 }
        let b = Task { try await session.readShort(Paths.battery, maxLength: 4) }
        let c = Task { try await session.readShort(Paths.charging, maxLength: 1) }
        await eventually("B, C queued") { await session.queuedCount == 2 }
        let stop = Task { try await session.stopHeatCycle() }
        await eventually("stop queued") { await session.queuedCount == 3 }

        await rig.mock.releaseHeldReply()  // finish A
        await eventually("next frame") { await rig.mock.received.count == base + 2 }
        let next = await rig.mock.received[base + 1]
        XCTAssertEqual(next.opcode, .writeShort)
        XCTAssertEqual(writes([next]).first?.path, Paths.mode)
        XCTAssertEqual(writes([next]).first?.value, [8])

        await rig.mock.setHoldReplies(false)
        while await rig.mock.heldCount > 0 { await rig.mock.releaseHeldReply() }
        _ = try await a.value
        _ = try await b.value
        _ = try await c.value
        let outcome = try await stop.value
        XCTAssertEqual(outcome, .sent(acceptedWrites: 1))
    }

    func testIdempotentReadRetriesOnTimeout() async throws {
        let rig = try await makeRig()
        var f = MockPuffco.Faults()
        f.dropReplies = 2
        await rig.mock.setFaults(f)

        let session = rig.session
        let t = Task { try await session.readState() }
        for n in 1...2 {
            await eventually("timer \(n) armed") { rig.clock.sleeperCount == 1 }
            rig.clock.advance(by: 2.0)
        }
        let state = try await t.value
        XCTAssertEqual(state, .idle(5))
        let d = await session.diagnostics
        XCTAssertEqual(d.timeouts, 2)
        XCTAssertEqual(d.retries, 2)
    }

    func testReadGivesUpAfterTwoRetries() async throws {
        let rig = try await makeRig()
        var f = MockPuffco.Faults()
        f.dropReplies = 3
        await rig.mock.setFaults(f)
        let session = rig.session
        let t = Task { try await session.readState() }
        for n in 1...3 {
            await eventually("timer \(n) armed") { rig.clock.sleeperCount == 1 }
            rig.clock.advance(by: 2.0)
        }
        await assertThrowsTerpy(try await t.value) { $0.isTimeout }
    }

    func testWritesAndHeatStartNeverRetry() async throws {
        let rig = try await makeRig()
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        var f = MockPuffco.Faults()
        // R16: Start first checks for a leftover offset (one read, never retried; a read with no
        // answer ends the check), then sends the start. Both replies are dropped here.
        f.dropReplies = 2
        await rig.mock.setFaults(f)

        let session = rig.session
        let t = Task { try await session.startHeatCycle(UserHeatRequest(.tap)) }
        for n in 1...2 {
            await eventually("timer \(n) armed") { rig.clock.sleeperCount == 1 }
            rig.clock.advance(by: 2.0)
        }
        await assertThrowsTerpy(try await t.value) { $0.isTimeout }
        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [7], "start must be sent exactly once")
        let d = await session.diagnostics
        XCTAssertEqual(d.retries, 0)
    }

    func testCorruptReplyIsCountedAndRecovered() async throws {
        let rig = try await makeRig()
        var f = MockPuffco.Faults()
        f.corruptReplies = 1
        await rig.mock.setFaults(f)
        let session = rig.session
        let t = Task { try await session.readState() }
        await eventually("timer armed") { rig.clock.sleeperCount == 1 }
        await eventually("corrupt seen") { await session.diagnostics.corruptFrames == 1 }
        rig.clock.advance(by: 2.0)
        _ = try await t.value
    }

    func testDeviceErrorStatusIsTyped() async throws {
        let rig = try await makeRig()
        await assertThrowsTerpy(try await rig.session.readShort("/p/does/not/exist")) {
            if case .protocolError(let code, _) = $0 { return code == 2 }
            return false
        }
    }

    func testDisconnectFailsPendingRequests() async throws {
        let rig = try await makeRig()
        await rig.mock.setHoldReplies(true)
        let session = rig.session
        let base = await rig.mock.received.count
        let t = Task { try await session.readState() }
        await eventually("sent") { await rig.mock.received.count == base + 1 }
        await rig.transport.dropLink()
        await assertThrowsTerpy(try await t.value) { $0.isTransport }
        let connected = await session.isConnected
        XCTAssertFalse(connected)
        await assertThrowsTerpy(try await session.readState()) { $0 == .notConnected }
    }

    func testFallsBackToWriteWithResponse() async throws {
        let rig = try await makeRig(rejectWriteWithoutResponse: true)
        _ = try await rig.session.readState()
        let log = rig.transport.writeLog
        XCTAssertEqual(log.first?.withResponse, false)
        XCTAssertEqual(log.last?.withResponse, true)
    }

    func testStopBurstIsThreeWrites45msApart() async throws {
        let rig = try await makeRig(config: testConfig(stopBurstGap: 0.045))
        let session = rig.session
        let base = await rig.mock.received.count
        let t = Task { try await session.stopHeatCycle() }
        for n in 1...2 {
            // Wait until the session is in the inter-write gap (a 45 ms sleeper, not a 2 s timeout).
            await eventually("gap \(n)") {
                let c = rig.clock
                return await rig.mock.received.count == base + n
                    && c.pendingDeadlines.count == 1
                    && abs(c.pendingDeadlines[0] - (c.now + 0.045)) < 1e-9
            }
            // Move device time first, then wake the session's sleeper, so the next write is
            // stamped at the new mock time (the reverse order raced on Linux CI).
            await rig.mock.advance(by: 0.045)
            rig.clock.advance(by: 0.045)
        }
        let outcome = try await t.value
        XCTAssertEqual(outcome, .sent(acceptedWrites: 3))
        let stops = writes(await rig.mock.received).filter { $0.path == Paths.mode }
        XCTAssertEqual(stops.map(\.value), [[8], [8], [8]])
        let at = Array(await rig.mock.receivedAt.suffix(3))
        XCTAssertEqual(at[1] - at[0], 0.045, accuracy: 1e-9, "stop writes should be 45 ms apart")
        XCTAssertEqual(at[2] - at[1], 0.045, accuracy: 1e-9)
    }

    func testWatchDeliversPushedValues() async throws {
        let rig = try await makeRig()
        let session = rig.session
        let handle = try await session.watch(Paths.state, size: 1)
        var it = session.watchUpdates.makeAsyncIterator()
        await rig.mock.advance(by: 0.3)
        let u = await it.next()
        XCTAssertEqual(u?.handle, handle)
        XCTAssertEqual(u?.path, Paths.state)
        XCTAssertEqual(u?.value, [5])
        await eventually("event acked") { await rig.mock.received.contains { $0.opcode == .ack } }
        try await session.unwatch(handle: handle)
    }
}

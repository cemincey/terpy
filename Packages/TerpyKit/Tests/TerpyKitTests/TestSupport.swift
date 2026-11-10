import XCTest
@testable import TerpyKit

/// FIXTURE key 00 01 … 0f. Not the real Lorax key — that never enters git, chat or docs (§12.3).
let fixtureKey = AccessKey(bytes: Array(0..<16))!

/// Session config for tests: no settle/backoff/burst waits, so virtual time only moves when a test says so.
func testConfig(stopBurstGap: Double = 0) -> DeviceSession.Config {
    var c = DeviceSession.Config()
    c.settleAfterSubscribeS = 0
    c.connectBackoffS = 0
    c.silentStateRetryDelayS = 0
    c.stopBurstGapS = stopBurstGap
    return c
}

struct Rig {
    let mock: MockPuffco
    let transport: MockTransport
    let session: DeviceSession
    let clock: ManualClock
    let log: RingBufferLogSink
}

func makeRig(key: AccessKey = fixtureKey, deviceKey: AccessKey = fixtureKey, seed: UInt64 = 42,
             config: DeviceSession.Config = testConfig(), profiles: [MockPuffco.Profile]? = nil,
             connectFailures: Int = 0, rejectWriteWithoutResponse: Bool = false,
             start: Bool = true) async throws -> Rig {
    let mock = MockPuffco(key: deviceKey, seed: seed, profiles: profiles)
    let transport = MockTransport(device: mock, connectFailures: connectFailures,
                                  rejectWriteWithoutResponse: rejectWriteWithoutResponse)
    let clock = ManualClock()
    let log = RingBufferLogSink()
    let session = DeviceSession(transport: transport, clock: clock, log: log, config: config)
    if start { _ = try await session.start(key: key) }
    return Rig(mock: mock, transport: transport, session: session, clock: clock, log: log)
}

/// Poll a condition (real time) until it holds or ~2 s pass.
func eventually(_ what: String = "condition", file: StaticString = #filePath, line: UInt = #line,
                _ cond: @Sendable () async -> Bool) async {
    for _ in 0..<2000 {
        if await cond() { return }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    XCTFail("timed out waiting for \(what)", file: file, line: line)
}

/// Assert an async call throws a TerpyError matching `match`.
func assertThrowsTerpy<T>(_ expr: @autoclosure () async throws -> T, file: StaticString = #filePath, line: UInt = #line,
                          _ match: (TerpyError) -> Bool) async {
    do {
        _ = try await expr()
        XCTFail("expected a TerpyError", file: file, line: line)
    } catch let e as TerpyError {
        XCTAssertTrue(match(e), "unexpected error \(e)", file: file, line: line)
    } catch {
        XCTFail("unexpected non-Terpy error \(error)", file: file, line: line)
    }
}

extension TerpyError {
    var isTimeout: Bool { if case .timeout = self { true } else { false } }
    var isUnsafe: Bool { if case .unsafeWrite = self { true } else { false } }
    var isOutOfRange: Bool { if case .outOfRange = self { true } else { false } }
    var isInterlock: Bool { if case .interlock = self { true } else { false } }
    var isAuth: Bool { if case .auth = self { true } else { false } }
    var isTransport: Bool { if case .transport = self { true } else { false } }
}

/// Decoded WriteShort frames the mock received: (path, value).
func writes(_ frames: [CommandFrame]) -> [(path: String, value: [UInt8])] {
    frames.filter { $0.opcode == .writeShort }.compactMap { f in
        let body = Array(f.payload.dropFirst(3))
        guard let nul = body.firstIndex(of: 0) else { return nil }
        return (String(decoding: body[..<nul], as: UTF8.self), Array(body[(nul + 1)...]))
    }
}

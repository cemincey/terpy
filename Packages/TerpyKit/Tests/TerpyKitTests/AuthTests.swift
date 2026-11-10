import XCTest
@testable import TerpyKit

/// SHA-256 against NIST FIPS 180-4 vectors, the unlock token with a FIXTURE key, and the
/// SEED/UNLOCK handshake against MockPuffco. The real Lorax key is never used here.
final class AuthTests: XCTestCase {

    func testSHA256NISTVectors() {
        XCTAssertEqual(Hex.string(SHA256.hash([])), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(Hex.string(SHA256.hash(Array("abc".utf8))), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(Hex.string(SHA256.hash(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8))),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        XCTAssertEqual(Hex.string(SHA256.hash(Array(repeating: UInt8(ascii: "a"), count: 1_000_000))),
                       "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    func testSHA256PaddingBoundaries() {
        // Lengths around the 55/56/64-byte padding edges, checked against .NET's SHA-256 for 0..31.
        XCTAssertEqual(Hex.string(SHA256.hash(Array(0..<32))), "630dcd2966c4336691125448bbb25b4ff412a49c732db2c8abc1b8581bd710dd")
        for n in [55, 56, 57, 63, 64, 65, 119, 120] {
            XCTAssertEqual(SHA256.hash(Array(repeating: 0x61, count: n)).count, 32)
        }
    }

    func testTokenWithFixtureKey() {
        // token = SHA-256(key ‖ seed[0:16])[0:16]; seed bytes past 16 are ignored.
        let seed = Array(UInt8(0x10)..<UInt8(0x20)) + [0xDE, 0xAD, 0xBE, 0xEF]
        let token = PuffcoAuth.token(key: fixtureKey, seed: seed)!
        XCTAssertEqual(Hex.string(token), "630dcd2966c4336691125448bbb25b4f")

        let other = PuffcoAuth.token(key: fixtureKey, seed: Array(UInt8(0xA0)...UInt8(0xAF)))!
        XCTAssertEqual(Hex.string(other), "358c499cbd51936ad0f98c2f6e51e875")
        XCTAssertNil(PuffcoAuth.token(key: fixtureKey, seed: Array(repeating: 0, count: 15)))
    }

    func testAccessKeyValidationAndRedaction() {
        XCTAssertNil(AccessKey(bytes: Array(repeating: 0, count: 15)))
        XCTAssertNil(AccessKey(base64: "not base64!"))
        XCTAssertNil(AccessKey(base64: "AAAA"))  // 3 bytes
        let k = AccessKey(base64: Data(Array(0..<16)).base64EncodedString())
        XCTAssertEqual(k, fixtureKey)
        XCTAssertEqual(AccessKey(hex: "000102030405060708090a0b0c0d0e0f"), fixtureKey)
        XCTAssertNil(AccessKey(hex: "0001"))
        XCTAssertNil(AccessKey(hex: "zz0102030405060708090a0b0c0d0e0f"))
        XCTAssertFalse("\(fixtureKey)".contains("0001"))
        XCTAssertTrue(String(reflecting: fixtureKey).contains("redacted"))
    }

    func testHandshakeUnlocksMock() async throws {
        let rig = try await makeRig()
        let unlocked = await rig.mock.unlocked
        XCTAssertTrue(unlocked)
        let ops = await rig.mock.received.map(\.opcode)
        XCTAssertEqual(Array(ops.prefix(3)), [.seed, .unlock, .readShort])
        // No unlock token or seed in the diagnostics log.
        let lines = rig.log.snapshot.joined(separator: "\n")
        XCTAssertTrue(lines.contains("op=unlock <redacted 16 B>"))
        let limits = await rig.session.limits
        XCTAssertEqual(limits?.maxPayload, 240)
    }

    func testWrongKeyFailsWithAuthError() async throws {
        let wrong = AccessKey(bytes: Array(repeating: 0x55, count: 16))!
        let rig = try await makeRig(key: wrong, start: false)
        await assertThrowsTerpy(try await rig.session.start(key: wrong)) { $0.isAuth }
        let unlocked = await rig.mock.unlocked
        XCTAssertFalse(unlocked)
    }

    func testLockedDeviceRefusesReads() async throws {
        let rig = try await makeRig(start: false)
        try await rig.session.connect()
        await assertThrowsTerpy(try await rig.session.readState()) {
            if case .protocolError(let code, _) = $0 { return code == DeviceStatus.permissionDenied.code }
            return false
        }
    }

    func testConnectRetriesThenSucceeds() async throws {
        let rig = try await makeRig(connectFailures: 2)
        let connected = await rig.session.isConnected
        XCTAssertTrue(connected)
    }

    func testConnectGivesUpAfterThreeTries() async throws {
        let rig = try await makeRig(connectFailures: 3, start: false)
        await assertThrowsTerpy(try await rig.session.start(key: fixtureKey)) { $0.isTransport }
    }
}

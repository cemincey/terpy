import XCTest
@testable import TerpyKit

final class TerpyKitTests: XCTestCase {

    func testFahrenheitCelsiusRoundTrip() {
        XCTAssertEqual(Temperature.cToF(Temperature.fToC(450)), 450, accuracy: 1e-9)
        XCTAssertEqual(Temperature.fToC(32), 0, accuracy: 1e-9)
        XCTAssertEqual(Temperature.cToF(100), 212, accuracy: 1e-9)
    }

    func testHeatLimitsClamp() {
        let limits = HeatLimits()
        XCTAssertEqual(limits.clamp(999), 590)   // above max
        XCTAssertEqual(limits.clamp(100), 350)   // below min
        XCTAssertEqual(limits.clamp(500), 500)   // in range
        XCTAssertEqual(limits.clamp(.nan), 350)  // non-finite -> min
    }

    func testMaxStaysBelowHardCutoff() {
        XCTAssertLessThan(HeatLimits().maxF, HeatLimits.hardCutoffF)
    }

    func testVersionIsSet() {
        XCTAssertFalse(TerpyKit.version.isEmpty)
    }
}

import XCTest
import CoreMedia
@testable import SimpleVideo

final class CMTimeHelpersTests: XCTestCase {

    func testDisplayString_zero() {
        let t = CMTime.zero
        XCTAssertEqual(t.displayString, "0:00.00")
    }

    func testDisplayString_secondsOnly() {
        let t = CMTime(seconds: 5.0, preferredTimescale: 600)
        XCTAssertEqual(t.displayString, "0:05.00")
    }

    func testDisplayString_minutesAndSeconds() {
        let t = CMTime(seconds: 150.5, preferredTimescale: 600)
        XCTAssertEqual(t.displayString, "2:30.50")
    }

    func testDisplayString_withHours() {
        let t = CMTime(seconds: 3723.0, preferredTimescale: 600)
        XCTAssertEqual(t.displayString, "1:02:03.00")
    }

    func testDisplayString_invalidTime() {
        XCTAssertEqual(CMTime.invalid.displayString, "--:--")
    }

    func testDisplayString_indefiniteTime() {
        XCTAssertEqual(CMTime.indefinite.displayString, "--:--")
    }

    func testLessThanComparison() {
        let a = CMTime(seconds: 1.0, preferredTimescale: 600)
        let b = CMTime(seconds: 2.0, preferredTimescale: 600)
        // Test the custom < operator from CMTime+Helpers
        XCTAssertTrue(CMTimeCompare(a, b) < 0)
        XCTAssertFalse(CMTimeCompare(b, a) < 0)
        XCTAssertFalse(CMTimeCompare(a, a) < 0)
    }
}

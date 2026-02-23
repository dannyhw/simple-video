import XCTest
import CoreMedia
@testable import SimpleVideo

final class TimelineMarkerTests: XCTestCase {

    func testUniqueIdsOnCreation() {
        let m1 = TimelineMarker(time: CMTime(seconds: 1.0, preferredTimescale: 600))
        let m2 = TimelineMarker(time: CMTime(seconds: 1.0, preferredTimescale: 600))
        XCTAssertNotEqual(m1.id, m2.id)
    }

    func testEquatableConformance() {
        let m1 = TimelineMarker(time: CMTime(seconds: 2.0, preferredTimescale: 600))
        var m2 = m1
        XCTAssertEqual(m1, m2)
        m2.time = CMTime(seconds: 3.0, preferredTimescale: 600)
        XCTAssertNotEqual(m1, m2)
    }
}

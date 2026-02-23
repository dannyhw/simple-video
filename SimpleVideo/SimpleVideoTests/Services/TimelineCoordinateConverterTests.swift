import XCTest
import CoreMedia
@testable import SimpleVideo

final class TimelineCoordinateConverterTests: XCTestCase {

    private let accuracy = 0.01

    // MARK: - effectiveDuration

    func testEffectiveDuration_keepSection() {
        let section = VideoSection(
            startTime: .zero,
            endTime: CMTime(seconds: 4.0, preferredTimescale: 600),
            action: .keep
        )
        let conv = TimelineCoordinateConverter(sections: [section], durationSeconds: 4.0, sectionGap: 6)
        XCTAssertEqual(conv.effectiveDuration(section), 4.0, accuracy: accuracy)
    }

    func testEffectiveDuration_removeSection() {
        let section = VideoSection(
            startTime: .zero,
            endTime: CMTime(seconds: 4.0, preferredTimescale: 600),
            action: .remove
        )
        let conv = TimelineCoordinateConverter(sections: [section], durationSeconds: 4.0, sectionGap: 6)
        XCTAssertEqual(conv.effectiveDuration(section), 0)
    }

    func testEffectiveDuration_speedUp2x() {
        let section = VideoSection(
            startTime: .zero,
            endTime: CMTime(seconds: 4.0, preferredTimescale: 600),
            action: .speedUp(multiplier: 2.0)
        )
        let conv = TimelineCoordinateConverter(sections: [section], durationSeconds: 4.0, sectionGap: 6)
        XCTAssertEqual(conv.effectiveDuration(section), 2.0, accuracy: accuracy)
    }

    func testEffectiveDuration_muteSection() {
        let section = VideoSection(
            startTime: .zero,
            endTime: CMTime(seconds: 4.0, preferredTimescale: 600),
            action: .mute
        )
        let conv = TimelineCoordinateConverter(sections: [section], durationSeconds: 4.0, sectionGap: 6)
        XCTAssertEqual(conv.effectiveDuration(section), 4.0, accuracy: accuracy)
    }

    // MARK: - totalEffectiveDuration

    func testTotalEffectiveDuration_mixedSections() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 4.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 4.0, preferredTimescale: 600), endTime: CMTime(seconds: 8.0, preferredTimescale: 600), action: .remove)
        let s3 = VideoSection(startTime: CMTime(seconds: 8.0, preferredTimescale: 600), endTime: CMTime(seconds: 12.0, preferredTimescale: 600), action: .speedUp(multiplier: 2.0))
        let conv = TimelineCoordinateConverter(sections: [s1, s2, s3], durationSeconds: 12.0, sectionGap: 6)
        // keep=4 + remove=0 + speedUp(2)=2 → 6
        XCTAssertEqual(conv.totalEffectiveDuration, 6.0, accuracy: accuracy)
    }

    // MARK: - compositionTimeFromX

    func testCompositionTimeFromX_singleKeepSection_linearMapping() {
        let section = VideoSection(startTime: .zero, endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [section], durationSeconds: 10.0, sectionGap: 0)
        let trackWidth: CGFloat = 1000

        XCTAssertEqual(conv.compositionTimeFromX(0, trackWidth: trackWidth), 0, accuracy: accuracy)
        XCTAssertEqual(conv.compositionTimeFromX(500, trackWidth: trackWidth), 5.0, accuracy: accuracy)
        XCTAssertEqual(conv.compositionTimeFromX(1000, trackWidth: trackWidth), 10.0, accuracy: accuracy)
    }

    func testCompositionTimeFromX_withRemovedSection_skipsIt() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .remove)
        let conv = TimelineCoordinateConverter(sections: [s1, s2], durationSeconds: 10.0, sectionGap: 0)
        let trackWidth: CGFloat = 1000

        // The whole track width maps to only the keep section (5s)
        XCTAssertEqual(conv.compositionTimeFromX(500, trackWidth: trackWidth), 2.5, accuracy: accuracy)
        XCTAssertEqual(conv.compositionTimeFromX(1000, trackWidth: trackWidth), 5.0, accuracy: accuracy)
    }

    func testCompositionTimeFromX_withSpedUpSection_proportional() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .speedUp(multiplier: 2.0))
        let conv = TimelineCoordinateConverter(sections: [s1, s2], durationSeconds: 10.0, sectionGap: 0)
        let trackWidth: CGFloat = 1000

        // Total effective: keep=5 + speedUp(2)=2.5 → 7.5
        // s1 width: (5/7.5)*1000 = 666.67, s2 width: (2.5/7.5)*1000 = 333.33
        let totalEff = conv.totalEffectiveDuration
        XCTAssertEqual(totalEff, 7.5, accuracy: accuracy)
    }

    // MARK: - xFromCompositionTime (inverse)

    func testXFromCompositionTime_inverseOfCompositionTimeFromX() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 4.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 4.0, preferredTimescale: 600), endTime: CMTime(seconds: 8.0, preferredTimescale: 600), action: .speedUp(multiplier: 2.0))
        let conv = TimelineCoordinateConverter(sections: [s1, s2], durationSeconds: 8.0, sectionGap: 0)
        let trackWidth: CGFloat = 800

        // Test round-trip for several x values within the keep section
        for x in stride(from: 0.0, through: 600.0, by: 100.0) {
            let compTime = conv.compositionTimeFromX(CGFloat(x), trackWidth: trackWidth)
            let recoveredX = conv.xFromCompositionTime(compTime, trackWidth: trackWidth)
            XCTAssertEqual(Double(recoveredX), x, accuracy: 1.0, "Round-trip failed for x=\(x)")
        }
    }

    // MARK: - xFromFraction / sourceFractionFromX round-trip

    func testFractionRoundTrip() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [s1, s2], durationSeconds: 10.0, sectionGap: 6)
        let trackWidth: CGFloat = 994 // 1000 - 6 gap

        for frac in stride(from: 0.0, through: 0.9, by: 0.1) {
            let x = conv.xFromFraction(frac, trackWidth: trackWidth)
            let recoveredFrac = conv.sourceFractionFromX(x, trackWidth: trackWidth)
            XCTAssertEqual(recoveredFrac, frac, accuracy: 0.02, "Round-trip failed for fraction=\(frac)")
        }
    }

    // MARK: - sectionLayout

    func testSectionLayout_widthsSumToTrackWidth() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let sections = [s1, s2]
        let conv = TimelineCoordinateConverter(sections: sections, durationSeconds: 10.0, sectionGap: 6)
        let trackWidth: CGFloat = 994

        let l1 = conv.sectionLayout(s1, in: sections, trackWidth: trackWidth)
        let l2 = conv.sectionLayout(s2, in: sections, trackWidth: trackWidth)
        XCTAssertEqual(l1.width + l2.width, trackWidth, accuracy: 1.0)
    }

    func testSectionLayout_removedSectionHasZeroWidth() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .remove)
        let sections = [s1, s2]
        let conv = TimelineCoordinateConverter(sections: sections, durationSeconds: 10.0, sectionGap: 6)
        let trackWidth: CGFloat = 1000

        let l2 = conv.sectionLayout(s2, in: sections, trackWidth: trackWidth)
        XCTAssertEqual(l2.width, 0, accuracy: accuracy)
    }

    // MARK: - visibleMarkerCount

    func testVisibleMarkerCount_allKeep() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [s1, s2], durationSeconds: 10.0, sectionGap: 6)
        XCTAssertEqual(conv.visibleMarkerCount, 1)
    }

    func testVisibleMarkerCount_removedSectionShowsOneMarker() {
        // [Keep][Remove][Keep] — one gap after the keep section (s1), one divider
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 3.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 3.0, preferredTimescale: 600), endTime: CMTime(seconds: 6.0, preferredTimescale: 600), action: .remove)
        let s3 = VideoSection(startTime: CMTime(seconds: 6.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [s1, s2, s3], durationSeconds: 10.0, sectionGap: 6)
        XCTAssertEqual(conv.visibleMarkerCount, 1)
    }

    func testVisibleMarkerCount_mixedActions() {
        // [Keep][Keep][Remove][Keep] — gap after s1 (keep→keep) and after s2 (keep→...→keep)
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 2.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 2.0, preferredTimescale: 600), endTime: CMTime(seconds: 4.0, preferredTimescale: 600), action: .keep)
        let s3 = VideoSection(startTime: CMTime(seconds: 4.0, preferredTimescale: 600), endTime: CMTime(seconds: 6.0, preferredTimescale: 600), action: .remove)
        let s4 = VideoSection(startTime: CMTime(seconds: 6.0, preferredTimescale: 600), endTime: CMTime(seconds: 8.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [s1, s2, s3, s4], durationSeconds: 8.0, sectionGap: 6)
        // Marker 0 (after s1, keep): gap exists (s2 is visible) → visible
        // Marker 1 (after s2, keep): gap exists (s4 is visible) → visible
        // Marker 2 (after s3, remove): no gap (eff=0) → hidden
        XCTAssertEqual(conv.visibleMarkerCount, 2)
    }

    func testIsMarkerVisible_byIndex() {
        // [Keep][Remove][Keep] — gap after s1, not after s2
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 3.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 3.0, preferredTimescale: 600), endTime: CMTime(seconds: 6.0, preferredTimescale: 600), action: .remove)
        let s3 = VideoSection(startTime: CMTime(seconds: 6.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [s1, s2, s3], durationSeconds: 10.0, sectionGap: 6)
        XCTAssertTrue(conv.isMarkerVisible(at: 0))   // after keep, later visible exists → gap
        XCTAssertFalse(conv.isMarkerVisible(at: 1))   // after remove (eff=0) → no gap
    }

    func testVisibleMarkerCount_firstSectionRemoved() {
        // [Remove][Keep] — no gap after the removed section, no divider at left edge
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .remove)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [s1, s2], durationSeconds: 10.0, sectionGap: 6)
        XCTAssertEqual(conv.visibleMarkerCount, 0)
    }

    func testVisibleMarkerCount_lastSectionRemoved() {
        // [Keep][Remove] — no gap after keep (no later visible section), no dangling divider
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .remove)
        let conv = TimelineCoordinateConverter(sections: [s1, s2], durationSeconds: 10.0, sectionGap: 6)
        XCTAssertEqual(conv.visibleMarkerCount, 0)
    }

    // MARK: - Gap allocated only for visible markers

    func testSectionLayout_oneGapForRemovedSection() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .remove)
        let s3 = VideoSection(startTime: CMTime(seconds: 10.0, preferredTimescale: 600), endTime: CMTime(seconds: 15.0, preferredTimescale: 600), action: .keep)
        let sections = [s1, s2, s3]
        let conv = TimelineCoordinateConverter(sections: sections, durationSeconds: 15.0, sectionGap: 6)
        let trackWidth: CGFloat = 1000

        let l1 = conv.sectionLayout(s1, in: sections, trackWidth: trackWidth)
        let l3 = conv.sectionLayout(s3, in: sections, trackWidth: trackWidth)
        // One visible marker → one gap of 6pt between the two keep sections
        XCTAssertEqual(l1.width + l3.width, trackWidth, accuracy: 1.0)
        XCTAssertEqual(l3.xOffset, l1.width + 6, accuracy: 1.0)
    }

    // MARK: - sourceTimeFromCompositionTime

    func testSourceTimeFromCompositionTime_allKeep_identity() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [s1], durationSeconds: 10.0, sectionGap: 0)
        XCTAssertEqual(conv.sourceTimeFromCompositionTime(5.0), 5.0, accuracy: accuracy)
    }

    func testSourceTimeFromCompositionTime_speedUp2x() {
        // [0-10s keep][10-20s speedUp(2x)] → effective: 10 + 5 = 15s
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 10.0, preferredTimescale: 600), endTime: CMTime(seconds: 20.0, preferredTimescale: 600), action: .speedUp(multiplier: 2.0))
        let conv = TimelineCoordinateConverter(sections: [s1, s2], durationSeconds: 20.0, sectionGap: 0)

        // compTime 5.0 → in s1 (keep), source = 5.0
        XCTAssertEqual(conv.sourceTimeFromCompositionTime(5.0), 5.0, accuracy: accuracy)
        // compTime 10.0 → start of s2, source = 10.0
        XCTAssertEqual(conv.sourceTimeFromCompositionTime(10.0), 10.0, accuracy: accuracy)
        // compTime 12.5 → halfway through s2 effective (2.5s into 5s eff), source = 10 + 2.5*2 = 15.0
        XCTAssertEqual(conv.sourceTimeFromCompositionTime(12.5), 15.0, accuracy: accuracy)
        // compTime 15.0 → end of s2, source = 20.0
        XCTAssertEqual(conv.sourceTimeFromCompositionTime(15.0), 20.0, accuracy: accuracy)
    }

    func testSourceTimeFromCompositionTime_withRemovedSection() {
        // [0-5s keep][5-10s remove][10-15s keep] → effective: 5 + 0 + 5 = 10s
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 5.0, preferredTimescale: 600), action: .keep)
        let s2 = VideoSection(startTime: CMTime(seconds: 5.0, preferredTimescale: 600), endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .remove)
        let s3 = VideoSection(startTime: CMTime(seconds: 10.0, preferredTimescale: 600), endTime: CMTime(seconds: 15.0, preferredTimescale: 600), action: .keep)
        let conv = TimelineCoordinateConverter(sections: [s1, s2, s3], durationSeconds: 15.0, sectionGap: 0)

        // compTime 3.0 → in s1, source = 3.0
        XCTAssertEqual(conv.sourceTimeFromCompositionTime(3.0), 3.0, accuracy: accuracy)
        // compTime 5.0 → s2 is skipped, so this is start of s3, source = 10.0
        XCTAssertEqual(conv.sourceTimeFromCompositionTime(5.0), 10.0, accuracy: accuracy)
        // compTime 7.5 → 2.5s into s3, source = 12.5
        XCTAssertEqual(conv.sourceTimeFromCompositionTime(7.5), 12.5, accuracy: accuracy)
    }

    // MARK: - Edge cases

    func testZeroDuration() {
        let conv = TimelineCoordinateConverter(sections: [], durationSeconds: 0, sectionGap: 6)
        XCTAssertEqual(conv.totalEffectiveDuration, 0)
        XCTAssertEqual(conv.compositionTimeFromX(100, trackWidth: 1000), 0)
    }

    func testEmptySections() {
        let conv = TimelineCoordinateConverter(sections: [], durationSeconds: 10.0, sectionGap: 6)
        XCTAssertEqual(conv.totalEffectiveDuration, 0)
        // Falls back to linear mapping
        XCTAssertEqual(conv.compositionTimeFromX(500, trackWidth: 1000), 5.0, accuracy: accuracy)
    }

    func testAllRemoved() {
        let s1 = VideoSection(startTime: .zero, endTime: CMTime(seconds: 10.0, preferredTimescale: 600), action: .remove)
        let conv = TimelineCoordinateConverter(sections: [s1], durationSeconds: 10.0, sectionGap: 0)
        XCTAssertEqual(conv.totalEffectiveDuration, 0)
    }
}

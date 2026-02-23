import XCTest
import AVFoundation
import CoreMedia
@testable import SimpleVideo

final class CompositionBuilderTests: XCTestCase {

    private var testVideoURL: URL!

    override func setUp() async throws {
        testVideoURL = try await TestVideoGenerator.makeTestVideo(duration: 2.0)
    }

    override func tearDown() {
        if let url = testVideoURL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Helpers

    private func makeProject(url: URL, markerTimes: [Double] = [], sectionActions: [(Int, SectionAction)] = []) -> VideoProject {
        let project = VideoProject()
        let asset = AVAsset(url: url)
        project.asset = asset
        project.sourceURL = url
        for t in markerTimes {
            project.markers.append(TimelineMarker(time: CMTime(seconds: t, preferredTimescale: 600)))
        }
        project.recalculateSections()
        for (idx, action) in sectionActions {
            if idx < project.sections.count {
                project.setSectionAction(sectionId: project.sections[idx].id, action: action)
            }
        }
        return project
    }

    // MARK: - Tests

    func testBuild_noSections_singleKeepSection() {
        let project = VideoProject()
        let asset = AVAsset(url: testVideoURL)
        project.asset = asset
        project.sourceURL = testVideoURL
        // No markers, no sections
        let builder = CompositionBuilder(project: project)
        let result = builder.build()
        XCTAssertNotNil(result)
        XCTAssertGreaterThan(result!.composition.duration.seconds, 0)
    }

    func testBuild_keepAction_correctDuration() {
        let project = makeProject(url: testVideoURL)
        let builder = CompositionBuilder(project: project)
        let result = builder.build()
        XCTAssertNotNil(result)
        // Should be roughly 2 seconds
        XCTAssertEqual(result!.composition.duration.seconds, 2.0, accuracy: 0.2)
    }

    func testBuild_removeAction_shorterComposition() {
        let project = makeProject(url: testVideoURL, markerTimes: [1.0], sectionActions: [(1, .remove)])
        let builder = CompositionBuilder(project: project)
        let result = builder.build()
        XCTAssertNotNil(result)
        // First section ~1s kept, second section removed → ~1s total
        XCTAssertLessThan(result!.composition.duration.seconds, 1.5)
    }

    func testBuild_speedUp_shorterComposition() {
        let project = makeProject(url: testVideoURL, markerTimes: [1.0], sectionActions: [(1, .speedUp(multiplier: 2.0))])
        let builder = CompositionBuilder(project: project)
        let result = builder.build()
        XCTAssertNotNil(result)
        // First section 1s + second section 0.5s (sped 2x) → ~1.5s
        XCTAssertLessThan(result!.composition.duration.seconds, 2.0)
    }

    func testBuild_muteAction_preservesDuration() {
        let project = makeProject(url: testVideoURL, markerTimes: [1.0], sectionActions: [(1, .mute)])
        let builder = CompositionBuilder(project: project)
        let result = builder.build()
        XCTAssertNotNil(result)
        // Duration should be unchanged (~2s)
        XCTAssertEqual(result!.composition.duration.seconds, 2.0, accuracy: 0.2)
    }

    func testBuild_noAsset_returnsNil() {
        let project = VideoProject()
        let builder = CompositionBuilder(project: project)
        XCTAssertNil(builder.build())
    }

    func testBuild_nonRotatedVideo_noVideoComposition() {
        let project = makeProject(url: testVideoURL)
        let builder = CompositionBuilder(project: project)
        let result = builder.build()
        XCTAssertNotNil(result)
        // Test video generated with no rotation, identity transform
        XCTAssertNil(result!.videoComposition)
    }

    func testBuild_multipleMixedSections_correctTotalDuration() {
        let project = makeProject(
            url: testVideoURL,
            markerTimes: [0.5, 1.0, 1.5],
            sectionActions: [(1, .remove), (3, .speedUp(multiplier: 2.0))]
        )
        let builder = CompositionBuilder(project: project)
        let result = builder.build()
        XCTAssertNotNil(result)
        // Section 0: 0-0.5 keep (0.5s)
        // Section 1: 0.5-1.0 remove (0s)
        // Section 2: 1.0-1.5 keep (0.5s)
        // Section 3: 1.5-2.0 speedUp(2) (~0.25s)
        // Total: ~1.25s
        XCTAssertLessThan(result!.composition.duration.seconds, 1.7)
        XCTAssertGreaterThan(result!.composition.duration.seconds, 0.8)
    }
}

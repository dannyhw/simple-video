import XCTest
import CoreMedia
@testable import SimpleVideo

final class VideoProjectTests: XCTestCase {

    // MARK: - recalculateSections

    func testRecalculateSections_noMarkers_oneSectionCoveringFullDuration() {
        let project = makePopulatedProject(duration: 10.0)
        XCTAssertEqual(project.sections.count, 1)
        XCTAssertEqual(project.sections[0].startTime.seconds, 0, accuracy: 0.001)
        XCTAssertEqual(project.sections[0].endTime.seconds, 10.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[0].action, .keep)
    }

    func testRecalculateSections_oneMarker_twoSections() {
        let project = makePopulatedProject(duration: 10.0, markerTimes: [5.0])
        XCTAssertEqual(project.sections.count, 2)
        XCTAssertEqual(project.sections[0].startTime.seconds, 0, accuracy: 0.001)
        XCTAssertEqual(project.sections[0].endTime.seconds, 5.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[1].startTime.seconds, 5.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[1].endTime.seconds, 10.0, accuracy: 0.001)
    }

    func testRecalculateSections_multipleMarkers_correctOrderedSections() {
        let project = makePopulatedProject(duration: 12.0, markerTimes: [3.0, 6.0, 9.0])
        XCTAssertEqual(project.sections.count, 4)
        XCTAssertEqual(project.sections[0].endTime.seconds, 3.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[1].startTime.seconds, 3.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[1].endTime.seconds, 6.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[2].startTime.seconds, 6.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[2].endTime.seconds, 9.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[3].startTime.seconds, 9.0, accuracy: 0.001)
        XCTAssertEqual(project.sections[3].endTime.seconds, 12.0, accuracy: 0.001)
    }

    func testRecalculateSections_preservesExistingActions() {
        let project = makePopulatedProject(duration: 10.0, markerTimes: [5.0])
        let sectionId = project.sections[0].id
        project.setSectionAction(sectionId: sectionId, action: .remove)

        // Recalculate — boundaries haven't changed, so action should be preserved
        project.recalculateSections()
        XCTAssertEqual(project.sections[0].action, .remove)
    }

    func testRecalculateSections_splittingInheritsParentAction() {
        let project = makePopulatedProject(duration: 10.0, markerTimes: [5.0])
        // Set first section to speedUp
        project.setSectionAction(sectionId: project.sections[0].id, action: .speedUp(multiplier: 2.0))
        XCTAssertEqual(project.sections[0].action, .speedUp(multiplier: 2.0))

        // Split that section at 2.5s — both halves should inherit speedUp
        project.addMarker(at: CMTime(seconds: 2.5, preferredTimescale: 600))
        XCTAssertEqual(project.sections.count, 3)
        XCTAssertEqual(project.sections[0].action, .speedUp(multiplier: 2.0))
        XCTAssertEqual(project.sections[1].action, .speedUp(multiplier: 2.0))
        XCTAssertEqual(project.sections[2].action, .keep) // untouched section
    }

    // MARK: - addMarker

    func testAddMarker_clampsToValidRange() {
        let project = makePopulatedProject(duration: 10.0)
        // Try to add at 0 — should clamp to 0.01
        project.addMarker(at: .zero)
        XCTAssertEqual(project.markers.count, 1)
        XCTAssertGreaterThanOrEqual(project.markers[0].time.seconds, 0.01)
    }

    func testAddMarker_rejectsDuplicatesWithin005s() {
        let project = makePopulatedProject(duration: 10.0)
        project.addMarker(at: CMTime(seconds: 5.0, preferredTimescale: 600))
        let countBefore = project.markers.count
        project.addMarker(at: CMTime(seconds: 5.02, preferredTimescale: 600))
        XCTAssertEqual(project.markers.count, countBefore, "Duplicate marker within 0.05s should be rejected")
    }

    func testAddMarker_withNoAsset_doesNothing() {
        let project = VideoProject()
        project.addMarker(at: CMTime(seconds: 2.0, preferredTimescale: 600))
        XCTAssertTrue(project.markers.isEmpty)
    }

    // MARK: - removeMarker

    func testRemoveMarker_byId() {
        let project = makePopulatedProject(duration: 10.0, markerTimes: [3.0, 7.0])
        let idToRemove = project.markers[0].id
        project.removeMarker(id: idToRemove)
        XCTAssertEqual(project.markers.count, 1)
        XCTAssertFalse(project.markers.contains { $0.id == idToRemove })
    }

    func testRemoveMarker_nonexistentId_isNoOp() {
        let project = makePopulatedProject(duration: 10.0, markerTimes: [5.0])
        let countBefore = project.markers.count
        project.removeMarker(id: UUID())
        XCTAssertEqual(project.markers.count, countBefore)
    }

    // MARK: - setSectionAction

    func testSetSectionAction_updatesCorrectSection() {
        let project = makePopulatedProject(duration: 10.0, markerTimes: [5.0])
        let sectionId = project.sections[1].id
        project.setSectionAction(sectionId: sectionId, action: .mute)
        XCTAssertEqual(project.sections[1].action, .mute)
        XCTAssertEqual(project.sections[0].action, .keep)
    }

    func testSetSectionAction_nonexistentSection_isNoOp() {
        let project = makePopulatedProject(duration: 10.0)
        let originalAction = project.sections[0].action
        project.setSectionAction(sectionId: UUID(), action: .remove)
        XCTAssertEqual(project.sections[0].action, originalAction)
    }

    // MARK: - reset

    func testReset_clearsAllState() {
        let project = makePopulatedProject(duration: 10.0, markerTimes: [3.0, 7.0])
        project.globalMuteAudio = true
        project.reset()

        XCTAssertNil(project.sourceURL)
        XCTAssertNil(project.asset)
        XCTAssertTrue(project.markers.isEmpty)
        XCTAssertTrue(project.sections.isEmpty)
        XCTAssertFalse(project.globalMuteAudio)
    }
}

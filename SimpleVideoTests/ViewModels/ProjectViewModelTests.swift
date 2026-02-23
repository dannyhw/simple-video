import XCTest
import CoreMedia
import AVFoundation
@testable import SimpleVideo

final class ProjectViewModelTests: XCTestCase {

    // MARK: - effectiveDurationSeconds (pure computation, no rebuild needed)

    private func makeVM(duration: Double = 4.0) -> ProjectViewModel {
        let vm = ProjectViewModel()
        let project = makePopulatedProject(duration: duration)
        vm.project = project
        return vm
    }

    func testEffectiveDurationSeconds_allKeep_originalDuration() {
        let vm = makeVM(duration: 4.0)
        XCTAssertEqual(vm.effectiveDurationSeconds, 4.0, accuracy: 0.01)
    }

    func testEffectiveDurationSeconds_withRemove_reduced() {
        let vm = makeVM(duration: 4.0)
        vm.project.addMarker(at: CMTime(seconds: 2.0, preferredTimescale: 600))
        guard vm.project.sections.count == 2 else {
            XCTFail("Expected 2 sections"); return
        }
        vm.project.setSectionAction(sectionId: vm.project.sections[1].id, action: .remove)
        XCTAssertEqual(vm.effectiveDurationSeconds, 2.0, accuracy: 0.1)
    }

    func testEffectiveDurationSeconds_withSpeedUp_halved() {
        let vm = makeVM(duration: 4.0)
        vm.project.addMarker(at: CMTime(seconds: 2.0, preferredTimescale: 600))
        guard vm.project.sections.count == 2 else {
            XCTFail("Expected 2 sections"); return
        }
        vm.project.setSectionAction(sectionId: vm.project.sections[1].id, action: .speedUp(multiplier: 2.0))
        let expected = vm.project.sections[0].duration.seconds + vm.project.sections[1].duration.seconds / 2.0
        XCTAssertEqual(vm.effectiveDurationSeconds, expected, accuracy: 0.1)
    }

    func testEffectiveDurationSeconds_mixedActions() {
        let vm = makeVM(duration: 4.0)
        vm.project.addMarker(at: CMTime(seconds: 1.0, preferredTimescale: 600))
        vm.project.addMarker(at: CMTime(seconds: 2.0, preferredTimescale: 600))
        vm.project.addMarker(at: CMTime(seconds: 3.0, preferredTimescale: 600))
        guard vm.project.sections.count == 4 else {
            XCTFail("Expected 4 sections, got \(vm.project.sections.count)"); return
        }
        vm.project.setSectionAction(sectionId: vm.project.sections[1].id, action: .remove)
        vm.project.setSectionAction(sectionId: vm.project.sections[2].id, action: .speedUp(multiplier: 2.0))
        vm.project.setSectionAction(sectionId: vm.project.sections[3].id, action: .mute)

        let s = vm.project.sections
        let expected = s[0].duration.seconds + 0 + s[2].duration.seconds / 2.0 + s[3].duration.seconds
        XCTAssertEqual(vm.effectiveDurationSeconds, expected, accuracy: 0.1)
    }

    // MARK: - effectiveDurationDisplay

    func testEffectiveDurationDisplay_formatting() {
        let vm = makeVM(duration: 4.0)
        let display = vm.effectiveDurationDisplay
        XCTAssertTrue(display.contains(":"))
        XCTAssertTrue(display.contains("."))
        XCTAssertNotEqual(display, "--:--")
    }

    // MARK: - Tests using real video (for undo/redo and VM methods that trigger rebuild)

    private var testVideoURL: URL?

    override func tearDown() {
        if let url = testVideoURL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func makeVMWithRealVideo() async throws -> ProjectViewModel {
        let url = try await TestVideoGenerator.makeTestVideo(duration: 2.0)
        testVideoURL = url
        let vm = ProjectViewModel()
        vm.importVideo(url: url)
        return vm
    }

    func testAddSplitAtCurrentTime_addsMarkerAndRebuilds() async throws {
        let vm = try await makeVMWithRealVideo()
        let markerCountBefore = vm.project.markers.count
        vm.currentTime = CMTime(seconds: 1.0, preferredTimescale: 600)
        vm.addSplitAtCurrentTime()
        XCTAssertEqual(vm.project.markers.count, markerCountBefore + 1)
        XCTAssertEqual(vm.project.sections.count, 2)
    }

    func testUndo_afterAddSplit_restoresPreviousState() async throws {
        let vm = try await makeVMWithRealVideo()
        let sectionCountBefore = vm.project.sections.count
        vm.addSplit(at: CMTime(seconds: 1.0, preferredTimescale: 600))
        XCTAssertEqual(vm.project.sections.count, 2)

        vm.undoManager.undo()
        XCTAssertEqual(vm.project.sections.count, sectionCountBefore)
    }

    func testRedo_afterUndo_restoresNewState() async throws {
        let vm = try await makeVMWithRealVideo()
        vm.addSplit(at: CMTime(seconds: 1.0, preferredTimescale: 600))
        XCTAssertEqual(vm.project.sections.count, 2)

        vm.undoManager.undo()
        XCTAssertEqual(vm.project.sections.count, 1)

        vm.undoManager.redo()
        XCTAssertEqual(vm.project.sections.count, 2)
    }

    func testSetSectionAction_updatesAndRebuilds() async throws {
        let vm = try await makeVMWithRealVideo()
        vm.addSplit(at: CMTime(seconds: 1.0, preferredTimescale: 600))
        let sectionId = vm.project.sections[0].id
        vm.setSectionAction(.remove, forSectionId: sectionId)
        XCTAssertEqual(vm.project.sections[0].action, .remove)
    }

    func testSetSectionAction_mergesAdjacentRemoveSections() async throws {
        let vm = try await makeVMWithRealVideo()
        // Add two markers to create 3 sections in ~2s video
        vm.addSplit(at: CMTime(seconds: 0.5, preferredTimescale: 600))
        vm.addSplit(at: CMTime(seconds: 1.0, preferredTimescale: 600))

        XCTAssertEqual(vm.project.markers.count, 2)
        XCTAssertEqual(vm.project.sections.count, 3)

        // Set section 0 to remove
        vm.setSectionAction(.remove, forSectionId: vm.project.sections[0].id)
        // No merge yet — only one removed section
        XCTAssertEqual(vm.project.markers.count, 2)
        XCTAssertEqual(vm.project.sections.count, 3)

        // Set section 1 to remove — now sections 0 and 1 are adjacent removes
        vm.setSectionAction(.remove, forSectionId: vm.project.sections[1].id)
        // The marker between them should be removed, merging into one section
        XCTAssertEqual(vm.project.markers.count, 1)
        XCTAssertEqual(vm.project.sections.count, 2)
    }

    func testUndo_afterSetSectionAction_restoresOldAction() async throws {
        let vm = try await makeVMWithRealVideo()
        vm.addSplit(at: CMTime(seconds: 1.0, preferredTimescale: 600))
        let sectionId = vm.project.sections[0].id
        XCTAssertEqual(vm.project.sections[0].action, .keep)

        vm.setSectionAction(.remove, forSectionId: sectionId)
        XCTAssertEqual(vm.project.sections[0].action, .remove)

        vm.undoManager.undo()
        XCTAssertEqual(vm.project.sections[0].action, .keep)
    }
}

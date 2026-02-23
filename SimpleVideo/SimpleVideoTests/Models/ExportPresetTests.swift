import XCTest
import AVFoundation
@testable import SimpleVideo

final class ExportPresetTests: XCTestCase {

    func testAllPresets_countAndIds() {
        let presets = ExportPreset.allPresets
        XCTAssertEqual(presets.count, 3)
        let ids = Set(presets.map(\.id))
        XCTAssertTrue(ids.contains("twitter"))
        XCTAssertTrue(ids.contains("youtube"))
        XCTAssertTrue(ids.contains("linkedin"))
    }

    func testEachPreset_hasValidResolutionBitrateCodec() {
        for preset in ExportPreset.allPresets {
            XCTAssertGreaterThan(preset.width, 0, "\(preset.name) width should be > 0")
            XCTAssertGreaterThan(preset.height, 0, "\(preset.name) height should be > 0")
            XCTAssertGreaterThan(preset.videoBitrate, 0, "\(preset.name) videoBitrate should be > 0")
            XCTAssertGreaterThan(preset.audioBitrate, 0, "\(preset.name) audioBitrate should be > 0")
            XCTAssertGreaterThan(preset.audioSampleRate, 0, "\(preset.name) audioSampleRate should be > 0")
            XCTAssertTrue(preset.codec == .h264 || preset.codec == .hevc, "\(preset.name) codec should be h264 or hevc")
        }
    }

    func testResolutionStringFormat() {
        let preset = ExportPreset.twitterX
        XCTAssertEqual(preset.resolution, "1280×720")

        let yt = ExportPreset.youtube
        XCTAssertEqual(yt.resolution, "1920×1080")
    }
}

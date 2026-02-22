import Foundation
import AVFoundation

struct ExportPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let width: Int
    let height: Int
    let videoBitrate: Int
    let audioBitrate: Int
    let audioSampleRate: Double
    let codec: AVVideoCodecType

    var resolution: String { "\(width)×\(height)" }

    static let twitterX = ExportPreset(
        id: "twitter",
        name: "Twitter / X",
        width: 1280,
        height: 720,
        videoBitrate: 5_000_000,
        audioBitrate: 128_000,
        audioSampleRate: 44100,
        codec: .h264
    )

    static let youtube = ExportPreset(
        id: "youtube",
        name: "YouTube",
        width: 1920,
        height: 1080,
        videoBitrate: 10_000_000,
        audioBitrate: 192_000,
        audioSampleRate: 48000,
        codec: .h264
    )

    static let linkedIn = ExportPreset(
        id: "linkedin",
        name: "LinkedIn",
        width: 1920,
        height: 1080,
        videoBitrate: 8_000_000,
        audioBitrate: 128_000,
        audioSampleRate: 44100,
        codec: .h264
    )

    static let allPresets: [ExportPreset] = [.twitterX, .youtube, .linkedIn]
}

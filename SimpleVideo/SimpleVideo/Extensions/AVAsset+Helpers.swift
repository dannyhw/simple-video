import AVFoundation

extension AVAsset {
    var firstVideoTrack: AVAssetTrack? {
        tracks(withMediaType: .video).first
    }

    var firstAudioTrack: AVAssetTrack? {
        tracks(withMediaType: .audio).first
    }

    var hasAudioTrack: Bool {
        firstAudioTrack != nil
    }

    var videoNaturalSize: CGSize? {
        guard let track = firstVideoTrack else { return nil }
        let size = track.naturalSize
        let transform = track.preferredTransform
        let rotatedSize = size.applying(transform)
        return CGSize(width: abs(rotatedSize.width), height: abs(rotatedSize.height))
    }
}

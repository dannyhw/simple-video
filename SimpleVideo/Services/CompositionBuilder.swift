import AVFoundation

struct CompositionResult {
    let composition: AVMutableComposition
    let videoComposition: AVMutableVideoComposition?
}

struct CompositionBuilder {
    let project: VideoProject

    func build() -> CompositionResult? {
        guard let asset = project.asset else { return nil }

        let composition = AVMutableComposition()

        guard let videoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { return nil }

        let sourceVideoTrack = asset.firstVideoTrack
        let sourceAudioTrack = asset.firstAudioTrack

        // Only create an audio track if the source has audio
        let audioTrack: AVMutableCompositionTrack? = sourceAudioTrack != nil
            ? composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            : nil

        guard let sourceVideoTrack else { return nil }

        var insertionTime = CMTime.zero
        let sections = project.sections.isEmpty
            ? [VideoSection(startTime: .zero, endTime: asset.duration, action: .keep)]
            : project.sections

        for section in sections {
            switch section.action {
            case .remove:
                continue

            case .keep:
                let timeRange = CMTimeRange(start: section.startTime, end: section.endTime)
                do {
                    try videoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: insertionTime)
                    if let sourceAudioTrack, let audioTrack, !project.globalMuteAudio {
                        try audioTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: insertionTime)
                    }
                } catch {
                    print("CompositionBuilder: Failed to insert keep section: \(error)")
                    continue
                }
                insertionTime = CMTimeAdd(insertionTime, section.duration)

            case .speedUp(let multiplier):
                let timeRange = CMTimeRange(start: section.startTime, end: section.endTime)
                do {
                    try videoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: insertionTime)
                    if let sourceAudioTrack, let audioTrack, !project.globalMuteAudio {
                        try audioTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: insertionTime)
                    }
                } catch {
                    print("CompositionBuilder: Failed to insert speedUp section: \(error)")
                    continue
                }

                let originalDuration = section.duration
                let newDuration = CMTimeMultiplyByFloat64(originalDuration, multiplier: 1.0 / multiplier)
                let insertedRange = CMTimeRange(start: insertionTime, duration: originalDuration)

                composition.scaleTimeRange(insertedRange, toDuration: newDuration)
                insertionTime = CMTimeAdd(insertionTime, newDuration)

            case .mute:
                let timeRange = CMTimeRange(start: section.startTime, end: section.endTime)
                do {
                    try videoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: insertionTime)
                    // Insert empty audio range for sync — skip audio insertion
                    if let audioTrack {
                        audioTrack.insertEmptyTimeRange(
                            CMTimeRange(start: insertionTime, duration: section.duration)
                        )
                    }
                } catch {
                    print("CompositionBuilder: Failed to insert mute section: \(error)")
                    continue
                }
                insertionTime = CMTimeAdd(insertionTime, section.duration)
            }
        }

        // Only build a video composition if the source has a non-identity transform
        // (e.g. iPhone portrait recordings). Otherwise let the system handle it.
        let transform = sourceVideoTrack.preferredTransform
        let isIdentity = transform == .identity

        if isIdentity {
            // Apply the source track's preferred transform to the composition track
            videoTrack.preferredTransform = transform
            return CompositionResult(composition: composition, videoComposition: nil)
        }

        let naturalSize = sourceVideoTrack.naturalSize
        let rotatedSize = naturalSize.applying(transform)
        let renderSize = CGSize(width: abs(rotatedSize.width), height: abs(rotatedSize.height))

        guard renderSize.width > 0 && renderSize.height > 0 else {
            return CompositionResult(composition: composition, videoComposition: nil)
        }

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: composition.duration)

        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
        layerInstruction.setTransform(transform, at: .zero)
        instruction.layerInstructions = [layerInstruction]

        // Match the source frame rate if possible, fall back to 30fps
        let nominalFrameRate = sourceVideoTrack.nominalFrameRate
        let fps = nominalFrameRate > 0 ? nominalFrameRate : 30
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))

        let vc = AVMutableVideoComposition()
        vc.renderSize = renderSize
        vc.frameDuration = frameDuration
        vc.instructions = [instruction]

        return CompositionResult(composition: composition, videoComposition: vc)
    }
}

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

        let audioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        )

        let sourceVideoTrack = asset.firstVideoTrack
        let sourceAudioTrack = asset.firstAudioTrack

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

        // Build video composition for correct orientation
        var vidComp: AVMutableVideoComposition?
        let transform = sourceVideoTrack.preferredTransform
        let naturalSize = sourceVideoTrack.naturalSize
        let rotatedSize = naturalSize.applying(transform)
        let renderSize = CGSize(width: abs(rotatedSize.width), height: abs(rotatedSize.height))

        if renderSize.width > 0 && renderSize.height > 0 {
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: composition.duration)

            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
            // Apply transform to fix rotation
            var finalTransform = transform
            if transform.tx < 0 { finalTransform.tx += renderSize.width }
            if transform.ty < 0 { finalTransform.ty += renderSize.height }
            // Handle 90° rotation offset
            if transform.a == 0 && transform.d == 0 {
                if transform.b == 1.0 { finalTransform.tx = renderSize.width }
                if transform.c == -1.0 { finalTransform.ty = 0 }
                if transform.b == -1.0 { finalTransform.tx = 0; finalTransform.ty = renderSize.height }
            }
            layerInstruction.setTransform(transform, at: .zero)
            instruction.layerInstructions = [layerInstruction]

            let vc = AVMutableVideoComposition()
            vc.renderSize = renderSize
            vc.frameDuration = CMTime(value: 1, timescale: 30)
            vc.instructions = [instruction]
            vidComp = vc
        }

        return CompositionResult(composition: composition, videoComposition: vidComp)
    }
}

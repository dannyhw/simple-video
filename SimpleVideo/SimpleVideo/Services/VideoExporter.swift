import AVFoundation

final class VideoExporter {
    private let composition: AVMutableComposition
    private let videoComposition: AVMutableVideoComposition?
    private let preset: ExportPreset
    private let outputURL: URL
    private var writer: AVAssetWriter?
    private var isCancelled = false

    init(
        composition: AVMutableComposition,
        videoComposition: AVMutableVideoComposition?,
        preset: ExportPreset,
        outputURL: URL
    ) {
        self.composition = composition
        self.videoComposition = videoComposition
        self.preset = preset
        self.outputURL = outputURL
    }

    func export(progressHandler: @escaping @Sendable (Double) -> Void) async throws {
        // Remove existing file
        try? FileManager.default.removeItem(at: outputURL)

        let reader = try AVAssetReader(asset: composition)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        self.writer = writer

        // Video output settings
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: preset.codec,
            AVVideoWidthKey: preset.width,
            AVVideoHeightKey: preset.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: preset.videoBitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 2
            ]
        ]

        // Audio output settings
        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: preset.audioSampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: preset.audioBitrate
        ]

        // Video reader/writer
        let videoReaderSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]

        var videoReaderOutput: AVAssetReaderOutput?
        if composition.tracks(withMediaType: .video).first != nil {
            let output = AVAssetReaderVideoCompositionOutput(
                videoTracks: composition.tracks(withMediaType: .video),
                videoSettings: videoReaderSettings
            )
            output.videoComposition = videoComposition
            if reader.canAdd(output) {
                reader.add(output)
                videoReaderOutput = output
            }
        }

        let videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoWriterInput.expectsMediaDataInRealTime = false
        if writer.canAdd(videoWriterInput) {
            writer.add(videoWriterInput)
        }

        // Audio reader/writer
        var audioReaderOutput: AVAssetReaderOutput?
        var audioWriterInput: AVAssetWriterInput?

        if composition.tracks(withMediaType: .audio).first != nil {
            let output = AVAssetReaderTrackOutput(
                track: composition.tracks(withMediaType: .audio).first!,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsNonInterleaved: false
                ]
            )
            if reader.canAdd(output) {
                reader.add(output)
                audioReaderOutput = output
            }

            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioWriterInput = input
            }
        }

        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let totalDuration = composition.duration.seconds

        // Write video
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            videoWriterInput.requestMediaDataWhenReady(on: DispatchQueue(label: "video.export")) {
                while videoWriterInput.isReadyForMoreMediaData {
                    if self.isCancelled {
                        reader.cancelReading()
                        writer.cancelWriting()
                        continuation.resume()
                        return
                    }

                    if let sampleBuffer = videoReaderOutput?.copyNextSampleBuffer() {
                        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                        let progress = min(timestamp.seconds / totalDuration, 1.0)
                        progressHandler(progress * 0.9)
                        videoWriterInput.append(sampleBuffer)
                    } else {
                        videoWriterInput.markAsFinished()
                        continuation.resume()
                        return
                    }
                }
            }
        }

        // Write audio
        if let audioReaderOutput, let audioWriterInput {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                audioWriterInput.requestMediaDataWhenReady(on: DispatchQueue(label: "audio.export")) {
                    while audioWriterInput.isReadyForMoreMediaData {
                        if self.isCancelled {
                            continuation.resume()
                            return
                        }

                        if let sampleBuffer = audioReaderOutput.copyNextSampleBuffer() {
                            audioWriterInput.append(sampleBuffer)
                        } else {
                            audioWriterInput.markAsFinished()
                            continuation.resume()
                            return
                        }
                    }
                }
            }
        }

        guard !isCancelled else {
            throw ExportError.cancelled
        }

        progressHandler(0.95)
        await writer.finishWriting()

        if writer.status == .failed {
            throw writer.error ?? ExportError.unknown
        }

        progressHandler(1.0)
    }

    func cancel() {
        isCancelled = true
        writer?.cancelWriting()
    }

    enum ExportError: LocalizedError {
        case cancelled
        case unknown

        var errorDescription: String? {
            switch self {
            case .cancelled: return "Export was cancelled."
            case .unknown: return "An unknown error occurred during export."
            }
        }
    }
}

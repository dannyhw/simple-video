import AVFoundation
import CoreMedia
@testable import SimpleVideo

enum TestVideoGenerator {
    /// Creates a minimal test video synchronously using AVAssetWriter.
    /// Uses requestMediaDataWhenReady with a serial queue to avoid deadlocks.
    static func makeTestVideo(duration: Double = 2.0) async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")

        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 1280,
            AVVideoHeightKey: 720,
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        writer.add(videoInput)

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: 1280,
                kCVPixelBufferHeightKey as String: 720,
            ]
        )

        // Audio track
        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        audioInput.expectsMediaDataInRealTime = false
        writer.add(audioInput)

        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        // Write video frames using requestMediaDataWhenReady
        let fps = 30
        let totalFrames = Int(duration * Double(fps))

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let queue = DispatchQueue(label: "test.video.writer")
            var frame = 0
            videoInput.requestMediaDataWhenReady(on: queue) {
                while videoInput.isReadyForMoreMediaData && frame < totalFrames {
                    let time = CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))
                    var pixelBuffer: CVPixelBuffer?
                    CVPixelBufferCreate(nil, 1280, 720, kCVPixelFormatType_32ARGB, nil, &pixelBuffer)
                    if let pb = pixelBuffer {
                        CVPixelBufferLockBaseAddress(pb, [])
                        let baseAddr = CVPixelBufferGetBaseAddress(pb)!
                        memset(baseAddr, 128, CVPixelBufferGetDataSize(pb))
                        CVPixelBufferUnlockBaseAddress(pb, [])
                        adaptor.append(pb, withPresentationTime: time)
                    }
                    frame += 1
                }
                if frame >= totalFrames {
                    videoInput.markAsFinished()
                    continuation.resume()
                }
            }
        }

        // Write silent audio
        let sampleRate: Double = 44100
        let totalSamples = Int(duration * sampleRate)

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let queue = DispatchQueue(label: "test.audio.writer")
            var samplesWritten = 0
            let samplesPerBuffer = 4096

            audioInput.requestMediaDataWhenReady(on: queue) {
                while audioInput.isReadyForMoreMediaData && samplesWritten < totalSamples {
                    let count = min(samplesPerBuffer, totalSamples - samplesWritten)
                    let time = CMTime(value: CMTimeValue(samplesWritten), timescale: CMTimeScale(sampleRate))
                    let dataSize = count * 2

                    var blockBuffer: CMBlockBuffer?
                    CMBlockBufferCreateWithMemoryBlock(
                        allocator: nil, memoryBlock: nil, blockLength: dataSize,
                        blockAllocator: nil, customBlockSource: nil,
                        offsetToData: 0, dataLength: dataSize,
                        flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &blockBuffer
                    )

                    guard let blockBuffer else { continue }
                    CMBlockBufferFillDataBytes(with: 0, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: dataSize)

                    var formatDesc: CMAudioFormatDescription?
                    var asbd = AudioStreamBasicDescription(
                        mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
                        mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                        mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
                        mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
                    )
                    CMAudioFormatDescriptionCreate(
                        allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
                        magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &formatDesc
                    )

                    guard let formatDesc else { continue }
                    var sampleBuffer: CMSampleBuffer?
                    var timing = CMSampleTimingInfo(
                        duration: CMTime(value: 1, timescale: CMTimeScale(sampleRate)),
                        presentationTimeStamp: time, decodeTimeStamp: .invalid
                    )
                    CMSampleBufferCreate(
                        allocator: nil, dataBuffer: blockBuffer, dataReady: true,
                        makeDataReadyCallback: nil, refcon: nil, formatDescription: formatDesc,
                        sampleCount: count, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                        sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sampleBuffer
                    )
                    if let sampleBuffer {
                        audioInput.append(sampleBuffer)
                    }
                    samplesWritten += count
                }
                if samplesWritten >= totalSamples {
                    audioInput.markAsFinished()
                    continuation.resume()
                }
            }
        }

        await writer.finishWriting()
        guard writer.status == .completed else {
            throw writer.error ?? NSError(domain: "TestVideoGenerator", code: -1)
        }
        return url
    }
}

extension CMTime {
    static func seconds(_ s: Double) -> CMTime {
        CMTime(seconds: s, preferredTimescale: 600)
    }
}

func makePopulatedProject(duration: Double, markerTimes: [Double] = [], actions: [UUID: SectionAction] = [:]) -> VideoProject {
    let project = VideoProject()
    let asset = MockAsset(mockDuration: CMTime(seconds: duration, preferredTimescale: 600))
    project.asset = asset
    project.sourceURL = URL(fileURLWithPath: "/tmp/test.mov")

    for time in markerTimes {
        project.markers.append(TimelineMarker(time: CMTime(seconds: time, preferredTimescale: 600)))
    }
    project.recalculateSections()

    for (id, action) in actions {
        project.setSectionAction(sectionId: id, action: action)
    }
    return project
}

class MockAsset: AVAsset {
    let mockDuration: CMTime

    init(mockDuration: CMTime) {
        self.mockDuration = mockDuration
        super.init()
    }

    override var duration: CMTime {
        mockDuration
    }
}

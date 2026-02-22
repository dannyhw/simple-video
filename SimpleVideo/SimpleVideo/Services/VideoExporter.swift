import AVFoundation

final class VideoExporter: @unchecked Sendable {
    private let composition: AVMutableComposition
    private let videoComposition: AVMutableVideoComposition?
    private let preset: ExportPreset
    private let outputURL: URL
    private var exportSession: AVAssetExportSession?
    private var progressTimer: Timer?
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
        try? FileManager.default.removeItem(at: outputURL)

        // Use AVAssetExportSession for reliable output
        guard let session = AVAssetExportSession(
            asset: composition,
            presetName: exportPresetName
        ) else {
            throw ExportError.sessionCreationFailed
        }

        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.videoComposition = videoComposition
        session.shouldOptimizeForNetworkUse = true
        self.exportSession = session

        // Poll progress on main thread
        await MainActor.run {
            progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                let p = Double(session.progress)
                progressHandler(p)
            }
        }

        await session.export()

        await MainActor.run {
            progressTimer?.invalidate()
            progressTimer = nil
        }

        if isCancelled {
            throw ExportError.cancelled
        }

        switch session.status {
        case .completed:
            progressHandler(1.0)
        case .failed:
            throw session.error ?? ExportError.unknown
        case .cancelled:
            throw ExportError.cancelled
        default:
            throw ExportError.unknown
        }
    }

    func cancel() {
        isCancelled = true
        exportSession?.cancelExport()
    }

    /// Map our preset to an AVAssetExportSession preset.
    /// Use the highest quality that matches the target resolution.
    private var exportPresetName: String {
        if preset.height <= 720 {
            return AVAssetExportPreset1280x720
        } else {
            return AVAssetExportPreset1920x1080
        }
    }

    enum ExportError: LocalizedError {
        case cancelled
        case unknown
        case sessionCreationFailed

        var errorDescription: String? {
            switch self {
            case .cancelled: return "Export was cancelled."
            case .unknown: return "An unknown error occurred during export."
            case .sessionCreationFailed: return "Failed to create export session. The video format may not be supported."
            }
        }
    }
}

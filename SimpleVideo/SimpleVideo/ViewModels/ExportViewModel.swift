import SwiftUI
import AVFoundation

@Observable
final class ExportViewModel {
    var isExporting: Bool = false
    var progress: Double = 0
    var errorMessage: String?
    var exportedURL: URL?
    var selectedPreset: ExportPreset = .youtube

    private var exporter: VideoExporter?

    @MainActor
    func export(projectVM: ProjectViewModel, to outputURL: URL) async {
        guard let (composition, videoComposition) = projectVM.getCompositionForExport() else {
            errorMessage = "No composition available for export."
            return
        }

        isExporting = true
        progress = 0
        errorMessage = nil
        exportedURL = nil

        let videoExporter = VideoExporter(
            composition: composition,
            videoComposition: videoComposition,
            preset: selectedPreset,
            outputURL: outputURL
        )
        self.exporter = videoExporter

        do {
            try await videoExporter.export { [weak self] p in
                Task { @MainActor in
                    self?.progress = p
                }
            }
            exportedURL = outputURL
        } catch {
            errorMessage = "\(error.localizedDescription)\n\nDetails: \(error)"
            print("Export failed: \(error)")
        }

        isExporting = false
    }

    func cancel() {
        exporter?.cancel()
        isExporting = false
    }
}

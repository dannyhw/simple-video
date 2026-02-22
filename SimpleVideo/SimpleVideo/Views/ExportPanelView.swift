import SwiftUI
import UniformTypeIdentifiers

struct ExportPanelView: View {
    @Bindable var exportVM: ExportViewModel
    let projectVM: ProjectViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text("Export Video")
                .font(.title2)
                .fontWeight(.semibold)

            // Preset picker
            VStack(alignment: .leading, spacing: 8) {
                Text("Platform Preset")
                    .font(.headline)

                Picker("Preset", selection: $exportVM.selectedPreset) {
                    ForEach(ExportPreset.allPresets) { preset in
                        VStack(alignment: .leading) {
                            Text(preset.name)
                        }
                        .tag(preset)
                    }
                }
                .pickerStyle(.radioGroup)

                let preset = exportVM.selectedPreset
                VStack(alignment: .leading, spacing: 4) {
                    Text("Resolution: \(preset.resolution)")
                    Text("Video: \(preset.videoBitrate / 1_000_000) Mbps H.264")
                    Text("Audio: \(preset.audioBitrate / 1000) kbps AAC")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Divider()

            // Progress / status
            if exportVM.isExporting {
                VStack(spacing: 8) {
                    ProgressView(value: exportVM.progress)
                    Text("\(Int(exportVM.progress * 100))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button("Cancel") {
                        exportVM.cancel()
                    }
                }
            } else if let error = exportVM.errorMessage {
                Text(error)
                    .foregroundStyle(.red)
                    .font(.caption)
            } else if let url = exportVM.exportedURL {
                VStack(spacing: 8) {
                    Label("Export Complete", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)

                    Button("Show in Finder") {
                        NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
                    }
                }
            }

            // Action buttons
            HStack {
                Button("Close") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if !exportVM.isExporting {
                    Button("Export...") {
                        chooseLocationAndExport()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 400)
    }

    private func chooseLocationAndExport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "export.mp4"
        panel.canCreateDirectories = true

        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return }

        Task {
            await exportVM.export(projectVM: projectVM, to: url)
        }
    }
}

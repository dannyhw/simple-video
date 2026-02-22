import SwiftUI

struct ControlsBarView: View {
    @Bindable var projectVM: ProjectViewModel
    let onExport: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            // Playback controls
            playbackControls

            Divider().frame(height: 24)

            // Time display
            Text(projectVM.currentTime.displayString)
                .font(.system(.body, design: .monospaced))
                .frame(width: 100)

            Text("/ \(projectVM.project.duration.displayString)")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)

            Divider().frame(height: 24)

            // Section actions
            sectionActions

            Spacer()

            // Export
            Button(action: onExport) {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var playbackControls: some View {
        HStack(spacing: 8) {
            Button(action: { projectVM.togglePlayPause() }) {
                Image(systemName: projectVM.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 20)
            }
            .keyboardShortcut(.space, modifiers: [])

            Button(action: { projectVM.addMarkerAtCurrentTime() }) {
                Label("Add Marker", systemImage: "scissors")
            }
        }
    }

    @ViewBuilder
    private var sectionActions: some View {
        if let section = projectVM.selectedSection {
            HStack(spacing: 8) {
                Text("Section:")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("Action", selection: actionBinding(for: section)) {
                    Text("Keep").tag(SectionAction.keep)
                    Text("Remove").tag(SectionAction.remove)
                    Text("Mute").tag(SectionAction.mute)
                    Text("1.5×").tag(SectionAction.speedUp(multiplier: 1.5))
                    Text("2×").tag(SectionAction.speedUp(multiplier: 2.0))
                    Text("3×").tag(SectionAction.speedUp(multiplier: 3.0))
                    Text("4×").tag(SectionAction.speedUp(multiplier: 4.0))
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 400)

                Button(role: .destructive) {
                    projectVM.removeSelectedSectionMarkers()
                } label: {
                    Image(systemName: "trash")
                }
                .help("Remove markers around this section")
            }
        } else {
            Text("Select a section to edit")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private func actionBinding(for section: VideoSection) -> Binding<SectionAction> {
        Binding(
            get: { section.action },
            set: { projectVM.setSectionAction($0) }
        )
    }
}

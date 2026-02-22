import SwiftUI
import CoreMedia

struct ControlsBarView: View {
    @Bindable var projectVM: ProjectViewModel
    let onExport: () -> Void
    @State private var editingTime: String = ""
    @State private var isEditingTime: Bool = false
    @FocusState private var timeFieldFocused: Bool

    var body: some View {
        HStack(spacing: 16) {
            undoRedoButtons

            Divider().frame(height: 24)

            playbackControls

            Divider().frame(height: 24)

            timeDisplay

            Divider().frame(height: 24)

            sectionActions

            Spacer()

            Button(action: onExport) {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var undoRedoButtons: some View {
        HStack(spacing: 4) {
            Button(action: { projectVM.undoManager.undo() }) {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(!projectVM.undoManager.canUndo)
            .help("Undo (\u{2318}Z)")
            .keyboardShortcut("z", modifiers: .command)

            Button(action: { projectVM.undoManager.redo() }) {
                Image(systemName: "arrow.uturn.forward")
            }
            .disabled(!projectVM.undoManager.canRedo)
            .help("Redo (\u{21E7}\u{2318}Z)")
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }

    private var playbackControls: some View {
        HStack(spacing: 4) {
            Button(action: { projectVM.skipToBeginning() }) {
                Image(systemName: "backward.end.fill")
            }
            .help("Skip to beginning")

            Button(action: { projectVM.stepBackward() }) {
                Image(systemName: "gobackward.5")
            }
            .help("Back 5s")

            Button(action: { projectVM.skipToPreviousSplit() }) {
                Image(systemName: "backward.frame.fill")
            }
            .help("Previous split")

            Button(action: { projectVM.togglePlayPause() }) {
                Image(systemName: projectVM.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 20)
            }

            Button(action: { projectVM.skipToNextSplit() }) {
                Image(systemName: "forward.frame.fill")
            }
            .help("Next split")

            Button(action: { projectVM.stepForward() }) {
                Image(systemName: "goforward.5")
            }
            .help("Forward 5s")

            Button(action: { projectVM.skipToEnd() }) {
                Image(systemName: "forward.end.fill")
            }
            .help("Skip to end")

            Divider().frame(height: 20).padding(.horizontal, 4)

            Button(action: { projectVM.addSplitAtCurrentTime() }) {
                Label("Split", systemImage: "scissors")
            }
        }
    }

    private var timeDisplay: some View {
        HStack(spacing: 4) {
            if isEditingTime {
                TextField("0:00.00", text: $editingTime)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 100)
                    .textFieldStyle(.roundedBorder)
                    .focused($timeFieldFocused)
                    .onSubmit {
                        jumpToEditedTime()
                    }
                    .onExitCommand {
                        isEditingTime = false
                    }
            } else {
                Text(projectVM.currentTime.displayString)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 100)
                    .padding(.vertical, 2)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.primary.opacity(0.05))
                    )
                    .onTapGesture {
                        editingTime = projectVM.currentTime.displayString
                        isEditingTime = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            timeFieldFocused = true
                        }
                    }
                    .help("Click to edit time and jump")
            }

            Text("/ \(projectVM.effectiveDurationDisplay)")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .help("Effective duration after edits (original: \(projectVM.project.duration.displayString))")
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
                    projectVM.removeSelectedSectionSplits()
                } label: {
                    Image(systemName: "trash")
                }
                .help("Remove splits around this section")
            }
        } else {
            Text("Right-click a section to edit")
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

    private func jumpToEditedTime() {
        isEditingTime = false
        guard let seconds = parseTimeString(editingTime) else { return }
        let clamped = max(0, min(seconds, projectVM.durationSeconds))
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        projectVM.seekToTime(time)
    }

    private func parseTimeString(_ str: String) -> Double? {
        let trimmed = str.trimmingCharacters(in: .whitespaces)
        if let secs = Double(trimmed) { return secs }

        let parts = trimmed.split(separator: ":")
        switch parts.count {
        case 2:
            guard let minutes = Double(parts[0]),
                  let seconds = Double(parts[1]) else { return nil }
            return minutes * 60 + seconds
        case 3:
            guard let hours = Double(parts[0]),
                  let minutes = Double(parts[1]),
                  let seconds = Double(parts[2]) else { return nil }
            return hours * 3600 + minutes * 60 + seconds
        default:
            return nil
        }
    }
}

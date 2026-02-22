import SwiftUI

struct ContentView: View {
    @State private var projectVM = ProjectViewModel()
    @State private var exportVM = ExportViewModel()
    @State private var showExportPanel = false

    var body: some View {
        Group {
            if projectVM.hasVideo {
                videoEditorLayout
            } else {
                ImportDropZone { url in
                    projectVM.importVideo(url: url)
                }
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .sheet(isPresented: $showExportPanel) {
            ExportPanelView(exportVM: exportVM, projectVM: projectVM)
        }
        .onKeyPress(.space) {
            projectVM.togglePlayPause()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "s")) { _ in
            projectVM.addSplitAtCurrentTime()
            return .handled
        }
        .onKeyPress(.delete) {
            if projectVM.selectedSectionId != nil {
                projectVM.removeSelectedSectionSplits()
            }
            return .handled
        }
        .onKeyPress(.leftArrow) {
            projectVM.stepBackward()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            projectVM.stepForward()
            return .handled
        }
        .onKeyPress(.home) {
            projectVM.skipToBeginning()
            return .handled
        }
        .onKeyPress(.end) {
            projectVM.skipToEnd()
            return .handled
        }
        .focusable()
    }

    private var videoEditorLayout: some View {
        VStack(spacing: 0) {
            VideoPlayerView(player: projectVM.player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            TimelineView(projectVM: projectVM)
                .frame(height: 120)
                .padding(.horizontal, 8)

            ControlsBarView(
                projectVM: projectVM,
                onExport: { showExportPanel = true }
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

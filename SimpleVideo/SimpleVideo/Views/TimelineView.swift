import SwiftUI
import AVFoundation

struct TimelineView: View {
    @Bindable var projectVM: ProjectViewModel
    @State private var thumbnails: [NSImage] = []
    @State private var thumbnailTask: Task<Void, Never>?
    @State private var draggedMarkerId: UUID?

    private let generator = ThumbnailGenerator()

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height

            ZStack(alignment: .leading) {
                // Thumbnail strip
                thumbnailStrip(width: width, height: height)

                // Section overlays
                ForEach(projectVM.project.sections) { section in
                    TimelineSectionView(
                        section: section,
                        totalDuration: projectVM.durationSeconds,
                        timelineWidth: width,
                        isSelected: projectVM.selectedSectionId == section.id
                    )
                    .onTapGesture {
                        projectVM.selectedSectionId =
                            projectVM.selectedSectionId == section.id ? nil : section.id
                    }
                }

                // Markers
                ForEach(projectVM.project.markers) { marker in
                    markerView(marker: marker, width: width, height: height)
                }

                // Playhead
                playheadView(width: width, height: height)
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                let fraction = location.x / width
                projectVM.seek(to: max(0, min(1, fraction)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onAppear { loadThumbnails() }
        .onChange(of: projectVM.project.sourceURL) { _, _ in loadThumbnails() }
    }

    @ViewBuilder
    private func thumbnailStrip(width: CGFloat, height: CGFloat) -> some View {
        if thumbnails.isEmpty {
            Rectangle()
                .fill(Color.black.opacity(0.3))
        } else {
            HStack(spacing: 0) {
                ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, image in
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: width / CGFloat(thumbnails.count), height: height)
                        .clipped()
                }
            }
        }
    }

    private func markerView(marker: TimelineMarker, width: CGFloat, height: CGFloat) -> some View {
        let x = (marker.time.seconds / projectVM.durationSeconds) * width
        return Rectangle()
            .fill(Color.yellow)
            .frame(width: 3, height: height)
            .position(x: x, y: height / 2)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let fraction = value.location.x / width
                        let newTime = CMTime(
                            seconds: max(0.01, min(projectVM.durationSeconds - 0.01, fraction * projectVM.durationSeconds)),
                            preferredTimescale: 600
                        )
                        if let idx = projectVM.project.markers.firstIndex(where: { $0.id == marker.id }) {
                            projectVM.project.markers[idx].time = newTime
                        }
                    }
                    .onEnded { _ in
                        projectVM.project.recalculateSections()
                        projectVM.rebuildComposition()
                    }
            )
            .shadow(color: .black.opacity(0.5), radius: 2)
    }

    private func playheadView(width: CGFloat, height: CGFloat) -> some View {
        let x = projectVM.durationSeconds > 0
            ? (projectVM.currentTimeSeconds / projectVM.durationSeconds) * width
            : 0

        return Rectangle()
            .fill(Color.white)
            .frame(width: 2, height: height)
            .position(x: x, y: height / 2)
            .shadow(color: .black, radius: 1)
            .allowsHitTesting(false)
    }

    private func loadThumbnails() {
        thumbnailTask?.cancel()
        thumbnailTask = Task {
            guard let asset = projectVM.project.asset else { return }
            let images = await generator.generateThumbnails(from: asset, count: 30)
            if !Task.isCancelled {
                thumbnails = images
            }
        }
    }
}

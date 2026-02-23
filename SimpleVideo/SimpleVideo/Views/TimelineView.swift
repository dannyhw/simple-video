import SwiftUI
import AVFoundation

struct TimelineView: View {
    @Bindable var projectVM: ProjectViewModel
    @State private var thumbnails: [NSImage] = []
    @State private var thumbnailTask: Task<Void, Never>?
    @State private var dragStartState: (markers: [TimelineMarker], sections: [VideoSection], selection: UUID?)?
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureZoomScale: CGFloat = 1.0
    @State private var zoomThumbnailDebounce: Task<Void, Never>?

    private let generator = ThumbnailGenerator()
    private let sectionGap: CGFloat = 6

    private var effectiveZoom: CGFloat {
        min(max(zoomScale * gestureZoomScale, 1.0), 10.0)
    }

    private var thumbnailCount: Int {
        min(Int(60 * effectiveZoom), 200)
    }

    private var converter: TimelineCoordinateConverter {
        TimelineCoordinateConverter(
            sections: projectVM.project.sections,
            durationSeconds: projectVM.durationSeconds,
            sectionGap: sectionGap
        )
    }

    var body: some View {
        GeometryReader { outerGeo in
            let outerWidth = outerGeo.size.width
            let outerHeight = outerGeo.size.height

            ScrollView(.horizontal, showsIndicators: true) {
                let width = outerWidth * effectiveZoom
                let height = outerHeight
                let totalGapWidth = sectionGap * CGFloat(converter.visibleMarkerCount)
                let trackWidth = width - totalGapWidth

                ZStack(alignment: .leading) {
                    thumbnailStrip(width: width, height: height)
                    sectionOverlays(trackWidth: trackWidth, height: height)
                    markerDividers(trackWidth: trackWidth, height: height)
                    playheadView(trackWidth: trackWidth, height: height)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let compTime = converter.compositionTimeFromX(value.location.x, trackWidth: trackWidth)
                            let clamped = max(0, min(compTime, projectVM.effectiveDurationSeconds))
                            projectVM.seekToTime(CMTime(seconds: clamped, preferredTimescale: 600))
                        }
                )
                .frame(width: width, height: height)
            }
            .scrollIndicators(.visible)
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        gestureZoomScale = value
                    }
                    .onEnded { value in
                        zoomScale = min(max(zoomScale * value, 1.0), 10.0)
                        gestureZoomScale = 1.0
                    }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onAppear { loadThumbnails() }
        .onChange(of: projectVM.project.sourceURL) { _, _ in loadThumbnails() }
        .onChange(of: projectVM.project.sections) { _, _ in loadThumbnails() }
        .onChange(of: thumbnailCount) { _, _ in
            zoomThumbnailDebounce?.cancel()
            zoomThumbnailDebounce = Task {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if !Task.isCancelled { loadThumbnails() }
            }
        }
    }

    // MARK: - Section overlays

    private func sectionOverlays(trackWidth: CGFloat, height: CGFloat) -> some View {
        let sections = projectVM.project.sections
        let conv = converter

        return ZStack(alignment: .leading) {
            if conv.totalEffectiveDuration > 0 {
                ForEach(sections) { section in
                    let layout = conv.sectionLayout(section, in: sections, trackWidth: trackWidth)
                    let isSelected = projectVM.selectedSectionId == section.id

                    if layout.width > 0 {
                        Rectangle()
                            .fill(sectionColor(section.action).opacity(isSelected ? 0.5 : 0.3))
                            .overlay(alignment: .top) {
                                Rectangle()
                                    .fill(sectionColor(section.action))
                                    .frame(height: isSelected ? 4 : 2)
                            }
                            .overlay {
                                if layout.width > 40 {
                                    Text(sectionLabel(section.action))
                                        .font(.caption2)
                                        .fontWeight(.medium)
                                        .foregroundStyle(.white)
                                        .shadow(radius: 1)
                                }
                            }
                            .frame(width: max(layout.width, 1), height: height)
                            .position(x: layout.xOffset + max(layout.width, 1) / 2, y: height / 2)
                            .onTapGesture {
                                projectVM.selectedSectionId =
                                    projectVM.selectedSectionId == section.id ? nil : section.id
                            }
                            .contextMenu {
                                Button("Keep") { projectVM.setSectionAction(.keep, forSectionId: section.id) }
                                Button("Remove") { projectVM.setSectionAction(.remove, forSectionId: section.id) }
                                Button("Mute") { projectVM.setSectionAction(.mute, forSectionId: section.id) }
                                Divider()
                                Menu("Speed Up") {
                                    Button("1.5×") { projectVM.setSectionAction(.speedUp(multiplier: 1.5), forSectionId: section.id) }
                                    Button("2×") { projectVM.setSectionAction(.speedUp(multiplier: 2.0), forSectionId: section.id) }
                                    Button("3×") { projectVM.setSectionAction(.speedUp(multiplier: 3.0), forSectionId: section.id) }
                                    Button("4×") { projectVM.setSectionAction(.speedUp(multiplier: 4.0), forSectionId: section.id) }
                                }
                                Divider()
                                Button("Split at Playhead") {
                                    projectVM.addSplitAtCurrentTime()
                                }
                            }
                    }
                }
            }
        }
    }

    // MARK: - Marker dividers

    private func markerDividers(trackWidth: CGFloat, height: CGFloat) -> some View {
        let duration = projectVM.durationSeconds
        let conv = converter
        return ZStack(alignment: .leading) {
            if duration > 0 {
                ForEach(Array(projectVM.project.markers.enumerated()), id: \.element.id) { index, marker in
                    if conv.isMarkerVisible(at: index) {
                    let fraction = marker.time.seconds / duration
                    let x = conv.xFromFraction(fraction, trackWidth: trackWidth)

                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.yellow)
                        .frame(width: sectionGap, height: height)
                        .position(x: x + sectionGap / 2, y: height / 2)
                        .shadow(color: .black.opacity(0.4), radius: 1)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    if dragStartState == nil {
                                        dragStartState = (projectVM.project.markers, projectVM.project.sections, projectVM.selectedSectionId)
                                    }
                                    let newFraction = conv.sourceFractionFromX(value.location.x, trackWidth: trackWidth)
                                    let newTime = CMTime(
                                        seconds: max(0.01, min(duration - 0.01, newFraction * duration)),
                                        preferredTimescale: 600
                                    )
                                    if let idx = projectVM.project.markers.firstIndex(where: { $0.id == marker.id }) {
                                        projectVM.project.markers[idx].time = newTime
                                    }
                                }
                                .onEnded { _ in
                                    if let old = dragStartState {
                                        projectVM.finishMarkerDrag(oldState: old)
                                        dragStartState = nil
                                    } else {
                                        projectVM.project.recalculateSections()
                                        projectVM.rebuildComposition()
                                    }
                                }
                        )
                        .contextMenu {
                            Button("Remove Split", role: .destructive) {
                                projectVM.removeSplit(id: marker.id)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Playhead

    private func playheadView(trackWidth: CGFloat, height: CGFloat) -> some View {
        let x = converter.xFromCompositionTime(projectVM.currentTimeSeconds, trackWidth: trackWidth)

        return VStack(spacing: 0) {
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 10))
                .foregroundStyle(.white)
                .offset(y: 2)
            Rectangle()
                .fill(Color.white)
                .frame(width: 2, height: height - 10)
        }
        .frame(height: height)
        .position(x: x, y: height / 2)
        .shadow(color: .black, radius: 1)
        .allowsHitTesting(false)
    }

    // MARK: - Thumbnails

    private func thumbnailStrip(width: CGFloat, height: CGFloat) -> some View {
        Group {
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
    }

    // MARK: - Helpers

    private func sectionColor(_ action: SectionAction) -> Color {
        switch action {
        case .keep: return .green
        case .speedUp: return .blue
        case .remove: return .red
        case .mute: return .orange
        }
    }

    private func sectionLabel(_ action: SectionAction) -> String {
        switch action {
        case .keep: return ""
        case .speedUp(let m): return "\(m)×"
        case .remove: return "Remove"
        case .mute: return "Mute"
        }
    }

    private func loadThumbnails() {
        thumbnailTask?.cancel()
        thumbnailTask = Task {
            guard let sourceAsset = projectVM.project.asset else { return }
            let asset: AVAsset = projectVM.composition ?? sourceAsset
            let count = thumbnailCount
            let images = await generator.generateThumbnails(from: asset, count: count)
            if !Task.isCancelled {
                thumbnails = images
            }
        }
    }
}

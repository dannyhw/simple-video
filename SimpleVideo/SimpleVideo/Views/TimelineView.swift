import SwiftUI
import AVFoundation

struct TimelineView: View {
    @Bindable var projectVM: ProjectViewModel
    @State private var thumbnails: [NSImage] = []
    @State private var thumbnailTask: Task<Void, Never>?
    @State private var dragStartState: (markers: [TimelineMarker], sections: [VideoSection], selection: UUID?)?

    private let generator = ThumbnailGenerator()
    private let sectionGap: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let totalGapWidth = sectionGap * CGFloat(max(0, projectVM.project.markers.count))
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
                        let compTime = compositionTimeFromX(value.location.x, trackWidth: trackWidth)
                        let clamped = max(0, min(compTime, projectVM.effectiveDurationSeconds))
                        projectVM.seekToTime(CMTime(seconds: clamped, preferredTimescale: 600))
                    }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onAppear { loadThumbnails() }
        .onChange(of: projectVM.project.sourceURL) { _, _ in loadThumbnails() }
    }

    // MARK: - Effective duration helpers

    /// Returns the effective (visual) duration for a section, accounting for speed and removal.
    private func effectiveDuration(_ section: VideoSection) -> Double {
        switch section.action {
        case .remove: return 0
        case .speedUp(let multiplier): return section.duration.seconds / multiplier
        case .keep, .mute: return section.duration.seconds
        }
    }

    /// Total effective duration of all sections.
    private var totalEffectiveDuration: Double {
        projectVM.project.sections.reduce(0) { $0 + effectiveDuration($1) }
    }

    // MARK: - Coordinate conversion

    /// Convert an x position on the timeline to a composition time (seconds).
    /// This accounts for removed/sped-up sections so seeking lands at the right spot.
    private func compositionTimeFromX(_ x: CGFloat, trackWidth: CGFloat) -> Double {
        let sections = projectVM.project.sections
        let totalEff = totalEffectiveDuration
        guard !sections.isEmpty, totalEff > 0, trackWidth > 0 else {
            let dur = projectVM.durationSeconds
            return dur > 0 ? Double(x / trackWidth) * dur : 0
        }

        var accX: CGFloat = 0
        var accCompTime: Double = 0
        for (i, section) in sections.enumerated() {
            let eff = effectiveDuration(section)
            let sw = CGFloat(eff / totalEff) * trackWidth
            let gap: CGFloat = (i < sections.count - 1 && eff > 0) ? sectionGap : 0

            if x < accX + sw + gap {
                if sw > 0 && x < accX + sw {
                    let within = Double((x - accX) / sw)
                    return accCompTime + within * eff
                } else {
                    return accCompTime + eff
                }
            }
            accX += sw + gap
            accCompTime += eff
        }
        return totalEff
    }

    /// Convert an x position to a source-time fraction (for marker dragging).
    private func sourceFractionFromX(_ x: CGFloat, trackWidth: CGFloat) -> Double {
        let sections = projectVM.project.sections
        let totalEff = totalEffectiveDuration
        guard !sections.isEmpty, totalEff > 0, trackWidth > 0 else {
            return trackWidth > 0 ? Double(x / trackWidth) : 0
        }

        var accX: CGFloat = 0
        for (i, section) in sections.enumerated() {
            let eff = effectiveDuration(section)
            let sw = CGFloat(eff / totalEff) * trackWidth
            let gap: CGFloat = (i < sections.count - 1 && eff > 0) ? sectionGap : 0

            if x < accX + sw + gap {
                if sw > 0 && x < accX + sw {
                    let within = (x - accX) / sw
                    let startFrac = section.startTime.seconds / projectVM.durationSeconds
                    let endFrac = section.endTime.seconds / projectVM.durationSeconds
                    return startFrac + Double(within) * (endFrac - startFrac)
                } else {
                    return section.endTime.seconds / projectVM.durationSeconds
                }
            }
            accX += sw + gap
        }
        return 1.0
    }

    /// Convert a source-time fraction to an x position, accounting for effective durations.
    private func xFromFraction(_ fraction: Double, trackWidth: CGFloat) -> CGFloat {
        let sections = projectVM.project.sections
        let totalEff = totalEffectiveDuration
        guard !sections.isEmpty, totalEff > 0, projectVM.durationSeconds > 0 else {
            return CGFloat(fraction) * trackWidth
        }

        var accX: CGFloat = 0
        for (i, section) in sections.enumerated() {
            let startFrac = section.startTime.seconds / projectVM.durationSeconds
            let endFrac = section.endTime.seconds / projectVM.durationSeconds
            let eff = effectiveDuration(section)
            let sw = CGFloat(eff / totalEff) * trackWidth
            let gap: CGFloat = (i < sections.count - 1 && eff > 0) ? sectionGap : 0

            if fraction <= endFrac {
                let within = (endFrac - startFrac) > 0
                    ? CGFloat((fraction - startFrac) / (endFrac - startFrac))
                    : 0
                return accX + within * sw
            }
            accX += sw + gap
        }
        return accX
    }

    /// Get the visual width and x-offset for a section.
    private func sectionLayout(_ section: VideoSection, in sections: [VideoSection], trackWidth: CGFloat) -> (width: CGFloat, xOffset: CGFloat) {
        let totalEff = totalEffectiveDuration
        guard totalEff > 0 else { return (0, 0) }

        let eff = effectiveDuration(section)
        let sw = CGFloat(eff / totalEff) * trackWidth

        var accX: CGFloat = 0
        for (i, s) in sections.enumerated() {
            if s.id == section.id { break }
            let sEff = effectiveDuration(s)
            let sWidth = CGFloat(sEff / totalEff) * trackWidth
            let gap: CGFloat = (i < sections.count - 1 && sEff > 0) ? sectionGap : 0
            accX += sWidth + gap
        }

        return (sw, accX)
    }

    // MARK: - Section overlays

    private func sectionOverlays(trackWidth: CGFloat, height: CGFloat) -> some View {
        let sections = projectVM.project.sections

        return ZStack(alignment: .leading) {
            if totalEffectiveDuration > 0 {
                ForEach(sections) { section in
                    let layout = sectionLayout(section, in: sections, trackWidth: trackWidth)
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

        return ZStack(alignment: .leading) {
            if duration > 0 {
                ForEach(projectVM.project.markers) { marker in
                    let fraction = marker.time.seconds / duration
                    let x = xFromFraction(fraction, trackWidth: trackWidth)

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
                                    let newFraction = sourceFractionFromX(value.location.x, trackWidth: trackWidth)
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

    // MARK: - Playhead

    /// Convert composition playback time to an x position on the timeline.
    /// The composition collapses removed sections and compresses sped-up sections,
    /// so we walk through sections mapping accumulated composition time to visual position.
    private func xFromCompositionTime(_ compTime: Double, trackWidth: CGFloat) -> CGFloat {
        let sections = projectVM.project.sections
        let totalEff = totalEffectiveDuration
        guard !sections.isEmpty, totalEff > 0 else {
            // No edits — composition time == source time
            let dur = projectVM.durationSeconds
            guard dur > 0 else { return 0 }
            return CGFloat(compTime / dur) * trackWidth
        }

        var accCompTime: Double = 0
        var accX: CGFloat = 0

        for (i, section) in sections.enumerated() {
            let eff = effectiveDuration(section)
            let sw = CGFloat(eff / totalEff) * trackWidth
            let gap: CGFloat = (i < sections.count - 1 && eff > 0) ? sectionGap : 0

            if eff > 0 && compTime < accCompTime + eff {
                // Playhead is within this section
                let within = eff > 0 ? CGFloat((compTime - accCompTime) / eff) : 0
                return accX + within * sw
            }

            accCompTime += eff
            accX += sw + gap
        }

        return accX
    }

    private func playheadView(trackWidth: CGFloat, height: CGFloat) -> some View {
        let x = xFromCompositionTime(projectVM.currentTimeSeconds, trackWidth: trackWidth)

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
            guard let asset = projectVM.project.asset else { return }
            let images = await generator.generateThumbnails(from: asset, count: 30)
            if !Task.isCancelled {
                thumbnails = images
            }
        }
    }
}

import SwiftUI
import AVFoundation
import Combine
import os

private let logger = Logger(subsystem: "com.simplevideo", category: "ProjectViewModel")

@Observable
final class ProjectViewModel {
    var project = VideoProject()
    var player: AVPlayer?
    var currentTime: CMTime = .zero
    var isPlaying: Bool = false
    var selectedSectionId: UUID?
    let undoManager = UndoManager()

    private var timeObserverToken: Any?
    private(set) var composition: AVMutableComposition?
    private var videoComposition: AVMutableVideoComposition?

    var hasVideo: Bool { project.asset != nil }

    var durationSeconds: Double {
        project.duration.seconds
    }

    var currentTimeSeconds: Double {
        currentTime.seconds
    }

    /// Effective duration after speed changes and removals.
    var effectiveDurationSeconds: Double {
        project.sections.reduce(0) { total, section in
            switch section.action {
            case .remove: return total
            case .speedUp(let multiplier): return total + section.duration.seconds / multiplier
            case .keep, .mute: return total + section.duration.seconds
            }
        }
    }

    var effectiveDurationDisplay: String {
        let secs = effectiveDurationSeconds
        guard secs > 0, secs.isFinite else { return "--:--" }
        let total = Int(secs)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let s = total % 60
        let ms = Int((secs - Double(total)) * 100)
        if hours > 0 {
            return String(format: "%d:%02d:%02d.%02d", hours, minutes, s, ms)
        }
        return String(format: "%d:%02d.%02d", minutes, s, ms)
    }

    // MARK: - Import

    func importVideo(url: URL) {
        let asset = AVAsset(url: url)

        project.reset()
        project.sourceURL = url
        project.asset = asset

        let playerItem = AVPlayerItem(asset: asset)
        if let player {
            player.replaceCurrentItem(with: playerItem)
        } else {
            player = AVPlayer(playerItem: playerItem)
        }

        setupTimeObserver()
        project.recalculateSections()
        undoManager.removeAllActions()
    }

    // MARK: - Playback

    func togglePlayPause() {
        guard let player else { return }
        if isPlaying {
            player.pause()
        } else {
            if let duration = player.currentItem?.duration,
               CMTimeCompare(player.currentTime(), duration) >= 0 {
                player.seek(to: .zero)
            }
            player.play()
        }
        isPlaying = !isPlaying
    }

    func seek(to fraction: Double) {
        guard let player else { return }
        let time = CMTime(seconds: fraction * durationSeconds, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func seekToTime(_ time: CMTime) {
        player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skipToBeginning() {
        player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        if isPlaying {
            player?.pause()
            isPlaying = false
        }
    }

    func skipToEnd() {
        guard let item = player?.currentItem else { return }
        let end = CMTimeSubtract(item.duration, CMTime(seconds: 0.01, preferredTimescale: 600))
        player?.seek(to: end, toleranceBefore: .zero, toleranceAfter: .zero)
        if isPlaying {
            player?.pause()
            isPlaying = false
        }
    }

    func stepForward(seconds: Double = 5) {
        guard let player else { return }
        let target = CMTimeAdd(player.currentTime(), CMTime(seconds: seconds, preferredTimescale: 600))
        if let duration = player.currentItem?.duration {
            let clamped = CMTimeMinimum(target, duration)
            player.seek(to: clamped, toleranceBefore: .zero, toleranceAfter: .zero)
        } else {
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    func stepBackward(seconds: Double = 5) {
        guard let player else { return }
        let target = CMTimeSubtract(player.currentTime(), CMTime(seconds: seconds, preferredTimescale: 600))
        let clamped = CMTimeMaximum(target, .zero)
        player.seek(to: clamped, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skipToNextSplit() {
        let current = currentTime.seconds
        let sortedMarkers = project.markers.sorted { $0.time.seconds < $1.time.seconds }
        if let next = sortedMarkers.first(where: { $0.time.seconds > current + 0.05 }) {
            seekToTime(next.time)
        } else {
            skipToEnd()
        }
    }

    func skipToPreviousSplit() {
        let current = currentTime.seconds
        let sortedMarkers = project.markers.sorted { $0.time.seconds < $1.time.seconds }
        if let prev = sortedMarkers.last(where: { $0.time.seconds < current - 0.05 }) {
            seekToTime(prev.time)
        } else {
            skipToBeginning()
        }
    }

    // MARK: - Undo helpers

    private func snapshotState() -> (markers: [TimelineMarker], sections: [VideoSection], selection: UUID?) {
        (project.markers, project.sections, selectedSectionId)
    }

    private func restoreState(_ state: (markers: [TimelineMarker], sections: [VideoSection], selection: UUID?)) {
        project.markers = state.markers
        project.sections = state.sections
        selectedSectionId = state.selection
        rebuildCompositionIfNeeded()
    }

    private func registerUndo(actionName: String, oldState: (markers: [TimelineMarker], sections: [VideoSection], selection: UUID?)) {
        let newState = snapshotState()
        undoManager.registerUndo(withTarget: self) { vm in
            vm.restoreState(oldState)
            vm.undoManager.registerUndo(withTarget: vm) { vm in
                vm.restoreState(newState)
            }
        }
        undoManager.setActionName(actionName)
    }

    // MARK: - Splits (markers)

    func addSplit(at time: CMTime) {
        let old = snapshotState()
        project.addMarker(at: time)
        rebuildCompositionIfNeeded()
        registerUndo(actionName: "Split", oldState: old)
    }

    func addSplitAtCurrentTime() {
        let converter = TimelineCoordinateConverter(
            sections: project.sections,
            durationSeconds: durationSeconds,
            sectionGap: 0
        )
        let sourceSeconds = converter.sourceTimeFromCompositionTime(currentTime.seconds)
        addSplit(at: CMTime(seconds: sourceSeconds, preferredTimescale: 600))
    }

    func removeSplit(id: UUID) {
        let old = snapshotState()
        project.removeMarker(id: id)
        rebuildCompositionIfNeeded()
        registerUndo(actionName: "Remove Split", oldState: old)
    }

    func removeSelectedSectionSplits() {
        guard let sectionId = selectedSectionId,
              let section = project.sections.first(where: { $0.id == sectionId }) else { return }

        let old = snapshotState()

        project.markers.removeAll {
            abs($0.time.seconds - section.startTime.seconds) < 0.05 ||
            abs($0.time.seconds - section.endTime.seconds) < 0.05
        }
        selectedSectionId = nil
        project.recalculateSections()
        rebuildCompositionIfNeeded()
        registerUndo(actionName: "Remove Section", oldState: old)
    }

    /// Called after a marker drag finishes — records undo for the drag.
    func finishMarkerDrag(oldState: (markers: [TimelineMarker], sections: [VideoSection], selection: UUID?)) {
        project.recalculateSections()
        rebuildCompositionIfNeeded()
        registerUndo(actionName: "Move Split", oldState: oldState)
    }

    // MARK: - Section Actions

    func setSectionAction(_ action: SectionAction, forSectionId sectionId: UUID? = nil) {
        let targetId = sectionId ?? selectedSectionId
        guard let targetId else { return }
        guard project.sections.contains(where: { $0.id == targetId }) else { return }

        let old = snapshotState()
        project.setSectionAction(sectionId: targetId, action: action)
        logger.info("setSectionAction: \(String(describing: action)) for section \(targetId)")
        for (i, s) in project.sections.enumerated() {
            logger.info("  section[\(i)]: \(String(describing: s.action)) [\(s.startTime.seconds, format: .fixed(precision: 2))–\(s.endTime.seconds, format: .fixed(precision: 2))]")
        }
        mergeAdjacentRemovedSections()
        rebuildCompositionIfNeeded()
        registerUndo(actionName: "Change Section Action", oldState: old)
    }

    private func mergeAdjacentRemovedSections() {
        var markersToRemove: Set<UUID> = []
        let sections = project.sections
        for i in 0..<(sections.count - 1) {
            if sections[i].action == .remove && sections[i + 1].action == .remove {
                let boundaryTime = sections[i].endTime
                if let marker = project.markers.first(where: {
                    abs($0.time.seconds - boundaryTime.seconds) < 0.05
                }) {
                    markersToRemove.insert(marker.id)
                }
            }
        }
        if !markersToRemove.isEmpty {
            project.markers.removeAll { markersToRemove.contains($0.id) }
            project.recalculateSections()
        }
    }

    var selectedSection: VideoSection? {
        guard let id = selectedSectionId else { return nil }
        return project.sections.first { $0.id == id }
    }

    // MARK: - Composition

    func rebuildCompositionIfNeeded() {
        guard project.asset != nil else { return }

        // If there are no edits (no markers, all sections keep), play original
        let hasEdits = !project.markers.isEmpty ||
            project.sections.contains(where: { $0.action != .keep }) ||
            project.globalMuteAudio

        if !hasEdits {
            if composition != nil {
                // Switch back to original
                let playerItem = AVPlayerItem(asset: project.asset!)
                player?.replaceCurrentItem(with: playerItem)
                composition = nil
                videoComposition = nil
            }
            return
        }

        let builder = CompositionBuilder(project: project)
        guard let result = builder.build() else { return }

        self.composition = result.composition
        self.videoComposition = result.videoComposition

        let currentPos = currentTime
        let playerItem = AVPlayerItem(asset: result.composition)
        playerItem.videoComposition = result.videoComposition
        player?.replaceCurrentItem(with: playerItem)

        let clampedTime = min(currentPos.seconds, result.composition.duration.seconds)
        let seekTime = CMTime(seconds: max(0, clampedTime), preferredTimescale: 600)
        player?.seek(to: seekTime, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func rebuildComposition() {
        rebuildCompositionIfNeeded()
    }

    func getCompositionForExport() -> (AVMutableComposition, AVMutableVideoComposition?)? {
        guard project.asset != nil else { return nil }
        let builder = CompositionBuilder(project: project)
        guard let result = builder.build() else { return nil }
        return (result.composition, result.videoComposition)
    }

    // MARK: - Private

    private func setupTimeObserver() {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
        }

        let interval = CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600)
        timeObserverToken = player?.addPeriodicTimeObserver(
            forInterval: interval,
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            self.currentTime = time

            if let item = self.player?.currentItem,
               item.status == .readyToPlay,
               CMTimeCompare(time, item.duration) >= 0 {
                self.isPlaying = false
            }
        }
    }

    deinit {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
        }
    }
}

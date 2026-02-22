import SwiftUI
import AVFoundation
import Combine

@Observable
final class ProjectViewModel {
    var project = VideoProject()
    var player: AVPlayer?
    var currentTime: CMTime = .zero
    var isPlaying: Bool = false
    var selectedSectionId: UUID?
    let undoManager = UndoManager()

    private var timeObserverToken: Any?
    private var composition: AVMutableComposition?
    private var videoComposition: AVMutableVideoComposition?

    var hasVideo: Bool { project.asset != nil }

    var durationSeconds: Double {
        project.duration.seconds
    }

    var currentTimeSeconds: Double {
        currentTime.seconds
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
        addSplit(at: currentTime)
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
        rebuildCompositionIfNeeded()
        registerUndo(actionName: "Change Section Action", oldState: old)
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

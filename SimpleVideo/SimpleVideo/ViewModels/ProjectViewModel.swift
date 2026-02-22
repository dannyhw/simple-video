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

    // MARK: - Markers

    func addMarkerAtCurrentTime() {
        project.addMarker(at: currentTime)
        rebuildComposition()
    }

    func removeMarker(id: UUID) {
        project.removeMarker(id: id)
        rebuildComposition()
    }

    func removeSelectedSectionMarkers() {
        guard let sectionId = selectedSectionId,
              let section = project.sections.first(where: { $0.id == sectionId }) else { return }

        project.markers.removeAll {
            abs($0.time.seconds - section.startTime.seconds) < 0.05 ||
            abs($0.time.seconds - section.endTime.seconds) < 0.05
        }
        selectedSectionId = nil
        project.recalculateSections()
        rebuildComposition()
    }

    // MARK: - Section Actions

    func setSectionAction(_ action: SectionAction) {
        guard let sectionId = selectedSectionId else { return }
        project.setSectionAction(sectionId: sectionId, action: action)
        rebuildComposition()
    }

    var selectedSection: VideoSection? {
        guard let id = selectedSectionId else { return nil }
        return project.sections.first { $0.id == id }
    }

    // MARK: - Composition

    func rebuildComposition() {
        guard project.asset != nil else { return }

        let builder = CompositionBuilder(project: project)
        if let result = builder.build() {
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
    }

    func previewOriginal() {
        guard let asset = project.asset else { return }
        let playerItem = AVPlayerItem(asset: asset)
        player?.replaceCurrentItem(with: playerItem)
        composition = nil
        videoComposition = nil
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

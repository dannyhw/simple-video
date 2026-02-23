import Foundation
import AVFoundation

enum SectionAction: Equatable, Hashable {
    case keep
    case speedUp(multiplier: Double)
    case remove
    case mute
}

struct VideoSection: Identifiable, Equatable {
    let id = UUID()
    var startTime: CMTime
    var endTime: CMTime
    var action: SectionAction

    var duration: CMTime {
        CMTimeSubtract(endTime, startTime)
    }
}

@Observable
final class VideoProject {
    var sourceURL: URL?
    var asset: AVAsset?
    var markers: [TimelineMarker] = []
    var sections: [VideoSection] = []
    var globalMuteAudio: Bool = false

    var duration: CMTime {
        guard let asset else { return .zero }
        return asset.duration
    }

    func recalculateSections() {
        guard let asset, asset.duration.seconds > 0 else {
            sections = []
            return
        }

        let sortedMarkers = markers.sorted { $0.time < $1.time }
        var times: [CMTime] = [.zero]
        for marker in sortedMarkers {
            times.append(marker.time)
        }
        times.append(asset.duration)

        var newSections: [VideoSection] = []
        for i in 0..<(times.count - 1) {
            let start = times[i]
            let end = times[i + 1]
            if CMTimeCompare(start, end) < 0 {
                let existingAction = sections.first {
                    CMTimeCompare($0.startTime, start) == 0 &&
                    CMTimeCompare($0.endTime, end) == 0
                }?.action ?? sections.first {
                    CMTimeCompare($0.startTime, start) <= 0 &&
                    CMTimeCompare($0.endTime, end) >= 0
                }?.action ?? .keep

                newSections.append(VideoSection(
                    startTime: start,
                    endTime: end,
                    action: existingAction
                ))
            }
        }
        sections = newSections
    }

    func addMarker(at time: CMTime) {
        guard let asset else { return }
        let clampedTime = CMTimeClampToRange(
            time,
            range: CMTimeRange(start: CMTime(seconds: 0.01, preferredTimescale: 600),
                               end: CMTimeSubtract(asset.duration, CMTime(seconds: 0.01, preferredTimescale: 600)))
        )

        let isDuplicate = markers.contains { abs($0.time.seconds - clampedTime.seconds) < 0.05 }
        guard !isDuplicate else { return }

        markers.append(TimelineMarker(time: clampedTime))
        recalculateSections()
    }

    func removeMarker(id: UUID) {
        markers.removeAll { $0.id == id }
        recalculateSections()
    }

    func setSectionAction(sectionId: UUID, action: SectionAction) {
        guard let index = sections.firstIndex(where: { $0.id == sectionId }) else { return }
        sections[index].action = action
    }

    func reset() {
        sourceURL = nil
        asset = nil
        markers = []
        sections = []
        globalMuteAudio = false
    }
}

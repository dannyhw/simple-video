import Foundation
import CoreMedia

struct TimelineMarker: Identifiable, Equatable {
    let id = UUID()
    var time: CMTime
}

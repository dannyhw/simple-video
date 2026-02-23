import SwiftUI

struct TimelineSectionView: View {
    let section: VideoSection
    let totalDuration: Double
    let timelineWidth: CGFloat
    let isSelected: Bool

    var body: some View {
        let startFraction = section.startTime.seconds / totalDuration
        let endFraction = section.endTime.seconds / totalDuration
        let x = startFraction * timelineWidth
        let width = (endFraction - startFraction) * timelineWidth

        Rectangle()
            .fill(sectionColor.opacity(isSelected ? 0.5 : 0.3))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(sectionColor)
                    .frame(height: isSelected ? 3 : 2)
            }
            .overlay {
                if width > 40 {
                    Text(sectionLabel)
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .shadow(radius: 1)
                }
            }
            .frame(width: max(width, 1))
            .offset(x: x)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(true)
    }

    private var sectionColor: Color {
        switch section.action {
        case .keep: return .green
        case .speedUp: return .blue
        case .remove: return .red
        case .mute: return .orange
        }
    }

    private var sectionLabel: String {
        switch section.action {
        case .keep: return ""
        case .speedUp(let m): return "\(m)×"
        case .remove: return "Remove"
        case .mute: return "Mute"
        }
    }
}

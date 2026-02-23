import Foundation
import CoreMedia

struct TimelineCoordinateConverter {
    let sections: [VideoSection]
    let durationSeconds: Double
    let sectionGap: CGFloat

    func effectiveDuration(_ section: VideoSection) -> Double {
        switch section.action {
        case .remove: return 0
        case .speedUp(let multiplier): return section.duration.seconds / multiplier
        case .keep, .mute: return section.duration.seconds
        }
    }

    var totalEffectiveDuration: Double {
        sections.reduce(0) { $0 + effectiveDuration($1) }
    }

    /// Whether a visual gap/divider should appear after section `i`.
    /// True when section `i` has visual width AND a later section also has visual width.
    func hasGapAfterSection(_ index: Int) -> Bool {
        guard index >= 0, index < sections.count - 1 else { return false }
        guard effectiveDuration(sections[index]) > 0 else { return false }
        return sections[(index + 1)...].contains { effectiveDuration($0) > 0 }
    }

    /// A marker at index `i` sits between section `i` and section `i+1`.
    /// It is visible only at a gap position — meaning the gap falls right after
    /// the last visible section before (or at) this marker boundary.
    func isMarkerVisible(at markerIndex: Int) -> Bool {
        guard markerIndex >= 0, markerIndex < sections.count - 1 else { return false }
        // This marker is visible if the gap after some visible section
        // lines up with this marker's position. Specifically: section[markerIndex]
        // has a gap after it, and no sections between markerIndex+1 and the next
        // visible section are visible (i.e., the gap "absorbs" through removed sections).
        //
        // Simpler: a marker is visible when the section before it (markerIndex) is the
        // last visible section before a run of removed sections (or is directly followed
        // by a visible section).
        return hasGapAfterSection(markerIndex)
    }

    var visibleMarkerCount: Int {
        (0..<max(0, sections.count - 1)).filter { hasGapAfterSection($0) }.count
    }

    func compositionTimeFromX(_ x: CGFloat, trackWidth: CGFloat) -> Double {
        let totalEff = totalEffectiveDuration
        guard !sections.isEmpty, totalEff > 0, trackWidth > 0 else {
            return durationSeconds > 0 ? Double(x / trackWidth) * durationSeconds : 0
        }

        var accX: CGFloat = 0
        var accCompTime: Double = 0
        for (i, section) in sections.enumerated() {
            let eff = effectiveDuration(section)
            let sw = CGFloat(eff / totalEff) * trackWidth
            let gap: CGFloat = hasGapAfterSection(i) ? sectionGap : 0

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

    func sourceFractionFromX(_ x: CGFloat, trackWidth: CGFloat) -> Double {
        let totalEff = totalEffectiveDuration
        guard !sections.isEmpty, totalEff > 0, trackWidth > 0 else {
            return trackWidth > 0 ? Double(x / trackWidth) : 0
        }

        var accX: CGFloat = 0
        for (i, section) in sections.enumerated() {
            let eff = effectiveDuration(section)
            let sw = CGFloat(eff / totalEff) * trackWidth
            let gap: CGFloat = hasGapAfterSection(i) ? sectionGap : 0

            if x < accX + sw + gap {
                if sw > 0 && x < accX + sw {
                    let within = (x - accX) / sw
                    let startFrac = section.startTime.seconds / durationSeconds
                    let endFrac = section.endTime.seconds / durationSeconds
                    return startFrac + Double(within) * (endFrac - startFrac)
                } else {
                    return section.endTime.seconds / durationSeconds
                }
            }
            accX += sw + gap
        }
        return 1.0
    }

    func xFromFraction(_ fraction: Double, trackWidth: CGFloat) -> CGFloat {
        let totalEff = totalEffectiveDuration
        guard !sections.isEmpty, totalEff > 0, durationSeconds > 0 else {
            return CGFloat(fraction) * trackWidth
        }

        var accX: CGFloat = 0
        for (i, section) in sections.enumerated() {
            let startFrac = section.startTime.seconds / durationSeconds
            let endFrac = section.endTime.seconds / durationSeconds
            let eff = effectiveDuration(section)
            let sw = CGFloat(eff / totalEff) * trackWidth
            let gap: CGFloat = hasGapAfterSection(i) ? sectionGap : 0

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

    func xFromCompositionTime(_ compTime: Double, trackWidth: CGFloat) -> CGFloat {
        let totalEff = totalEffectiveDuration
        guard !sections.isEmpty, totalEff > 0 else {
            guard durationSeconds > 0 else { return 0 }
            return CGFloat(compTime / durationSeconds) * trackWidth
        }

        var accCompTime: Double = 0
        var accX: CGFloat = 0

        for (i, section) in sections.enumerated() {
            let eff = effectiveDuration(section)
            let sw = CGFloat(eff / totalEff) * trackWidth
            let gap: CGFloat = hasGapAfterSection(i) ? sectionGap : 0

            if eff > 0 && compTime < accCompTime + eff {
                let within = eff > 0 ? CGFloat((compTime - accCompTime) / eff) : 0
                return accX + within * sw
            }

            accCompTime += eff
            accX += sw + gap
        }

        return accX
    }

    /// Converts composition time (playback position) to source video time.
    /// Accounts for removed sections (skipped) and speed changes.
    func sourceTimeFromCompositionTime(_ compTime: Double) -> Double {
        var accCompTime: Double = 0

        for section in sections {
            let eff = effectiveDuration(section)
            if eff > 0 && compTime < accCompTime + eff {
                let within = (compTime - accCompTime) / eff
                return section.startTime.seconds + within * section.duration.seconds
            }
            accCompTime += eff
        }

        // Past the end — return last section's end
        return sections.last?.endTime.seconds ?? durationSeconds
    }

    func sectionLayout(_ section: VideoSection, in allSections: [VideoSection], trackWidth: CGFloat) -> (width: CGFloat, xOffset: CGFloat) {
        let totalEff = totalEffectiveDuration
        guard totalEff > 0 else { return (0, 0) }

        let eff = effectiveDuration(section)
        let sw = CGFloat(eff / totalEff) * trackWidth

        var accX: CGFloat = 0
        for (i, s) in allSections.enumerated() {
            if s.id == section.id { break }
            let sEff = effectiveDuration(s)
            let sWidth = CGFloat(sEff / totalEff) * trackWidth
            let gap: CGFloat = hasGapAfterSection(i) ? sectionGap : 0
            accX += sWidth + gap
        }

        return (sw, accX)
    }
}

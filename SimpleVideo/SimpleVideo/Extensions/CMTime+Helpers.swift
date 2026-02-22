import CoreMedia

extension CMTime {
    var displayString: String {
        guard isValid, !isIndefinite else { return "--:--" }
        let totalSeconds = Int(seconds)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        let ms = Int((seconds - Double(totalSeconds)) * 100)

        if hours > 0 {
            return String(format: "%d:%02d:%02d.%02d", hours, minutes, secs, ms)
        }
        return String(format: "%d:%02d.%02d", minutes, secs, ms)
    }

    static func < (lhs: CMTime, rhs: CMTime) -> Bool {
        CMTimeCompare(lhs, rhs) < 0
    }
}

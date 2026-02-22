import AVFoundation
import AppKit

actor ThumbnailGenerator {
    func generateThumbnails(from asset: AVAsset, count: Int = 30) async -> [NSImage] {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 90)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        let duration = asset.duration
        guard duration.seconds > 0 else { return [] }

        let interval = duration.seconds / Double(count)
        var images: [NSImage] = []

        for i in 0..<count {
            let time = CMTime(seconds: Double(i) * interval, preferredTimescale: 600)
            do {
                let (cgImage, _) = try await generator.image(at: time)
                images.append(NSImage(cgImage: cgImage, size: NSSize(width: 160, height: 90)))
            } catch {
                // Use placeholder for failed frames
                let placeholder = NSImage(size: NSSize(width: 160, height: 90))
                placeholder.lockFocus()
                NSColor.darkGray.setFill()
                NSBezierPath.fill(NSRect(origin: .zero, size: placeholder.size))
                placeholder.unlockFocus()
                images.append(placeholder)
            }
        }

        return images
    }
}

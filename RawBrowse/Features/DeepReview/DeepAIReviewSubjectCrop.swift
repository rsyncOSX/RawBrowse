import CoreGraphics
import Foundation

/// Finds the subject in a Deep Review mask and cuts a same-size window around it,
/// so frames can be compared side by side at actual pixels.
nonisolated enum DeepAIReviewSubjectCrop {
    /// Bounding box of the mask's subject pixels, normalized to 0…1 with a
    /// top-left origin. Nil when the mask holds no subject.
    static func subjectBounds(in mask: CGImage, maximumSampleSide: Int = 512) -> CGRect? {
        guard mask.width > 0, mask.height > 0 else { return nil }
        let scale = min(1, Double(maximumSampleSide) / Double(max(mask.width, mask.height)))
        let width = max(1, Int((Double(mask.width) * scale).rounded()))
        let height = max(1, Int((Double(mask.height) * scale).rounded()))
        // Gray plus alpha, 2 bytes a pixel; the mask lives in the alpha byte.
        var pixels = [UInt8](repeating: 0, count: width * height * 2)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 2,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        // Row 0 of the bitmap is the top of the image.
        var minX = width, minY = height, maxX = -1, maxY = -1
        for row in 0 ..< height {
            for column in 0 ..< width where pixels[(row * width + column) * 2 + 1] >= 128 {
                minX = min(minX, column)
                maxX = max(maxX, column)
                minY = min(minY, row)
                maxY = max(maxY, row)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(
            x: Double(minX) / Double(width),
            y: Double(minY) / Double(height),
            width: Double(maxX - minX + 1) / Double(width),
            height: Double(maxY - minY + 1) / Double(height),
        )
    }

    /// A `cropSize` window centered on the subject, moved inside the image when
    /// the subject is near an edge. Pixel coordinates with a top-left origin.
    static func cropRect(imageSize: CGSize, subjectBounds: CGRect, cropSize: CGSize) -> CGRect {
        let width = min(cropSize.width, imageSize.width).rounded(.down)
        let height = min(cropSize.height, imageSize.height).rounded(.down)
        let centerX = subjectBounds.midX * imageSize.width
        let centerY = subjectBounds.midY * imageSize.height
        let x = min(max(0, centerX - width / 2), imageSize.width - width).rounded(.down)
        let y = min(max(0, centerY - height / 2), imageSize.height - height).rounded(.down)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// True when the image and the mask have the same shape, so the mask's
    /// normalized bounds can be placed on the image.
    static func matchesAspect(_ image: CGImage, mask: CGImage, tolerance: Double = 0.02) -> Bool {
        guard image.height > 0, mask.height > 0 else { return false }
        let imageAspect = Double(image.width) / Double(image.height)
        let maskAspect = Double(mask.width) / Double(mask.height)
        return abs(imageAspect - maskAspect) / maskAspect <= tolerance
    }

    @concurrent
    static func crop(_ image: CGImage, subjectBounds: CGRect, cropSize: CGSize) async -> CGImage? {
        let rect = cropRect(
            imageSize: CGSize(width: image.width, height: image.height),
            subjectBounds: subjectBounds,
            cropSize: cropSize,
        )
        guard rect.width >= 1, rect.height >= 1 else { return nil }
        return image.cropping(to: rect)
    }
}

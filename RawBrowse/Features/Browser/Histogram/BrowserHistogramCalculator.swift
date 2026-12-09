import CoreGraphics
import RawCullCore

nonisolated enum BrowserHistogramCalculator {
    static let maximumSampleDimension = 512

    /// Calculates a display histogram from a bounded, aspect-preserving sample.
    /// Reading a lazily decoded full-resolution image's data provider would copy
    /// and scan every pixel even though the histogram is only a few hundred
    /// points wide.
    @concurrent static func normalizedLuminanceHistogram(from image: CGImage) async -> [CGFloat] {
        guard !Task.isCancelled else { return [] }
        let sampledImage = sampledImage(from: image)
        guard !Task.isCancelled else { return [] }
        return HistogramCalculator.normalizedLuminanceHistogram(from: sampledImage)
    }

    /// Share of sampled pixels with a channel at full white, or with every channel at black.
    @concurrent static func clipping(from image: CGImage) async -> BrowserHistogramClipping {
        guard !Task.isCancelled else { return BrowserHistogramClipping() }
        return clippingSync(from: image)
    }

    static func clippingSync(
        from image: CGImage,
        maximumDimension: Int = maximumSampleDimension,
    ) -> BrowserHistogramClipping {
        let boundedMaximumDimension = max(maximumDimension, 1)
        let scale = min(1, CGFloat(boundedMaximumDimension) / CGFloat(max(image.width, image.height, 1)))
        let width = max(Int((CGFloat(image.width) * scale).rounded()), 1)
        let height = max(Int((CGFloat(image.height) * scale).rounded()), 1)
        let colorSpace = image.colorSpace?.model == .rgb ? image.colorSpace : CGColorSpace(name: CGColorSpace.sRGB)
        // Draw into a known 8-bit RGBA layout, whatever the source format.
        guard let colorSpace,
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: width * 4,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue,
              )
        else { return BrowserHistogramClipping() }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return BrowserHistogramClipping() }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var highlights = 0
        var shadows = 0
        for row in 0 ..< height {
            let rowStart = row * context.bytesPerRow
            for column in 0 ..< width {
                let index = rowStart + column * 4
                let brightest = max(pixels[index], pixels[index + 1], pixels[index + 2])
                if brightest == 255 {
                    highlights += 1
                } else if brightest == 0 {
                    shadows += 1
                }
            }
        }
        let total = Double(width * height)
        return BrowserHistogramClipping(shadows: Double(shadows) / total, highlights: Double(highlights) / total)
    }

    static func sampledImage(
        from image: CGImage,
        maximumDimension: Int = maximumSampleDimension,
    ) -> CGImage {
        let boundedMaximumDimension = max(maximumDimension, 1)
        let longestDimension = max(image.width, image.height)
        guard longestDimension > boundedMaximumDimension else { return image }

        let scale = CGFloat(boundedMaximumDimension) / CGFloat(longestDimension)
        let sampleWidth = max(Int((CGFloat(image.width) * scale).rounded()), 1)
        let sampleHeight = max(Int((CGFloat(image.height) * scale).rounded()), 1)
        let colorSpace = if image.colorSpace?.model == .rgb {
            image.colorSpace
        } else {
            CGColorSpace(name: CGColorSpace.sRGB)
        }

        guard let colorSpace,
              let context = CGContext(
                  data: nil,
                  width: sampleWidth,
                  height: sampleHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: sampleWidth * 4,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                      | CGImageAlphaInfo.premultipliedLast.rawValue,
              )
        else { return image }

        // Nearest-neighbor sampling preserves source pixel values instead of
        // inventing intermediate luminance values at color boundaries.
        context.interpolationQuality = .none
        context.draw(
            image,
            in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight),
        )
        return context.makeImage() ?? image
    }
}

nonisolated struct BrowserHistogramClipping: Equatable, Sendable {
    /// Below this share, clipping is usually specular highlights or small black details.
    static let warningThreshold = 0.0005

    var shadows: Double = 0
    var highlights: Double = 0

    var isShadowWarning: Bool {
        shadows >= Self.warningThreshold
    }

    var isHighlightWarning: Bool {
        highlights >= Self.warningThreshold
    }
}

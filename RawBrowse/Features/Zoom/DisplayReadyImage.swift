import CoreGraphics

/// Prepares a zoom image for display before SwiftUI sees it.
///
/// When SwiftUI shows a `CGImage`, Core Animation first copies it into a
/// decoded bitmap in the display's color space. A JPG preview from ImageIO is
/// still compressed, and a RAW 9 render is in sRGB, so that copy decodes or
/// color-converts the whole image. The main thread waits for it while
/// committing the frame, which Instruments reported as 90–120 ms hangs.
///
/// Drawing the image here, off the main actor, into a bitmap that already has
/// the display's color space and Core Animation's pixel layout moves that work
/// to a background thread.
nonisolated enum DisplayReadyImage {
    @concurrent
    static func prepare(_ image: CGImage, colorSpace: CGColorSpace) async -> CGImage {
        let width = image.width
        let height = image.height
        // Keep 16-bit RAW previews at 16 bits; only their color space changes.
        let isDeep = image.bitsPerComponent > 8
        let bitsPerComponent = isDeep ? 16 : 8
        let bitmapInfo = isDeep
            ? CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue
            | CGBitmapInfo.byteOrder16Little.rawValue
            : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard width > 0, height > 0, !Task.isCancelled,
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: bitsPerComponent,
                  bytesPerRow: 0, space: colorSpace, bitmapInfo: bitmapInfo,
              )
        else { return image }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}

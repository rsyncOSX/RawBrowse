import CoreGraphics
import Foundation
import ImageIO
import RawParserKit

/// Cameras record the focus point in sensor (unrotated) coordinates, while every image
/// RawBrowse shows or analyzes is upright. Ported from RawCull's `AFPointOrientation`.
nonisolated enum FocusPointOrientation {
    /// EXIF orientation of the primary image, or 1 when the file carries none.
    /// Nil only when the file cannot be opened.
    static func orientation(for url: URL) -> UInt32? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        return (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value
            ?? (tiff?[kCGImagePropertyTIFFOrientation] as? NSNumber)?.uint32Value ?? 1
    }

    /// Maps a normalized sensor point to the upright image for EXIF orientations 1–8.
    /// Unknown orientations leave the point unchanged.
    static func oriented(_ point: CGPoint, orientation: UInt32) -> CGPoint {
        let x = point.x, y = point.y
        return switch orientation {
        case 2: CGPoint(x: 1 - x, y: y)
        case 3: CGPoint(x: 1 - x, y: 1 - y)
        case 4: CGPoint(x: x, y: 1 - y)
        case 5: CGPoint(x: y, y: x)
        case 6: CGPoint(x: 1 - y, y: x)
        case 7: CGPoint(x: 1 - y, y: 1 - x)
        case 8: CGPoint(x: y, y: 1 - x)
        default: point
        }
    }

    /// `metadata` with its focus point turned to match the upright image.
    static func upright(_ metadata: RawImageMetadata, orientation: UInt32) -> RawImageMetadata {
        guard let recorded = metadata.focusPoint else { return metadata }
        let point = oriented(CGPoint(x: recorded.normalizedX, y: recorded.normalizedY), orientation: orientation)
        return RawImageMetadata(
            camera: metadata.camera,
            lens: metadata.lens,
            exposure: metadata.exposure,
            exposureTimeSeconds: metadata.exposureTimeSeconds,
            aperture: metadata.aperture,
            apertureValue: metadata.apertureValue,
            focalLength: metadata.focalLength,
            focalLengthMM: metadata.focalLengthMM,
            iso: metadata.iso,
            isoValue: metadata.isoValue,
            exposureCompensationEV: metadata.exposureCompensationEV,
            capturedAt: metadata.capturedAt,
            captureDate: metadata.captureDate,
            captureTimeZoneOffsetSeconds: metadata.captureTimeZoneOffsetSeconds,
            dimensions: metadata.dimensions,
            focusPoint: RawFocusPoint(normalizedX: point.x, normalizedY: point.y),
            rawFileType: metadata.rawFileType,
            rawSizeClass: metadata.rawSizeClass,
            pixelWidth: metadata.pixelWidth,
            pixelHeight: metadata.pixelHeight,
        )
    }

    /// Reads the file's orientation off the main actor; the caller holds its access lease.
    @concurrent static func upright(_ metadata: RawImageMetadata, of url: URL) async -> RawImageMetadata {
        guard metadata.focusPoint != nil, let orientation = orientation(for: url) else { return metadata }
        return upright(metadata, orientation: orientation)
    }
}

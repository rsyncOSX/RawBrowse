import Foundation
import ImageIO

/// The few facts the grid sorts and filters by.
nonisolated struct BrowserFileMetadata: Equatable, Sendable {
    /// Capture time on the camera's own clock as sortable text, for example
    /// `2026:12:17 10:15:30.25`. Time zones are ignored, because cameras that
    /// record one could not be compared with cameras that do not.
    var captureTime: String?
    /// `-1` reject, `0` unrated, `1...5` stars; nil when no editor wrote one.
    var rating: Int?

    /// Reads one file off the main actor; the caller holds its access lease.
    @concurrent static func read(from url: URL) async -> BrowserFileMetadata {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let source = CGImageSourceCreateWithURL(url as CFURL, options)
        let properties = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, options) as? [CFString: Any] }
        let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        return await BrowserFileMetadata(
            captureTime: captureTime(
                original: exif?[kCGImagePropertyExifDateTimeOriginal] as? String,
                subseconds: exif?[kCGImagePropertyExifSubsecTimeOriginal] as? String,
            ),
            rating: XMPRatingReader.rating(for: url)?.value,
        )
    }

    /// Nil for missing dates and the blank or zero dates some devices write.
    static func captureTime(original: String?, subseconds: String?) -> String? {
        guard let original = original?.trimmingCharacters(in: .whitespacesAndNewlines),
              original.wholeMatch(of: /\d{4}:\d{2}:\d{2} \d{2}:\d{2}:\d{2}/) != nil,
              !original.hasPrefix("0000")
        else { return nil }
        let fraction = subseconds?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return fraction.isEmpty ? original : "\(original).\(fraction)"
    }
}

/// Remembers what was read, so a refresh or a changed sidecar rereads only
/// the files that differ.
actor BrowserFileMetadataReader {
    static let shared = BrowserFileMetadataReader()

    private var cache: [String: BrowserFileMetadata] = [:]
    private let maximumCount = 20000

    func metadata(for url: URL) async -> BrowserFileMetadata {
        let key = await Self.key(for: url)
        if let cached = cache[key] {
            return cached
        }
        let metadata = await BrowserFileMetadata.read(from: url)
        guard !Task.isCancelled else { return metadata }
        if cache.count >= maximumCount {
            cache.removeAll()
        }
        cache[key] = metadata
        return metadata
    }

    /// A rating can live in a sidecar, so that file is part of the key.
    @concurrent private static func key(for url: URL) async -> String {
        let sidecar = XMPRatingReader.usesSidecar(url) ? XMPRatingReader.sidecarURL(for: url) : nil
        return ImageSourceFingerprint.key(for: url) + "|" + (sidecar.map { ImageSourceFingerprint.key(for: $0) } ?? "")
    }
}

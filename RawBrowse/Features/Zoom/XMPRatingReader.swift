import Foundation
import ImageIO

/// A star rating or reject that another editor wrote in `xmp:Rating`.
/// RawBrowse only displays it and never writes XMP.
nonisolated struct XMPRatingInfo: Hashable, Sendable {
    enum Source: Hashable, Sendable {
        /// A sidecar beside the original, such as `IMG.xmp` or `IMG.ARW.xmp`.
        case sidecar(fileName: String)
        /// XMP embedded in the image file (JPEG, TIFF, DNG, HEIC).
        case embedded
    }

    /// `-1` reject, `0` unrated, `1...5` stars.
    let value: Int
    let source: Source

    var isReject: Bool { value == -1 }

    var displayText: String {
        switch value {
        case -1: "Rejected"
        case 0: "Unrated"
        default: String(repeating: "★", count: value) + String(repeating: "☆", count: 5 - value)
        }
    }

    var accessibilityText: String {
        switch value {
        case -1: "Rejected"
        case 0: "Unrated"
        case 1: "1 star"
        default: "\(value) stars"
        }
    }

    var sourceText: String {
        switch source {
        case let .sidecar(fileName): fileName
        case .embedded: "Embedded XMP"
        }
    }
}

/// Reads `xmp:Rating` without changing any file. Follows the same rules as
/// XMPSidecarKit: proprietary RAW files keep their rating in a sidecar
/// (`IMG.xmp` from Lightroom/Capture One/DxO or `IMG.ARW.xmp` from darktable),
/// while DNG, JPEG, TIFF and HEIC carry it inside the file. In a RAW+JPEG pair
/// the `IMG.xmp` sidecar belongs to the RAW, so the JPEG never reads it.
nonisolated enum XMPRatingReader {
    static let xmpNamespace = "http://ns.adobe.com/xap/1.0/"

    /// Proprietary RAW extensions that use sidecars (XMPSidecarKit's `proprietaryRAW`).
    static let sidecarExtensions: Set<String> = [
        "arw", "sr2", "srf", "nef", "nrw", "cr2", "cr3", "crw", "raf", "orf", "rw2",
        "pef", "ptx", "srw", "x3f", "iiq", "3fr", "fff", "dcr", "kdc", "mrw", "erf",
        "mef", "mos", "rwl", "bay"
    ]

    /// The rating for `url`, or nil when no editor has written one. Reading
    /// happens off the main actor; the caller holds the folder's access lease.
    @concurrent static func rating(for url: URL) async -> XMPRatingInfo? {
        if usesSidecar(url) {
            if let sidecar = sidecarURL(for: url),
               let data = try? Data(contentsOf: sidecar),
               let value = rating(inXMP: data) {
                return XMPRatingInfo(value: value, source: .sidecar(fileName: sidecar.lastPathComponent))
            }
            // Some cameras write an in-camera rating into the RAW itself.
        }
        guard !Task.isCancelled, let value = embeddedRating(in: url) else { return nil }
        return XMPRatingInfo(value: value, source: .embedded)
    }

    static func usesSidecar(_ url: URL) -> Bool {
        sidecarExtensions.contains(url.pathExtension.lowercased())
    }

    /// Candidate sidecar names in both naming conventions and both common
    /// cases (for case-sensitive volumes). When several exist, the most
    /// recently modified one is the editor's current decision.
    static func sidecarURL(for url: URL, fileManager: FileManager = .default) -> URL? {
        let folder = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let base = url.deletingPathExtension().lastPathComponent
        var seen = Set<String>()
        let candidates = [base + ".xmp", base + ".XMP", name + ".xmp", name + ".XMP"]
            .map { folder.appending(path: $0, directoryHint: .notDirectory) }
            .filter { candidate in
                let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .fileResourceIdentifierKey])
                guard values?.isRegularFile == true else { return false }
                // On case-insensitive volumes `IMG.xmp` and `IMG.XMP` are one file.
                let identity = values?.fileResourceIdentifier.map { "\($0)" } ?? candidate.path
                return seen.insert(identity).inserted
            }
        return candidates.max { modificationDate($0) < modificationDate($1) }
    }

    private static func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
    }

    /// `xmp:Rating` in a sidecar, found by namespace so `xap:` prefixes work.
    static func rating(inXMP data: Data) -> Int? {
        guard let metadata = CGImageMetadataCreateFromXMPData(data as CFData)
            ?? doubleQuotedNamespaces(data).flatMap({ CGImageMetadataCreateFromXMPData($0 as CFData) })
        else { return nil }
        return rating(in: metadata)
    }

    static func embeddedRating(in url: URL) -> Int? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              CGImageSourceGetCount(source) > 0,
              let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, options)
        else { return nil }
        return rating(in: metadata)
    }

    private static func rating(in metadata: CGImageMetadata) -> Int? {
        var text: String?
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, tag in
            let namespace = CGImageMetadataTagCopyNamespace(tag) as String?
            let name = (path as String).split(separator: ":", maxSplits: 1).last.map(String.init)
            guard namespace == xmpNamespace, name == "Rating" else { return true }
            text = CGImageMetadataTagCopyValue(tag) as? String
            return false
        }
        return text.flatMap(parseRating)
    }

    /// Whole numbers in `-1...5`; editors may write decimals such as `"3.0"`.
    static func parseRating(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.wholeMatch(of: /[+-]?[0-9]+(\.0*)?/) != nil,
              let value = Double(trimmed).flatMap({ Int(exactly: $0) }),
              (-1 ... 5).contains(value)
        else { return nil }
        return value
    }

    /// ImageIO rejects namespaces declared in single quotes, which is how
    /// ExifTool writes sidecars. This in-memory copy uses double quotes.
    static func doubleQuotedNamespaces(_ data: Data) -> Data? {
        let pattern = #"(xmlns(?::[A-Za-z_][A-Za-z0-9_.\-]*)?\s*=\s*)'([^'"]*)'"#
        guard let text = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: pattern)
        else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard regex.firstMatch(in: text, range: range) != nil else { return nil }
        return Data(regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1\"$2\"").utf8)
    }
}

import CoreGraphics
import Foundation
import ImageIO
import PhotoAIContracts
// Scoped import: PhotoAnalysisKit also declares a `VisionFeaturePrintBackend` type.
import class PhotoAnalysisKit.VisionRequestGate
import RawCullCore
import RawParserKit
import VisionFeaturePrintBackend

/// One photo to sort into bursts.
nonisolated struct SoftFrameFile: Sendable, Equatable {
    let id: UUID
    let url: URL
}

/// Finds the bursts of a folder and where each photo's camera focused.
nonisolated protocol SoftFrameBurstFinding: Sendable {
    /// Bursts of two or more frames, in capture order. `progress` gets the number of photos read.
    func bursts(in files: [SoftFrameFile], progress: @escaping @Sendable (Int) async -> Void) async throws -> [[UUID]]
    /// The focus point in the upright photo, 0…1 from the top left.
    func focusPoint(for url: URL) async -> CGPoint?
}

/// Groups as RawCull does: neighbors in capture order that look alike, by Vision feature
/// print, and were taken close together with the same camera settings.
nonisolated struct VisionBurstFinder: SoftFrameBurstFinding {
    /// RawCull's default burst sensitivity.
    private static let visualDistanceThreshold: Float = 0.25
    private static let imageSize = 512
    private static let width = 4

    private struct Serializer: VisionWorkSerializing {
        func run<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
            try await VisionRequestGate.shared.run(body)
        }
    }

    private struct Read: Sendable {
        let item: RawCullFileItem
        /// Sorts like the grid's Capture Time order.
        let captureTime: String?
        /// Nil when the photo has no readable image; it then belongs to no burst.
        let artifact: SimilarityArtifact?
    }

    private let backend = VisionFeaturePrintBackend(serializer: Serializer())

    func bursts(in files: [SoftFrameFile], progress: @escaping @Sendable (Int) async -> Void) async throws -> [[UUID]] {
        var reads: [Read] = []
        reads.reserveCapacity(files.count)
        try await withThrowingTaskGroup(of: Read.self) { group in
            var pending = files.makeIterator()
            for _ in 0 ..< Self.width {
                guard let file = pending.next() else { break }
                group.addTask { try await read(file) }
            }
            while let result = try await group.next() {
                reads.append(result)
                await progress(reads.count)
                if let next = pending.next() {
                    group.addTask { try await read(next) }
                }
            }
        }
        try Task.checkCancellation()

        // The grid's order, so a burst's frames stay together there.
        reads.sort { first, second in
            switch (first.captureTime, second.captureTime) {
            case let (one?, two?) where one != two: one < two
            case (_?, nil): true
            case (nil, _?): false
            default: first.item.name.localizedStandardCompare(second.item.name) == .orderedAscending
            }
        }
        var distances: [String: Float] = [:]
        for index in reads.indices.dropFirst() {
            let previous = reads[index - 1], current = reads[index]
            guard let one = previous.artifact, let two = current.artifact,
                  let distance = (try? backend.distance(from: one, to: two)) ?? nil
            else { continue }
            distances[BurstPairKey.cacheKey(previousID: previous.item.id, currentID: current.item.id)] = distance
        }
        return BurstGroupingEngine.group(
            files: reads.map(\.item), adjacentDistances: distances,
            config: BurstGroupingConfig(visualDistanceThreshold: Self.visualDistanceThreshold),
        ).groups.map(\.fileIDs).filter { $0.count > 1 }
    }

    func focusPoint(for url: URL) async -> CGPoint? {
        guard let point = await BrowserImageLoader.shared.metadata(for: url)?.focusPoint else { return nil }
        // The camera records it in sensor coordinates; the measured image is upright.
        return await Self.upright(CGPoint(x: point.normalizedX, y: point.normalizedY), of: url)
    }

    private func read(_ file: SoftFrameFile) async throws -> Read {
        try Task.checkCancellation()
        async let metadata = BrowserImageLoader.shared.metadata(for: file.url)
        async let times = BrowserFileMetadataReader.shared.metadata(for: file.url)
        let thumbnail = await BrowserImageLoader.shared.thumbnail(for: file.url, targetSize: Self.imageSize)
        let source = AIImageSource(id: file.id, url: file.url, displayName: file.url.lastPathComponent)
        var artifact: SimilarityArtifact?
        if let image = thumbnail?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            artifact = try? await backend.artifact(for: image, source: source)
        }
        let (exif, captureTime) = await (metadata, times.captureTime)
        try Task.checkCancellation()
        let values = try? file.url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return Read(
            item: RawCullFileItem(
                id: file.id, url: file.url, name: file.url.lastPathComponent,
                size: Int64(values?.fileSize ?? 0),
                dateModified: values?.contentModificationDate ?? .distantPast,
                captureDate: exif?.captureDate,
                captureTimeZoneOffsetSeconds: exif?.captureTimeZoneOffsetSeconds,
                exifData: exif.map(Self.exifData),
                afFocusNormalized: nil,
            ),
            captureTime: captureTime,
            artifact: artifact,
        )
    }

    private static func exifData(_ metadata: RawImageMetadata) -> ExifMetadata {
        ExifMetadata(
            shutterSpeed: metadata.exposure,
            exposureTimeSeconds: metadata.exposureTimeSeconds,
            focalLength: metadata.focalLength,
            focalLengthMM: metadata.focalLengthMM,
            aperture: metadata.aperture,
            apertureValue: metadata.apertureValue,
            iso: metadata.iso,
            isoValue: metadata.isoValue,
            exposureCompensationEV: metadata.exposureCompensationEV,
            camera: metadata.camera,
            lensModel: metadata.lens,
            rawFileType: metadata.rawFileType,
            rawSizeClass: metadata.rawSizeClass,
            pixelWidth: metadata.pixelWidth,
            pixelHeight: metadata.pixelHeight,
        )
    }

    /// Maps a sensor point to the upright image for EXIF orientations 1–8, as RawCull does.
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

    @concurrent private static func upright(_ point: CGPoint, of url: URL) async -> CGPoint {
        let access = await CatalogAccess.shared.lease(for: url)
        defer { withExtendedLifetime(access) {} }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return point }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value
            ?? (tiff?[kCGImagePropertyTIFFOrientation] as? NSNumber)?.uint32Value ?? 1
        return oriented(point, orientation: orientation)
    }
}

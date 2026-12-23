import CoreGraphics
import Foundation
import OSLog
import PhotoAIContracts
import PhotoAIWorkflows

/// Measures the animal in one photo. Nil when the photo has no readable preview.
nonisolated protocol SubjectOutlineMeasuring: Sendable {
    func measurement(for candidate: DeepAIReviewInputCandidate) async throws -> SubjectOutlineMeasurement?
}

/// Finds the animal and its head with SAM 3 and measures both in the full-size preview.
actor SubjectOutlineMeasurer: SubjectOutlineMeasuring {
    private let finder: any SubjectOutlineFinding
    private let loadImage: @Sendable (URL) async -> CGImage?
    /// Finding the outline takes seconds per photo, so a repeated review reuses the results.
    private var measurements: [String: SubjectOutlineMeasurement] = [:]

    init(
        finder: any SubjectOutlineFinding,
        loadImage: @escaping @Sendable (URL) async -> CGImage? = SubjectOutlineMeasurer.fullSizeImage,
    ) {
        self.finder = finder
        self.loadImage = loadImage
    }

    func measurement(for candidate: DeepAIReviewInputCandidate) async throws -> SubjectOutlineMeasurement? {
        let key = "\(ImageSourceFingerprint.key(for: candidate.url))|\(String(describing: candidate.normalizedAFPoint))"
        if let known = measurements[key] {
            return known
        }
        guard let image = await loadImage(candidate.url),
              let small = await SubjectOutlineDetail.outlineImage(from: image)
        else { return nil }
        try Task.checkCancellation()

        var outline: CGImage?, head: CGImage?
        var modelAnswered = false
        do {
            outline = try await finder.outline(in: small, fileID: candidate.fileID, url: candidate.url)
            head = try await finder.head(in: small, fileID: candidate.fileID, url: candidate.url)
            modelAnswered = true
        } catch {
            // SAM 3 can wrap a cancellation in its own error.
            try Task.checkCancellation()
            Logger.process.warning(
                "SubjectOutlineMeasurer: no outline for \(candidate.fileName, privacy: .private): \(error.localizedDescription, privacy: .public)",
            )
        }
        let measurement = await SubjectOutlineMeasurement.measure(
            image, outline: outline, head: head, focusPoint: candidate.normalizedAFPoint, modelAnswered: modelAnswered,
        )
        try Task.checkCancellation()
        if modelAnswered {
            measurements[key] = measurement
        }
        return measurement
    }

    /// The camera's full-size preview, or the photo itself when it isn't a RAW file.
    static func fullSizeImage(for url: URL) async -> CGImage? {
        if SupportedFileType.isRenderedImage(url) {
            return await BrowserImageLoader.shared.previewImage(for: url)
        }
        return await SubjectOutlineDetail.fullSizePreview(for: url)
    }
}

/// Ported from RawCull; keep the two in step.
nonisolated struct SAM3SubjectOutlineFinder: SubjectOutlineFinding {
    let service: ObjectSegmentationService
    /// On the tested photos a clear animal scored 0.5 or more and everything else well below.
    private static let minimumScore: Float = 0.5

    func outline(in image: CGImage, fileID: UUID, url: URL) async throws -> CGImage? {
        try await outlines(in: image, fileID: fileID, url: url).first
    }

    func outlines(in image: CGImage, fileID: UUID, url: URL) async throws -> [CGImage] {
        try await clear(of: ["bird", "animal"], in: image, fileID: fileID, url: url)
    }

    func head(in image: CGImage, fileID: UUID, url: URL) async throws -> CGImage? {
        try await clear(of: ["head"], in: image, fileID: fileID, url: url).first
    }

    /// The clear matches for the first concept that has one, the best first.
    private func clear(of concepts: [String], in image: CGImage, fileID: UUID, url: URL) async throws -> [CGImage] {
        let source = AIImageSource(id: fileID, url: url, displayName: url.lastPathComponent)
        for concept in concepts {
            let found = try await service.segment(image: image, source: source, concept: SegmentationConcept(concept))
            let clear = found.instances.filter { $0.score >= Self.minimumScore }.sorted { $0.score > $1.score }
            if !clear.isEmpty {
                return clear.map(\.mask)
            }
        }
        return []
    }
}

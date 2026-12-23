import CoreGraphics
import Foundation
import Observation

@Observable @MainActor
final class DeepReviewModel {
    let deepAIReviewController: DeepAIReviewController
    @ObservationIgnored private let deepAIReviewRuntime = DeepAIReviewRuntime()
    private(set) var sam3ModelStatus: RawBrowseAICapabilityStatus = .missing(expectedLocations: []) {
        didSet { sam3StatusChanged?() }
    }

    @ObservationIgnored var sam3StatusChanged: (@MainActor () -> Void)?
    @ObservationIgnored private var activeSAM3ModelURL: URL?
    @ObservationIgnored private var sam3ValidationTask: Task<Void, Never>?

    init(controller: DeepAIReviewController = DeepAIReviewController()) {
        deepAIReviewController = controller
    }

    func activateModel(at selectedURL: URL?) {
        let standardizedURL = selectedURL?.standardizedFileURL
        guard activeSAM3ModelURL != standardizedURL else { return }
        validateSAM3Model(at: standardizedURL)
    }

    var outlineModelIdentity: String? {
        deepAIReviewRuntime.outlineModelIdentity
    }

    /// The outline finder, after any pending model check. Nil when the model can't be used.
    func outlineFinder() async -> (any SubjectOutlineFinding)? {
        await sam3ValidationTask?.value
        return deepAIReviewRuntime.outlineFinder
    }

    private func validateSAM3Model(at url: URL?) {
        let standardizedURL = url?.standardizedFileURL
        activeSAM3ModelURL = standardizedURL
        sam3ValidationTask?.cancel()
        sam3ModelStatus = .checking(expectedLocations: standardizedURL.map { [$0] } ?? [])

        sam3ValidationTask = Task { [self] in
            guard !Task.isCancelled, activeSAM3ModelURL == standardizedURL else { return }
            let status = await deepAIReviewRuntime.activateSAM3(
                at: standardizedURL,
                controller: deepAIReviewController,
            )
            guard !Task.isCancelled, activeSAM3ModelURL == standardizedURL else { return }
            sam3ModelStatus = status
            sam3ValidationTask = nil
        }
    }

    func cancelAndWait() async {
        await deepAIReviewController.cancelAndWait()
    }

    func deactivateAndWait() async {
        let validation = sam3ValidationTask
        validation?.cancel()
        await deepAIReviewController.cancelAndWait()
        await validation?.value
        activeSAM3ModelURL = nil
        sam3ModelStatus = await deepAIReviewRuntime.activateSAM3(at: nil, controller: deepAIReviewController)
        sam3ValidationTask = nil
    }

    func startDeepReview(
        groupID: Int,
        groupSignature: BurstGroupSignature,
        files: [BrowserFileItem],
        classify: @escaping @MainActor ([URL]) async -> [URL: String],
    ) async {
        let access = files.compactMap { CatalogAccess.shared.lease(for: $0.url) }
        defer { withExtendedLifetime(access) {} }
        await deepAIReviewController.prepareAndStart(
            groupID: groupID, groupSignature: groupSignature, totalCount: files.count,
        ) { scope in
            let preparationFiles = scope == .fast ? Array(files.prefix(8)) : files
            let labels = await classify(preparationFiles.map(\.url))
            try Task.checkCancellation()
            var focusPoints: [CGPoint?] = []
            var isoValues: [Int?] = []
            var measurements: [BurstSharpnessMeasurement?] = []
            focusPoints.reserveCapacity(preparationFiles.count)
            measurements.reserveCapacity(preparationFiles.count)
            for file in preparationFiles {
                try Task.checkCancellation()
                async let metadata = BrowserImageLoader.shared.metadata(for: file.url)
                async let thumbnail = BrowserImageLoader.shared.thumbnail(for: file.url, targetSize: 1024)
                let (loadedMetadata, loadedThumbnail) = await (metadata, thumbnail)
                try Task.checkCancellation()
                let focusPoint = loadedMetadata?.focusPoint.map {
                    CGPoint(x: CGFloat($0.normalizedX), y: CGFloat($0.normalizedY))
                }
                var measurement: BurstSharpnessMeasurement?
                if let image = loadedThumbnail?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    measurement = await BurstSharpnessScorer.measure(
                        image: image, iso: loadedMetadata?.isoValue,
                        aperture: loadedMetadata?.apertureValue, normalizedAFPoint: focusPoint,
                    )
                    try Task.checkCancellation()
                }
                focusPoints.append(focusPoint)
                isoValues.append(loadedMetadata?.isoValue)
                measurements.append(measurement)
            }
            // Sharpness is only comparable within this burst, so scores are made
            // relative to its sharpest frame once every frame has been measured.
            let sharpness = BurstSharpnessScorer.relativeScores(measurements)
            return preparationFiles.enumerated().map { index, file in
                DeepAIReviewInputCandidate(
                    fileID: file.id, fileName: file.name, url: file.url, burstRank: index + 1,
                    normalSharpnessScore: sharpness[index], subjectLabel: labels[file.url.standardizedFileURL],
                    normalizedAFPoint: focusPoints[index], iso: isoValues[index],
                )
            }
        }
    }
}

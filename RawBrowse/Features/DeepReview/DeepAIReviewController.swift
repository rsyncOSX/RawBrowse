import CoreGraphics
import Foundation
import Observation
import OSLog

@Observable @MainActor
final class DeepAIReviewController {
    @ObservationIgnored private let feature: DeepAIReviewFeature

    init(feature: DeepAIReviewFeature = DeepAIReviewFeature()) {
        self.feature = feature
    }

    var preset: DeepAIReviewPreset {
        get { feature.preset }
        set { feature.preset = newValue }
    }

    var scope: DeepAIReviewScope {
        get { feature.scope }
        set { feature.scope = newValue }
    }

    var isRunning: Bool {
        feature.isRunning
    }

    var isActionUnavailable: Bool {
        !feature.availability.isAvailable || feature.isRunning
    }

    func maskCandidate(for fileID: UUID) -> DeepAIReviewCandidate? {
        feature.maskCandidate(for: fileID)
    }

    func result(for signature: BurstGroupSignature) -> DeepAIReviewResult? {
        feature.result(for: signature)
    }

    /// Verdicts from the most recent finished review, keyed by file.
    var latestAssessmentsByFileID: [UUID: DeepAIReviewAssessment] {
        guard let result = feature.latestResult else { return [:] }
        return Dictionary(
            DeepAIReviewAssessor.assess(result.candidates).map { ($0.candidate.fileID, $0) },
            uniquingKeysWith: { first, _ in first },
        )
    }

    /// Frames done and frames to review while a review runs; nil otherwise.
    var runProgress: (completed: Int, total: Int)? {
        switch feature.state {
        case let .preparing(_, totalCount):
            (0, totalCount)

        case let .running(progress):
            (progress.completedCount, progress.totalCount)

        case .completing:
            nil

        case .idle, .cancelled, .failed, .completed:
            nil
        }
    }

    /// Why the last review could not finish, if it failed.
    var failureMessage: String? {
        guard case let .failed(_, failure) = feature.state else { return nil }
        return switch failure {
        case let .modelUnavailable(reason): reason
        case .noCandidates: "There are no selected images to compare."
        case let .pipelineFailed(reason): "Subject detection failed: \(reason)"
        }
    }

    func mask(
        for candidate: DeepAIReviewCandidate,
        in files: [BrowserFileItem],
    ) async -> CGImage? {
        guard let file = files.first(where: { $0.id == candidate.fileID })
        else { return nil }
        return await feature.mask(for: candidate, fileURL: file.url)
    }

    func install(
        service: (any DeepAIReviewServicing)?,
        maskLoader: (any DeepAIReviewMaskLoading)?,
        availability: RawBrowseAICapabilityStatus,
    ) {
        feature.install(
            service: service,
            maskLoader: maskLoader,
            availability: availability,
        )
    }

    func prepareAndStart(
        groupID: Int,
        groupSignature: BurstGroupSignature,
        totalCount: Int,
        prepare: @escaping @MainActor (DeepAIReviewScope) async throws -> [DeepAIReviewInputCandidate],
    ) async {
        let selectedPreset = preset
        let selectedScope = scope
        await feature.startPreparing(groupID: groupID, totalCount: totalCount) {
            let candidates = try await prepare(selectedScope)
            return DeepAIReviewRequest(groupID: groupID, groupSignature: groupSignature,
                                       candidates: candidates, preset: selectedPreset,
                                       scope: selectedScope, scoringSource: .embeddedPreview)
        }
    }

    func cancelAndWait() async {
        await feature.cancelAndWait()
    }

    func cancel() {
        feature.cancel()
    }
}

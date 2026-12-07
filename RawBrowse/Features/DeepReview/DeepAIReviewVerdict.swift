import Foundation
import PhotoAIContracts

/// How sharp a frame's subject is compared with the sharpest frame in the review.
nonisolated enum DeepAIReviewVerdict: Equatable, Sendable {
    case sharpest
    /// Within a few percent of the sharpest frame: too close to call.
    case nearlyAsSharp
    case slightlySofter
    case soft
    /// The subject could not be found or measured in this frame.
    case notMeasured
}

/// A focus problem worth showing even when the frame ranks well.
nonisolated enum DeepAIReviewFocusWarning: Equatable, Hashable, Sendable {
    /// The background holds more detail than the subject.
    case focusOnBackground
    /// The camera's AF point lies outside the subject.
    case autofocusOffSubject
}

nonisolated struct DeepAIReviewAssessment: Equatable, Identifiable, Sendable {
    var id: UUID {
        candidate.fileID
    }

    let candidate: DeepAIReviewCandidate
    let verdict: DeepAIReviewVerdict
    /// Subject detail relative to the sharpest frame (1 = sharpest).
    let relativeSharpness: Float?
    let warnings: [DeepAIReviewFocusWarning]
}

/// Turns Deep Review scores into plain verdicts. Pure, so it can be tested
/// without running the segmentation model.
nonisolated enum DeepAIReviewAssessor {
    /// At or above this share of the best score, a frame is as good as tied.
    /// Matches the 5% lead below which ranking confidence is low.
    static let nearlyAsSharpRatio: Float = 0.95
    /// At or above this share, a frame is slightly softer; below it, soft.
    static let slightlySofterRatio: Float = 0.80

    /// Assessments ordered sharpest first; frames that could not be measured come last.
    static func assess(_ candidates: [DeepAIReviewCandidate]) -> [DeepAIReviewAssessment] {
        let scored = candidates.compactMap { candidate -> (DeepAIReviewCandidate, Float)? in
            guard let score = candidate.deepScore, score.isFinite else { return nil }
            return (candidate, score)
        }
        let ordered = scored.sorted { lhs, rhs in
            lhs.1 == rhs.1 ? lhs.0.rank < rhs.0.rank : lhs.1 > rhs.1
        }
        let best = ordered.first?.1 ?? 0
        let measuredIDs = Set(ordered.map(\.0.fileID))

        let measured = ordered.enumerated().map { index, entry in
            let (candidate, score) = entry
            let ratio: Float? = best > 0 ? max(0, score) / best : nil
            return DeepAIReviewAssessment(
                candidate: candidate,
                verdict: verdict(isFirst: index == 0, ratio: ratio),
                relativeSharpness: ratio,
                warnings: warnings(for: candidate),
            )
        }
        let unmeasured = candidates
            .filter { !measuredIDs.contains($0.fileID) }
            .sorted { $0.rank < $1.rank }
            .map {
                DeepAIReviewAssessment(candidate: $0, verdict: .notMeasured, relativeSharpness: nil, warnings: [])
            }
        return measured + unmeasured
    }

    /// The frames worth choosing between: the sharpest and any it ties with.
    static func topPicks(_ assessments: [DeepAIReviewAssessment]) -> [DeepAIReviewAssessment] {
        assessments.filter { $0.verdict == .sharpest || $0.verdict == .nearlyAsSharp }
    }

    private static func verdict(isFirst: Bool, ratio: Float?) -> DeepAIReviewVerdict {
        // With a best score of zero there is no detail to compare against.
        guard let ratio else { return isFirst ? .sharpest : .nearlyAsSharp }
        if isFirst {
            return .sharpest
        }
        if ratio >= nearlyAsSharpRatio {
            return .nearlyAsSharp
        }
        return ratio >= slightlySofterRatio ? .slightlySofter : .soft
    }

    private static func warnings(for candidate: DeepAIReviewCandidate) -> [DeepAIReviewFocusWarning] {
        var warnings: [DeepAIReviewFocusWarning] = []
        if candidate.issues.contains(.backgroundDetailDominated) {
            warnings.append(.focusOnBackground)
        }
        // A head or face mask is smaller than the subject, so an AF point on the
        // body would read as "off subject"; only judge whole-subject masks.
        let isWholeSubjectMask = candidate.maskPromptUsed.map { !headPrompts.contains($0) } ?? false
        if candidate.autofocusInsideMask == false, isWholeSubjectMask {
            warnings.append(.autofocusOffSubject)
        }
        return warnings
    }

    private static let headPrompts: Set<SubjectSegmentationPrompt> = [.birdHead, .animalHead, .face]
}

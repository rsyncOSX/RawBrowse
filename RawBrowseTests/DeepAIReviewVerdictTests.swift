import Foundation
import PhotoAIContracts
@testable import RawBrowse
import Testing

@Suite("Find Sharpest verdicts")
struct DeepAIReviewVerdictTests {
    @Test
    func `Frames are judged against the sharpest frame`() {
        let assessments = DeepAIReviewAssessor.assess([
            candidate(rank: 1, score: 0.70),
            candidate(rank: 2, score: 1.00),
            candidate(rank: 3, score: 0.96),
            candidate(rank: 4, score: 0.85),
            candidate(rank: 5, score: nil),
        ])

        #expect(assessments.map(\.candidate.rank) == [2, 3, 4, 1, 5])
        #expect(assessments.map(\.verdict) == [.sharpest, .nearlyAsSharp, .slightlySofter, .soft, .notMeasured])
        #expect(DeepAIReviewAssessor.topPicks(assessments).map(\.candidate.rank) == [2, 3])
    }

    @Test
    func `A clear winner is the only top pick`() {
        let assessments = DeepAIReviewAssessor.assess([
            candidate(rank: 1, score: 0.50),
            candidate(rank: 2, score: 0.40),
        ])

        #expect(DeepAIReviewAssessor.topPicks(assessments).map(\.candidate.rank) == [1])
        #expect(assessments[1].relativeSharpness == 0.8)
    }

    @Test
    func `Focus warnings come from background dominance and an AF point off a whole-subject mask`() {
        let background = candidate(rank: 1, score: 1, issues: [.backgroundDetailDominated])
        let afOff = candidate(rank: 2, score: 0.9, prompt: .bird, autofocusInsideMask: false)
        let afOffHead = candidate(rank: 3, score: 0.8, prompt: .birdHead, autofocusInsideMask: false)

        let warnings = Dictionary(
            uniqueKeysWithValues: DeepAIReviewAssessor.assess([background, afOff, afOffHead])
                .map { ($0.candidate.rank, $0.warnings) },
        )

        #expect(warnings[1] == [.focusOnBackground])
        #expect(warnings[2] == [.autofocusOffSubject])
        // A head mask is smaller than the subject, so an AF point on the body is expected.
        #expect(warnings[3] == [])
    }

    private func candidate(
        rank: Int,
        score: Float?,
        prompt: SubjectSegmentationPrompt? = .subject,
        autofocusInsideMask: Bool? = nil,
        issues: [DeepAIReviewCandidateIssue] = [],
    ) -> DeepAIReviewCandidate {
        DeepAIReviewCandidate(
            fileID: UUID(),
            fileName: "frame-\(rank).ARW",
            rank: rank,
            isCompleted: true,
            deepScore: score,
            normalSharpnessScore: nil,
            broadSubjectScore: nil,
            localDetailScore: nil,
            fineDetailScore: nil,
            maskPromptUsed: prompt,
            maskConfidence: nil,
            maskCoverage: nil,
            autofocusInsideMask: autofocusInsideMask,
            promptVerified: nil,
            usedFallbackMask: false,
            issues: issues,
        )
    }
}

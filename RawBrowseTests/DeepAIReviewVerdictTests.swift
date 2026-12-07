import CoreGraphics
import Foundation
import PhotoAIContracts
@testable import RawBrowse
import Testing

@Suite("Deep Review verdicts and subject crops")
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

    @Test
    func `Subject bounds follow the mask's alpha with a top-left origin`() throws {
        let mask = try makeMask(width: 100, height: 50, subject: CGRect(x: 10, y: 5, width: 20, height: 10))

        let bounds = try #require(DeepAIReviewSubjectCrop.subjectBounds(in: mask))

        #expect(abs(bounds.minX - 0.10) < 0.001)
        #expect(abs(bounds.minY - 0.10) < 0.001)
        #expect(abs(bounds.width - 0.20) < 0.001)
        #expect(abs(bounds.height - 0.20) < 0.001)
    }

    @Test
    func `An empty mask has no subject`() throws {
        let mask = try makeMask(width: 40, height: 40, subject: .zero)

        #expect(DeepAIReviewSubjectCrop.subjectBounds(in: mask) == nil)
    }

    @Test
    func `The crop centers on the subject and stays inside the image`() {
        let imageSize = CGSize(width: 6000, height: 4000)
        let centered = DeepAIReviewSubjectCrop.cropRect(
            imageSize: imageSize,
            subjectBounds: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2),
            cropSize: CGSize(width: 520, height: 520),
        )
        #expect(centered == CGRect(x: 2740, y: 1740, width: 520, height: 520))

        let corner = DeepAIReviewSubjectCrop.cropRect(
            imageSize: imageSize,
            subjectBounds: CGRect(x: 0.95, y: 0, width: 0.05, height: 0.02),
            cropSize: CGSize(width: 520, height: 520),
        )
        #expect(corner == CGRect(x: 5480, y: 0, width: 520, height: 520))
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

    /// A mask with an opaque subject rectangle, given in top-left pixel coordinates.
    private func makeMask(width: Int, height: Int, subject: CGRect) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        // Core Graphics draws bottom-up; flip the rectangle to a top-left origin.
        context.fill(CGRect(
            x: subject.minX,
            y: CGFloat(height) - subject.maxY,
            width: subject.width,
            height: subject.height,
        ))
        return try #require(context.makeImage())
    }
}

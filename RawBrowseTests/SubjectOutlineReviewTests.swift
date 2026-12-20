import CoreGraphics
import Foundation
import PhotoAIContracts
@testable import RawBrowse
import Testing

@Suite("Find Sharpest by the animal's outline")
struct SubjectOutlineReviewTests {
    @Test
    func `A soft head is possibly soft and ranks after the other frames`() {
        let assessments = DeepAIReviewAssessor.assess([
            candidate(rank: 1, outline: 0.9, head: 0.03),
            candidate(rank: 2, outline: 0.8, head: 0.06),
            // A sharp head counts for more than a low share of the best frame.
            candidate(rank: 3, outline: 0.3, head: 0.05)
        ])

        #expect(assessments.map(\.candidate.rank) == [2, 3, 1])
        #expect(assessments.map(\.verdict) == [.sharpest, .slightlySofter, .possiblySoft])
        #expect(assessments[2].relativeSharpness == 1)
    }

    @Test
    func `Every frame of a burst can be possibly soft`() {
        let assessments = DeepAIReviewAssessor.assess([
            candidate(rank: 1, outline: 0.9, head: 0.03),
            candidate(rank: 2, outline: 0.8, head: 0.02)
        ])

        #expect(assessments.map(\.verdict) == [.possiblySoft, .possiblySoft])
    }

    @Test
    func `Without a clear head a frame is compared with the sharpest one`() {
        let assessments = DeepAIReviewAssessor.assess([
            candidate(rank: 1, outline: 1, head: nil),
            candidate(rank: 2, outline: 0.5, head: nil),
            candidate(rank: 3, outline: 0.49, head: nil)
        ])

        #expect(assessments.map(\.verdict) == [.sharpest, .slightlySofter, .possiblySoft])
    }

    @Test
    func `Frames without an animal are not scored when the burst shows one`() {
        let scored = RawBrowseDeepAIReviewPipeline.comparable([
            candidate(rank: 1, outline: 0.9, head: 0.06),
            candidate(rank: 2, outline: 2, head: nil, region: .wholeFrame, subjectIsMissing: true)
        ])

        #expect(scored.map(\.deepScore) == [0.9, nil])
        #expect(DeepAIReviewAssessor.assess(scored).map(\.verdict) == [.sharpest, .notMeasured])
    }

    @Test
    func `A burst that mostly shows no animal keeps the subject detail scores`() {
        let missing = { rank in
            self.candidate(rank: rank, outline: 2, head: nil, region: .wholeFrame, subjectIsMissing: true, deepScore: 0.5)
        }
        let scored = RawBrowseDeepAIReviewPipeline.comparable([
            candidate(rank: 1, outline: 0.9, head: 0.06, deepScore: 0.4), missing(2), missing(3)
        ])

        #expect(scored.map(\.deepScore) == [0.4, 0.5, 0.5])
        #expect(scored.allSatisfy { $0.outline == nil })
    }

    @Test(arguments: [
        ([nil, nil], true), (["bird", "person"], true), (["landscape", "landscape"], true),
        (["person", "person", "bird"], false), (["car"], false)
    ] as [([String?], Bool)])
    func `People and cars are not measured as animals`(labels: [String?], expected: Bool) {
        let candidates = labels.map { input(label: $0) }
        #expect(RawBrowseDeepAIReviewPipeline.mayShowAnimals(candidates) == expected)
    }

    @Test
    func `A measurement is reused but a model failure is tried again`() async throws {
        let image = try #require(Self.image())
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let finder = FinderStub(failures: 1)
        let measurer = SubjectOutlineMeasurer(finder: finder) { _ in image }
        let photo = input(label: nil, url: file)

        let fallback = try #require(try await measurer.measurement(for: photo))
        #expect(fallback.region == .wholeFrame)
        // Nothing is known about the subject when the model fails.
        #expect(!fallback.subjectIsMissing)

        let answered = try #require(try await measurer.measurement(for: photo))
        #expect(answered.subjectIsMissing)
        #expect(try await measurer.measurement(for: photo) == answered)
        #expect(await finder.calls == 2)
    }

    private actor FinderStub: SubjectOutlineFinding {
        private(set) var calls = 0
        private let failures: Int

        init(failures: Int) {
            self.failures = failures
        }

        func outline(in _: CGImage, fileID _: UUID, url _: URL) async throws -> CGImage? {
            calls += 1
            if calls <= failures {
                throw CocoaError(.fileReadUnknown)
            }
            return nil
        }

        func head(in _: CGImage, fileID _: UUID, url _: URL) async throws -> CGImage? {
            nil
        }
    }

    private static func image() -> CGImage? {
        let context = CGContext(
            data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue,
        )
        context?.setFillColor(gray: 0.8, alpha: 1)
        context?.fill(CGRect(x: 100, y: 50, width: 80, height: 80))
        return context?.makeImage()
    }

    private func input(label: String?, url: URL = URL(filePath: "/tmp/frame.jpg")) -> DeepAIReviewInputCandidate {
        DeepAIReviewInputCandidate(
            fileID: UUID(), fileName: url.lastPathComponent, url: url, burstRank: 1,
            normalSharpnessScore: nil, subjectLabel: label, normalizedAFPoint: nil,
        )
    }

    private func candidate(
        rank: Int,
        outline: Float,
        head: Float?,
        region: SubjectOutlineMeasurement.Region = .outline,
        subjectIsMissing: Bool = false,
        deepScore: Float? = nil,
    ) -> DeepAIReviewCandidate {
        DeepAIReviewCandidate(
            fileID: UUID(), fileName: "frame-\(rank).ARW", rank: rank, isCompleted: true,
            deepScore: deepScore ?? outline, normalSharpnessScore: nil, broadSubjectScore: nil,
            localDetailScore: nil, fineDetailScore: nil, maskPromptUsed: .subject, maskConfidence: nil,
            maskCoverage: nil, autofocusInsideMask: nil, promptVerified: nil, usedFallbackMask: false, issues: [],
            outline: SubjectOutlineMeasurement(
                score: outline, region: region, outlineBox: nil, headScore: head, subjectIsMissing: subjectIsMissing,
            ),
        )
    }
}

import CoreGraphics
import CoreImage
import Foundation
@testable import RawBrowse
import Testing

@Suite("Burst sharpness scorer")
struct BurstSharpnessScorerTests {
    @Test
    func `Focus ratio ranks the burst relative to its sharpest frame`() {
        let scores = BurstSharpnessScorer.relativeScores([
            BurstSharpnessMeasurement(focusRatio: 0.2, finalScore: 9),
            BurstSharpnessMeasurement(focusRatio: 0.4, finalScore: 1),
            nil,
        ])

        #expect(scores == [0.5, 1.0, nil])
    }

    @Test
    func `Missing focus ratio falls back to final score for the whole burst`() {
        let scores = BurstSharpnessScorer.relativeScores([
            BurstSharpnessMeasurement(focusRatio: 0.9, finalScore: 2),
            BurstSharpnessMeasurement(focusRatio: nil, finalScore: 4),
        ])

        #expect(scores == [0.5, 1.0])
    }

    @Test
    func `Unmeasured burst yields no scores`() {
        #expect(BurstSharpnessScorer.relativeScores([nil, nil]) == [nil, nil])
        #expect(BurstSharpnessScorer.relativeScores([]).isEmpty)
    }

    @Test
    func `Sharp frame outranks a blurred copy of itself`() async throws {
        let sharp = try #require(Self.texturedImage(size: 768))
        let blurred = try #require(Self.blurred(sharp, radius: 4))
        let afPoint = CGPoint(x: 0.5, y: 0.5)

        let sharpMeasurement = await BurstSharpnessScorer.measure(
            image: sharp, iso: 200, aperture: 5.6, normalizedAFPoint: afPoint,
        )
        let blurredMeasurement = await BurstSharpnessScorer.measure(
            image: blurred, iso: 200, aperture: 5.6, normalizedAFPoint: afPoint,
        )
        let scores = BurstSharpnessScorer.relativeScores([sharpMeasurement, blurredMeasurement])

        let sharpScore = try #require(scores[0])
        let blurredScore = try #require(scores[1])
        #expect(sharpScore == 1)
        #expect(blurredScore < sharpScore)
    }

    /// Deterministic high-frequency texture: checkerboard cells of varying size
    /// with pseudo-random grey levels, so there is fine edge detail everywhere.
    private static func texturedImage(size: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: size * size)
        var state: UInt32 = 0x1234_5678
        func next() -> UInt8 {
            state = state &* 1_664_525 &+ 1_013_904_223
            return UInt8(truncatingIfNeeded: state >> 24)
        }
        let cell = 6
        var levels = [UInt8](repeating: 0, count: (size / cell + 1) * (size / cell + 1))
        for index in levels.indices {
            levels[index] = next()
        }
        let columns = size / cell + 1
        for y in 0 ..< size {
            for x in 0 ..< size {
                pixels[y * size + x] = levels[(y / cell) * columns + x / cell]
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: size,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent,
        )
    }

    private static func blurred(_ image: CGImage, radius: Double) -> CGImage? {
        let input = CIImage(cgImage: image)
        let output = input.clampedToExtent()
            .applyingGaussianBlur(sigma: radius)
            .cropped(to: input.extent)
        return CIContext().createCGImage(output, from: input.extent)
    }
}

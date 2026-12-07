import CoreGraphics
import Foundation
import PhotoAnalysisKit

/// Raw PhotoAnalysisKit sharpness values for one frame. Neither value is
/// comparable across scenes; `BurstSharpnessScorer.relativeScores` turns a
/// burst's measurements into comparable 0…1 scores.
nonisolated struct BurstSharpnessMeasurement: Equatable, Sendable {
    /// Gain-invariant focus ratio around the AF point or subject (0…1).
    let focusRatio: Float?
    /// Absolute edge energy; rises with exposure and contrast as well as focus.
    let finalScore: Float?
}

/// Whole-frame sharpness used to preselect Deep Review candidates before SAM 3
/// runs. Backed by PhotoAnalysisKit so exposure, contrast and ISO noise do not
/// masquerade as focus.
nonisolated enum BurstSharpnessScorer {
    private static let analyzer = PhotoAnalyzer()

    static func measure(
        image: CGImage,
        iso: Int?,
        aperture: Double?,
        normalizedAFPoint: CGPoint?,
    ) async -> BurstSharpnessMeasurement? {
        let input: PhotoAnalysisInput = if let iso, iso > 0 {
            PhotoAnalysisInput(image: image, iso: iso, aperture: aperture, normalizedAFPoint: normalizedAFPoint)
        } else {
            PhotoAnalysisInput(image: image, aperture: aperture, normalizedAFPoint: normalizedAFPoint)
        }
        guard let breakdown = await analyzer.analyze(input).breakdown else { return nil }
        return BurstSharpnessMeasurement(
            focusRatio: finite(breakdown.focusRatio),
            finalScore: finite(breakdown.finalScore),
        )
    }

    /// Scores relative to the burst's sharpest frame (1.0 = sharpest).
    ///
    /// Uses `focusRatio` when every measured frame has one, otherwise falls back
    /// to `finalScore` for the whole burst, so frames are never ranked on a mix
    /// of the two scales. Frames without the chosen value score nil.
    static func relativeScores(_ measurements: [BurstSharpnessMeasurement?]) -> [Float?] {
        let measured = measurements.compactMap(\.self)
        guard !measured.isEmpty else { return measurements.map { _ in nil } }

        let metric: (BurstSharpnessMeasurement) -> Float? =
            measured.allSatisfy { $0.focusRatio != nil } ? \.focusRatio : \.finalScore
        let values = measurements.map { $0.flatMap(metric) }
        guard let best = values.compactMap(\.self).max(), best > 0 else {
            return values.map { $0.map { _ in 0 } }
        }
        return values.map { $0.map { max(0, $0) / best } }
    }

    private static func finite(_ value: Float?) -> Float? {
        guard let value, value.isFinite else { return nil }
        return value
    }
}

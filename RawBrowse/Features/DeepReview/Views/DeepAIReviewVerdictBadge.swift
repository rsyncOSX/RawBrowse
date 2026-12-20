import SwiftUI

/// Find Sharpest's verdict for one thumbnail, with any focus warning.
struct DeepAIReviewVerdictBadge: View {
    let assessment: DeepAIReviewAssessment

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            if !assessment.warnings.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
            }
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(color.opacity(0.9), in: Capsule())
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(helpText)
    }

    private var title: LocalizedStringResource {
        switch assessment.verdict {
        case .sharpest: "Sharpest"
        case .nearlyAsSharp: "Nearly as sharp"
        case .slightlySofter: "Slightly softer"
        case .soft: "Soft"
        case .possiblySoft: "Possibly soft"
        case .notMeasured: "No subject"
        }
    }

    private var color: Color {
        switch assessment.verdict {
        case .sharpest: .green
        case .nearlyAsSharp: .teal
        case .slightlySofter: .orange
        case .soft, .possiblySoft: .red
        case .notMeasured: .gray
        }
    }

    private var helpText: String {
        var lines: [String] = []
        if let ratio = assessment.relativeSharpness {
            let percent = ratio.formatted(.percent.precision(.fractionLength(0)))
            lines.append("Subject detail: \(percent) of the sharpest frame")
        } else {
            lines.append("The subject could not be found or measured")
        }
        if assessment.verdict == .possiblySoft, assessment.candidate.outline?.headScore != nil {
            lines.append("The animal's head shows little fine detail")
        }
        lines += assessment.warnings.map { warning in
            switch warning {
            case .focusOnBackground: "Focus may be on the background"
            case .autofocusOffSubject: "AF point is off the subject"
            }
        }
        return lines.joined(separator: "\n")
    }
}

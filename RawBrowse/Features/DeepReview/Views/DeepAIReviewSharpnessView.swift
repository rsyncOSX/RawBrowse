import SwiftUI

/// Deep Review's answer: which frames are sharpest on the subject, shown as
/// subject crops at actual pixels, with the full measurements under Details.
struct DeepAIReviewSharpnessView: View {
    let controller: DeepAIReviewController
    let files: [BrowserFileItem]
    let result: DeepAIReviewResult

    /// Frames compared side by side; the rest are listed below them.
    private static let comparedFrameCount = 4

    @State private var showsDetails = false
    @State private var detailCandidateID: UUID?

    private var assessments: [DeepAIReviewAssessment] {
        DeepAIReviewAssessor.assess(result.candidates)
    }

    var body: some View {
        let assessments = assessments
        let measured = assessments.filter { $0.verdict != .notMeasured }
        let compared = Array(measured.prefix(Self.comparedFrameCount))
        let remaining = Array(assessments.dropFirst(compared.count))

        VStack(alignment: .leading, spacing: 14) {
            DeepAIReviewHeadline(assessments: assessments)

            if !compared.isEmpty {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(compared) { assessment in
                            DeepAIReviewSubjectCropTile(
                                controller: controller,
                                files: files,
                                assessment: assessment,
                            )
                        }
                    }
                }
                .scrollIndicators(.automatic)
            }

            if !remaining.isEmpty {
                DeepAIReviewRemainingFrames(assessments: remaining)
            }

            DisclosureGroup("Details", isExpanded: $showsDetails) {
                HSplitView {
                    DeepAIReviewCandidateTable(
                        candidates: result.candidates,
                        winnerID: result.recommendedFileID,
                        selection: $detailCandidateID,
                    )
                    .frame(minWidth: 660)

                    DeepAIReviewMaskPreview(
                        controller: controller,
                        files: files,
                        candidate: result.candidates.first { $0.fileID == detailCandidateID },
                    )
                    .frame(minWidth: 330, idealWidth: 420)
                }
                .frame(height: 320)
                .padding(.top, 6)
            }
            .task(id: result.timestamp) {
                detailCandidateID = result.recommendedFileID ?? result.candidates.first?.fileID
            }
        }
    }
}

private struct DeepAIReviewHeadline: View {
    let assessments: [DeepAIReviewAssessment]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.weight(.semibold))
            if let subtitle {
                Text(subtitle)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var topPicks: [DeepAIReviewAssessment] {
        DeepAIReviewAssessor.topPicks(assessments)
    }

    private var title: String {
        switch topPicks.count {
        case 0:
            "The subject could not be measured"

        case 1:
            "\(topPicks[0].candidate.fileName) is the sharpest"

        default:
            "\(topPicks.count) frames are about equally sharp"
        }
    }

    private var subtitle: String? {
        switch topPicks.count {
        case 0:
            return "No subject was found in these frames. Try frames where the subject fills more of the picture."

        case 1:
            let next = assessments.dropFirst().first { $0.relativeSharpness != nil }
            guard let next, let ratio = next.relativeSharpness else { return nil }
            return "The next best frame has \(percent(ratio)) of its subject detail."

        default:
            return "Their subject detail is within a few percent. Pick on expression, pose or timing."
        }
    }
}

/// One frame's subject at actual pixels, centered on the subject.
private struct DeepAIReviewSubjectCropTile: View {
    let controller: DeepAIReviewController
    let files: [BrowserFileItem]
    let assessment: DeepAIReviewAssessment

    static let side: CGFloat = 260

    @Environment(\.displayScale) private var displayScale
    @State private var crop: CGImage?
    @State private var isLoading = true

    private var candidate: DeepAIReviewCandidate {
        assessment.candidate
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                if let crop {
                    Image(decorative: crop, scale: displayScale)
                } else if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: Self.side, height: Self.side)
            .background(.black, in: .rect(cornerRadius: 8))
            .clipShape(.rect(cornerRadius: 8))
            .overlay(alignment: .topLeading) {
                DeepAIReviewVerdictBadge(verdict: assessment.verdict)
                    .padding(8)
            }

            HStack {
                Text(candidate.fileName)
                    .lineLimit(1)
                Spacer()
                if let ratio = assessment.relativeSharpness {
                    Text(percent(ratio))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .help("Subject detail compared with the sharpest frame")
                }
            }
            .font(.callout)

            ForEach(assessment.warnings, id: \.self) { warning in
                Label(warningTitle(warning), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .frame(width: Self.side)
        .accessibilityElement(children: .combine)
        .task(id: "\(candidate.fileID.uuidString)|\(displayScale)") {
            await loadCrop()
        }
    }

    private func loadCrop() async {
        crop = nil
        isLoading = true
        defer { isLoading = false }
        guard let file = files.first(where: { $0.id == candidate.fileID }),
              let mask = await controller.mask(for: candidate, in: files),
              !Task.isCancelled,
              let bounds = DeepAIReviewSubjectCrop.subjectBounds(in: mask)
        else { return }

        // Prefer the full-size preview for actual pixels; fall back to the image
        // the mask was made from if their shapes differ.
        let fullSize = await BrowserImageLoader.shared.previewImage(for: file.url)
        guard !Task.isCancelled else { return }
        var source = fullSize.flatMap { DeepAIReviewSubjectCrop.matchesAspect($0, mask: mask) ? $0 : nil }
        if source == nil {
            source = await BrowserImageLoader.shared.thumbnail(for: file.url, targetSize: 2048)?
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        guard let source, !Task.isCancelled else { return }
        let pixels = Self.side * displayScale
        crop = await DeepAIReviewSubjectCrop.crop(
            source,
            subjectBounds: bounds,
            cropSize: CGSize(width: pixels, height: pixels),
        )
    }
}

private struct DeepAIReviewRemainingFrames: View {
    let assessments: [DeepAIReviewAssessment]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Other frames")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(assessments) { assessment in
                HStack(spacing: 10) {
                    DeepAIReviewVerdictBadge(verdict: assessment.verdict)
                        .frame(width: 140, alignment: .leading)
                    Text(assessment.candidate.fileName)
                        .lineLimit(1)
                    if let ratio = assessment.relativeSharpness {
                        Text(percent(ratio))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ForEach(assessment.warnings, id: \.self) { warning in
                        Text(warningTitle(warning))
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct DeepAIReviewVerdictBadge: View {
    let verdict: DeepAIReviewVerdict

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.85), in: Capsule())
            .foregroundStyle(.white)
    }

    private var title: LocalizedStringResource {
        switch verdict {
        case .sharpest: "Sharpest"
        case .nearlyAsSharp: "Nearly as sharp"
        case .slightlySofter: "Slightly softer"
        case .soft: "Soft"
        case .notMeasured: "Subject not found"
        }
    }

    private var color: Color {
        switch verdict {
        case .sharpest: .green
        case .nearlyAsSharp: .teal
        case .slightlySofter: .orange
        case .soft: .red
        case .notMeasured: .gray
        }
    }
}

private func warningTitle(_ warning: DeepAIReviewFocusWarning) -> String {
    switch warning {
    case .focusOnBackground: "Focus may be on the background"
    case .autofocusOffSubject: "AF point is off the subject"
    }
}

private func percent(_ ratio: Float) -> String {
    ratio.formatted(.percent.precision(.fractionLength(0)))
}

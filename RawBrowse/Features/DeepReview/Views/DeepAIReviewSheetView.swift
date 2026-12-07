import AppKit
import SwiftUI

struct DeepAIReviewSheetView: View {
    @Bindable var controller: DeepAIReviewController
    let groupID: Int
    let groupSignature: BurstGroupSignature
    let files: [BrowserFileItem]
    let onRun: () async -> Void
    let onClose: () -> Void
    var isEmbedded = false
    var canRunSelection = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DeepAIReviewSheetControls(
                controller: controller,
                canRun: canRunSelection && !files.isEmpty && !controller.isActionUnavailable,
                onRun: {
                    Task {
                        await onRun()
                    }
                },
                onCancel: controller.cancel,
                onClose: onClose,
                isEmbedded: isEmbedded,
            )

            Divider()

            DeepAIReviewSheetContent(
                controller: controller,
                files: files,
                state: controller.presentationState(
                    groupID: groupID,
                    groupSignature: groupSignature,
                ),
            )
        }
        .padding(16)
        .frame(minWidth: 1080, idealWidth: 1220, minHeight: isEmbedded ? 300 : 520, idealHeight: isEmbedded ? 420 : 640)
        .interactiveDismissDisabled(controller.isRunning)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Deep Review")
    }
}

private struct DeepAIReviewSheetControls: View {
    let controller: DeepAIReviewController
    let canRun: Bool
    let onRun: () -> Void
    let onCancel: () -> Void
    let onClose: () -> Void
    let isEmbedded: Bool

    var body: some View {
        HStack(spacing: 12) {
            if controller.isRunning {
                Button("Cancel", role: .cancel, action: onCancel)
                    .buttonStyle(.bordered)
                    .accessibilityHint("Cancels the active Deep Review.")
            } else {
                Button("Find Sharpest", systemImage: "sparkle.magnifyingglass", action: onRun)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canRun)
                    .accessibilityHint("Finds the subject in each selected image and compares how sharp it is.")
            }

            Spacer()

            Button(isEmbedded ? "Clear Review" : "Close", systemImage: "xmark", action: onClose)
                .buttonStyle(.bordered)
                .disabled(controller.isRunning)
                .accessibilityHint("Closes Deep Review without changing the selection.")
        }
    }
}

private struct DeepAIReviewSheetContent: View {
    let controller: DeepAIReviewController
    let files: [BrowserFileItem]
    let state: DeepAIReviewPresentationState

    var body: some View {
        switch state {
        case let .completed(result):
            DeepAIReviewSharpnessView(
                controller: controller,
                files: files,
                result: result,
            )

        case let .preparing(_, totalCount):
            DeepAIReviewProgressHeader(
                completedCount: 0,
                totalCount: totalCount,
                currentFileName: nil,
            )
            Spacer()

        case let .running(progress):
            DeepAIReviewProgressHeader(
                completedCount: progress.completedCount,
                totalCount: progress.totalCount,
                currentFileName: progress.currentFileName,
            )
            Spacer()

        case .completing:
            HStack(spacing: 10) {
                ProgressView()
                Text("Completing Deep Review…")
                    .font(.headline)
            }
            Spacer()

        case let .checking(expectedLocations):
            ContentUnavailableView(
                "Checking Deep Review",
                systemImage: "hourglass",
                description: Text(checkingMessage(expectedLocations)),
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case let .unavailable(reason):
            ContentUnavailableView(
                "Deep Review Unavailable",
                systemImage: "sparkle.magnifyingglass",
                description: Text(reason),
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .cancelled:
            ContentUnavailableView(
                "Deep Review Cancelled",
                systemImage: "xmark.circle",
                description: Text("Click Find Sharpest again when you are ready."),
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case let .failed(_, failure):
            ContentUnavailableView(
                "Deep Review Failed",
                systemImage: "exclamationmark.triangle",
                description: Text(failureMessage(failure)),
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .ready:
            ContentUnavailableView(
                "Find the Sharpest Frame",
                systemImage: "sparkle.magnifyingglass",
                description: Text("Select a burst in the browser and click Find Sharpest. RawBrowse finds the subject in each frame and compares how sharp it is."),
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func checkingMessage(_ expectedLocations: [URL]) -> String {
        expectedLocations.first.map {
            "RawBrowse is checking the selected segmentation model at \($0.path)."
        } ?? "RawBrowse is checking the selected segmentation model."
    }

    private func failureMessage(_ failure: DeepAIReviewFailure) -> String {
        switch failure {
        case let .modelUnavailable(reason):
            reason

        case .noCandidates:
            "There are no selected images to review."

        case let .pipelineFailed(reason):
            "The in-process segmentation pipeline failed: \(reason)"
        }
    }
}

struct DeepAIReviewMaskPreview: View {
    let controller: DeepAIReviewController
    let files: [BrowserFileItem]
    let candidate: DeepAIReviewCandidate?

    @State private var image: NSImage?
    @State private var maskOverlay: CGImage?
    @State private var isLoading = false
    @State private var isOrganicOutline = false

    private var file: BrowserFileItem? {
        guard let candidate else { return nil }
        return files.first { $0.id == candidate.fileID }
    }

    private var loadIdentity: String? {
        guard let candidate, let prompt = candidate.maskPromptUsed else { return nil }
        return "\(candidate.fileID.uuidString):\(prompt.rawValue)"
    }

    var body: some View {
        Group {
            if let candidate, let file {
                VStack(alignment: .leading, spacing: 8) {
                    ZStack {
                        if let image {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFit()
                        } else {
                            Image(systemName: "photo")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                        }

                        if let maskOverlay {
                            Image(decorative: maskOverlay, scale: 1, orientation: .up)
                                .resizable()
                                .scaledToFit()
                                .colorMultiply(.orange)
                                .blendMode(.screen)
                                .opacity(0.95)
                                .accessibilityHidden(true)
                        }

                        if isLoading {
                            ProgressView("Loading mask…")
                                .padding(10)
                                .background(.regularMaterial, in: .rect(cornerRadius: 8))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black, in: .rect(cornerRadius: 8))
                    .clipShape(.rect(cornerRadius: 8))

                    HStack {
                        Label(candidate.fileName, systemImage: "photo")
                            .lineLimit(1)
                        Spacer()
                        Text(maskOverlayLabel)
                            .foregroundStyle(maskOverlay == nil ? Color.orange : Color.secondary)
                    }
                    .font(.caption)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Mask preview for \(candidate.fileName)")
                .task(id: file.url) {
                    image = await BrowserImageLoader.shared.thumbnail(
                        for: file.url,
                        targetSize: 1200,
                    )
                }
            } else {
                ContentUnavailableView(
                    "Select a Candidate",
                    systemImage: "photo.badge.magnifyingglass",
                    description: Text("Select a completed row to inspect its stored subject mask."),
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: loadIdentity) {
            maskOverlay = nil
            isOrganicOutline = false
            isLoading = false
            guard let candidate, loadIdentity != nil else { return }
            isLoading = true
            let loadedMask = await controller.mask(for: candidate, in: files)
            guard !Task.isCancelled else {
                isLoading = false
                return
            }

            if let loadedMask {
                let outline = await DeepAIReviewMaskOutlineRenderer.outline(from: loadedMask)
                guard !Task.isCancelled else {
                    isLoading = false
                    return
                }
                if let outline {
                    maskOverlay = outline
                    isOrganicOutline = true
                } else {
                    maskOverlay = loadedMask
                }
            } else {
                maskOverlay = nil
            }
            isLoading = false
        }
    }

    private var maskOverlayLabel: LocalizedStringResource {
        if isOrganicOutline {
            "Orange subject outline"
        } else if maskOverlay != nil {
            "Orange subject mask"
        } else {
            "Mask unavailable"
        }
    }
}

private struct DeepAIReviewProgressHeader: View {
    let completedCount: Int
    let totalCount: Int
    let currentFileName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Comparing subject sharpness")
                    .font(.headline)
                Spacer()
                Text("\(completedCount) of \(totalCount)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(completedCount), total: Double(max(totalCount, 1)))
            if let currentFileName {
                Text("Analyzing \(currentFileName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Deep Review progress")
        .accessibilityValue(progressAccessibilityValue)
    }

    private var progressAccessibilityValue: String {
        var value = "\(completedCount) of \(totalCount) candidates complete"
        if let currentFileName {
            value += ". Analyzing \(currentFileName)"
        }
        return value
    }
}

struct DeepAIReviewCandidateTable: View {
    let candidates: [DeepAIReviewCandidate]
    let winnerID: UUID?
    @Binding var selection: UUID?

    init(
        candidates: [DeepAIReviewCandidate],
        winnerID: UUID?,
        selection: Binding<UUID?> = .constant(nil),
    ) {
        self.candidates = candidates
        self.winnerID = winnerID
        _selection = selection
    }

    var body: some View {
        Table(candidates, selection: $selection) {
            TableColumn("Done") { candidate in
                Image(systemName: candidate.isCompleted ? "checkmark.circle.fill" : "ellipsis.circle")
                    .foregroundStyle(candidate.isCompleted ? Color.green : Color.secondary)
                    .accessibilityLabel(candidate.isCompleted ? "Completed" : "Waiting")
            }
            .width(45)
            TableColumn("Rank") { candidate in
                Text("#\(candidate.rank)")
                    .monospacedDigit()
            }
            .width(45)
            TableColumn("File") { candidate in
                Text(candidate.fileName)
                    .lineLimit(1)
            }
            TableColumn("Subject detail") { candidate in
                Text(score(candidate.deepScore))
                    .monospacedDigit()
            }
            TableColumn("Sharp") { candidate in
                Text(score(candidate.normalSharpnessScore))
                    .monospacedDigit()
            }
            TableColumn("Prompt") { candidate in
                Text(promptTitle(candidate))
                    .lineLimit(1)
            }
            TableColumn("Mask") { candidate in
                Text(maskStatus(candidate))
                    .foregroundStyle(maskStatusColor(candidate.requestedPromptObtained))
            }
            TableColumn("AF") { candidate in
                Text(candidate.autofocusInsideMask.map { $0 ? "In" : "Out" } ?? "—")
            }
            TableColumn("Cover") { candidate in
                Text(percent(candidate.maskCoverage))
                    .monospacedDigit()
            }
            TableColumn("Notes") { candidate in
                Text(notes(candidate))
                    .foregroundStyle(candidate.issues.isEmpty ? Color.secondary : Color.orange)
                    .lineLimit(2)
            }
        }
    }

    private func score(_ value: Float?) -> String {
        guard let value, value.isFinite else { return "—" }
        return value.formatted(.number.precision(.fractionLength(3)))
    }

    private func percent(_ value: Float?) -> String {
        guard let value, value.isFinite else { return "—" }
        return value.formatted(.percent.precision(.fractionLength(0)))
    }

    private func promptTitle(_ candidate: DeepAIReviewCandidate) -> String {
        guard let prompt = candidate.maskPromptUsed else { return "—" }
        let title = switch prompt {
        case .subject: "Subject"
        case .person: "Person"
        case .bird: "Bird"
        case .deer: "Deer"
        case .animal: "Animal"
        case .car: "Car"
        case .birdHead: "Bird Head"
        case .animalHead: "Animal Head"
        case .face: "Face"
        }
        return candidate.usedFallbackMask ? "\(title) fallback" : title
    }

    private func maskStatus(_ candidate: DeepAIReviewCandidate) -> String {
        guard let verified = candidate.requestedPromptObtained else { return "—" }
        return verified ? "Obtained" : "Check"
    }

    private func maskStatusColor(_ verified: Bool?) -> Color {
        switch verified {
        case true: .green
        case false: .orange
        case nil: .secondary
        }
    }

    private func notes(_ candidate: DeepAIReviewCandidate) -> String {
        if candidate.fileID == winnerID, candidate.issues.isEmpty {
            return "Recommended"
        }
        return candidate.issues.map(issueTitle).joined(separator: " · ")
    }
}

private func issueTitle(_ issue: DeepAIReviewCandidateIssue) -> String {
    switch issue {
    case .imageDecodeFailed: "Image could not be decoded"
    case .maskUnavailable: "No subject mask"
    case let .maskAcquisitionFailed(reason): "Mask failed: \(reason)"
    case .poorMaskQuality: "Mask quality is poor"
    case .specificPromptNotFound: "Specific prompt not found"
    case .subjectDetailUnavailable: "Subject detail unavailable"
    case .noReliableLocalPatch: "No reliable local patch"
    case .backgroundDetailDominated: "Background detail dominated"
    }
}

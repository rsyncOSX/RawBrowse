import SwiftUI

/// Toolbar button for the soft-frame check of the open folder. The popover says what it
/// will do, runs it, and shows how far it has come.
struct SoftFramesToolbarButton: View {
    @Environment(BrowserPresentationState.self) private var presentation
    @Environment(SoftFrameCheck.self) private var check

    var body: some View {
        @Bindable var presentation = presentation

        Button {
            presentation.isSoftFramesPopoverPresented.toggle()
        } label: {
            Label {
                Text("Soft Frames")
            } icon: {
                if check.isRunning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "circle.dotted")
                }
            }
        }
        .disabled(check.files.count < 2 && !check.isRunning)
        .help("Check the bursts in this folder for soft frames")
        .popover(isPresented: $presentation.isSoftFramesPopoverPresented, arrowEdge: .bottom) {
            SoftFramesPopover()
        }
    }
}

private struct SoftFramesPopover: View {
    @Environment(\.openSettings) private var openSettings
    @Environment(BrowserPresentationState.self) private var presentation
    @Environment(FileBrowserViewModel.self) private var viewModel
    @Environment(DeepReviewModel.self) private var deepReview
    @Environment(SoftFrameCheck.self) private var check

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Soft Frames").font(.headline)
                Spacer()
                Text("Never changes your ratings")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            detail(String(localized: "Finds the bursts in this folder, measures sharpness inside the bird or animal with SAM 3, and marks soft frames. Single photos are not checked."))
            if case .missing = deepReview.sam3ModelStatus {
                missingModel
            } else if case .invalid = deepReview.sam3ModelStatus {
                missingModel
            } else if check.isRunning {
                progress
            } else {
                status
                runButton
            }
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }

    private var missingModel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("SAM 3 is needed", systemImage: "exclamationmark.triangle")
            Button("Open Settings…") {
                presentation.isSoftFramesPopoverPresented = false
                presentation.settingsTab = .aiModels
                openSettings()
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if case let .failed(message) = check.phase {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        } else if case .cancelled = check.phase {
            detail(String(localized: "Cancelled. Measured frames are kept."))
        }
        if check.bursts.isEmpty {
            detail(check.isComplete
                ? String(localized: "No bursts were found in this folder.")
                : String(localized: "\(check.files.count) photos. Only those in bursts are measured, at about \(Int(check.secondsPerPhoto.rounded())) seconds each."))
        } else {
            detail(String(localized: "\(check.checkedBurstCount) of \(check.summaries.count) bursts checked."))
            if check.checkedBurstCount > 0 {
                detail(found)
            }
        }
    }

    private var found: String {
        SoftFrameMarkKind.allCases.map { "\(check.count(of: $0)) \($0.title.lowercased())" }
            .joined(separator: " · ")
    }

    @ViewBuilder
    private var runButton: some View {
        if !check.isComplete {
            Button {
                check.start()
            } label: {
                Text(runTitle).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(check.blockedReason() != nil)
            if let reason = check.blockedReason() {
                detail(reason)
            } else if check.photosToMeasure > 0 {
                detail(String(localized: "\(check.photosToMeasure) frames to measure, \(timeText(check.photosToMeasure))."))
            }
        }
    }

    private var runTitle: String {
        check.checkedBurstCount > 0 || check.phase == .cancelled
            ? String(localized: "Continue Check")
            : String(localized: "Check for Soft Frames")
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch check.phase {
            case let .grouping(done, total):
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                detail(String(localized: "Finding bursts: \(done) of \(total) photos"))

            case .measuring:
                ProgressView(value: Double(check.completedPhotos), total: Double(max(check.totalPhotos, 1)))
                detail(String(localized: "\(check.completedPhotos) of \(check.totalPhotos) frames · \(timeText(check.totalPhotos - check.completedPhotos)) left"))

            case .cancelling:
                ProgressView()
                detail(String(localized: "Cancelling after the current photo…"))

            default:
                ProgressView()
                detail(String(localized: "Loading SAM 3…"))
            }
            Button("Cancel", role: .cancel) { check.cancel() }
                .disabled(check.phase == .cancelling)
        }
    }

    private func timeText(_ photos: Int) -> String {
        let seconds = Double(photos) * check.secondsPerPhoto
        guard seconds >= 60 else { return String(localized: "less than a minute") }
        let minutes = Duration.seconds((seconds / 60).rounded(.up) * 60)
        return String(localized: "about \(minutes.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))")
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

import SwiftUI

/// Toolbar text: what the soft-frame check says about the selected photo. Its size is the
/// same for every photo, so moving to the next one does not shift the toolbar.
struct SoftFrameStatusView: View {
    @Environment(SelectionModel.self) private var selection
    @Environment(SoftFrameCheck.self) private var check

    var body: some View {
        let frame = selection.selectedFile.flatMap { check.frames[$0.id] }
        VStack(alignment: .leading, spacing: 1) {
            if let frame {
                line(frame.evidence, symbol: symbol(for: frame.label),
                     isWarning: frame.label == .possiblySoft, help: frame.evidenceHelp)
                if let focus = frame.focus {
                    line(focus, symbol: frame.landing == .offSubject ? "scope" : "viewfinder",
                         isWarning: frame.landing == .offSubject, help: SoftFrame.focusHelp)
                }
            } else if selection.selectedFile != nil {
                line(String(localized: "Not checked"), symbol: "circle.dashed", isWarning: false,
                     help: String(localized: "The soft-frame check has not measured this photo."))
            }
        }
        .font(.caption)
        .lineLimit(1)
        .frame(width: 250, height: 30, alignment: .leading)
        .padding(.horizontal, 8)
    }

    private func symbol(for label: SoftFrameLabel) -> String {
        switch label {
        case .sharp: "checkmark.circle"
        case .possiblySoft: "circle.dotted"
        case .notJudged: "questionmark.circle"
        case .noSubject: "eye.slash"
        }
    }

    private func line(_ text: String, symbol: String, isWarning: Bool, help: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(text)
        }
        .foregroundStyle(isWarning ? .primary : .secondary)
        .help(help)
    }
}

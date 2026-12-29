import SwiftUI

/// Toolbar button for what RawBrowse checks in a folder: the CLIP index and soft
/// frames. Its icon shows running work and the index state.
struct ChecksToolbarButton: View {
    @Environment(BrowserPresentationState.self) private var presentation
    @Environment(CLIPFeatureModel.self) private var clip
    @Environment(SoftFrameCheck.self) private var softFrames

    var body: some View {
        @Bindable var presentation = presentation

        Button {
            presentation.isChecksPresented.toggle()
        } label: {
            Label {
                Text("Checks")
            } icon: {
                if clip.isIndexing {
                    ProgressView(value: clip.indexingFraction)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                } else if softFrames.isRunning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "checklist")
                        .foregroundStyle(iconStyle)
                }
            }
        }
        .help("CLIP index: \(statusText). Soft frames.")
        .accessibilityValue(statusText)
        .popover(isPresented: $presentation.isChecksPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 16) {
                CLIPIndexSection()
                Divider()
                SoftFramesSection()
            }
            .padding(16)
            .frame(width: 320, alignment: .leading)
        }
    }

    private var iconStyle: AnyShapeStyle {
        switch clip.clipIndexStatus {
        case .needsUpdate: AnyShapeStyle(.orange)
        case .invalid: AnyShapeStyle(.red)
        case .valid, .checking, .noFolderSelected, .modelRequired, .notFound: AnyShapeStyle(.primary)
        }
    }

    private var statusText: String {
        if clip.isIndexing {
            return String(localized: "Indexing")
        }
        return switch clip.clipIndexStatus {
        case .noFolderSelected: String(localized: "No folder selected")
        case .modelRequired: String(localized: "Needs a CLIP model")
        case .checking: String(localized: "Checking")
        case .notFound: String(localized: "None for this folder")
        case .valid: String(localized: "Up to date")
        case .needsUpdate: String(localized: "Needs an update")
        case .invalid: String(localized: "Can't be used")
        }
    }
}

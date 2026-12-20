import SwiftUI

/// Toolbar button for the CLIP index of the selected folder. Its icon shows
/// the state at a glance; the popover holds the details and actions.
struct CLIPIndexToolbarButton: View {
    @Environment(BrowserPresentationState.self) private var presentation
    @Environment(CLIPFeatureModel.self) private var clip

    var body: some View {
        @Bindable var presentation = presentation

        Button {
            presentation.isIndexPopoverPresented.toggle()
        } label: {
            Label {
                Text("CLIP Index")
            } icon: {
                if clip.isIndexing {
                    ProgressView(value: clip.indexingFraction)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                } else {
                    Image(systemName: "square.stack.3d.up")
                        .foregroundStyle(iconStyle)
                }
            }
        }
        .help("CLIP index: \(statusText)")
        .accessibilityValue(statusText)
        .popover(isPresented: $presentation.isIndexPopoverPresented, arrowEdge: .bottom) {
            CLIPIndexPopover()
        }
    }

    private var iconStyle: AnyShapeStyle {
        switch clip.clipIndexStatus {
        case .needsUpdate: AnyShapeStyle(.orange)
        case .invalid: AnyShapeStyle(.red)
        case .valid, .checking: AnyShapeStyle(.primary)
        case .noFolderSelected, .modelRequired, .notFound: AnyShapeStyle(.secondary)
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

private struct CLIPIndexPopover: View {
    @Environment(\.openSettings) private var openSettings
    @Environment(BrowserPresentationState.self) private var presentation
    @Environment(FileBrowserViewModel.self) private var viewModel
    @Environment(CLIPFeatureModel.self) private var clip

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if clip.isIndexing {
                indexingSection
            } else {
                statusSection
                actions
            }
            Divider()
            if clip.clipIndexStatus == .modelRequired {
                settingsButton("Choose CLIP Model…", tab: .aiModels)
            }
            settingsButton("Manage Indexes…", tab: .clipIndexes)
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
    }

    // MARK: Indexing

    @ViewBuilder
    private var indexingSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(clip.indexingDirectoryURL.map { "Indexing \($0.lastPathComponent)" } ?? "Indexing")
                .font(.headline)
                .help(clip.indexingDirectoryURL?.path ?? "")
            ProgressView(value: clip.indexingFraction)
            Text(indexingProgressText)
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .combine)
        Button(clip.isCancellingIndex ? "Cancelling…" : "Cancel Indexing", role: .cancel) {
            clip.cancelIndexing()
        }
        .disabled(clip.isCancellingIndex)
    }

    private var indexingProgressText: String {
        if clip.isCancellingIndex {
            return String(localized: "Waiting for indexing to stop…")
        }
        guard let progress = clip.indexingProgress else { return String(localized: "Discovering images…") }
        let count = String(localized: "\(progress.completed) of \(progress.total)")
        return progress.currentFileName.map { "\(count) · \($0)" } ?? count
    }

    // MARK: Status

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch clip.clipIndexStatus {
            case .noFolderSelected:
                title("No Folder Selected")
                detail("Select a folder to check its index.")

            case .modelRequired:
                title("CLIP Model Needed", systemImage: "exclamationmark.triangle", color: .orange)
                detail("Set and verify a CLIP model in Settings.")

            case .checking:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    title("Checking Index…")
                }

            case .notFound:
                title("No CLIP Index")
                detail(viewModel.isSelectedFolderLocation
                    ? "Select a photo folder inside it to create an index."
                    : "An index lets you search by description. It covers its folder and all subfolders.")

            case let .valid(_, indexed, updatedAt):
                title("Index Up to Date", systemImage: "checkmark.circle.fill", color: .green)
                detail("\(indexed) images · Updated \(formatted(updatedAt))")

            case let .needsUpdate(_, indexed, missing, changed, removed, updatedAt):
                title("Update Recommended", systemImage: "exclamationmark.triangle.fill", color: .orange)
                detail(updateDetails(indexed: indexed, missing: missing, changed: changed, removed: removed))
                detail("Updated \(formatted(updatedAt))")

            case let .invalid(_, reason):
                title("Index Can't Be Used", systemImage: "xmark.octagon.fill", color: .red)
                detail(reason)
            }
            if clip.clipIndexStatus != .modelRequired, let owner = clip.indexDirectoryURL {
                detail(ownerLocation(owner))
                    .help(owner.path)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let action = viewModel.clipIndexAction {
            Button {
                viewModel.performIndexAction(action)
            } label: {
                Text(action.title).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!clip.canIndexSelectedFolder)
            .help("Index \(action.directory.path) and all its subfolders")

            // Nothing covers the folder: also offer the favorite it belongs to.
            if clip.indexDirectoryURL == nil,
               let root = clip.suggestedIndexRootURL, root != action.directory
            {
                Button {
                    viewModel.performIndexAction(.create(root))
                } label: {
                    Text("Index All of \(root.lastPathComponent)").frame(maxWidth: .infinity)
                }
                .disabled(!clip.canIndexSelectedFolder)
                .help("Index \(root.path) and all its subfolders")
            }
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private func title(_ text: LocalizedStringKey, systemImage: String? = nil, color: Color = .primary) -> some View {
        if let systemImage {
            Label {
                Text(text)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(color)
            }
            .font(.headline)
        } else {
            Text(text).font(.headline)
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func settingsButton(_ title: LocalizedStringKey, tab: SettingsTab) -> some View {
        Button(title) {
            presentation.isIndexPopoverPresented = false
            presentation.settingsTab = tab
            openSettings()
        }
        .buttonStyle(.link)
    }

    private func formatted(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private func ownerLocation(_ owner: URL) -> String {
        if owner == clip.selectedFolderURL {
            return String(localized: "Index in this folder")
        }
        let path = SidebarIndexState.displayPath(of: owner, root: clip.selectedRootURL)
        return String(localized: "Inherited from \(path)")
    }

    private func updateDetails(indexed: Int, missing: Int, changed: Int, removed: Int) -> String {
        var changes: [String] = []
        if missing > 0 {
            changes.append("\(missing) missing")
        }
        if changed > 0 {
            changes.append("\(changed) changed")
        }
        if removed > 0 {
            changes.append("\(removed) removed")
        }
        return "\(indexed) indexed · \(changes.joined(separator: ", "))"
    }
}

/// Below the toolbar while the search field is in use and the folder has no
/// usable index: says why, and offers to create or rebuild it.
struct SearchIndexPromptView: View {
    @Environment(FileBrowserViewModel.self) private var viewModel
    @Environment(CLIPFeatureModel.self) private var clip
    let prompt: CLIPSearchIndexPrompt

    var body: some View {
        HStack(spacing: 12) {
            Label(prompt.message, systemImage: "square.stack.3d.up")
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let action = prompt.action {
                Button(action.title) {
                    viewModel.performIndexAction(action)
                }
                .disabled(!clip.canIndexSelectedFolder)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

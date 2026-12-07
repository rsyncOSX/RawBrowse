import AppKit
import SwiftUI

struct BrowserSidebarView: View {
    @Environment(BrowserPresentationState.self) private var browserPresentation

    @Environment(SidebarPresentationModel.self) private var sidebar

    @Environment(BrowserContentsModel.self) private var contents

    @Environment(CatalogStore.self) private var catalog

    @Environment(FileBrowserViewModel.self) private var viewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var browserPresentation = browserPresentation

        return List(selection: selectedFolderBinding) {
            if !sidebar.favoriteRows.isEmpty {
                Section("Favorites") {
                    ForEach(sidebar.favoriteRows) { row in
                        FolderOutlineRow(row: row)
                    }
                }
            }
            Section("Locations") {
                ForEach(sidebar.locationRows) { row in
                    FolderOutlineRow(row: row)
                }
            }
        }
        .task { catalog.refreshLocations() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            catalog.refreshLocations()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            catalog.refreshLocations()
        }
        .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        .focused($isFocused)
        .simultaneousGesture(
            TapGesture().onEnded {
                if !isFocused {
                    isFocused = true
                }
            },
        )
        .onMoveCommand { direction in
            switch direction {
            case .up:
                moveSelection(by: -1)

            case .down:
                moveSelection(by: 1)

            case .left:
                sidebar.collapseSelectedSidebarFolder(contents.selectedFolder, enabled: contents.isSidebarSelectionEnabled)

            case .right:
                sidebar.expandSelectedSidebarFolder(contents.selectedFolder, enabled: contents.isSidebarSelectionEnabled)

            @unknown default:
                break
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                SidebarIndexPanel()
                Divider()
                clearCatalogsBar
            }
        }
        .confirmationDialog(
            "Forget favorites and folder access?",
            isPresented: $browserPresentation.isShowingClearCatalogConfirmation,
        ) {
            Button("Forget", role: .destructive) {
                Task {
                    await viewModel.clearRememberedCatalogs()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes your favorites and the access you granted to Home and disks. RawBrowse asks again the next time you open them. No files are deleted.")
        }
    }

    private var clearCatalogsBar: some View {
        HStack {
            Spacer()
            Button(role: .destructive) {
                browserPresentation.isShowingClearCatalogConfirmation = true
            } label: {
                Label("Forget Favorites and Folder Access", systemImage: "trash")
                    .labelStyle(.iconOnly)
            }
            .disabled(catalog.rootFolders.isEmpty)
            .help("Forget favorites and folder access")
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(.bar)
    }

    private func moveSelection(by offset: Int) {
        guard let folder = sidebar.destination(by: offset, selectedFolder: contents.selectedFolder,
                                               enabled: contents.isSidebarSelectionEnabled) else { return }
        viewModel.selectFolder(folder)
    }

    private var selectedFolderBinding: Binding<BrowserFolderItem.ID?> {
        Binding {
            contents.selectedFolder?.id
        } set: { id in
            guard let id, contents.isSidebarSelectionEnabled else { return }
            if let folder = catalog.folder(for: id) {
                viewModel.selectFolder(folder)
            }
        }
    }
}

private struct SidebarIndexPanel: View {
    @Environment(CatalogStore.self) private var catalog
    @Environment(CLIPFeatureModel.self) private var clip
    @Environment(FileBrowserViewModel.self) private var viewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if clip.isIndexing {
                indexingSection
            } else {
                coverageSection
            }

            if clip.isShowingSimilarityResults {
                Button {
                    clip.clearSemanticSearchResults()
                } label: {
                    Label("Clear Similarity", systemImage: "xmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .help("Return to the selected folder")
            }

            Button {
                viewModel.startSimilaritySearch()
            } label: {
                Label("Find Similar", systemImage: "photo.stack")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!viewModel.canFindSimilar)
            .help("Rank the indexed folder by similarity to the selected image")
        }
        .padding(10)
        .background(.bar)
        .clipAbsorptionConfirmation(origin: .sidebar)
    }

    @ViewBuilder
    private var indexingSection: some View {
        if let directory = clip.indexingDirectoryURL {
            Label(directory.path, systemImage: "folder")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Indexing folder: \(directory.path)")
        }
        indexingProgress
        Button(role: .cancel) {
            clip.cancelIndexing()
        } label: {
            Label(clip.isCancellingIndex ? "Cancelling Index…" : "Cancel Indexing", systemImage: "stop.circle")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.red)
        .disabled(clip.isCancellingIndex)
        .help(clip.indexingDirectoryURL.map { "Cancel indexing \($0.path)" } ?? "Cancel indexing")
    }

    @ViewBuilder
    private var coverageSection: some View {
        if clip.selectedFolderURL == nil || clip.clipIndexStatus == .modelRequired {
            indexStatus
        } else if let owner = clip.indexDirectoryURL {
            VStack(alignment: .leading, spacing: 3) {
                indexStatus
                Text(ownerLocation(owner))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(owner.path)
            }
            if let title = ownerActionTitle {
                indexButton(title, directory: owner, prominent: true)
            }
        } else if let folder = clip.selectedFolderURL, catalog.locations.contains(where: { $0.url == folder }) {
            // Indexing all of Home or a whole disk is never offered.
            VStack(alignment: .leading, spacing: 3) {
                statusLabel("No CLIP index", systemImage: "circle.dashed", color: .secondary)
                Text("Select a photo folder inside it to create an index.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if let folder = clip.selectedFolderURL {
            VStack(alignment: .leading, spacing: 3) {
                statusLabel("No CLIP index", systemImage: "circle.dashed", color: .secondary)
                Text("An index covers its folder and all subfolders.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            indexButton("Create Index Here", directory: folder, prominent: true)
            if let root = clip.suggestedIndexRootURL, root != folder {
                indexButton("Index \(root.lastPathComponent)", directory: root, prominent: false)
            }
        }
    }

    @ViewBuilder
    private func indexButton(_ title: String, directory: URL, prominent: Bool) -> some View {
        let button = Button {
            clip.requestIndexing(directory: directory)
        } label: {
            Label(title, systemImage: "square.stack.3d.up")
                .frame(maxWidth: .infinity)
        }
        .disabled(!clip.canIndexSelectedFolder)
        .help(indexButtonHelp(for: directory))
        if prominent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private func ownerLocation(_ owner: URL) -> String {
        if owner == clip.selectedFolderURL {
            return String(localized: "Index in this folder")
        }
        let path = SidebarIndexState.displayPath(of: owner, root: clip.selectedRootURL)
        return String(localized: "Inherited from \(path)")
    }

    /// Action for the index covering the selected folder, when it needs one.
    private var ownerActionTitle: String? {
        switch clip.clipIndexStatus {
        case .needsUpdate: String(localized: "Update Index")
        case .invalid: String(localized: "Rebuild Index")
        case .notFound: String(localized: "Create Index")
        case .noFolderSelected, .modelRequired, .checking, .valid: nil
        }
    }

    private var indexingProgress: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: completed, total: total)
            Text(indexingProgressText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var indexStatus: some View {
        switch clip.clipIndexStatus {
        case .noFolderSelected:
            statusLabel("Select a folder to check its index", systemImage: "folder", color: .secondary)

        case .modelRequired:
            statusLabel("Set and verify a CLIP model in Settings", systemImage: "exclamationmark.triangle", color: .orange)

        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Validating index…")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

        case .notFound:
            statusLabel("No index found", systemImage: "circle.dashed", color: .secondary)

        case let .valid(_, indexed, updatedAt):
            VStack(alignment: .leading, spacing: 2) {
                statusLabel("Valid index · \(indexed) images", systemImage: "checkmark.circle.fill", color: .green)
                updatedLabel(updatedAt)
            }

        case let .needsUpdate(_, indexed, missing, changed, removed, updatedAt):
            VStack(alignment: .leading, spacing: 3) {
                statusLabel("Update recommended", systemImage: "exclamationmark.triangle.fill", color: .orange)
                Text(updateDetails(indexed: indexed, missing: missing, changed: changed, removed: removed))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                updatedLabel(updatedAt)
            }

        case let .invalid(_, reason):
            VStack(alignment: .leading, spacing: 2) {
                statusLabel("Invalid index", systemImage: "xmark.octagon.fill", color: .red)
                Text(reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(reason)
            }
        }
    }

    private func statusLabel(_ title: String, systemImage: String, color: Color) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func updatedLabel(_ date: Date) -> some View {
        Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    private func indexButtonHelp(for directory: URL) -> String {
        if !clip.clipModelStatus.isAvailable {
            return String(localized: "Choose and verify a CLIP model in Settings")
        }
        return String(localized: "Recursively synchronize the CLIP index in \(directory.path)")
    }

    private var completed: Double {
        Double(clip.indexingProgress?.completed ?? 0)
    }

    private var total: Double {
        Double(max(clip.indexingProgress?.total ?? 1, 1))
    }

    private var indexingProgressText: String {
        if clip.isCancellingIndex {
            return "Waiting for indexing to stop…"
        }
        guard let progress = clip.indexingProgress else { return "Discovering images…" }
        let count = "Indexing \(progress.completed) of \(progress.total)"
        return progress.currentFileName.map { "\(count) · \($0)" } ?? count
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
        return "\(indexed) indexed · \(changes.joined(separator: ", "))."
    }
}

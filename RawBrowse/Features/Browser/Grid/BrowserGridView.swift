import AppKit
import SwiftUI

struct BrowserGridView: View {
    @Environment(SelectionModel.self) private var selection

    @Environment(BrowserContentsModel.self) private var contents

    @Environment(SettingsModel.self) private var settingsModel

    @Environment(ZoomPresentationState.self) private var zoomPresentation

    @Environment(CLIPFeatureModel.self) private var clip

    @Environment(DeepReviewModel.self) private var deepReview

    @Environment(BrowserArrangement.self) private var arrangement

    @Environment(BrowserMetadataModel.self) private var metadata

    @Environment(CompareModel.self) private var compare

    @Environment(SoftFrameCheck.self) private var softFrames

    @Environment(FileBrowserViewModel.self) private var viewModel
    @FocusState private var isFocused: Bool
    @State private var horizontalThumbnailCount = 1

    private let thumbnailMinimumWidth: CGFloat = 150
    private let thumbnailMaximumWidth: CGFloat = 220
    private let gridSpacing: CGFloat = 12
    private let gridPadding: CGFloat = 16

    private var columns: [GridItem] {
        [
            GridItem(.adaptive(minimum: thumbnailMinimumWidth, maximum: thumbnailMaximumWidth), spacing: gridSpacing),
        ]
    }

    var body: some View {
        GeometryReader { geometry in
            let assessments = deepReview.deepAIReviewController.latestAssessmentsByFileID
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: gridSpacing) {
                    ForEach(selection.displayedFiles) { cell($0, assessment: assessments[$0.id]) }
                }
                .padding(gridPadding)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
                // Behind the cells, so it only gets clicks that miss them.
                .background {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture(perform: clearSelection)
                }
            }
            .onAppear {
                updateHorizontalThumbnailCount(for: geometry.size.width)
            }
            .onChange(of: geometry.size.width) { _, width in
                updateHorizontalThumbnailCount(for: width)
            }
        }
        .overlay {
            ObservationScope {
                if selection.displayedFiles.isEmpty, !contents.isScanning, !clip.isSearching {
                    if let error = contents.scanError {
                        ContentUnavailableView {
                            Label("Couldn’t Read Folder", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(error)
                        } actions: {
                            Button("Retry") {
                                if let folder = contents.selectedFolder {
                                    viewModel.selectFolder(folder)
                                }
                            }
                        }
                    } else if viewModel.hiddenFileCount > 0 {
                        ContentUnavailableView {
                            Label("No Matching Photos", systemImage: "line.3.horizontal.decrease.circle")
                        } description: {
                            Text("The rating filter hides all \(viewModel.hiddenFileCount) photos in this folder.")
                        } actions: {
                            Button("Show All") { arrangement.showAll() }
                        }
                    } else if clip.isShowingSimilarityResults {
                        ContentUnavailableView(
                            "No Similar Images",
                            systemImage: "photo.stack",
                            description: Text("The index contains no other compatible images."),
                        )
                    } else {
                        ContentUnavailableView(
                            clip.semanticSearchQuery.isEmpty ? "No Supported Files" : "No Semantic Matches",
                            systemImage: clip.semanticSearchQuery.isEmpty
                                ? "photo.on.rectangle.angled"
                                : "sparkle.magnifyingglass",
                            description: Text(
                                clip.semanticSearchQuery.isEmpty
                                    ? "This folder has no RAW, JPEG, HEIC, TIFF, or PNG files. Open its subfolders with the arrow in the sidebar."
                                    : "Try a different description.",
                            ),
                        )
                    }
                }

                if clip.isSearching {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .accessibilityLabel("Searching images")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ObservationScope {
                if showsStatusBar {
                    HStack(spacing: 12) {
                        if viewModel.hiddenFileCount > 0 {
                            Text("\(selection.displayedFiles.count) of \(contents.files.count) images")
                            Button("Show All") { arrangement.showAll() }
                                .help("Clear the rating filter")
                        } else {
                            Text("\(selection.displayedFiles.count) images")
                        }
                        if metadata.isLoading, arrangement.needsMetadata {
                            ProgressView().controlSize(.mini)
                                .help("Reading capture times and ratings")
                        }
                        if !selection.selectedFileIDs.isEmpty {
                            Divider().frame(height: 14)
                            Text("\(selection.selectedFileIDs.count) selected")
                        }
                        Spacer()
                        if !softFrames.marks.isEmpty, !clip.isShowingSemanticResults {
                            SoftFrameHighlightMenu()
                        }
                        if clip.isShowingSemanticResults {
                            Button("Back to Folder", systemImage: "arrow.uturn.backward") {
                                clip.clearSemanticSearchResults()
                            }
                        }
                        if hasMultipleSelection {
                            Button("Compare", systemImage: "rectangle.split.2x1", action: viewModel.compareSelected)
                                .disabled(!viewModel.canCompare)
                                .help("Show two to four selected photos side by side (⌘K)")
                        }
                        findSharpestControl
                    }
                    // Same height with and without buttons, so the grid does not shift.
                    .frame(minHeight: 24)
                    .font(.callout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.bar)
                }
            }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled(true)
        .onCopyCommand(perform: copyAction)
        .onAppear {
            isFocused = true
        }
        .onChange(of: zoomPresentation.zoomOverlayVisible) { _, isVisible in
            guard !isVisible else { return }
            Task { @MainActor in
                await Task.yield()
                isFocused = true
            }
        }
        .onChange(of: compare.isVisible) { _, isVisible in
            guard !isVisible else { return }
            Task { @MainActor in
                await Task.yield()
                isFocused = true
            }
        }
        .onKeyPress(.leftArrow) {
            viewModel.navigateSelection(by: -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            viewModel.navigateSelection(by: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            viewModel.navigateSelection(by: -horizontalThumbnailCount)
            return .handled
        }
        .onKeyPress(.downArrow) {
            viewModel.navigateSelection(by: horizontalThumbnailCount)
            return .handled
        }
        .onKeyPress(.return, phases: .down) { _ in
            viewModel.toggleFullScreenPhoto()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "vV")) { _ in
            viewModel.selectNextPossiblySoft()
            return .handled
        }
        .onKeyPress(.space) {
            viewModel.togglePreview()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "cC?")) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            if press.characters == "?" {
                viewModel.browserPresentation.isShortcutSheetPresented = true
            } else {
                viewModel.toggleCloseUps()
            }
            return .handled
        }
    }

    private func cell(_ file: BrowserFileItem, assessment: DeepAIReviewAssessment?) -> some View {
        BrowserThumbnailCell(
            file: file,
            isFocused: selection.selectedFileID == file.id,
            isSelected: selection.selectedFileIDs.contains(file.id),
            thumbnailSize: settingsModel.values.thumbnailSizeGrid,
            displayPath: clip.isShowingSemanticResults ? file.url.path : nil,
            showsRAW9Badge: clip.isShowingSemanticResults,
            assessment: assessment,
            rating: metadata.metadata[file.url]?.rating ?? 0,
            softFrameMarks: softFrames.marks[file.id],
            highlightedMark: softFrames.highlightedMark,
        )
        .onTapGesture {
            select(file)
        }
        .onTapGesture(count: 2) {
            viewModel.openZoom(for: file)
        }
        // Menu content reads selection and CLIP state; keep those reads
        // out of the grid so they do not rebuild every cell.
        .contextMenu { ObservationScope { contextMenu(for: file) } }
    }

    /// Without a filter, a multiple selection, marks, search results or a running
    /// review there is nothing to show; the title already counts the photos.
    private var showsStatusBar: Bool {
        let controller = deepReview.deepAIReviewController
        return viewModel.hiddenFileCount > 0
            || (metadata.isLoading && arrangement.needsMetadata)
            || hasMultipleSelection
            || clip.isShowingSemanticResults
            || !softFrames.marks.isEmpty
            || controller.runProgress != nil
            || (viewModel.isFindSharpestAvailable && controller.failureMessage != nil)
    }

    /// Compare and Find Sharpest need at least two photos; until then they are hidden.
    private var hasMultipleSelection: Bool {
        selection.selectedFileIDs.count >= 2
    }

    /// Find Sharpest, its progress while running, or why it failed. Hidden until
    /// the subject model is installed, so the bar stays clean without it.
    @ViewBuilder
    private var findSharpestControl: some View {
        let controller = deepReview.deepAIReviewController
        if let progress = controller.runProgress {
            ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1)))
                .frame(width: 120)
            Text("Comparing sharpness \(progress.completed) of \(progress.total)")
                .monospacedDigit()
            Button("Cancel", action: viewModel.cancelFindSharpest)
        } else if viewModel.isFindSharpestAvailable {
            if let failure = controller.failureMessage {
                Label("Find Sharpest failed", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .help(failure)
            }
            if hasMultipleSelection {
                Button("Find Sharpest", systemImage: "sparkle.magnifyingglass", action: viewModel.findSharpest)
                    .disabled(!viewModel.canFindSharpest)
                    .help("Compare how sharp the subject is in the selected frames (Shift-Command-S)")
            }
        }
    }

    @ViewBuilder
    private func contextMenu(for file: BrowserFileItem) -> some View {
        Button("Find Similar Images", systemImage: "photo.stack") {
            viewModel.findSimilar(to: file)
        }
        .disabled(!clip.canSearch)
        if selection.selectedFileIDs.contains(file.id), viewModel.isFindSharpestAvailable {
            Button("Find Sharpest", systemImage: "sparkle.magnifyingglass", action: viewModel.findSharpest)
                .disabled(!viewModel.canFindSharpest)
        }
        if selection.selectedFileIDs.contains(file.id), viewModel.canCompare {
            Button("Compare", systemImage: "rectangle.split.2x1", action: viewModel.compareSelected)
        }
        Divider()
        Button("Show in Finder", systemImage: "folder") { viewModel.showInFinder(file) }
        Menu("Open With") {
            ForEach(ExternalApplications.applications(for: file.url)) { application in
                Button {
                    viewModel.open(viewModel.actionFiles(for: file), with: application)
                } label: {
                    Label {
                        Text(application.isDefault ? "\(application.name) (default)" : application.name)
                    } icon: {
                        Image(nsImage: application.icon)
                    }
                }
            }
        }
    }

    private var copyAction: (() -> [NSItemProvider])? {
        let files = selection.selectedFiles
        guard !zoomPresentation.zoomOverlayVisible, !files.isEmpty else { return nil }

        return {
            files.map { NSItemProvider(object: $0.url as NSURL) }
        }
    }

    /// A click next to the thumbnails. With Command or Shift held the user is
    /// still picking photos, so a near miss keeps the selection, as in Finder.
    private func clearSelection() {
        isFocused = true
        guard NSEvent.modifierFlags.isDisjoint(with: [.shift, .command]) else { return }
        selection.clear()
    }

    private func select(_ file: BrowserFileItem) {
        // The keys work on the clicked photo, also after using the sidebar or search field.
        isFocused = true
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.shift) {
            selection.extendFileSelection(to: file)
        } else if modifiers.contains(.command) {
            selection.toggleFileSelection(file)
        } else {
            selection.selectOnlyFile(file)
        }
    }

    private func updateHorizontalThumbnailCount(for width: CGFloat) {
        let availableWidth = max(0, width - (gridPadding * 2))
        let thumbnailCount = Int((availableWidth + gridSpacing) / (thumbnailMinimumWidth + gridSpacing))
        horizontalThumbnailCount = max(1, thumbnailCount)
    }
}

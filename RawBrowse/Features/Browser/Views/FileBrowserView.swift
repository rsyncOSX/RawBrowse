import PhotoEvidenceUI
import SwiftUI

struct FileBrowserView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(CatalogStore.self) private var catalog

    @Environment(SelectionModel.self) private var selection

    @Environment(BrowserContentsModel.self) private var contents

    @Environment(ZoomPresentationState.self) private var zoomPresentation

    @Environment(CLIPFeatureModel.self) private var clip

    @Environment(CompareModel.self) private var compare

    @Environment(SoftFrameCheck.self) private var softFrames

    @Environment(BrowserPresentationState.self) private var presentation

    @Environment(FileBrowserViewModel.self) private var viewModel
    @FocusState private var isSearchFieldFocused: Bool
    @State private var closeUps = CloseUpModel(storage: BrowserCloseUpRegionStore())
    @State private var closeUpRenderer = BrowserCloseUpRenderer()
    /// Close-ups were open before the photo went full screen.
    @State private var reopensCloseUps = false
    private let exports = RAW9ExportQueue.shared

    var body: some View {
        HStack(spacing: 0) {
            browserWorkspace
            if presentation.isCloseUpsPresented, !closeUpsFloat {
                Divider()
                BrowserCloseUpsView(model: closeUps, renderer: closeUpRenderer,
                                    onClose: { presentation.isCloseUpsPresented = false })
            }
        }
        .toolbarVisibility(zoomPresentation.isFullScreen ? .hidden : .automatic, for: .windowToolbar)
        .background {
            PhotoFullScreenReader(isFullScreen: zoomPresentation.isFullScreen) {
                zoomPresentation.isFullScreen = false
            }
        }
        .onChange(of: zoomPresentation.isFullScreen) { _, isFullScreen in
            // Full screen starts with only the photo; C still shows Close-ups.
            if isFullScreen {
                reopensCloseUps = presentation.isCloseUpsPresented
                presentation.isCloseUpsPresented = false
            } else if reopensCloseUps {
                reopensCloseUps = false
                presentation.isCloseUpsPresented = true
            }
        }
        .onChange(of: zoomPresentation.isZoomFocusPointVisible, initial: true) { _, enabled in
            if closeUps.usesAFPoint != enabled {
                closeUps.usesAFPoint = enabled
            }
        }
        .onChange(of: closeUps.usesAFPoint) { _, enabled in
            if zoomPresentation.isZoomFocusPointVisible != enabled {
                zoomPresentation.isZoomFocusPointVisible = enabled
            }
        }
    }

    /// In zoom the close-ups float over the photo, so opening them does not move it.
    /// Beside the grid and Compare they take width of their own.
    private var closeUpsFloat: Bool {
        zoomPresentation.zoomOverlayVisible && !compare.isVisible
    }

    private var browserWorkspace: some View {
        ZStack {
            NavigationSplitView {
                BrowserSidebarView()
            } detail: {
                BrowserGridView()
                    .safeAreaInset(edge: .top, spacing: 0) {
                        ObservationScope {
                            if isSearchFieldFocused || !clip.semanticSearchQuery.isEmpty,
                               let prompt = viewModel.searchIndexPrompt
                            {
                                SearchIndexPromptView(prompt: prompt)
                            }
                        }
                    }
                    .navigationTitle(BrowserNavigationTitle.make(
                        folder: contents.selectedFolder, searchActive: clip.semanticSearchActive,
                        anchorName: clip.similaritySearchAnchorName,
                        resultCount: clip.semanticSearchResults.count, fileCount: contents.files.count,
                    ))
                    .toolbar { toolbarContent }
                    .searchable(text: searchQuery, placement: .toolbar, prompt: Text("Describe an image"))
                    .searchFocused($isSearchFieldFocused)
                    .onSubmit(of: .search) { viewModel.searchByDescription() }
                    .onChange(of: viewModel.searchFieldFocusRequest) { isSearchFieldFocused = true }
            }

            if zoomPresentation.zoomOverlayVisible {
                BrowserZoomOverlayView(closeUps: closeUps, closeUpRenderer: closeUpRenderer,
                                       showsCloseUps: presentation.isCloseUpsPresented && closeUpsFloat,
                                       onCloseCloseUps: { presentation.isCloseUpsPresented = false })
                    .transition(.opacity)
                    .zIndex(10)
            }

            if compare.isVisible {
                CompareView()
                    .transition(.opacity)
                    .zIndex(11)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                FolderAccessFailureView()
                RAW9SaveFailuresView()
                UnavailableCatalogNoticeView()
            }
        }
        .transaction { transaction in
            if reduceMotion {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .sheet(isPresented: Binding(
            get: { presentation.isShortcutSheetPresented },
            set: { presentation.isShortcutSheetPresented = $0 },
        )) {
            KeyboardShortcutsView()
        }
        .clipAbsorptionConfirmation(origin: .browser)
        .onChange(of: clip.pendingIndexAbsorption?.id) { _, pending in
            // The question is asked in the window, not behind the popover.
            if pending != nil {
                presentation.isChecksPresented = false
            }
        }
        .alert("Saved Folders", isPresented: Binding(
            get: { catalog.catalogError != nil },
            set: {
                if !$0 {
                    catalog.catalogError = nil
                }
            },
        )) {
            Button("OK") { catalog.catalogError = nil }
            Button("Retry Loading") { Task { await catalog.loadRememberedCatalogs() } }
        } message: {
            Text(catalog.catalogError ?? "Could not restore saved folders.")
        }
        .alert("Could Not Open", isPresented: Binding(
            get: { viewModel.externalOpenError != nil },
            set: {
                if !$0 {
                    viewModel.externalOpenError = nil
                }
            },
        )) {
            Button("OK") { viewModel.externalOpenError = nil }
        } message: {
            Text(viewModel.externalOpenError ?? "")
        }
        .alert("CLIP Operation Failed", isPresented: clipFailureBinding) {
            Button("OK") {
                clip.clipFeatureError = nil
            }
        } message: {
            Text(clip.clipFeatureError ?? "The CLIP operation could not be completed.")
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Each item reads its own state (selection, exports, scanning), so a
        // selection change no longer rebuilds the whole browser view.
        ToolbarItemGroup {
            ArrangementMenu()
            ObservationScope {
                Button("Close-ups", systemImage: "viewfinder") {
                    presentation.isCloseUpsPresented.toggle()
                }
                .disabled(selection.selectedFiles.isEmpty && closeUps.reference == nil && !presentation.isCloseUpsPresented)
                .help("Inspect manual close-ups, detected faces, and animal landmarks in selected images (C)")
                .accessibilityValue(presentation.isCloseUpsPresented ? "Shown" : "Hidden")
            }
            ObservationScope { ChecksToolbarButton() }
            ObservationScope {
                // Stays while its popover is open, so finishing does not close it.
                if exports.hasContent || presentation.isExportQueuePresented {
                    @Bindable var presentation = presentation
                    Button("Exports (\(exports.outstandingCount))", systemImage: exports.failures.isEmpty ? "square.and.arrow.up" : "exclamationmark.triangle") {
                        presentation.isExportQueuePresented = true
                    }
                    .help(exports.failures.isEmpty ? "Show the export queue" : "Some exports failed")
                    .popover(isPresented: $presentation.isExportQueuePresented) { RAW9ExportQueueView(queue: exports) }
                }
            }
            ObservationScope {
                if contents.isScanning || contents.isCreatingThumbnails {
                    ProgressView().controlSize(.small)
                }
            }
        }
        // Last, next to the search field, so items that come and go do not move them.
        // Shown for the whole folder, not per photo.
        if softFrames.hasMarks, !clip.isShowingSemanticResults {
            ToolbarItem { SoftFrameStatusView() }
            ToolbarItem { SoftFrameHighlightMenu() }
        }
    }

    /// The text-search query; clearing the field returns to the folder.
    private var searchQuery: Binding<String> {
        Binding {
            clip.semanticSearchQuery
        } set: { query in
            clip.semanticSearchQuery = query
            if query.isEmpty, clip.isShowingSemanticResults, !clip.isShowingSimilarityResults {
                clip.clearSemanticSearchResults()
            }
        }
    }

    private var clipFailureBinding: Binding<Bool> {
        Binding {
            clip.clipFeatureError != nil
        } set: { isPresented in
            if !isPresented {
                clip.clipFeatureError = nil
            }
        }
    }
}

/// Passing message that a saved catalog could not be opened. It needs no
/// answer; saved catalogs are managed in Settings › Catalogs.
private struct UnavailableCatalogNoticeView: View {
    @Environment(CatalogStore.self) private var catalog

    var body: some View {
        if let notice = catalog.unavailableCatalogNotice {
            Label(notice, systemImage: "externaldrive.badge.xmark")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.bar)
                .task(id: notice) {
                    AccessibilityNotification.Announcement(notice).post()
                    try? await Task.sleep(for: .seconds(6))
                    guard !Task.isCancelled else { return }
                    withAnimation { catalog.unavailableCatalogNotice = nil }
                }
        }
    }
}

private struct RAW9SaveFailuresView: View {
    @Environment(RAW9EditingSession.self) private var raw9

    var body: some View {
        if !raw9.failedSaves.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(raw9.failedSaves.keys.sorted(by: { $0.path < $1.path }), id: \.self) { url in
                    HStack {
                        Label("Unsaved adjustments: \(url.path)", systemImage: "exclamationmark.triangle")
                            .lineLimit(2)
                            .help(raw9.failedSaves[url] ?? "")
                        Spacer()
                        Button("Retry Save") { raw9.retrySave(for: url) }
                    }
                }
            }
            .padding(12)
            .background(.bar)
        }
    }
}

private struct FolderAccessFailureView: View {
    @Environment(FileBrowserViewModel.self) private var viewModel

    var body: some View {
        if let failure = viewModel.folderAccessFailure {
            VStack(alignment: .leading, spacing: 8) {
                Label(failure.message, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Retry") { viewModel.retryFolderAccess() }
                    Button("Grant Access Again…") {
                        viewModel.dismissFolderAccessFailure()
                        viewModel.requestAccess(to: failure.folder)
                    }
                    Button("Dismiss") { viewModel.dismissFolderAccessFailure() }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
    }
}

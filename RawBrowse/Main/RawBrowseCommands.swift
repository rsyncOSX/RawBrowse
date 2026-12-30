import SwiftUI

struct RawBrowseCommands: Commands {
    let viewModel: FileBrowserViewModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    private var presentation: BrowserPresentationState {
        viewModel.browserPresentation
    }

    var body: some Commands {
        CommandMenu("Workspace") {
            Button("Refresh Folder", systemImage: "arrow.clockwise") { viewModel.refreshSelectedFolder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!viewModel.canRefreshSelectedFolder)
            Divider()
            Button("Preview  (Space)", systemImage: "arrow.up.left.and.arrow.down.right") { viewModel.togglePreview() }
                .disabled(viewModel.selection.selectedFile == nil || viewModel.zoom.presentation.zoomOverlayVisible)
            Button("Full-Screen Photo  (Return)", systemImage: "arrow.up.backward.and.arrow.down.forward.rectangle") {
                viewModel.toggleFullScreenPhoto()
            }
            .disabled(viewModel.selection.selectedFile == nil || viewModel.compare.isVisible)
            Button(presentation.isCloseUpsPresented ? "Hide Close-ups  (C)" : "Show Close-ups  (C)", systemImage: "viewfinder") {
                viewModel.toggleCloseUps()
            }
            .disabled(viewModel.selection.selectedFiles.isEmpty && !presentation.isCloseUpsPresented)
            Button("Compare Selected", systemImage: "rectangle.split.2x1") { viewModel.compareSelected() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!viewModel.canCompare)
            Button("Show in Finder", systemImage: "folder") { viewModel.showInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(viewModel.selection.selectedFile == nil)
            Divider()
            Button("Show Exports", systemImage: "square.and.arrow.up") {
                openWindow(id: "main-window")
                presentation.isExportQueuePresented = true
            }
            .disabled(!RAW9ExportQueue.shared.hasContent)
            Button("Manage Favorites and Folder Access…", systemImage: "folder.badge.gearshape") {
                showSettings(.catalogs)
            }
            Divider()
            Button("Image Browser") { openWindow(id: "main-window") }
                .keyboardShortcut("1", modifiers: .command)
        }
        CommandMenu("AI") {
            Button("Search by Description…", systemImage: "magnifyingglass") { viewModel.focusSearchField() }
                .keyboardShortcut("f", modifiers: .command)
            Button("Find Similar Images", systemImage: "photo.stack") { viewModel.findSimilar() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(!viewModel.canFindSimilar)
            Divider()
            Button("Find Sharpest", systemImage: "sparkle.magnifyingglass") { viewModel.findSharpest() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!viewModel.canFindSharpest)
            Button("Check for Soft Frames", systemImage: "circle.dotted") {
                openWindow(id: "main-window")
                presentation.isChecksPresented = true
                viewModel.softFrames.start()
            }
            .disabled(viewModel.softFrames.files.isEmpty || viewModel.softFrames.isRunning)
            Button("Next Possibly Soft Frame  (V)", systemImage: "forward") { viewModel.selectNextPossiblySoft() }
                .disabled(viewModel.softFrames.marks.isEmpty)
            Divider()
            if viewModel.clip.isIndexing {
                Button("Cancel Indexing", systemImage: "stop.circle") { viewModel.clip.cancelIndexing() }
                    .disabled(viewModel.clip.isCancellingIndex)
            } else {
                let action = viewModel.clipIndexAction
                Button(action?.title ?? String(localized: "Update Index"), systemImage: "square.stack.3d.up") {
                    if let action {
                        openWindow(id: "main-window")
                        viewModel.performIndexAction(action)
                    }
                }
                .disabled(action == nil || !viewModel.clip.canIndexSelectedFolder)
            }
            Button("Show Index Status", systemImage: "info.circle") {
                openWindow(id: "main-window")
                presentation.isChecksPresented = true
            }
            Button("Manage Indexes…", systemImage: "gearshape") { showSettings(.clipIndexes) }
        }
        CommandGroup(before: .sidebar) {
            viewMenuItems
            Divider()
        }
        CommandGroup(before: .help) {
            Button("Keyboard Shortcuts") {
                openWindow(id: "main-window")
                presentation.isShortcutSheetPresented = true
            }
            .keyboardShortcut("/", modifiers: .command)
        }
        CommandGroup(replacing: .appInfo) {
            Button("About RawBrowse") {
                openWindow(id: "about-window")
            }
        }
    }

    /// Sorting, filtering and everything Zoom can show. The bare keys are handled
    /// by the views, so they are named in the titles: as menu key equivalents
    /// they would take letters typed in the search field.
    @ViewBuilder
    private var viewMenuItems: some View {
        @Bindable var arrangement = viewModel.arrangement
        let zoom = viewModel.zoom.presentation
        let isZoomUnavailable = !zoom.zoomOverlayVisible || viewModel.compare.isVisible

        Menu("Sort and Filter") {
            Picker("Sort By", selection: $arrangement.sortKey) {
                Text("Name").tag(BrowserSortKey.name)
                Text("Capture Time").tag(BrowserSortKey.captureTime)
            }
            Picker("Order", selection: $arrangement.isDescending) {
                Text("Ascending").tag(false)
                Text("Descending").tag(true)
            }
            Picker("Rating", selection: $arrangement.minimumRating) {
                Text("All Ratings").tag(0)
                ForEach(1 ... 5, id: \.self) { stars in
                    Text(stars == 5 ? "★★★★★" : "\(String(repeating: "★", count: stars)) and up").tag(stars)
                }
            }
            Toggle("Hide Rejected", isOn: $arrangement.hidesRejects)
        }
        .disabled(viewModel.clip.isShowingSemanticResults)
        Divider()
        Group {
            Button("Camera JPG  (J)") { zoom.request(.selectJPG) }
            Button("Developed RAW  (R)") { zoom.request(.selectRAW) }
            Button("Unedited RAW  (\\)") { zoom.request(.toggleUneditedRAW) }
            Divider()
            Button("Zoom to Fit  (0)") { zoom.request(.fit) }
            Button("Magnify  (+)") { zoom.request(.zoomIn) }
            Button("Reduce  (−)") { zoom.request(.zoomOut) }
            Divider()
            Button("Info and Histogram  (E)") { zoom.request(.toggleMetadata) }
            Button("Focus Point  (A)") { zoom.request(.toggleFocusPoints) }
            Button("Subject Outline  (S)") { zoom.request(.toggleSubjectOutline) }
            Button(zoom.isImageOnlyPreview ? "Show Controls  (H)" : "Hide Controls  (H)") { zoom.request(.toggleControls) }
            Button("Close Photo  (Esc)") { zoom.request(.escape) }
        }
        .disabled(isZoomUnavailable)
    }

    private func showSettings(_ tab: SettingsTab) {
        presentation.settingsTab = tab
        openSettings()
    }
}

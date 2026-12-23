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
            Button("Preview", systemImage: "arrow.up.left.and.arrow.down.right") { viewModel.togglePreview() }
                .disabled(viewModel.selection.selectedFile == nil)
            Button(presentation.isCloseUpsPresented ? "Hide Close-ups" : "Show Close-ups", systemImage: "viewfinder") {
                presentation.isCloseUpsPresented.toggle()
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
                presentation.isSoftFramesPopoverPresented = true
                viewModel.softFrames.start()
            }
            .disabled(viewModel.softFrames.files.count < 2 || viewModel.softFrames.isRunning)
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
                presentation.isIndexPopoverPresented = true
            }
            Button("Manage Indexes…", systemImage: "gearshape") { showSettings(.clipIndexes) }
        }
        CommandGroup(replacing: .appInfo) {
            Button("About RawBrowse") {
                openWindow(id: "about-window")
            }
        }
    }

    private func showSettings(_ tab: SettingsTab) {
        presentation.settingsTab = tab
        openSettings()
    }
}

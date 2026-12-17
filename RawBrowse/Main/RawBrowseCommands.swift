import SwiftUI

struct RawBrowseCommands: Commands {
    let viewModel: FileBrowserViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Workspace") {
            Button("Refresh Folder", systemImage: "arrow.clockwise") { viewModel.refreshSelectedFolder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!viewModel.canRefreshSelectedFolder)
            Divider()
            Button("Compare Selected", systemImage: "rectangle.split.2x1") { viewModel.compareSelected() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!viewModel.canCompare)
            Button("Show in Finder", systemImage: "folder") { viewModel.showInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(viewModel.selection.selectedFile == nil)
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
        }
        CommandGroup(replacing: .appInfo) {
            Button("About RawBrowse") {
                openWindow(id: "about-window")
            }
        }
    }
}

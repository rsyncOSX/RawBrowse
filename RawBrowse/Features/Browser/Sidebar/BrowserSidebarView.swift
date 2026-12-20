import AppKit
import SwiftUI

struct BrowserSidebarView: View {
    @Environment(SidebarPresentationModel.self) private var sidebar

    @Environment(BrowserContentsModel.self) private var contents

    @Environment(CatalogStore.self) private var catalog

    @Environment(FileBrowserViewModel.self) private var viewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        List(selection: selectedFolderBinding) {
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
            Task { await catalog.restoreUnavailableCatalogs() }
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

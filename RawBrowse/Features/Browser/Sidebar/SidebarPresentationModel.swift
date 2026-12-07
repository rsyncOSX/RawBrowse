import Foundation
import Observation

/// One visible line in the sidebar. A folder can appear twice, under
/// Favorites and inside a location, so rows are identified per section.
struct SidebarRow: Identifiable, Equatable {
    enum Section: Equatable {
        case favorites
        case locations
    }

    let section: Section
    let folder: BrowserFolderItem
    let depth: Int
    /// Set on the top row of a location (Home or a disk).
    let location: SidebarLocation?

    var id: String {
        "\(section):\(folder.id.path)"
    }
}

@Observable @MainActor
final class SidebarPresentationModel {
    let catalog: CatalogStore
    private(set) var favoriteRows: [SidebarRow] = []
    private(set) var locationRows: [SidebarRow] = []
    /// Folders in display order, for keyboard navigation.
    private(set) var visibleSidebarFolders: [BrowserFolderItem] = []
    /// Depth of a folder's first visible row.
    private(set) var depthByID: [BrowserFolderItem.ID: Int] = [:]
    /// Called when a locked location is opened; the owner asks for access.
    @ObservationIgnored var accessRequired: (@MainActor (BrowserFolderItem) -> Void)?
    var expandedFolderIDs: Set<BrowserFolderItem.ID> = [] {
        didSet { rebuildVisibleFolders() }
    }

    init(catalog: CatalogStore) {
        self.catalog = catalog
    }

    func hierarchyDidChange() {
        let known = Set(catalog.rootFolders.map(\.id) + catalog.locations.map(\.url)
            + catalog.folderChildren.values.flatMap { $0.map(\.id) })
        let expanded = expandedFolderIDs.intersection(known)
        if expanded != expandedFolderIDs {
            expandedFolderIDs = expanded
        } else {
            rebuildVisibleFolders()
        }
    }

    func isFolderExpanded(_ folder: BrowserFolderItem) -> Bool {
        expandedFolderIDs.contains(folder.id)
    }

    func setFolder(_ folder: BrowserFolderItem, expanded: Bool) {
        if expanded, catalog.location(for: folder) != nil, !catalog.isAccessible(folder.url) {
            accessRequired?(folder)
        } else if expanded {
            expandedFolderIDs.insert(folder.id)
            catalog.loadChildrenIfNeeded(for: folder)
        } else {
            expandedFolderIDs.remove(folder.id)
        }
    }

    private func rebuildVisibleFolders() {
        func rows(
            for folder: BrowserFolderItem,
            in section: SidebarRow.Section,
            location: SidebarLocation? = nil,
            depth: Int = 0,
        ) -> [SidebarRow] {
            var result = [SidebarRow(section: section, folder: folder, depth: depth, location: location)]
            guard isFolderExpanded(folder) else { return result }
            for child in catalog.children(of: folder) {
                result += rows(for: child, in: section, depth: depth + 1)
            }
            return result
        }

        favoriteRows = catalog.favoriteFolders.flatMap { rows(for: $0, in: .favorites) }
        locationRows = catalog.locations.flatMap {
            rows(for: catalog.folder(for: $0), in: .locations, location: $0)
        }
        let all = favoriteRows + locationRows
        var depths: [BrowserFolderItem.ID: Int] = [:]
        for row in all where depths[row.folder.id] == nil {
            depths[row.folder.id] = row.depth
        }
        visibleSidebarFolders = all.map(\.folder)
        depthByID = depths
    }

    @discardableResult
    func destination(by offset: Int, selectedFolder: BrowserFolderItem?, enabled: Bool) -> BrowserFolderItem? {
        guard enabled, offset != 0 else { return nil }

        let folders = visibleSidebarFolders
        guard !folders.isEmpty else { return nil }

        let destinationIndex: Int = if let selectedFolder,
                                       let selectedIndex = folders.firstIndex(where: { $0.id == selectedFolder.id })
        {
            selectedIndex + offset
        } else {
            offset > 0 ? folders.startIndex : folders.index(before: folders.endIndex)
        }

        guard folders.indices.contains(destinationIndex) else { return nil }
        return folders[destinationIndex]
    }

    @discardableResult
    func expandSelectedSidebarFolder(_ selectedFolder: BrowserFolderItem?, enabled: Bool) -> Bool {
        guard enabled,
              let selectedFolder,
              !isFolderExpanded(selectedFolder),
              !catalog.hasLoadedChildren(for: selectedFolder) || !catalog.children(of: selectedFolder).isEmpty
        else { return false }

        setFolder(selectedFolder, expanded: true)
        return true
    }

    @discardableResult
    func collapseSelectedSidebarFolder(_ selectedFolder: BrowserFolderItem?, enabled: Bool) -> Bool {
        guard enabled,
              let selectedFolder,
              isFolderExpanded(selectedFolder)
        else { return false }

        setFolder(selectedFolder, expanded: false)
        return true
    }
}

import Foundation

/// One row in Settings › CLIP Indexes.
nonisolated struct CLIPIndexListEntry: Equatable, Identifiable, Sendable {
    let url: URL
    /// Path from its top-level catalog, such as "Photos › 2026 › Birds".
    let displayPath: String
    /// False for the suggested target of a folder that nothing covers yet.
    let hasIndex: Bool
    /// The index serving the folder selected in the browser.
    let coversSelection: Bool

    var id: URL {
        url
    }
}

nonisolated enum CLIPIndexList {
    /// Indexes found in the loaded folder tree, sorted by path. When nothing
    /// covers the selected folder, `suggestedTarget` (its top-level catalog) is
    /// added so an index can be created from Settings.
    static func entries(
        indexedFolders: Set<URL>,
        roots: [URL],
        coveringIndex: URL?,
        suggestedTarget: URL?,
    ) -> [CLIPIndexListEntry] {
        let roots = roots.map(\.standardizedFileURL)
        let covering = coveringIndex?.standardizedFileURL
        var folders = Set(indexedFolders.map(\.standardizedFileURL))
        let suggested = suggestedTarget?.standardizedFileURL
        if covering == nil, let suggested {
            folders.insert(suggested)
        }
        return folders
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            .map { folder in
                CLIPIndexListEntry(
                    url: folder,
                    displayPath: SidebarIndexState.displayPath(of: folder, root: outermostRoot(of: folder, in: roots)),
                    hasIndex: indexedFolders.contains { $0.standardizedFileURL == folder },
                    coversSelection: folder == covering,
                )
            }
    }

    /// The row chosen by default: the index serving the selection, else the
    /// suggested target, else the first row.
    static func defaultSelection(in entries: [CLIPIndexListEntry]) -> URL? {
        (entries.first(where: \.coversSelection) ?? entries.first(where: { !$0.hasIndex }) ?? entries.first)?.url
    }

    private static func outermostRoot(of folder: URL, in roots: [URL]) -> URL? {
        roots
            .filter { folder.isEqualOrDescendant(of: $0) }
            .min { $0.pathComponents.count < $1.pathComponents.count }
    }
}

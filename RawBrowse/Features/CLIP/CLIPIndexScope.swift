import Foundation

/// Which CLIP index covers a folder. An index stored in a folder's `.clipbench`
/// directory covers that folder and every folder below it.
nonisolated enum CLIPIndexScope {
    /// The nearest folder at or above `folder`, and not above `root`, that holds
    /// an index; nil when nothing covers `folder`. A `folder` outside `root` is
    /// only checked itself.
    static func owner(
        of folder: URL,
        root: URL?,
        hasIndex: (URL) -> Bool = CLIPIndexPaths.containsIndex(in:),
    ) -> URL? {
        let folder = folder.cachedStandardizedFileURL
        guard let root = root?.cachedStandardizedFileURL, folder.isEqualOrDescendant(of: root) else {
            return hasIndex(folder) ? folder : nil
        }
        var current = folder
        while true {
            if hasIndex(current) {
                return current
            }
            guard current != root else { return nil }
            let parent = current.deletingLastPathComponent().cachedStandardizedFileURL
            guard parent != current, parent.isEqualOrDescendant(of: root) else { return nil }
            current = parent
        }
    }

    /// Folders strictly below `directory` that hold their own index, sorted by
    /// path. These are the indexes absorbed when `directory` is indexed.
    static func nestedIndexDirectories(
        under directory: URL,
        hasIndex: (URL) -> Bool = CLIPIndexPaths.containsIndex(in:),
    ) throws -> [URL] {
        let directory = directory.standardizedFileURL
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
        ) else {
            throw CLIPFeatureError.cannotReadDirectory(directory.path)
        }
        var found: [URL] = []
        for case let url as URL in enumerator {
            guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { continue }
            let folder = url.standardizedFileURL
            if folder != directory, hasIndex(folder) {
                found.append(folder)
            }
        }
        return found.sorted { $0.path < $1.path }
    }
}

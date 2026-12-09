import Foundation
import Synchronization

extension URL {
    /// `standardizedFileURL`, remembered for folders.
    ///
    /// Foundation rebuilds a standardized file URL with `fileURLWithPath:`,
    /// which calls `stat` to learn whether the path is a directory (and so
    /// whether the URL ends in "/"). Sidebar rows and catalog lookups
    /// standardize the same folder URLs on every SwiftUI update, which put
    /// thousands of `stat` calls on the main thread.
    ///
    /// Only directory results are cached. A file or a missing path is
    /// standardized again each time, because a missing path may later become a
    /// folder and its standardized form would then change.
    nonisolated var cachedStandardizedFileURL: URL {
        guard isFileURL else { return standardizedFileURL }
        if let cached = StandardizedFolderURLCache.lookup(self) {
            return cached
        }
        let standardized = standardizedFileURL
        if standardized.hasDirectoryPath {
            StandardizedFolderURLCache.store(standardized, for: self)
        }
        return standardized
    }
}

private nonisolated enum StandardizedFolderURLCache {
    /// Far more folders than a sidebar shows; cleared when reached.
    static let limit = 8192
    static let entries = Mutex<[URL: URL]>([:])

    static func lookup(_ url: URL) -> URL? {
        entries.withLock { $0[url] }
    }

    static func store(_ standardized: URL, for url: URL) {
        entries.withLock { entries in
            if entries.count >= limit {
                entries.removeAll(keepingCapacity: true)
            }
            entries[url] = standardized
            entries[standardized] = standardized
        }
    }
}

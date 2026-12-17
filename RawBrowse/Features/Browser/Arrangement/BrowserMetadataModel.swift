import Foundation
import Observation

/// Capture times and ratings for the files of the open folder.
@Observable @MainActor
final class BrowserMetadataModel {
    private(set) var metadata: [URL: BrowserFileMetadata] = [:]
    private(set) var isLoading = false
    /// The folder whose files have all been read. Sorting and filtering wait
    /// for this, so thumbnails do not move while files are still being read.
    private(set) var completedFolder: URL?

    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private let runner = LatestTaskRunner()
    @ObservationIgnored private let read: @Sendable (URL) async -> BrowserFileMetadata
    /// Runs when all files of the folder have been read.
    @ObservationIgnored var finished: (@MainActor () -> Void)?

    init(read: @escaping @Sendable (URL) async -> BrowserFileMetadata = {
        await BrowserFileMetadataReader.shared.metadata(for: $0)
    }) {
        self.read = read
    }

    /// Reads every file, a few at a time. For the folder already shown, the
    /// known values stay in use until the new ones are complete.
    @discardableResult
    func load(_ urls: [URL], in folder: URL, access: CatalogAccessLease?) -> Task<Void, Never> {
        if self.folder != folder {
            clear()
            self.folder = folder
        }
        isLoading = true
        return runner.start { [self] token in
            defer { withExtendedLifetime(access) {} }
            var loaded: [URL: BrowserFileMetadata] = [:]
            loaded.reserveCapacity(urls.count)
            await withTaskGroup(of: (URL, BrowserFileMetadata).self) { group in
                var pending = urls.makeIterator()
                for _ in 0 ..< 4 {
                    guard let url = pending.next() else { break }
                    group.addTask { [read] in await (url, read(url)) }
                }
                while let (url, value) = await group.next() {
                    loaded[url] = value
                    guard !Task.isCancelled, let next = pending.next() else { continue }
                    group.addTask { [read] in await (next, read(next)) }
                }
            }
            guard !Task.isCancelled, runner.isCurrent(token) else { return }
            metadata = loaded
            completedFolder = folder
            isLoading = false
            finished?()
        }
    }

    func clear() {
        runner.cancel()
        folder = nil
        completedFolder = nil
        isLoading = false
        metadata = [:]
    }
}

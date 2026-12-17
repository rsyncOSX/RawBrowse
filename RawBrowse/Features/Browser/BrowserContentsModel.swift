import Foundation
import Observation

@Observable @MainActor
final class BrowserContentsModel {
    var selectedFolder: BrowserFolderItem?
    var files: [BrowserFileItem] = [] {
        didSet { filesChanged?() }
    }

    private(set) var isScanning = false
    private(set) var scanError: String?
    var isCreatingThumbnails = false
    var isSidebarSelectionEnabled: Bool {
        !isCreatingThumbnails
    }

    @ObservationIgnored private let scanRunner = LatestTaskRunner()
    @ObservationIgnored private let discover: @MainActor (URL) async throws -> ([BrowserFolderItem], [BrowserFileItem])
    @ObservationIgnored var filesChanged: (@MainActor () -> Void)?
    @ObservationIgnored var childrenDiscovered: (@MainActor (BrowserFolderItem, [BrowserFolderItem]) -> Void)?
    @ObservationIgnored var scanFinished: (@MainActor () -> Void)?
    /// Subfolders found after a change on disk.
    @ObservationIgnored var childrenUpdated: (@MainActor (BrowserFolderItem, [BrowserFolderItem]) -> Void)?
    /// Runs after the file list changed because of a change on disk.
    @ObservationIgnored var filesUpdatedFromDisk: (@MainActor () -> Void)?
    /// Runs after every change on disk, also when only a sidecar changed.
    @ObservationIgnored var diskChangeApplied: (@MainActor () -> Void)?
    @ObservationIgnored private let updateRunner = LatestTaskRunner()
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var pendingChange = FolderChange()
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private let watch: Watch

    typealias Watch = @MainActor (URL, CatalogAccessLease?, @escaping @MainActor (FolderChange) -> Void) -> FolderWatcher?

    init(discover: @escaping @MainActor (URL) async throws -> ([BrowserFolderItem], [BrowserFileItem]) = { url in
        async let folders = BrowserImageLoader.shared.discoverFolders(at: url)
        async let files = BrowserImageLoader.shared.discoverSupportedFiles(at: url)
        return try await (folders, files)
    }, watch: @escaping Watch = { FolderWatcher(url: $0, access: $1, onChange: $2) }) {
        self.discover = discover
        self.watch = watch
    }

    @discardableResult
    func scan(_ folder: BrowserFolderItem, access: CatalogAccessLease?) -> Task<Void, Never> {
        stopWatching()
        selectedFolder = folder
        scanError = nil
        files = []
        isCreatingThumbnails = false
        isScanning = true
        // Watch before listing, so a change during the scan is not missed.
        watcher = watch(folder.url, access) { [weak self] change in
            self?.applyDiskChange(change, access: access)
        }
        let task = scanRunner.start { [self] token in
            defer { withExtendedLifetime(access) {} }
            defer {
                if scanRunner.isCurrent(token) {
                    isScanning = false
                }
            }
            do {
                let diagnostic = BrowserPerformance.begin("scan.discoveryAndPublication", folder.url)
                defer { diagnostic?.end(Task.isCancelled ? "cancelled" : "finished") }
                let (children, discoveredFiles) = try await discover(folder.url)
                guard !Task.isCancelled, scanRunner.isCurrent(token) else { return }
                childrenDiscovered?(folder, children)
                let publication = BrowserPerformance.begin("scan.publishFileList", folder.url)
                files = discoveredFiles
                publication?.end()
                scanFinished?()
            } catch {
                guard !Task.isCancelled, scanRunner.isCurrent(token) else { return }
                scanError = "Could not read \(folder.url.path): \(error.localizedDescription)"
            }
        }
        scanTask = task
        return task
    }

    /// Lists the folder again after a change on disk, keeping the identity of
    /// files that remain so selection and scroll position survive. Changes that
    /// arrive while listing are handled in one further pass.
    @discardableResult
    func applyDiskChange(_ change: FolderChange, access: CatalogAccessLease?) -> Task<Void, Never>? {
        guard let folder = selectedFolder else { return nil }
        pendingChange.formUnion(change)
        if let updateTask {
            return updateTask
        }
        let task = updateRunner.start { [self] token in
            defer { withExtendedLifetime(access) {} }
            defer {
                if updateRunner.isCurrent(token) {
                    updateTask = nil
                }
            }
            await scanTask?.value
            while !Task.isCancelled, updateRunner.isCurrent(token), !pendingChange.isEmpty {
                let change = pendingChange
                pendingChange = FolderChange()
                do {
                    let (children, discovered) = try await discover(folder.url)
                    guard !Task.isCancelled, updateRunner.isCurrent(token) else { return }
                    scanError = nil
                    childrenUpdated?(folder, children)
                    publish(discovered, after: change)
                    diskChangeApplied?()
                } catch {
                    guard !Task.isCancelled, updateRunner.isCurrent(token) else { return }
                    scanError = "Could not read \(folder.url.path): \(error.localizedDescription)"
                    publish([], after: change)
                }
            }
        }
        updateTask = task
        return task
    }

    private func publish(_ discovered: [BrowserFileItem], after change: FolderChange) {
        let previous = files
        let known = Dictionary(previous.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let updated = discovered.map { file in
            guard let existing = known[file.name] else { return file }
            return change.affectsEverything || change.names.contains(file.name) ? existing.revised() : existing
        }
        guard updated != previous else { return }
        files = updated
        filesUpdatedFromDisk?()
    }

    private func stopWatching() {
        watcher = nil
        updateRunner.cancel()
        updateTask = nil
        pendingChange = FolderChange()
    }

    func clear() {
        stopWatching()
        scanRunner.cancel()
        scanError = nil
        isScanning = false
        isCreatingThumbnails = false
        selectedFolder = nil
        files = []
    }
}

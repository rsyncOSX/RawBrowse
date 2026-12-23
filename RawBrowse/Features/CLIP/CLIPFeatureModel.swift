import CoreAICLIPBackend
import Foundation
import Observation

/// Where an indexing request came from, so only that view asks for confirmation.
enum CLIPIndexingOrigin: Equatable, Sendable {
    case browser
    case settings
}

/// Indexing that waits for the user to confirm that indexes in subfolders of
/// `directory` are absorbed and moved to the Trash.
struct CLIPPendingIndexAbsorption: Equatable, Identifiable, Sendable {
    let directory: URL
    let nestedDirectories: [URL]
    let origin: CLIPIndexingOrigin

    var id: URL {
        directory
    }

    /// Nested folders named relative to `directory`, such as "2026/Birds";
    /// at most `limit`, then "and N more".
    func nestedFolderList(limit: Int = 3) -> String {
        let base = directory.standardizedFileURL.pathComponents.count
        let names = nestedDirectories.map {
            $0.standardizedFileURL.pathComponents.dropFirst(base).joined(separator: "/")
        }
        let shown = names.prefix(limit).joined(separator: ", ")
        let hidden = names.count - min(limit, names.count)
        return hidden > 0 ? "\(shown) and \(hidden) more" : shown
    }
}

@Observable @MainActor
final class CLIPFeatureModel {
    let settingsModel: SettingsModel
    /// Folder whose index serves search: the nearest indexed folder at or above
    /// the selected folder (see `CLIPIndexScope`), or nil when nothing covers it.
    private(set) var indexDirectoryURL: URL?
    /// Folder shown in the browser.
    private(set) var selectedFolderURL: URL?
    /// Outermost granted folder containing the selected folder; the search for
    /// a covering index stops here.
    private(set) var selectedRootURL: URL?
    /// Folder suggested for a new index when nothing covers the selection: its
    /// outermost favorite, or the folder itself inside Home or a disk.
    private(set) var suggestedIndexRootURL: URL?
    /// Validated index status per index directory, for sidebar rows.
    private(set) var indexStatuses: [URL: CLIPIndexStatus] = [:]
    /// Whether a folder holds its own index. Replaceable in tests.
    @ObservationIgnored var folderHasIndex: (URL) -> Bool = CLIPIndexPaths.containsIndex(in:)
    /// Finds indexes below a folder. Runs off the main actor; replaceable in tests.
    @ObservationIgnored var findNestedIndexes: @Sendable (URL) throws -> [URL] = {
        try CLIPIndexScope.nestedIndexDirectories(under: $0)
    }

    /// Removes an absorbed `.clipbench` folder. Replaceable in tests.
    @ObservationIgnored var removeIndexFolder: (URL) throws -> Void = CLIPFeatureModel.moveIndexFolderToTrash
    /// Indexing waiting for confirmation because nested indexes would be absorbed.
    private(set) var pendingIndexAbsorption: CLIPPendingIndexAbsorption?
    /// True while looking for nested indexes before indexing starts.
    private(set) var isPreparingIndexing = false
    @ObservationIgnored private var nestedIndexLookupTask: Task<Void, Never>?
    var catalogURLs: [URL] = []
    @ObservationIgnored var displayedFilesChanged: (@MainActor () -> Void)?
    @ObservationIgnored var indexPresenceChanged: (@MainActor (URL, Bool) -> Void)?
    var clipModelStatus: CLIPModelStatus = .notConfigured
    var clipIndexStatus: CLIPIndexStatus = .noFolderSelected
    private(set) var isIndexing = false
    private(set) var isCancellingIndex = false
    var indexingProgress: CLIPIndexingProgress?
    private(set) var indexingDirectoryURL: URL?
    /// Share of images indexed so far; zero while images are being discovered.
    var indexingFraction: Double {
        guard let progress = indexingProgress, progress.total > 0 else { return 0 }
        return min(Double(progress.completed) / Double(progress.total), 1)
    }

    private var indexSummaries: [URL: CLIPIndexSummary] = [:]
    var lastIndexSummary: CLIPIndexSummary? {
        defaultIndexingDirectoryURL.flatMap { indexSummaries[$0] }
    }

    var semanticSearchQuery = ""
    var semanticSearchResults: [CLIPSearchResult] = []
    var semanticSearchActive = false
    var similaritySearchAnchorName: String?
    var isSearching = false
    var hasCompatibleCLIPIndex = false
    var clipFeatureError: String?
    private var isRuntimeSuspended = false
    @ObservationIgnored private var runtimeTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var activeCLIPModelURL: URL?
    @ObservationIgnored private let clipModelManager = CLIPModelManager()
    @ObservationIgnored private var clipProvider: CoreAICLIPProvider?
    @ObservationIgnored private var clipEngine: CLIPSearchEngine?
    @ObservationIgnored private var modelValidationTask: Task<Void, Never>?
    @ObservationIgnored private var indexingTask: Task<Void, Never>?
    @ObservationIgnored private var indexValidationTask: Task<Void, Never>?
    @ObservationIgnored private var catalogCLIPIndexes: [URL: (engine: CLIPSearchEngine, status: CLIPIndexStatus)] = [:] {
        didSet { indexStatuses = catalogCLIPIndexes.mapValues(\.status) }
    }

    @ObservationIgnored private var catalogIndexValidationTasks: [URL: Task<Void, Never>] = [:]
    @ObservationIgnored private let searchRunner = LatestTaskRunner()
    private(set) var semanticFiles: [BrowserFileItem] = []
    @ObservationIgnored private var indexingID = UUID()
    @ObservationIgnored private var indexValidationID = UUID()
    var isShowingSemanticResults: Bool {
        semanticSearchActive
    }

    var isShowingSimilarityResults: Bool {
        similaritySearchAnchorName != nil
    }

    var activeCLIPModelName: String {
        guard case let .available(_, _, modelName) = clipModelStatus else {
            return settingsModel.values.selectedCLIPModel.displayName
        }
        return modelName
    }

    var semanticSearchLimit: Int {
        settingsModel.values.semanticSearchLimit
    }

    /// Folder that "Index" acts on: the index covering the selected folder, or
    /// the suggested folder when nothing covers it.
    var defaultIndexingDirectoryURL: URL? {
        indexDirectoryURL ?? suggestedIndexRootURL
    }

    /// Validated status of the index stored in `directory`, if checked.
    func indexStatus(for directory: URL) -> CLIPIndexStatus? {
        indexStatuses[directory.cachedStandardizedFileURL]
    }

    /// Indexing waits while the soft-frame check uses the Mac's memory for SAM 3.
    @ObservationIgnored var isBlockedByOtherAIWork: @MainActor () -> Bool = { false }

    var canIndexSelectedFolder: Bool {
        defaultIndexingDirectoryURL != nil && canStartIndexing
    }

    /// Whether an index can be built now for any folder.
    var canStartIndexing: Bool {
        !isRuntimeSuspended
            && !isBlockedByOtherAIWork()
            && clipProvider != nil
            && !isIndexing
            && !isPreparingIndexing
            && !isSearching
    }

    var canSearch: Bool {
        !isRuntimeSuspended && hasCompatibleCLIPIndex
            && clipEngine != nil
            && !isIndexing
            && !isSearching
    }

    /// Why text and similarity search can't run right now; nil when they can.
    var searchUnavailableReason: String? {
        if canSearch {
            return nil
        }
        if isSearching {
            return "A search is already running."
        }
        if isIndexing {
            return "Wait for indexing to finish before searching."
        }
        switch clipModelStatus {
        case .notConfigured:
            return "Choose and verify a CLIP model in Settings → AI."

        case .missing:
            return "The selected CLIP model is missing. Choose a model in Settings → AI."

        case .invalid:
            return "The selected CLIP model could not be verified. Check Settings → AI."

        case .checking:
            return "Checking the CLIP model…"

        case .available:
            break
        }
        switch clipIndexStatus {
        case .noFolderSelected:
            return "Select a folder in the sidebar to search."

        case .checking:
            return "Checking the CLIP index…"

        case .notFound:
            return "No CLIP index covers this folder. Create one with the CLIP Index button in the toolbar."

        case .invalid:
            return "The CLIP index can't be used. Rebuild it with the CLIP Index button in the toolbar."

        case .modelRequired, .valid, .needsUpdate:
            return "Search is temporarily unavailable."
        }
    }

    init(settings: SettingsModel) {
        settingsModel = settings
    }

    /// Selects the browsed folder and the top-level catalog containing it, then
    /// switches search to the index that covers the folder.
    func selectFolder(_ folder: URL?, root: URL?, indexRoot: URL? = nil) {
        selectedFolderURL = folder?.standardizedFileURL
        selectedRootURL = folder == nil ? nil : (root ?? folder)?.standardizedFileURL
        suggestedIndexRootURL = folder == nil ? nil : (indexRoot ?? folder)?.standardizedFileURL
        guard selectedFolderURL != nil else {
            indexDirectoryURL = nil
            resetCLIPIndexSelection()
            return
        }
        refreshIndexDirectory(force: true)
    }

    /// Re-resolves which index covers the selected folder, for example after an
    /// index was created or removed.
    func refreshIndexDirectory(force: Bool = false) {
        guard let folder = selectedFolderURL else { return }
        let owner = CLIPIndexScope.owner(of: folder, root: selectedRootURL, hasIndex: folderHasIndex)
        guard force || owner != indexDirectoryURL else { return }
        indexDirectoryURL = owner
        if let owner {
            useCatalogCLIPIndex(at: owner)
        } else {
            showUncoveredFolder(folder)
        }
    }

    private func showUncoveredFolder(_ folder: URL) {
        indexValidationTask = nil
        clipEngine = nil
        hasCompatibleCLIPIndex = false
        clipIndexStatus = clipProvider == nil ? .modelRequired : .notFound(folder)
        clearSemanticSearchResults(keepingQuery: true)
    }

    func removeCatalog(at url: URL) {
        let url = url.standardizedFileURL
        // Indexes inside the catalog go with it, not only the one at its root.
        for directory in Set(catalogIndexValidationTasks.keys).union(catalogCLIPIndexes.keys)
            where directory.isEqualOrDescendant(of: url) {
            catalogIndexValidationTasks.removeValue(forKey: directory)?.cancel()
            catalogCLIPIndexes.removeValue(forKey: directory)
        }
        indexSummaries = indexSummaries.filter { !$0.key.isEqualOrDescendant(of: url) }
        catalogURLs.removeAll { $0 == url }
    }

    func classifySubjects(in urls: [URL]) async -> [URL: String] {
        guard !isRuntimeSuspended, !isIndexing, let engine = clipEngine else { return [:] }
        var labels: [URL: String] = [:]
        let task = trackRuntimeTask {
            labels = await (try? engine.classifySubjects(in: urls)) ?? [:]
        }
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        return Task.isCancelled ? [:] : labels
    }

    func activateModel(at selectedURL: URL?) {
        isRuntimeSuspended = false
        guard let modelURL = selectedURL else {
            deactivateCLIPModelRuntime()
            return
        }

        let standardizedURL = modelURL.standardizedFileURL
        let isCurrentModelReady = activeCLIPModelURL == standardizedURL && clipProvider != nil
        let isCurrentModelBeingValidated = activeCLIPModelURL == standardizedURL
            && modelValidationTask != nil
        guard !isCurrentModelReady, !isCurrentModelBeingValidated else { return }

        validateCLIPModel(at: standardizedURL)
    }

    func adjustSemanticSearchLimit(by delta: Int) {
        let adjusted = min(max(settingsModel.values.semanticSearchLimit + delta, 10), 500)
        guard adjusted != settingsModel.values.semanticSearchLimit else { return }
        settingsModel.values.semanticSearchLimit = adjusted
        settingsModel.persistSettings()
        if !semanticSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           hasCompatibleCLIPIndex {
            startSemanticSearch()
        }
    }

    /// Indexes `directory`, first asking for confirmation when indexes in its
    /// subfolders would be absorbed (see `pendingIndexAbsorption`).
    @discardableResult
    func requestIndexing(directory: URL, origin: CLIPIndexingOrigin = .browser) -> Task<Void, Never>? {
        let directory = directory.standardizedFileURL
        guard !isRuntimeSuspended, !isIndexing, !isPreparingIndexing, !isBlockedByOtherAIWork() else { return nil }
        pendingIndexAbsorption = nil
        isPreparingIndexing = true
        let find = findNestedIndexes
        let access = CatalogAccess.shared.lease(for: directory)
        let task = Task { [weak self] in
            let result = await Task.detached {
                withExtendedLifetime(access) { Result { try find(directory) } }
            }.value
            guard let self else { return }
            isPreparingIndexing = false
            nestedIndexLookupTask = nil
            guard !Task.isCancelled, !isRuntimeSuspended else { return }
            switch result {
            case let .success(nested) where nested.isEmpty:
                startIndexing(directory: directory)

            case let .success(nested):
                pendingIndexAbsorption = CLIPPendingIndexAbsorption(
                    directory: directory,
                    nestedDirectories: nested,
                    origin: origin,
                )

            case let .failure(error):
                clipFeatureError = String(describing: error)
            }
        }
        nestedIndexLookupTask = task
        return task
    }

    /// Starts the confirmed indexing; its nested indexes are absorbed.
    func confirmIndexing(_ pending: CLIPPendingIndexAbsorption) {
        pendingIndexAbsorption = nil
        startIndexing(directory: pending.directory, absorbing: pending.nestedDirectories)
    }

    func cancelPendingIndexing() {
        pendingIndexAbsorption = nil
    }

    /// Builds or updates the index stored in `directory`, covering its subtree.
    /// Entries of the indexes in `nestedDirectories` are reused, and those
    /// indexes are removed once the new index is saved.
    func startIndexing(directory: URL, absorbing nestedDirectories: [URL] = []) {
        let directory = directory.standardizedFileURL
        guard !isRuntimeSuspended, !isIndexing else { return }
        guard let provider = clipProvider
        else {
            clipFeatureError = CLIPFeatureError.modelNotConfigured.description
            return
        }

        cancelIndexing()
        indexValidationTask?.cancel()
        searchRunner.cancel()
        let operationID = UUID()
        indexingID = operationID
        indexValidationID = UUID()
        let engine = makeCLIPEngine(provider: provider, directory: directory)
        clipEngine = engine
        hasCompatibleCLIPIndex = false
        clipIndexStatus = .checking(directory)
        let access = CatalogAccess.shared.lease(for: directory)
        beginIndexing(directory: directory, absorbing: nestedDirectories, operationID: operationID) { [self] in
            defer { withExtendedLifetime(access) {} }
            return try await engine.synchronize(
                directory: directory,
                absorbing: nestedDirectories,
            ) { [weak self] progress in
                await self?.publishIndexingProgress(progress, operationID: operationID)
            }
        }
    }

    /// Own the writer until it exits, even when a runtime transition cancels it.
    @discardableResult
    func beginIndexing(
        directory: URL,
        absorbing nestedDirectories: [URL] = [],
        operationID: UUID = UUID(),
        operation: @escaping @MainActor () async throws -> CLIPIndexSummary,
    ) -> Task<Void, Never>? {
        guard !isRuntimeSuspended, indexingTask == nil else { return nil }
        indexingID = operationID
        isIndexing = true
        isCancellingIndex = false
        indexingProgress = nil
        indexingDirectoryURL = directory
        clipFeatureError = nil
        clearSemanticSearchResults(keepingQuery: true)
        // Include replaced/cancelled readers still unwinding, not just the
        // validation handles currently visible in the catalog cache.
        let readers = Array(runtimeTasks.values)
        readers.forEach { $0.cancel() }
        indexingTask = trackRuntimeTask { [self] in
            defer {
                isIndexing = false
                isCancellingIndex = false
                indexingProgress = nil
                indexingTask = nil
                indexingDirectoryURL = nil
                if !isRuntimeSuspended, clipProvider != nil {
                    validateCatalogCLIPIndex(at: directory)
                }
            }
            do {
                for reader in readers {
                    await reader.value
                }
                await searchRunner.cancelAndWait()
                try Task.checkCancellation()
                let summary = try await operation()
                try Task.checkCancellation()
                guard indexingID == operationID else { return }
                recordIndexSummary(summary, for: directory)
                // Only after the parent index is saved: a cancelled or failed run
                // leaves every nested index in place.
                removeAbsorbedIndexes(nestedDirectories)
            } catch is CancellationError {
                // Ownership is released only by the cleanup above.
            } catch {
                guard !Task.isCancelled, indexingID == operationID else { return }
                clipFeatureError = String(describing: error)
            }
        }
        return indexingTask
    }

    func recordIndexSummary(_ summary: CLIPIndexSummary, for directory: URL) {
        indexSummaries[directory.standardizedFileURL] = summary
        settingsModel.values.lastIndexedDirectoryPath = directory.path
        settingsModel.persistSettings()
    }

    /// Removes the indexes absorbed into a parent index and forgets their state.
    func removeAbsorbedIndexes(_ directories: [URL]) {
        var failures: [String] = []
        for directory in directories.map(\.standardizedFileURL) {
            do {
                try removeIndexFolder(CLIPIndexPaths.indexFolderURL(directory: directory))
            } catch {
                failures.append("\(directory.path): \(error.localizedDescription)")
                continue
            }
            catalogIndexValidationTasks.removeValue(forKey: directory)?.cancel()
            catalogCLIPIndexes.removeValue(forKey: directory)
            indexSummaries[directory] = nil
            indexPresenceChanged?(directory, false)
        }
        if !failures.isEmpty {
            clipFeatureError = "The new index is saved, but these replaced indexes could not be removed:\n"
                + failures.joined(separator: "\n")
        }
    }

    /// Moves a `.clipbench` folder to the Trash. If the Trash is unavailable,
    /// renames it so it no longer counts as an index.
    nonisolated static func moveIndexFolderToTrash(_ folder: URL) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: folder.path) else { return }
        do {
            try fileManager.trashItem(at: folder, resultingItemURL: nil)
        } catch {
            let stamp = Int(Date.now.timeIntervalSince1970)
            let renamed = folder.deletingLastPathComponent()
                .appendingPathComponent(".clipbench-absorbed-\(stamp)", isDirectory: true)
            try fileManager.moveItem(at: folder, to: renamed)
        }
    }

    func cancelIndexing() {
        // Keep ownership until the worker exits, including non-cooperative inference.
        guard let indexingTask else { return }
        isCancellingIndex = true
        indexingTask.cancel()
        indexingProgress = nil
    }

    func validateCatalogCLIPIndex(at directory: URL) {
        guard !isRuntimeSuspended else { return }
        guard let provider = clipProvider else {
            if indexDirectoryURL == directory {
                clipIndexStatus = .modelRequired
                hasCompatibleCLIPIndex = false
            }
            return
        }
        catalogIndexValidationTasks[directory]?.cancel()
        let engine = makeCLIPEngine(provider: provider, directory: directory)
        catalogCLIPIndexes[directory] = (engine, .checking(directory))
        if indexDirectoryURL == directory {
            useCatalogCLIPIndex(at: directory)
        }
        let access = CatalogAccess.shared.lease(for: directory)
        let writer = indexingTask
        let task = trackRuntimeTask { [weak self] in
            defer { withExtendedLifetime(access) {} }
            await writer?.value
            guard !Task.isCancelled else { return }
            let status = await engine.validateIndex(directory: directory)
            guard let self, !Task.isCancelled else { return }
            self.catalogCLIPIndexes[directory] = (engine, status)
            if let indexFileExists = status.indexFileExists {
                self.indexPresenceChanged?(directory, indexFileExists)
            }
            // A new or removed index can change which index covers the selection.
            self.refreshIndexDirectory()
            if self.indexDirectoryURL == directory {
                self.useCatalogCLIPIndex(at: directory)
                if status.allowsSearch {
                    self.settingsModel.values.lastIndexedDirectoryPath = directory.path
                    self.settingsModel.persistSettings()
                } else {
                    self.clearSemanticSearchResults(keepingQuery: true)
                }
            }
            self.catalogIndexValidationTasks[directory] = nil
            if self.indexDirectoryURL == directory {
                self.indexValidationTask = nil
            }
        }
        catalogIndexValidationTasks[directory] = task
        if indexDirectoryURL == directory {
            indexValidationTask = task
        }
    }

    private func useCatalogCLIPIndex(at directory: URL) {
        guard let cached = catalogCLIPIndexes[directory] else {
            validateCatalogCLIPIndex(at: directory)
            return
        }
        clipEngine = cached.engine
        clipIndexStatus = cached.status
        hasCompatibleCLIPIndex = cached.status.allowsSearch
        indexValidationTask = catalogIndexValidationTasks[directory]
    }

    func clearCatalogCLIPIndexes() {
        for task in catalogIndexValidationTasks.values {
            task.cancel()
        }
        catalogIndexValidationTasks.removeAll()
        catalogCLIPIndexes.removeAll()
    }

    func startSemanticSearch() {
        let query = semanticSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            clearSemanticSearchResults()
            return
        }
        guard let engine = clipEngine, hasCompatibleCLIPIndex else {
            clipFeatureError = CLIPFeatureError.missingCompatibleIndex.description
            return
        }

        startSearch(anchorName: nil) { limit in
            try await engine.search(text: query, limit: limit)
        }
    }

    func startSimilaritySearch(anchor: BrowserFileItem?) {
        guard let anchor else { return }
        guard let engine = clipEngine, hasCompatibleCLIPIndex else {
            clipFeatureError = CLIPFeatureError.missingCompatibleIndex.description
            return
        }
        startSearch(anchorName: anchor.name) { limit in
            try await engine.search(similarTo: anchor.url, limit: limit)
        }
    }

    @discardableResult
    func startSearch(
        anchorName: String?,
        operation: @escaping @MainActor (Int) async throws -> [CLIPSearchResult],
    ) -> Task<Void, Never> {
        guard !isRuntimeSuspended, !isIndexing else { return Task {} }
        isSearching = true
        clipFeatureError = nil
        semanticSearchActive = true
        similaritySearchAnchorName = anchorName
        semanticSearchResults = []
        semanticFiles = []
        let limit = settingsModel.values.semanticSearchLimit
        let access = indexDirectoryURL.flatMap { CatalogAccess.shared.lease(for: $0) }
        return searchRunner.start { [self] token in
            defer { withExtendedLifetime(access) {} }
            defer {
                if searchRunner.isCurrent(token) {
                    isSearching = false
                }
            }
            do {
                let found = try await operation(limit)
                guard !Task.isCancelled, searchRunner.isCurrent(token) else { return }
                let results = try await Self.existingSearchResults(found)
                guard !Task.isCancelled, searchRunner.isCurrent(token) else { return }
                semanticSearchResults = results
                semanticFiles = results.map { BrowserFileItem(url: $0.url) }
                displayedFilesChanged?()
            } catch is CancellationError {
                // A newer search owns publication.
            } catch {
                guard !Task.isCancelled, searchRunner.isCurrent(token) else { return }
                clipFeatureError = error.localizedDescription
                clearSemanticSearchResults(keepingQuery: true)
            }
        }
    }

    @concurrent
    private nonisolated static func existingSearchResults(_ results: [CLIPSearchResult]) async throws -> [CLIPSearchResult] {
        try results.filter { result in
            try Task.checkCancellation()
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: result.url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }
    }

    func clearSemanticSearchResults(keepingQuery: Bool = false) {
        searchRunner.cancel()
        isSearching = false
        semanticSearchResults = []
        semanticSearchActive = false
        similaritySearchAnchorName = nil
        semanticFiles = []
        if !keepingQuery {
            semanticSearchQuery = ""
        }
        displayedFilesChanged?()
    }

    private func trackRuntimeTask(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let id = UUID()
        let task = Task { [self] in
            defer { runtimeTasks[id] = nil }
            // The operation must enter its cleanup path even if cancelled before it starts.
            await operation()
        }
        runtimeTasks[id] = task
        return task
    }

    func deactivateAndWait() async {
        isRuntimeSuspended = true
        let pending = Array(runtimeTasks.values)
        pending.forEach { $0.cancel() }
        deactivateCLIPModelRuntime()
        await searchRunner.cancelAndWait()
        for task in pending {
            await task.value
        }
    }

    private func deactivateCLIPModelRuntime() {
        clearCatalogCLIPIndexes()
        activeCLIPModelURL = nil
        modelValidationTask?.cancel()
        cancelIndexing()
        indexValidationTask?.cancel()
        searchRunner.cancel()
        clipModelStatus = .notConfigured
        clipProvider = nil
        clipEngine = nil
        hasCompatibleCLIPIndex = false
        clipIndexStatus = selectedFolderURL == nil ? .noFolderSelected : .modelRequired
        isSearching = false
        clearSemanticSearchResults()
    }

    private func validateCLIPModel(at url: URL) {
        clearCatalogCLIPIndexes()
        let url = url.standardizedFileURL
        activeCLIPModelURL = url
        modelValidationTask?.cancel()
        cancelIndexing()
        indexValidationTask?.cancel()
        searchRunner.cancel()
        indexValidationID = UUID()
        clipModelStatus = .checking(url)
        clipProvider = nil
        clipEngine = nil
        hasCompatibleCLIPIndex = false
        clipIndexStatus = selectedFolderURL == nil ? .noFolderSelected : .modelRequired
        isSearching = false
        clipFeatureError = nil
        clearSemanticSearchResults()

        let writer = indexingTask
        modelValidationTask = trackRuntimeTask { [self] in
            await writer?.value
            guard !Task.isCancelled, activeCLIPModelURL == url else { return }
            let load = await self.clipModelManager.load(url: url)
            guard !Task.isCancelled, self.activeCLIPModelURL == url else { return }
            self.clipModelStatus = load.status
            self.clipProvider = load.provider
            for directory in self.catalogURLs {
                self.validateCatalogCLIPIndex(at: directory)
            }
            if self.selectedFolderURL != nil {
                self.refreshIndexDirectory(force: true)
            } else if let provider = load.provider,
                      let directoryPath = self.settingsModel.values.lastIndexedDirectoryPath {
                await self.restoreCLIPEngine(
                    provider: provider,
                    directory: URL(filePath: directoryPath),
                    modelURL: url,
                )
            }
            guard !Task.isCancelled, self.activeCLIPModelURL == url else { return }
            self.modelValidationTask = nil
        }
    }

    private func restoreCLIPEngine(
        provider: CoreAICLIPProvider,
        directory: URL,
        modelURL: URL,
    ) async {
        let standardizedDirectory = directory.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: standardizedDirectory.path,
            isDirectory: &isDirectory,
        ), isDirectory.boolValue else { return }
        let engine = makeCLIPEngine(provider: provider, directory: standardizedDirectory)
        guard await engine.hasCompatibleIndex(),
              !Task.isCancelled, activeCLIPModelURL == modelURL, selectedFolderURL == nil else { return }
        let status = await engine.validateIndex(directory: standardizedDirectory)
        guard !Task.isCancelled, activeCLIPModelURL == modelURL, selectedFolderURL == nil else { return }
        clipEngine = engine
        clipIndexStatus = status
        hasCompatibleCLIPIndex = status.allowsSearch
    }

    private func makeCLIPEngine(
        provider: CoreAICLIPProvider,
        directory: URL,
    ) -> CLIPSearchEngine {
        let indexURL = CLIPIndexPaths.defaultIndexURL(
            directory: directory,
            modelFingerprint: provider.backendDescriptor.modelFingerprint,
        )
        return CLIPSearchEngine(
            provider: provider,
            indexStore: CLIPIndexStore(fileURL: indexURL),
            concurrencyLimit: 1,
        )
    }

    private func publishIndexingProgress(
        _ progress: CLIPIndexingProgress,
        operationID: UUID,
    ) {
        guard indexingID == operationID, indexingTask?.isCancelled == false else { return }
        indexingProgress = progress
    }

    func resetCLIPIndexSelection() {
        cancelIndexing()
        nestedIndexLookupTask?.cancel()
        pendingIndexAbsorption = nil
        indexValidationTask?.cancel()
        searchRunner.cancel()
        indexValidationID = UUID()
        clipEngine = nil
        clipIndexStatus = .noFolderSelected
        hasCompatibleCLIPIndex = false
        clearSemanticSearchResults()
    }
}

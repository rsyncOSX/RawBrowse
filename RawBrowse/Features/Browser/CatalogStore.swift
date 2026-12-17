import Foundation
import Observation
import OSLog

@Observable @MainActor
final class CatalogStore {
    var catalogError: String?
    /// Says that saved catalogs could not be opened; shown briefly, then cleared.
    var unavailableCatalogNotice: String?
    /// Every remembered folder by path, including those on disconnected disks.
    private(set) var savedCatalogs: [SavedCatalog] = []
    @ObservationIgnored private var catalogLoadFailed = true
    @ObservationIgnored private var persistenceGeneration = 0
    @ObservationIgnored private var isLoadingCatalogs = false
    @ObservationIgnored private let resolveCatalog: @MainActor (RememberedCatalog) throws -> (url: URL, isStale: Bool)
    @ObservationIgnored private let makeCatalog: @MainActor (URL) -> RememberedCatalog?
    @ObservationIgnored private let loadCatalogs: @MainActor () async throws -> [RememberedCatalog]

    var rootFolders: [BrowserFolderItem] = [] {
        didSet {
            hierarchyDidChange()
            updateSavedCatalogs()
        }
    }

    var folderChildren: [BrowserFolderItem.ID: [BrowserFolderItem]] = [:] {
        didSet { hierarchyDidChange() }
    }

    var loadingFolderIDs: Set<BrowserFolderItem.ID> = []
    @ObservationIgnored private var securityScopedSessionURLs: Set<URL> = []
    @ObservationIgnored private var catalogSaveTask: Task<Void, Never>?
    @ObservationIgnored private var folderTasks: [BrowserFolderItem.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var rootDiscoveryTasks: [BrowserFolderItem.ID: LatestTaskRunner] = [:]
    @ObservationIgnored private var rememberedCatalogs: [URL: RememberedCatalog] = [:] {
        didSet {
            let grants = Set(rememberedCatalogs.filter(\.value.isGrant).keys)
            if grants != grantURLs {
                grantURLs = grants
                hierarchyDidChange()
            }
            updateSavedCatalogs()
        }
    }

    /// Roots remembered only to unlock a sidebar location; not Favorites.
    private(set) var grantURLs: Set<URL> = []
    /// Home and mounted disks, shown under Locations.
    private(set) var locations: [SidebarLocation] = [] {
        didSet { hierarchyDidChange() }
    }

    @ObservationIgnored private let listLocations: @MainActor () -> [SidebarLocation]
    @ObservationIgnored private var removedCatalogURLs: Set<URL> = []

    @ObservationIgnored private var foldersByID: [BrowserFolderItem.ID: BrowserFolderItem] = [:]
    /// Standardized URLs of loaded folders that hold their own CLIP index.
    private(set) var indexedFolderURLs: Set<URL> = []
    @ObservationIgnored var hierarchyChanged: (@MainActor () -> Void)?
    @ObservationIgnored var rootChildrenDiscovered: (@MainActor (BrowserFolderItem) -> Void)?
    @ObservationIgnored var folderChanged: (@MainActor (BrowserFolderItem) -> Void)?

    @ObservationIgnored private let saveCatalogs: @MainActor ([RememberedCatalog]) async throws -> Void
    @ObservationIgnored private let clearCatalogs: @MainActor () async throws -> Void
    @ObservationIgnored private let openAccess: @MainActor (URL) -> Bool
    @ObservationIgnored private let closeAccess: @MainActor (URL) -> Void
    @ObservationIgnored private let acquireLease: @MainActor (URL) -> CatalogAccessLease?
    @ObservationIgnored private let discoverFolders: @MainActor (URL) async -> [BrowserFolderItem]

    init(
        load: @escaping @MainActor () async throws -> [RememberedCatalog] = { try await RememberedCatalogStore.load() },
        save: @escaping @MainActor ([RememberedCatalog]) async throws -> Void = { try await RememberedCatalogStore.save($0) },
        clear: @escaping @MainActor () async throws -> Void = { try await RememberedCatalogStore.clear() },
        resolve: @escaping @MainActor (RememberedCatalog) throws -> (url: URL, isStale: Bool) = { try RememberedCatalogStore.resolve($0) },
        remember: @escaping @MainActor (URL) -> RememberedCatalog? = { RememberedCatalogStore.catalog(for: $0) },
        openAccess: @escaping @MainActor (URL) -> Bool = { CatalogAccess.shared.open($0) },
        closeAccess: @escaping @MainActor (URL) -> Void = { CatalogAccess.shared.close($0) },
        lease: @escaping @MainActor (URL) -> CatalogAccessLease? = { CatalogAccess.shared.lease(for: $0) },
        discoverFolders: @escaping @MainActor (URL) async -> [BrowserFolderItem] = { await BrowserImageLoader.shared.discoverFolders(at: $0) },
        locations: @escaping @MainActor () -> [SidebarLocation] = { SidebarLocation.current() },
    ) {
        listLocations = locations
        resolveCatalog = resolve
        makeCatalog = remember
        loadCatalogs = load
        saveCatalogs = save
        clearCatalogs = clear
        self.openAccess = openAccess
        self.closeAccess = closeAccess
        acquireLease = lease
        self.discoverFolders = discoverFolders
    }

    func lease(for url: URL) -> CatalogAccessLease? {
        acquireLease(url)
    }

    isolated deinit {
        for url in securityScopedSessionURLs {
            closeAccess(url)
        }
    }

    private func hierarchyDidChange() {
        foldersByID = Dictionary(rootFolders.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        for location in locations where foldersByID[location.url] == nil {
            foldersByID[location.url] = BrowserFolderItem(url: location.url)
        }
        for children in folderChildren.values {
            for folder in children {
                foldersByID[folder.id] = folder
            }
        }
        let indexed = Set(foldersByID.values.filter(\.hasCLIPIndex).map(\.url.standardizedFileURL))
        if indexed != indexedFolderURLs {
            indexedFolderURLs = indexed
        }
        hierarchyChanged?()
    }

    private func updateSavedCatalogs() {
        let available = Set(rootFolders.map(\.url.standardizedFileURL))
        let current = rememberedCatalogs
            .map { SavedCatalog(url: $0.key, isLocationGrant: $0.value.isGrant, isAvailable: available.contains($0.key)) }
            .sorted { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        if current != savedCatalogs {
            savedCatalogs = current
        }
    }

    /// Opens saved catalogs whose disk was just connected.
    func restoreUnavailableCatalogs() async {
        guard savedCatalogs.contains(where: { !$0.isAvailable }) else { return }
        await loadRememberedCatalogs(reportsUnavailable: false)
    }

    /// Remembered folders the user added, shown under Favorites.
    var favoriteFolders: [BrowserFolderItem] {
        rootFolders.filter { !grantURLs.contains($0.url.cachedStandardizedFileURL) }
    }

    func isFavorite(_ folder: BrowserFolderItem) -> Bool {
        let url = folder.url.cachedStandardizedFileURL
        return rootFolders.contains { $0.url.cachedStandardizedFileURL == url } && !grantURLs.contains(url)
    }

    /// The folder shown for a location: its granted root when access exists.
    func folder(for location: SidebarLocation) -> BrowserFolderItem {
        foldersByID[location.url] ?? BrowserFolderItem(url: location.url)
    }

    func location(for folder: BrowserFolderItem) -> SidebarLocation? {
        let url = folder.url.cachedStandardizedFileURL
        return locations.first { $0.url == url }
    }

    /// Whether a remembered grant covers `url`, so it can be listed.
    func isAccessible(_ url: URL) -> Bool {
        let url = url.cachedStandardizedFileURL
        return rootFolders.contains { url.isEqualOrDescendant(of: $0.url.cachedStandardizedFileURL) }
    }

    /// Re-reads Home and the mounted disks, for example after a disk mounts.
    func refreshLocations() {
        let current = listLocations()
        if current != locations {
            locations = current
        }
        let accessible = current.compactMap { location in
            rootFolders.first { $0.url.standardizedFileURL == location.url }
        }
        Task { await loadChildren(for: accessible) }
    }

    /// Outermost favorite containing `folderURL`: the suggested folder to
    /// index when nothing covers it. Location grants such as Home are skipped.
    func favoriteRootURL(containing folderURL: URL) -> URL? {
        let url = folderURL.cachedStandardizedFileURL
        return favoriteFolders
            .map(\.url.cachedStandardizedFileURL)
            .filter { url.isEqualOrDescendant(of: $0) }
            .min { $0.pathComponents.count < $1.pathComponents.count }
    }

    /// Outermost remembered catalog containing `folderURL`. An index in an outer
    /// catalog also covers catalogs nested inside it.
    func outermostRootURL(containing folderURL: URL) -> URL? {
        let url = folderURL.cachedStandardizedFileURL
        return rootFolders
            .map(\.url.cachedStandardizedFileURL)
            .filter { url.isEqualOrDescendant(of: $0) }
            .min { $0.pathComponents.count < $1.pathComponents.count }
    }

    func clearRememberedCatalogs() async {
        persistenceGeneration += 1
        isLoadingCatalogs = false
        for task in folderTasks.values {
            task.cancel()
        }
        for task in rootDiscoveryTasks.values {
            task.cancel()
        }
        stopActiveSecurityScopedAccess()
        rootFolders = []
        folderChildren = [:]
        loadingFolderIDs = []
        rememberedCatalogs = [:]
        removedCatalogURLs = []
        let previous = catalogSaveTask
        let clear = Task {
            await previous?.value
            do {
                try await clearCatalogs()
                catalogLoadFailed = false
            } catch {
                catalogError = "Could not clear saved folders: \(error.localizedDescription)"
            }
        }
        catalogSaveTask = clear
        await clear.value
    }

    func removeRootCatalog(_ folder: BrowserFolderItem) async {
        let url = folder.url.standardizedFileURL
        for (id, task) in folderTasks where id.standardizedFileURL.isEqualOrDescendant(of: url) {
            task.cancel()
        }
        rootDiscoveryTasks.removeValue(forKey: url)?.cancel()
        rootFolders.removeAll { $0.url.standardizedFileURL == url }
        folderChildren = folderChildren.filter { !$0.key.standardizedFileURL.isEqualOrDescendant(of: url) }
        loadingFolderIDs = loadingFolderIDs.filter { !$0.standardizedFileURL.isEqualOrDescendant(of: url) }
        rememberedCatalogs.removeValue(forKey: url)
        removedCatalogURLs.insert(url)
        closeSecurityScopedAccess(for: url)
        await saveRememberedCatalogs()
    }

    func children(of folder: BrowserFolderItem) -> [BrowserFolderItem] {
        folderChildren[folder.id] ?? []
    }

    func hasLoadedChildren(for folder: BrowserFolderItem) -> Bool {
        folderChildren[folder.id] != nil
    }

    func folder(for id: BrowserFolderItem.ID) -> BrowserFolderItem? {
        foldersByID[id]
    }

    @discardableResult
    func loadChildrenIfNeeded(for folder: BrowserFolderItem) -> Task<Void, Never>? {
        guard folderTasks[folder.id] == nil else { return folderTasks[folder.id] }
        folderTasks[folder.id] = Task {
            defer { folderTasks[folder.id] = nil }
            await loadChildren(for: [folder])
        }
        return folderTasks[folder.id]
    }

    private func loadChildren(for folders: [BrowserFolderItem]) async {
        for folder in folders where folderChildren[folder.id] == nil && !loadingFolderIDs.contains(folder.id) {
            guard startSecurityScopedAccess(for: securityScopedURL(for: folder.url)) else { continue }
            let access = lease(for: folder.url)
            defer { withExtendedLifetime(access) {} }
            loadingFolderIDs.insert(folder.id)
            let loadedFolders = await discoverFolders(folder.url)
            guard !Task.isCancelled else {
                loadingFolderIDs.remove(folder.id)
                // Cancellation abandons the entire discovery batch.
                return
            }
            setLoadedChildren(loadedFolders, for: folder)
            loadingFolderIDs.remove(folder.id)
        }
    }

    func setLoadedChildren(_ children: [BrowserFolderItem], for folder: BrowserFolderItem) {
        folderChildren[folder.id] = children
        // Favorites open on discovery; Home and disks stay as the user left them.
        if rootFolders.contains(where: { $0.id == folder.id }),
           !grantURLs.contains(folder.url.standardizedFileURL), !children.isEmpty
        {
            rootChildrenDiscovered?(folder)
        }
    }

    /// Applies subfolders found after a change on disk. Unlike a first
    /// discovery, this leaves the folder expanded or collapsed as it was.
    func updateChildren(_ children: [BrowserFolderItem], for folder: BrowserFolderItem) {
        if folderChildren[folder.id] != children {
            folderChildren[folder.id] = children
        }
    }

    func setCLIPIndexPresence(_ isPresent: Bool, for directory: URL) {
        let folderID = directory.standardizedFileURL

        func updated(_ folder: BrowserFolderItem) -> BrowserFolderItem {
            BrowserFolderItem(
                url: folder.url,
                supportedFileCount: folder.supportedFileCount,
                hasCLIPIndex: isPresent,
            )
        }

        if let index = rootFolders.firstIndex(where: { $0.url.standardizedFileURL == folderID }) {
            rootFolders[index] = updated(rootFolders[index])
        }

        for parentID in Array(folderChildren.keys) {
            guard var children = folderChildren[parentID],
                  let index = children.firstIndex(where: { $0.url.standardizedFileURL == folderID })
            else { continue }
            children[index] = updated(children[index])
            folderChildren[parentID] = children
        }

        if let folder = foldersByID[folderID] {
            folderChanged?(folder)
        }
    }

    func stopActiveSecurityScopedAccess() {
        for url in securityScopedSessionURLs {
            closeAccess(url)
        }
        securityScopedSessionURLs.removeAll()
    }

    private func closeSecurityScopedAccess(for url: URL) {
        closeAccess(url)
        securityScopedSessionURLs.remove(url.standardizedFileURL)
    }

    func securityScopedURL(for folderURL: URL) -> URL {
        let standardizedFolderURL = folderURL.standardizedFileURL
        return rootFolders
            .map(\.url)
            .filter { rootURL in
                standardizedFolderURL.isEqualOrDescendant(of: rootURL.standardizedFileURL)
            }
            .max { first, second in
                first.standardizedFileURL.pathComponents.count < second.standardizedFileURL.pathComponents.count
            } ?? folderURL
    }

    private func rememberCatalog(at url: URL, asLocationGrant: Bool) {
        guard var catalog = makeCatalog(url) else {
            catalogError = "Could not remember access to \(url.lastPathComponent). Please add the folder again."
            return
        }
        // A favorite that is also a location stays a favorite.
        let wasFavorite = rememberedCatalogs[url.standardizedFileURL].map { !$0.isGrant } ?? false
        catalog.isLocationGrant = asLocationGrant && !wasFavorite ? true : nil
        removedCatalogURLs.remove(url.standardizedFileURL)
        rememberedCatalogs[url.standardizedFileURL] = catalog
        enqueueCatalogSave()
    }

    @discardableResult
    private func enqueueCatalogSave() -> Task<Void, Never> {
        let generation = persistenceGeneration
        let catalogs = rememberedCatalogs.values.sorted { $0.path < $1.path }
        let previousSave = catalogSaveTask
        let task = Task {
            await previousSave?.value
            guard generation == persistenceGeneration, !isLoadingCatalogs else { return }
            guard !catalogLoadFailed else {
                catalogError = "Saved folders could not be loaded. Changes will not be saved until loading succeeds. The existing file has been preserved."
                return
            }
            do {
                try await saveCatalogs(catalogs)
            } catch {
                catalogError = "Could not save folders: \(error.localizedDescription)"
            }
        }
        catalogSaveTask = task
        return task
    }

    func saveRememberedCatalogs() async {
        await enqueueCatalogSave().value
    }

    private func uniqueFolders(_ folders: [BrowserFolderItem]) -> [BrowserFolderItem] {
        var seen: Set<URL> = []
        return folders
            .filter { folder in
                guard !seen.contains(folder.url) else { return false }
                seen.insert(folder.url)
                return true
            }
    }

    func startSecurityScopedAccess(for url: URL) -> Bool {
        let url = url.standardizedFileURL
        guard openAccess(url) else { return false }
        securityScopedSessionURLs.insert(url)
        return true
    }

    /// A folder found inside a granted root (for example a subfolder of Home)
    /// carries no security scope of its own, so starting access on it fails.
    /// While the root's access is open, bookmark the folder and open access
    /// through the resolved bookmark instead; it then outlives the root grant.
    private func startBookmarkedAccess(for url: URL) -> Bool {
        guard isAccessible(url),
              let catalog = makeCatalog(url),
              let resolution = try? resolveCatalog(catalog)
        else { return false }
        return startSecurityScopedAccess(for: resolution.url)
    }

    func loadRememberedCatalogs(reportsUnavailable: Bool = true) async {
        guard !isLoadingCatalogs else { return }
        isLoadingCatalogs = true
        persistenceGeneration += 1
        let generation = persistenceGeneration
        catalogError = nil
        unavailableCatalogNotice = nil
        defer {
            if generation == persistenceGeneration {
                isLoadingCatalogs = false
            }
        }
        let sessionAtStart = rememberedCatalogs
        await catalogSaveTask?.value
        guard generation == persistenceGeneration else { return }
        let catalogs: [RememberedCatalog]
        do {
            catalogs = try await loadCatalogs()
            guard generation == persistenceGeneration else { return }
            catalogLoadFailed = false
        } catch {
            guard generation == persistenceGeneration else { return }
            catalogLoadFailed = true
            catalogError = "Could not load saved folders: \(error.localizedDescription). The existing file has been preserved; changes will not be saved until loading succeeds."
            return
        }
        var unavailablePaths: [String] = []
        var renewedBookmarks = false
        var loadedCatalogs: [URL: RememberedCatalog] = [:]
        var loadedFolders: [BrowserFolderItem] = []

        for catalog in catalogs {
            guard !removedCatalogURLs.contains(URL(filePath: catalog.path).standardizedFileURL) else { continue }
            // Retain unavailable entries so a later save cannot erase them.
            loadedCatalogs[URL(filePath: catalog.path).standardizedFileURL] = catalog
            let resolution: (url: URL, isStale: Bool)
            do { resolution = try resolveCatalog(catalog) } catch {
                unavailablePaths.append(catalog.path)
                continue
            }
            let standardizedURL = resolution.url.standardizedFileURL
            guard startSecurityScopedAccess(for: standardizedURL) else {
                unavailablePaths.append(catalog.path)
                continue
            }

            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: standardizedURL.path, isDirectory: &isDirectory),
                  isDirectory.boolValue
            else {
                closeSecurityScopedAccess(for: standardizedURL)
                unavailablePaths.append(catalog.path)
                continue
            }

            loadedCatalogs.removeValue(forKey: URL(filePath: catalog.path).standardizedFileURL)
            loadedCatalogs[standardizedURL] = catalog
            if resolution.isStale || catalog.path != standardizedURL.path {
                if var renewed = makeCatalog(standardizedURL) {
                    renewed.isLocationGrant = catalog.isLocationGrant
                    loadedCatalogs[standardizedURL] = renewed
                    renewedBookmarks = true
                } else {
                    // The folder is open and usable now; only refreshing its stale
                    // bookmark failed. Keep the old one and try again next launch
                    // rather than reporting the folder as unavailable.
                    Logger.process.warning("CatalogStore: could not renew the bookmark for \(standardizedURL.path, privacy: .public)")
                }
            }
            let loadedFolder = await BrowserImageLoader.shared.folderItem(at: standardizedURL)
            guard generation == persistenceGeneration else { return }
            guard !removedCatalogURLs.contains(standardizedURL) else {
                loadedCatalogs.removeValue(forKey: standardizedURL)
                continue
            }
            loadedFolders.append(loadedFolder)
        }

        // A folder may have been added while the file was being read.
        let hadSessionCatalogs = !rememberedCatalogs.isEmpty
        for (url, sessionCatalog) in rememberedCatalogs {
            if loadedCatalogs[url] == nil || sessionAtStart[url] != sessionCatalog {
                loadedCatalogs[url] = sessionCatalog
            }
        }
        loadedCatalogs = loadedCatalogs.filter { !removedCatalogURLs.contains($0.key) }
        loadedFolders.removeAll { removedCatalogURLs.contains($0.url.standardizedFileURL) }
        rememberedCatalogs = loadedCatalogs
        rootFolders = uniqueFolders(loadedFolders + rootFolders)
        isLoadingCatalogs = false
        if reportsUnavailable, !unavailablePaths.isEmpty {
            unavailableCatalogNotice = unavailablePaths.count == 1
                ? "The saved catalog “\(URL(filePath: unavailablePaths[0]).lastPathComponent)” is not available."
                : "\(unavailablePaths.count) saved catalogs are not available."
        }
        if renewedBookmarks || hadSessionCatalogs || !removedCatalogURLs.isEmpty {
            await saveRememberedCatalogs()
        }
        await loadChildren(for: rootFolders)
    }

    func addRootFolder(_ url: URL, asLocationGrant: Bool = false) -> BrowserFolderItem? {
        let standardizedURL = url.standardizedFileURL
        guard startSecurityScopedAccess(for: standardizedURL)
            || startBookmarkedAccess(for: standardizedURL)
        else { return nil }
        let folder = BrowserFolderItem(url: standardizedURL)
        if !rootFolders.contains(where: { $0.url == standardizedURL }) {
            rootFolders.append(folder)
            let access = lease(for: standardizedURL)
            let runner = rootDiscoveryTasks[folder.id] ?? LatestTaskRunner()
            rootDiscoveryTasks[folder.id] = runner
            runner.start { [self] token in
                defer { withExtendedLifetime(access) {} }
                let discoveredFolder = await BrowserImageLoader.shared.folderItem(at: standardizedURL)
                guard !Task.isCancelled, runner.isCurrent(token),
                      let rootIndex = rootFolders.firstIndex(where: { $0.id == discoveredFolder.id })
                else {
                    return
                }
                rootFolders[rootIndex] = discoveredFolder
                folderChanged?(discoveredFolder)
                await loadChildren(for: [discoveredFolder])
            }
        }
        rememberCatalog(at: standardizedURL, asLocationGrant: asLocationGrant)
        return folder
    }
}

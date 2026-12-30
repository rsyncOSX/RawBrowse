import Foundation
import Observation
import OSLog

struct FolderAccessFailure {
    enum Operation { case select, refresh, addRoot }
    let folder: BrowserFolderItem
    let operation: Operation
    var message: String {
        "Could not access \(folder.url.path). Reconnect the drive, or grant access again to renew it."
    }
}

/// App-owned composition and cross-feature transitions shared by all scenes.
@Observable @MainActor
final class FileBrowserViewModel {
    private(set) var isShuttingDown = false
    private(set) var folderAccessFailure: FolderAccessFailure?
    let settingsModel: SettingsModel
    let downloads: ModelDownloadsModel
    let clip: CLIPFeatureModel
    let deepReview: DeepReviewModel
    let raw9: RAW9EditingSession
    let zoom: ZoomModel
    let catalog: CatalogStore
    let contents: BrowserContentsModel
    let selection: SelectionModel
    let sidebar: SidebarPresentationModel
    let browserPresentation = BrowserPresentationState()
    let arrangement: BrowserArrangement
    let metadata: BrowserMetadataModel
    let compare = CompareModel()
    let softFrames: SoftFrameCheck
    /// Bumped to move keyboard focus to the toolbar search field.
    var searchFieldFocusRequest = 0
    @ObservationIgnored private let refreshRunner = LatestTaskRunner()
    /// What the grid showed before the folder's files last changed.
    @ObservationIgnored private var shownBeforeChange: (files: [BrowserFileItem], selectedID: BrowserFileItem.ID?) = ([], nil)
    /// The photo selected by opening a folder rather than by the user.
    @ObservationIgnored var automaticSelectionID: BrowserFileItem.ID?
    /// Why another app could not open a photo.
    var externalOpenError: String?
    @ObservationIgnored private var workspaceTask: Task<Void, Never>?
    /// Asks the user to allow a folder; returns the folder they allowed.
    @ObservationIgnored var requestFolderAccess: @MainActor (URL, String) async -> URL? = {
        await FolderAccessPanel.request($0, name: $1)
    }

    @ObservationIgnored private var accessRequestTask: Task<Void, Never>?

    init(
        settings: SettingsModel = SettingsModel(),
        downloads: ModelDownloadsModel = ModelDownloadsModel(),
        catalog: CatalogStore = CatalogStore(),
        contents: BrowserContentsModel = BrowserContentsModel(),
        raw9: RAW9EditingSession = RAW9EditingSession(),
        deepReview: DeepReviewModel = DeepReviewModel(),
        arrangement: BrowserArrangement = BrowserArrangement(),
        metadata: BrowserMetadataModel = BrowserMetadataModel(),
        softFrames: SoftFrameCheck? = nil,
    ) {
        self.arrangement = arrangement
        self.metadata = metadata
        settingsModel = settings
        self.downloads = downloads
        self.catalog = catalog
        self.contents = contents
        self.raw9 = raw9
        clip = CLIPFeatureModel(settings: settings)
        self.deepReview = deepReview
        self.softFrames = softFrames ?? SoftFrameCheck(access: SoftFrameModelAccess(
            finder: { await deepReview.outlineFinder() },
            identity: { deepReview.outlineModelIdentity },
        ))
        zoom = ZoomModel(settings: settings, raw9: raw9)
        selection = SelectionModel()
        sidebar = SidebarPresentationModel(catalog: catalog)
        clip.displayedFilesChanged = { [weak self] in self?.updateDisplayedFiles(selectFirst: true) }
        contents.filesChanged = { [weak self] in
            guard let self else { return }
            shownBeforeChange = (selection.displayedFiles, selection.selectedFileID)
            updateDisplayedFiles()
        }
        contents.scanFinished = { [weak self] in
            guard let self else { return }
            openSoftFrames()
            updateDisplayedFiles(selectFirst: true)
            automaticSelectionID = clip.semanticSearchActive ? nil : selection.selectedFileID
            loadMetadata()
        }
        arrangement.changed = { [weak self] in self?.rearrange() }
        metadata.finished = { [weak self] in
            self?.rearrange()
            // From here on the selection is the user's, even if it did not change.
            self?.automaticSelectionID = nil
        }
        contents.childrenDiscovered = { [weak catalog] folder, children in
            catalog?.setLoadedChildren(children, for: folder)
        }
        contents.childrenUpdated = { [weak catalog] folder, children in
            catalog?.updateChildren(children, for: folder)
        }
        contents.filesUpdatedFromDisk = { [weak self] in
            guard let self else { return }
            reconcileSelection(previousFiles: shownBeforeChange.files, selectedID: shownBeforeChange.selectedID)
        }
        contents.diskChangeApplied = { [weak self] in
            self?.loadMetadata()
            // Also drops the results of rewritten photos.
            self?.openSoftFrames()
        }
        bindSoftFrames()
        clip.indexPresenceChanged = { [weak catalog] url, present in
            catalog?.setCLIPIndexPresence(present, for: url)
        }
        catalog.hierarchyChanged = { [weak self] in
            guard let self else { return }
            self.sidebar.hierarchyDidChange()
            self.clip.catalogURLs = self.catalog.rootFolders.map { $0.url.standardizedFileURL }
        }
        sidebar.accessRequired = { [weak self] folder in
            self?.requestAccess(to: folder)
        }
        catalog.rootChildrenDiscovered = { [weak sidebar] folder in
            sidebar?.expandedFolderIDs.insert(folder.id)
        }
        catalog.folderChanged = { [weak contents] folder in
            if contents?.selectedFolder?.id == folder.id {
                contents?.selectedFolder = folder
            }
        }
        downloads.prepareForRemoval = { [weak self] id in
            guard let self else { return }
            switch id {
            case .clipDataComp:
                await deepReview.cancelAndWait()
                await clip.deactivateAndWait()

            case .sam3:
                await self.softFrames.cancelAndWait()
                await deepReview.deactivateAndWait()
            }
        }
        downloads.locationsChanged = { [weak self] locations in
            guard let self else { return }
            clip.activateModel(at: locations[settingsModel.values.selectedCLIPModel.downloadID])
            deepReview.activateModel(at: locations[.sam3])
        }
        sidebar.hierarchyDidChange()
        updateDisplayedFiles()
    }

    var catalogAccessURL: URL? {
        contents.selectedFolder.map { catalog.securityScopedURL(for: $0.url) }
    }

    func loadIfNeeded() async {
        if let workspaceTask {
            await workspaceTask.value; return
        }
        let task = Task { [self] in
            await settingsModel.loadSettings()
            BrowserPerformance.recordWorkspace(settings: settingsModel.values)
            await catalog.loadRememberedCatalogs()
            await downloads.refreshCLIPModels()
            for folder in catalog.rootFolders {
                clip.validateCatalogCLIPIndex(at: folder.url.standardizedFileURL)
            }
            // Open on a favorite; Home or a disk only when there are none.
            if contents.selectedFolder == nil,
               let first = catalog.favoriteFolders.first ?? catalog.rootFolders.first
            {
                selectFolder(first)
            }
        }
        workspaceTask = task
        await task.value
    }

    func prepareForTermination(exports: RAW9ExportQueue = .shared) async -> String? {
        isShuttingDown = true
        await workspaceTask?.value
        await raw9.finishSaving()
        await exports.waitUntilFinished()
        await settingsModel.finishSaving()
        if settingsModel.hasUnsavedChanges {
            isShuttingDown = false
            return settingsModel.settingsError ?? "Some settings could not be saved."
        }
        if raw9.hasUnsavedChanges {
            isShuttingDown = false
            return raw9.raw9SidecarError ?? "Some image adjustments could not be saved."
        }
        // Prevent late download refreshes from reactivating a drained runtime.
        clip.cancelIndexing()
        deepReview.deepAIReviewController.cancel()
        await downloads.cancelAndWait()
        await softFrames.cancelAndWait()
        await deepReview.deactivateAndWait()
        await clip.deactivateAndWait()
        // Index completion may have persisted its final summary while we waited.
        await settingsModel.finishSaving()
        if settingsModel.hasUnsavedChanges {
            isShuttingDown = false
            await downloads.resumeAfterCancelledTermination()
            return settingsModel.settingsError ?? "Some settings could not be saved."
        }
        return nil
    }

    func addRootFolder(_ url: URL) {
        guard !isShuttingDown else { return }
        guard let folder = catalog.addRootFolder(url) else {
            folderAccessFailure = FolderAccessFailure(folder: BrowserFolderItem(url: url), operation: .addRoot)
            return
        }
        folderAccessFailure = nil
        clip.removeCatalog(at: url.standardizedFileURL)
        clip.catalogURLs = catalog.rootFolders.map { $0.url.standardizedFileURL }
        selectFolder(folder)
    }

    /// Asks once for access to a locked folder (Home, a disk, or one whose
    /// access was lost), then opens it. One request runs at a time.
    @discardableResult
    func requestAccess(to folder: BrowserFolderItem) -> Task<Void, Never>? {
        guard !isShuttingDown, accessRequestTask == nil else { return nil }
        let name = catalog.location(for: folder)?.name ?? folder.name
        let task = Task { [self] in
            defer { accessRequestTask = nil }
            let picked = await requestFolderAccess(folder.url, name)
            Self.accessLog.info("Access panel for \(folder.url.path, privacy: .public) returned \(picked?.path ?? "nil", privacy: .public)")
            guard let allowed = picked, !isShuttingDown else { return }
            let target = folder.url.standardizedFileURL
            // Allowing the folder itself or a folder above it unlocks it. Any
            // other folder the user picked is kept as a favorite instead.
            let unlocks = target.isEqualOrDescendant(of: allowed)
            guard let root = catalog.addRootFolder(allowed, asLocationGrant: unlocks && catalog.location(for: folder) != nil)
            else {
                Self.accessLog.error("Could not start access to \(allowed.path, privacy: .public)")
                folderAccessFailure = FolderAccessFailure(folder: BrowserFolderItem(url: allowed), operation: .addRoot)
                return
            }
            folderAccessFailure = nil
            clip.catalogURLs = catalog.rootFolders.map { $0.url.standardizedFileURL }
            let opened = unlocks ? (catalog.folder(for: folder.id) ?? folder) : root
            sidebar.setFolder(opened, expanded: true)
            selectFolder(opened)
        }
        accessRequestTask = task
        return task
    }

    private static let accessLog = Logger(subsystem: "no.blogspot.RawBrowse", category: "FolderAccess")

    /// Remembers an accessible folder under Favorites.
    func addFavorite(_ folder: BrowserFolderItem) {
        guard !isShuttingDown, catalog.isAccessible(folder.url) else { return }
        guard catalog.addRootFolder(folder.url) != nil else {
            folderAccessFailure = FolderAccessFailure(folder: folder, operation: .addRoot)
            return
        }
        folderAccessFailure = nil
        clip.catalogURLs = catalog.rootFolders.map { $0.url.standardizedFileURL }
    }

    @discardableResult
    func selectFolder(_ folder: BrowserFolderItem) -> Bool {
        guard !isShuttingDown, contents.isSidebarSelectionEnabled else { return false }
        if catalog.location(for: folder) != nil, !catalog.isAccessible(folder.url) {
            requestAccess(to: folder)
            return false
        }
        guard admitFolderAccess(folder, operation: .select) else { return false }
        refreshRunner.cancel()
        deepReview.deepAIReviewController.cancel()
        zoom.closeZoom()
        zoom.presentation.resetZoomInterfaceState()
        selection.clear()
        softFrames.reset()
        clip.clearSemanticSearchResults()
        contents.scan(folder, access: catalog.lease(for: folder.url))
        clip.selectFolder(folder.url, root: catalog.outermostRootURL(containing: folder.url),
                          indexRoot: catalog.favoriteRootURL(containing: folder.url))
        return true
    }

    var canRefreshSelectedFolder: Bool {
        !isShuttingDown && contents.selectedFolder != nil && !contents.isScanning
    }

    @discardableResult
    func refreshSelectedFolder() -> Task<Void, Never>? {
        guard canRefreshSelectedFolder, let folder = contents.selectedFolder,
              admitFolderAccess(folder, operation: .refresh) else { return nil }
        let selectedURLs = Set(selection.selectedFiles.map { $0.url.standardizedFileURL })
        let primaryURL = selection.selectedFile?.url.standardizedFileURL
        deepReview.deepAIReviewController.cancel()
        zoom.closeZoom()
        softFrames.reset()
        clip.clearSemanticSearchResults()
        let scan = contents.scan(folder, access: catalog.lease(for: folder.url))
        clip.validateCatalogCLIPIndex(at: folder.url.standardizedFileURL)
        return refreshRunner.start { [self] token in
            await scan.value
            guard !Task.isCancelled, refreshRunner.isCurrent(token),
                  contents.selectedFolder?.id == folder.id, contents.scanError == nil,
                  !clip.semanticSearchActive else { return }
            let surviving = selection.displayedFiles.filter { selectedURLs.contains($0.url.standardizedFileURL) }
            selection.selectedFileIDs = Set(surviving.map(\.id))
            selection.selectedFileID = surviving.first(where: { $0.url.standardizedFileURL == primaryURL })?.id
                ?? surviving.first?.id
        }
    }

    private func admitFolderAccess(_ folder: BrowserFolderItem, operation: FolderAccessFailure.Operation) -> Bool {
        guard catalog.startSecurityScopedAccess(for: catalog.securityScopedURL(for: folder.url)) else {
            folderAccessFailure = FolderAccessFailure(folder: folder, operation: operation)
            return false
        }
        folderAccessFailure = nil
        return true
    }

    func dismissFolderAccessFailure() {
        folderAccessFailure = nil
    }

    func retryFolderAccess() {
        guard let failure = folderAccessFailure else { return }
        switch failure.operation {
        case .addRoot:
            addRootFolder(failure.folder.url)

        case .refresh where contents.selectedFolder?.id == failure.folder.id:
            refreshSelectedFolder()

        case .select, .refresh:
            selectFolder(failure.folder)
        }
    }

    func openZoom(for file: BrowserFileItem? = nil, initialZoomMode: BrowserZoomInitialMode = .fit,
                  showFocusPointOnOpen: Bool = false, preserveViewport: Bool = false)
    {
        if let file {
            selection.selectedFileID = file.id
        }
        guard let selectedFile = selection.selectedFile else { return }
        zoom.openZoom(for: selectedFile, initialZoomMode: initialZoomMode,
                      showFocusPointOnOpen: showFocusPointOnOpen, preserveViewport: preserveViewport)
    }

    /// Opens the selected photo without controls or filmstrip. In an open Zoom
    /// it switches that view on and off, like H.
    func togglePreview() {
        guard selection.selectedFile != nil else { return }
        if zoom.presentation.zoomOverlayVisible {
            zoom.presentation.isImageOnlyPreview.toggle()
        } else {
            zoom.presentation.isImageOnlyPreview = true
            openZoom()
        }
    }

    /// Shows only the selected photo, on the whole screen. Again closes it, like Escape.
    func toggleFullScreenPhoto() {
        guard selection.selectedFile != nil else { return }
        if zoom.presentation.isFullScreen {
            zoom.closeZoom()
            return
        }
        zoom.presentation.isImageOnlyPreview = true
        zoom.presentation.isFullScreen = true
        if !zoom.presentation.zoomOverlayVisible {
            openZoom()
        }
    }

    func toggleCloseUps() {
        guard browserPresentation.isCloseUpsPresented || !selection.selectedFiles.isEmpty else { return }
        browserPresentation.isCloseUpsPresented.toggle()
    }

    func navigateSelection(by delta: Int) {
        guard let next = selection.navigateSelection(by: delta) else { return }
        if zoom.presentation.zoomOverlayVisible {
            showInZoom(next)
        }
    }

    /// Replaces the zoomed image, keeping how Zoom was opened.
    func showInZoom(_ file: BrowserFileItem) {
        selection.selectOnlyFile(file)
        openZoom(for: file, initialZoomMode: zoom.presentation.zoomLaunchContext.initialZoomMode,
                 showFocusPointOnOpen: zoom.presentation.zoomLaunchContext.showFocusPointOnOpen)
    }

    func clearRememberedCatalogs() async {
        folderAccessFailure = nil
        deepReview.deepAIReviewController.cancel()
        refreshRunner.cancel()
        clip.clearCatalogCLIPIndexes()
        zoom.closeZoom()
        contents.clear()
        softFrames.reset()
        metadata.clear()
        selection.clear()
        clip.selectFolder(nil, root: nil)
        await catalog.clearRememberedCatalogs()
    }

    func removeRootCatalog(_ folder: BrowserFolderItem) async {
        deepReview.deepAIReviewController.cancel()
        let url = folder.url.standardizedFileURL
        if folderAccessFailure?.folder.url.standardizedFileURL.isEqualOrDescendant(of: url) == true {
            folderAccessFailure = nil
        }
        // A folder still reachable through Home or another root stays open.
        let stillReachable = contents.selectedFolder.map { selected in
            catalog.rootFolders.contains { root in
                let rootURL = root.url.standardizedFileURL
                return rootURL != url && selected.url.standardizedFileURL.isEqualOrDescendant(of: rootURL)
            }
        } ?? false
        if !stillReachable, contents.selectedFolder?.url.standardizedFileURL.isEqualOrDescendant(of: url) == true {
            refreshRunner.cancel()
            zoom.closeZoom()
            contents.clear()
            softFrames.reset()
            metadata.clear()
            selection.clear()
            clip.selectFolder(nil, root: nil)
        }
        clip.removeCatalog(at: url)
        await catalog.removeRootCatalog(folder)
    }
}

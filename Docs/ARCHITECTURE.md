# RawBrowse architecture

This document explains how RawBrowse works internally: how the app is put together, who owns which state, how a folder becomes a grid of thumbnails, how CLIP search and SAM 3 Deep Review run, and where everything is stored. It is written for developers who want to change the app. File paths are relative to the repository root.

Last reviewed for version 1.3.3 (December 2026).

## Contents

1. [Overview](#1-overview)
2. [Source layout](#2-source-layout)
3. [App lifecycle](#3-app-lifecycle)
4. [Composition root and state ownership](#4-composition-root-and-state-ownership)
5. [Concurrency model](#5-concurrency-model)
6. [Sandbox and folder access](#6-sandbox-and-folder-access)
7. [Sidebar and folder tree](#7-sidebar-and-folder-tree)
8. [Browsing pipeline: folders, files and thumbnails](#8-browsing-pipeline-folders-files-and-thumbnails)
9. [Image caches](#9-image-caches)
10. [Selection and Zoom](#10-selection-and-zoom)
11. [RAW 9 editing and export](#11-raw-9-editing-and-export)
12. [CLIP indexing and search](#12-clip-indexing-and-search)
13. [SAM 3 Deep Review](#13-sam-3-deep-review)
14. [Close-ups](#14-close-ups)
15. [AI model downloads](#15-ai-model-downloads)
16. [Settings and persisted data](#16-settings-and-persisted-data)
17. [Diagnostics](#17-diagnostics)
18. [Testing](#18-testing)
19. [Package dependencies](#19-package-dependencies)
20. [Extending RawBrowse](#20-extending-rawbrowse)

---

## 1. Overview

RawBrowse is a sandboxed macOS SwiftUI app (Swift 6, macOS 27, Apple Silicon). It has four layers:

- **Scenes and views**: the main browser window, Settings and About.
- **Feature models**: `@Observable @MainActor` classes, one per feature, that own state and coordinate work.
- **Infrastructure**: shared actors for image loading, caching, folder access and task ownership.
- **Swift packages**: RAW parsing, Core AI inference (CLIP, SAM 3), image analysis and close-up evidence.

```mermaid
flowchart TB
    subgraph Scenes["Scenes (SwiftUI)"]
        Main["Main window<br/>FileBrowserView"]
        Set["Settings<br/>SettingsView"]
    end

    Root["FileBrowserViewModel<br/>(composition root)"]

    subgraph Features["Feature models (@MainActor)"]
        Catalog["CatalogStore"]
        Sidebar["SidebarPresentationModel"]
        Contents["BrowserContentsModel"]
        Selection["SelectionModel"]
        Zoom["ZoomModel"]
        RAW9["RAW9EditingSession"]
        CLIP["CLIPFeatureModel"]
        Deep["DeepReviewModel"]
        Downloads["ModelDownloadsModel"]
        Settings["SettingsModel"]
    end

    subgraph Infra["Infrastructure (actors)"]
        Loader["BrowserImageLoader"]
        Caches["Memory and disk caches"]
        Access["CatalogAccess / CatalogAccessLease"]
        Runner["LatestTaskRunner"]
    end

    subgraph Packages["Swift packages"]
        RPK["RawParserKit"]
        PAI["PhotoAIKit<br/>(CLIP, SAM 3)"]
        PAK["PhotoAnalysisKit"]
        PEK["PhotoEvidenceKit"]
        RCC["RawCullCore"]
    end

    Scenes -->|"environment"| Root
    Root --> Features
    Features --> Infra
    Loader --> RPK
    Loader --> Caches
    CLIP --> PAI
    Deep --> PAI
    Deep --> PAK
    Zoom --> PEK
    Main --> RCC
```

Everything runs on the Mac. The only network access is the optional download of AI model files from GitHub.

## 2. Source layout

| Folder | Contents |
|---|---|
| `RawBrowse/Main` | App entry point (`RawBrowseApp`), `AppDelegate` (quit handling), menu commands, the composition root `FileBrowserViewModel` (its AI actions are in `FileBrowserViewModel+AI.swift`), and `BrowserWorkspaceEnvironment`, which injects every model into a scene. |
| `RawBrowse/Features/Browser` | Folder tree, file list, grid, selection, histogram, sidebar and the remembered-folder store. |
| `RawBrowse/Features/Browser/Sidebar` | Sidebar view and rows, Favorites/Locations rows, Home and disk discovery, the access panel and CLIP badges. |
| `RawBrowse/Features/Compare` | Side-by-side comparison of two to four photos. |
| `RawBrowse/Features/Zoom` | Zoom overlay, focus-point markers, metadata panel, XMP rating reader, display preparation (`DisplayReadyImage`). |
| `RawBrowse/Features/RAW9` | RAW 9 adjustments, preview renderer, sidecar store, crop editor and export queue. |
| `RawBrowse/Features/CLIP` | CLIP model loading, index files, index scope, indexing, semantic and similarity search. |
| `RawBrowse/Features/DeepReview` | SAM 3 Deep Review (Find Sharpest): runtime, controller, pipeline, sharpness and subject-detail scoring, verdicts and the thumbnail badge. |
| `RawBrowse/Features/CloseUps` | Adapters between the browser and PhotoEvidenceKit's close-up, face and landmark views. |
| `RawBrowse/Features/EyeState` | Eye state (open, closed, unclear) for detected faces, ported from RawCull: analyzer, thresholds, loader, disk cache and badge. |
| `RawBrowse/Features/ModelDownloads` | Model catalog, GitHub manifest download service, licence acceptance, download UI. |
| `RawBrowse/Features/Settings` | `BrowserSettings`, persistence, memory diagnostics and the Settings tabs. |
| `RawBrowse/Features/About` | About window. |
| `RawBrowse/Infrastructure` | `ObservationScope` (see [5.5](#55-keeping-the-main-thread-free)). |
| `RawBrowse/Infrastructure/CatalogAccess` | Security-scoped access sessions and leases; URL hierarchy helpers; cached folder-URL standardization (`URL+CachedStandardization.swift`). |
| `RawBrowse/Infrastructure/ImageLoading` | `BrowserImageLoader`, memory and disk caches, cache eviction policy. |
| `RawBrowse/Infrastructure/Concurrency` | `LatestTaskRunner`. |
| `RawBrowse/Infrastructure/Logging` | Opt-in performance log and `Logger.process`. |
| `RawBrowse/Resources` | Bundled, checksum-verified model licence texts. |
| `RawBrowseTests` | Swift Testing suites (see [Testing](#18-testing)). |
| `Scripts` | Release script and performance-experiment helpers. |
| `ModelAssets` | Model manifest template, notices and publishing instructions. |

Each feature folder holds its own model, support types and views. A feature never reaches into another feature's internals. Cross-feature behaviour goes through the composition root.

## 3. App lifecycle

### 3.1 Scenes

`RawBrowseApp` declares three scenes:

| Scene | ID | Root view |
|---|---|---|
| Main window | `main-window` | `FileBrowserView` |
| Settings | (Settings scene) | `SettingsView` |
| About | `about-window` | `AboutRawBrowseView` |

The app owns one `FileBrowserViewModel` in `@State`. Every scene except About applies `.browserWorkspace(viewModel)`, which puts the root and all its feature models into the SwiftUI environment, so the main window and Settings share the same models.

All AI actions run in the main window; there is no separate AI window. `RawBrowseCommands` adds two menus:

- **View**: Sort and Filter, and every Zoom display command. The commands reach the Zoom view through `ZoomPresentationState.request(_:)`; their bare keys are handled by the views and only named in the titles.
- **Help**: Keyboard Shortcuts (⌘/).
- **Workspace**: Refresh Folder (⇧⌘R), Preview, Full-Screen Photo, Show/Hide Close-ups, Compare Selected (⌘K), Show in Finder (⌥⌘R), Show Exports, Manage Favorites and Folder Access…, and Image Browser (⌘1).
- **AI**: Search by Description… (⌘F, focuses the toolbar search field), Find Similar Images (⇧⌘F), Find Sharpest (⇧⌘S), the index action the selected folder needs (or Cancel Indexing), Show Index Status and Manage Indexes….

`BrowserPresentationState` holds what the menus and views open together: the index and export popovers, the close-ups panel and the selected Settings tab.

### 3.2 Launch

```mermaid
sequenceDiagram
    participant App as RawBrowseApp
    participant VM as FileBrowserViewModel
    participant S as SettingsModel
    participant C as CatalogStore
    participant D as ModelDownloadsModel
    participant CL as CLIPFeatureModel
    participant SB as BrowserSidebarView

    App->>VM: init (wire feature callbacks)
    App->>VM: loadIfNeeded() in main window .task
    VM->>S: loadSettings() (settings.json)
    VM->>C: loadRememberedCatalogs() (catalogs.json)
    C->>C: resolve bookmarks, start access, load children
    VM->>D: refreshCLIPModels()
    D-->>VM: locationsChanged → activate CLIP and SAM 3 models
    VM->>CL: validateCatalogCLIPIndex for each root
    VM->>VM: select first favorite (else first root)
    SB->>C: refreshLocations() (Home and mounted disks)
```

`loadIfNeeded()` runs once; later calls await the same task.

### 3.3 Quit

`AppDelegate.applicationShouldTerminate` returns `.terminateLater` and runs an async shutdown:

1. If RAW 9 exports are still running, ask whether to wait, cancel them or keep the app open.
2. Call `FileBrowserViewModel.prepareForTermination()`, which:
   - sets `isShuttingDown` (all scenes are disabled);
   - waits for launch work, pending RAW 9 sidecar saves, the export queue and settings saves;
   - cancels indexing, Deep Review and downloads, then deactivates the SAM 3 and CLIP runtimes;
   - saves settings again in case an index summary was written while waiting.
3. If anything could not be saved, show an alert and keep the app open. Otherwise quit.

Closing the last window quits the app.

## 4. Composition root and state ownership

`FileBrowserViewModel` (`RawBrowse/Main/FileBrowserViewModel.swift`) creates every feature model and connects them. Feature models do not hold references to each other. They expose callback closures, and the root wires them in `init`:

```mermaid
flowchart LR
    Contents["BrowserContentsModel"] -- "filesChanged / scanFinished" --> Root["FileBrowserViewModel"]
    Contents -- "childrenDiscovered" --> Catalog["CatalogStore"]
    Catalog -- "hierarchyChanged" --> Root
    Root -- "hierarchyDidChange()" --> Sidebar["SidebarPresentationModel"]
    Catalog -- "rootChildrenDiscovered" --> Sidebar
    Catalog -- "folderChanged" --> Contents
    Sidebar -- "accessRequired" --> Root
    CLIP["CLIPFeatureModel"] -- "displayedFilesChanged" --> Root
    CLIP -- "indexPresenceChanged" --> Catalog
    Downloads["ModelDownloadsModel"] -- "locationsChanged" --> Root
    Downloads -- "prepareForRemoval" --> Root
    Root -- "replaceDisplayedFiles" --> Selection["SelectionModel"]
    Root -- "activateModel" --> CLIP
    Root -- "activateModel" --> Deep["DeepReviewModel"]
```

The root also implements the operations that span several features:

| Operation | What it coordinates |
|---|---|
| `selectFolder(_:)` | Ask for access to a locked location, check folder access, cancel Deep Review and Zoom, clear the selection and search results, start the folder scan, tell CLIP which folder and index root are selected. |
| `refreshSelectedFolder()` | Rescan the folder, revalidate its index and restore the previous selection. |
| `requestAccess(to:)` | Show the access panel and add the granted folder (see [6.4](#64-granting-access-to-a-location)). |
| `addFavorite(_:)`, `removeRootCatalog(_:)`, `clearRememberedCatalogs()` | Change remembered folders and reset the features that depended on them. |
| `openZoom`, `navigateSelection(by:)` | Move the selection and keep Zoom in step. |
| `searchByDescription()`, `findSimilar(to:)`, `findSharpest()` | The AI actions, in `FileBrowserViewModel+AI.swift`. Search and Find Similar report why they can't run (`CLIPFeatureModel.searchUnavailableReason`). Find Sharpest holds access leases for the selected files, passes CLIP labels to Deep Review and focuses the sharpest frame when the run finishes, if the selection is unchanged. |
| `prepareForTermination()` | The quit sequence above. |

The displayed file list is a single source of truth: `SelectionModel.displayedFiles` holds either the folder's files (`BrowserContentsModel.files`, sorted and filtered by `BrowserArrangement`) or the semantic search results (`CLIPFeatureModel.semanticFiles`). The grid, Zoom navigation and Deep Review all read from it.

## 5. Concurrency model

RawBrowse uses Swift 6 strict concurrency. The rules below keep long-running work off the main thread and stop stale results from reaching the UI.

### 5.1 Isolation

| Kind | Examples | Isolation |
|---|---|---|
| Feature models and view state | `CatalogStore`, `ZoomModel`, `CLIPFeatureModel`, `RAW9ExportQueue` | `@Observable @MainActor` |
| Shared services with internal state | `BrowserImageLoader`, `MemoryImageCache`, `ThumbnailDiskCache`, `FullSizeJPGDiskCache`, `RAW9PreviewRenderer`, `RAW9SidecarStore`, `CLIPIndexStore` | `actor` |
| Pure computation | `CLIPIndexScope`, `SidebarIndexState`, `CLIPIndexList`, scorers, `DiskCachePolicy` | `nonisolated` enums and structs |
| Heavy work that must leave the caller's actor | `CLIPSearchEngine.synchronize/search`, `RawBrowseDeepAIReviewPipeline.review`, `BrowserImageLoader.resizedPreview`, `DisplayReadyImage.prepare`, SAM 3 loading (`DeepAIReviewRuntime.loadSAM3`), RAW 9 export | `@concurrent` functions or `Task.detached` |

### 5.2 Replaceable operations

Many UI operations are "latest wins": selecting another folder must cancel the previous scan, and a slow result must never overwrite a newer one. `LatestTaskRunner` (`Infrastructure/Concurrency/LatestTaskRunner.swift`) owns one such operation:

- `start { token in ... }` cancels the previous task and runs the new one with a fresh token.
- The operation checks `runner.isCurrent(token)` before publishing, because cancellation alone cannot stop non-cooperative work from returning.
- `cancelAndWait()` cancels and waits for every outstanding task, which shutdown and model removal need.

Other places use the same idea with their own tokens or generations:

- `ThumbnailPresentationModel` keeps a generation UUID and re-checks the file's fingerprint before showing an image.
- `BrowserImageLoader` has a `cacheGeneration` that is bumped when caches are cleared, so in-flight work is discarded.
- `CLIPFeatureModel` uses `indexingID` and `indexValidationID`.
- `ZoomModel` uses `renderOperationID`.
- `DeepAIReviewController` uses a run generation.

### 5.3 Shared in-flight work

`BrowserImageLoader` keeps dictionaries of in-flight tasks keyed by URL and size (`thumbnailTasks`, `extractedJPGTasks`, `developedTasks`). A second request for the same image awaits the existing task instead of decoding again. Callers that go away stop waiting without cancelling the shared work, so a later request can still reuse its result.

### 5.4 Ownership of writers

Some work must finish even if the view that started it disappears:

- **CLIP indexing**: `CLIPFeatureModel.beginIndexing` keeps the writer until it exits, even after cancellation, and refuses a new writer until then.
- **RAW 9 exports**: `RAW9ExportQueue` has its own worker task, which never belongs to a view's `.task`.
- **Developed RAW previews**: `developedPreview(for:)` runs in a task that is independent of the Zoom caller, so the disk cache still gets the result.

### 5.5 Keeping the main thread free

Instruments traces showed four kinds of main-thread cost. Each has a fixed pattern:

- **Whole-view rebuilds.** SwiftUI re-runs a view's whole `body` when any observable property read there changes. `ObservationScope` (`Infrastructure/ObservationScope.swift`) runs a section in its own `body`, so its reads are tracked separately. The zoom overlay's image layer, top bar, control row and RAW panel, the grid's context menus, overlay and status bar, and each toolbar button use one. When a large view reads several models, wrap each section that reads its own state in a scope.
- **One value read by many views.** `RAW9EditingSession` manages observation by hand. Readers of `raw9Adjustments` see every change; `adjustment(_:)` is observed per field, and `setAdjustments` notifies only the fields that changed. Each RAW slider reads only its own field, and the zoom image layer reads only crop and straightening. `RAW9EditingSession.observedFields` must list every `RAW9Adjustments` property; a test checks it.
- **Image decode in the frame commit.** Core Animation decodes and color-converts a `CGImage` on the main thread when it is first shown. `DisplayReadyImage.prepare` redraws zoom images off the main actor into a bitmap in the main screen's color space and Core Animation's pixel layout (16-bit RAW previews stay 16-bit). `ZoomModel` prepares every image before assigning `zoomImage`.
- **`stat` calls.** `URL.standardizedFileURL` calls `stat` to learn whether a path is a folder. `cachedStandardizedFileURL` remembers folder results (files and missing paths are not cached) and is used by sidebar rows, `CLIPIndexScope`, `SidebarIndexState` and catalog lookups. Use it for folder URLs read during view updates.

## 6. Sandbox and folder access

RawBrowse runs in the macOS App Sandbox (`RawBrowse.entitlements`):

| Entitlement | Why |
|---|---|
| `com.apple.security.app-sandbox` | Run sandboxed. |
| `com.apple.security.files.user-selected.read-write` | Read photos and write sidecars, exports and indexes in folders the user grants. |
| `com.apple.security.files.bookmarks.app-scope` | Remember granted folders across launches with security-scoped bookmarks. |
| `com.apple.security.network.client` | Download AI models. |

Inside the sandbox, the app can read a folder only after the user grants it through an Open panel. That permission is then stored as a security-scoped bookmark.

### 6.1 Remembered folders

`RememberedCatalog` is one entry in `Application Support/RawBrowse/catalogs.json`:

```swift
struct RememberedCatalog: Codable {
    let path: String
    let bookmarkData: Data?      // security-scoped bookmark
    var isLocationGrant: Bool?   // true: unlocks Home or a disk, not a favorite
}
```

`RememberedCatalogStore` reads, writes and resolves these. `CatalogStore` keeps them in `rememberedCatalogs`, keyed by standardized URL, and derives:

- `rootFolders`: every granted folder (favorites and location grants);
- `grantURLs`: the location grants;
- `favoriteFolders`: `rootFolders` minus the grants.

A failed load sets `catalogLoadFailed`, and saving stays disabled until a load succeeds, so a read error never overwrites the user's file. Entries whose bookmarks cannot be resolved (for example, a disconnected disk) are kept. `unavailableCatalogNotice` reports them in a message at the bottom of the window that disappears after six seconds, and they are tried again when a disk mounts. `savedCatalogs` lists every entry, available or not, for **Settings › Catalogs**, where each can be deleted. Load and save errors still use the `catalogError` alert.

### 6.2 Access sessions and leases

macOS requires `startAccessingSecurityScopedResource()` before reading a bookmarked folder, and a matching `stop...` afterwards. RawBrowse wraps this in two types (`Infrastructure/CatalogAccess/CatalogAccess.swift`):

- `CatalogAccessLease`: one balanced start/stop pair. Access stops when the lease is deallocated.
- `CatalogAccess.shared`: one long-lived lease per granted root. `lease(for: url)` returns the lease of the deepest root that contains `url`.

Background work holds a lease for as long as it runs:

```swift
let access = CatalogAccess.shared.lease(for: url)
let task = Task {
    defer { withExtendedLifetime(access) {} }
    // read files under url
}
```

This pattern appears in the image loader, scans, indexing, Deep Review and exports. Releasing the session (for example, removing a favorite) never revokes access that a running task still holds.

### 6.3 Favorites and locations

The sidebar has two sections:

- **Favorites**: folders the user added (`favoriteFolders`).
- **Locations**: the user's home folder and every mounted disk except the startup disk, from `SidebarLocation.current()`.

`SidebarLocation.realHomeDirectory()` reads the home folder from `getpwuid`, because inside the sandbox `homeDirectoryForCurrentUser` points to the app container. The disk list comes from `FileManager.mountedVolumeURLs` and is refreshed on `NSWorkspace.didMountNotification` and `didUnmountNotification`.

A location is **locked** until a remembered root covers it (`CatalogStore.isAccessible`). Locked rows show a lock icon.

### 6.4 Granting access to a location

```mermaid
sequenceDiagram
    actor User
    participant Row as FolderOutlineRow
    participant SB as SidebarPresentationModel
    participant VM as FileBrowserViewModel
    participant Panel as FolderAccessPanel
    participant C as CatalogStore

    User->>Row: click arrow or row of locked "Home"
    Row->>SB: setFolder(expanded: true)
    SB->>VM: accessRequired(folder)
    VM->>Panel: request(url, name)
    Panel-->>User: NSOpenPanel opened at Home
    User->>Panel: Allow Access
    Panel-->>VM: allowed URL
    alt allowed folder is the location or above it
        VM->>C: addRootFolder(url, asLocationGrant: true)
    else another folder
        VM->>C: addRootFolder(url) as a favorite
    end
    C->>C: start access, remember bookmark, load children
    VM->>SB: expand the folder
    VM->>VM: selectFolder(folder)
```

Only one access request runs at a time (`accessRequestTask`). The result is logged under the `FolderAccess` category of the `no.blogspot.RawBrowse` subsystem.

## 7. Sidebar and folder tree

### 7.1 Data

`CatalogStore` holds the tree:

- `rootFolders`: top-level granted folders;
- `folderChildren[folderID]`: loaded children of each folder;
- `locations`: Home and disks;
- `foldersByID`: a lookup of every known folder, rebuilt in `hierarchyDidChange()`;
- `indexedFolderURLs`: loaded folders that hold their own CLIP index (from `BrowserFolderItem.hasCLIPIndex`).

Children load lazily. `loadChildrenIfNeeded(for:)` lists one level with `BrowserImageLoader.discoverFolders(at:)`, which also counts supported images in each child and checks for a `.clipbench` index. Hidden folders and package contents are skipped. Favorites expand automatically once their children are known; Home and disks stay as the user left them.

### 7.2 Rows

`SidebarPresentationModel` flattens the tree into `favoriteRows` and `locationRows`. Each `SidebarRow` carries its section, folder, depth and (for top rows) its location. A folder can appear twice, once under Favorites and once inside Home, so row IDs combine the section and the path. `visibleSidebarFolders` and `depthByID` give the flattened order for keyboard navigation (↑ ↓ to move, ← → to collapse and expand).

`FolderOutlineRow` draws a row. It shows:

- the disclosure arrow (clicking the rest of the row selects the folder and expands it, ↑ ↓ only select), folder or location icon and name;
- a lock icon for a locked location;
- the CLIP badge (see [12.6](#126-sidebar-badges-and-panels));
- the image count.

Right-clicking a row offers Allow Access…, Add to Favorites or Remove from Favorites.

The sidebar has no footer. The CLIP status of the selected folder is on the toolbar's **Checks** button ([12.6](#126-sidebar-badges-and-panels)), and **Settings › Catalogs** forgets all favorites and folder access.

## 8. Browsing pipeline: folders, files and thumbnails

```mermaid
flowchart TD
    A["User selects a folder"] --> B["FileBrowserViewModel.selectFolder"]
    B --> C{"Locked location?"}
    C -- yes --> D["requestAccess (access panel)"]
    C -- no --> E["Check access and cancel Deep Review, Zoom, search"]
    E --> F["BrowserContentsModel.scan(folder, lease)"]
    F --> G["discoverFolders + discoverSupportedFiles<br/>(in parallel, off the main actor)"]
    G --> H["childrenDiscovered → CatalogStore"]
    G --> I["files published"]
    I --> J["SelectionModel.replaceDisplayedFiles<br/>(nothing selected)"]
    J --> K["BrowserGridView (LazyVGrid)"]
    K --> L["BrowserThumbnailCell per visible file"]
    L --> M["ThumbnailPresentationModel.load"]
    M --> N["BrowserImageLoader.thumbnail(url, 200 px)"]
    E --> O["CLIPFeatureModel.selectFolder<br/>(find covering index)"]
```

### 8.1 Supported files

`SupportedFileType` and `RawFormatRegistry` (RawParserKit) decide which files appear: the RAW formats that RawParserKit recognises (including Sony ARW and DNG), plus JPEG, HEIC/HEIF, TIFF and PNG. `BrowserImageLoader` makes HEIC thumbnails itself, because RawParserKit does not handle them. Discovery is non-recursive; subfolders appear in the sidebar.

`BrowserContentsModel.scan` also starts a `FolderWatcher` (FSEvents) on the folder. Changes to supported images, XMP sidecars and subfolders directly inside it call `applyDiskChange`, which lists the folder again without clearing the grid. Unchanged files keep their `BrowserFileItem.id`; rewritten files keep it too but get a new `revision`, so their cells request a new thumbnail. If the selected file was deleted, the nearest remaining file is selected and Zoom closes. Search results and the CLIP index status are not updated by the watcher.

### 8.2 Thumbnail request path

`BrowserImageLoader.thumbnail(for:targetSize:)` looks for an image in this order:

```mermaid
flowchart LR
    R["thumbnail(url, size)"] --> M{"MemoryImageCache?"}
    M -- hit --> Done["NSImage"]
    M -- miss --> T{"In-flight task<br/>for url+size?"}
    T -- yes --> W["await existing task"] --> Done
    T -- no --> Dk{"ThumbnailDiskCache?"}
    Dk -- hit --> SM["store in memory"] --> Done
    Dk -- miss --> P["RawParserKit<br/>RawImageLoader.thumbnail"]
    P --> S1["store in memory"]
    S1 --> S2["encode JPEG, store on disk"]
    S2 --> Done
```

Every cache key includes `ImageSourceFingerprint.key(for:)`: path, device, inode, size, modification time and change time. If a file is replaced or edited in place, the key changes and stale images are not shown. `ThumbnailPresentationModel` re-checks the fingerprint after loading, so a cell never shows an image of an older version of the file.

### 8.3 Preview path

Zoom asks `BrowserImageLoader.previewImage(for:maxPixelSize:)`:

1. `PreviewMemoryCache` (keyed by fingerprint and size).
2. In-flight task for the same URL.
3. For JPEG, PNG and TIFF: load the original file.
4. For RAW: `FullSizeJPGDiskCache`, then `RawImageLoader.previewImage` from RawParserKit, which prefers a matching `.jpg` file next to the RAW file and otherwise extracts the embedded preview. The embedded JPEG bytes are saved to the disk cache unchanged when possible.
5. Optional resize to `maxPixelSize` (`@concurrent`).

`developedPreview(for:)` renders a full-size JPEG from the RAW data itself (`SonyRawFormat.createFullSizeJPEG(useRAW9: true)`) and caches it as a separate disk-cache variant.

`clearImageCaches()` bumps `cacheGeneration`, clears memory and disk caches and makes in-flight work drop its results.

## 9. Image caches

| Cache | Type | Holds | Key | Limit | Location |
|---|---|---|---|---|---|
| `MemoryImageCache` | actor over `NSCache` | Grid thumbnails (`NSImage`) | fingerprint + pixel size | `gridCacheSizeMB` (default 768 MB), 3000 items | memory |
| `PreviewMemoryCache` | struct owned by the loader | Zoom previews (`CGImage`), LRU | fingerprint + size | `memoryCacheSizeMB` (768 MB), `maxCachedExtractedJPGs` (4) | memory |
| `ThumbnailDiskCache` | actor | JPEG thumbnails | hash of fingerprint + size | 1 GB | `~/Library/Caches/RawBrowse/Thumbnails` (inside the container) |
| `FullSizeJPGDiskCache` | actor | Embedded RAW previews and developed RAW JPEGs | hash of fingerprint + variant | 8 GB | `~/Library/Caches/RawBrowse/FullsizeJPGs` |
| `RAW9RenderedPreviewCache` | struct in `RAW9PreviewRenderer` | Rendered RAW 9 previews | URL, file size and date, adjustments, size, bit depth | byte limit | memory |
| Subject masks | PhotoAIStorage stores | SAM 3 masks | image + prompt + model | n/a | memory and `~/Library/Caches/RawBrowse/SubjectMasks-v2` |
| `EyeStateCache` | struct | Eye-state results (JSON) | SHA-256 of the file URL; record checked against a signature | records unused for 30 days are pruned | `~/Library/Caches/RawBrowse/EyeState` |

Disk caches use `DiskCachePolicy`: it records each file's size, uses the file's modification date as its last-use time (so recency survives restarts) and evicts the least recently used files when the total exceeds the limit. **Settings › Cache** shows the sizes and clears them; **Settings › Memory** sets the memory limits. The eye-state cache is not managed by `DiskCachePolicy` or Settings › Cache: its records are small and the loader prunes them itself (see [14.1](#141-eye-state)).

## 10. Selection and Zoom

### 10.1 Selection

`SelectionModel` holds `displayedFiles`, the primary `selectedFileID` and the multi-selection `selectedFileIDs`, with an anchor for Shift-click ranges. `replaceDisplayedFiles(_:selectFirst:)` keeps the selection where possible when the list changes. Opening a folder selects nothing; search results start at the best match. `makeCurrent(_:)` selects a photo that is opened from outside the selection, so the current photo is always a selected one and Close-ups follow it. Keyboard navigation in the grid and in Zoom goes through `FileBrowserViewModel.navigateSelection(by:)`.

`ReviewKeyboardScope` limits keyboard shortcuts to the window they belong to, and lets text fields and sheets receive their own keys.

`BrowserArrangement` holds the sort key, direction and rating filter; only the sort order is stored (`UserDefaults`). `BrowserMetadataModel` reads capture times and ratings for the open folder, four files at a time, through `BrowserFileMetadataReader`, which caches by the fingerprints of the file and its sidecar. Sorting and filtering apply only when the whole folder has been read, so thumbnails do not move during loading. `FileBrowserViewModel+Arrangement.swift` applies them (`rearrange()`) and moves a selection that was deleted or filtered out to the nearest shown file (`reconcileSelection`). Capture times compare as local text without time zones.

`CompareModel` keeps the compared files, one shared scale and a center per photo as a fraction of its size, so each photo pans on its own. The zoom filmstrip adds photos to the selection with `toggleFileSelectionKeepingCurrent` / `extendFileSelectionKeepingCurrent`, which keep the zoomed photo current; `compareSelected` closes Zoom before opening the comparison. `CompareView` draws native-size previews from `BrowserImageLoader.previewImage`, or with `showsRAW` developed images from `CompareImageLoader`: RAW 9 with unsaved edits, the sidecar or defaults, in that order, and `developedPreview` for cameras RAW 9 does not support. It never changes `RAW9EditingSession`. Files that leave `displayedFiles` leave the comparison.

### 10.2 Zoom

`ZoomModel` owns the open file, the displayed image, metadata and RAW 9 state. `ZoomPresentationState` holds pure view state such as visibility, zoom mode and overlay toggles. `openZoom(for:)`:

1. Starts a new render operation (`renderOperationID`) and takes an access lease.
2. Loads metadata (`RawParserKit.RawImageLoader.metadata`) and the XMP rating (`XMPRatingReader`) in parallel.
3. In **JPG** mode, loads the preview (see [8.3](#83-preview-path)).
4. In **RAW 9** mode, restores the adjustments sidecar and renders through `RAW9PreviewRenderer` at the display's size. Zooming in switches to native-resolution rendering (`updateRAWPreviewViewport`).
5. Prepares the image for display with `DisplayReadyImage` (see [5.5](#55-keeping-the-main-thread-free)) before assigning `zoomImage`.

`BrowserZoomOverlayView` draws the image with pan and zoom, the focus point, the histogram (RawCullCore's `HistogramCalculator` via `BrowserHistogramCalculator`) and the metadata panel. `BrowserHistogramCalculator.clipping(from:)` counts clipped pixels in a sample bounded to the same 512 px: a highlight when any channel is 255, a shadow when all channels are 0. `BrowserHistogramClipping` flags a warning at 0.05 % or more, and `BrowserHistogramView` shows it as a marker in each top corner. XMP ratings and rejects are read only. RawBrowse never writes XMP.

`ZoomFilmstripView` sits below the image (a bottom safe-area inset, so it never covers the photo) and lists `SelectionModel.displayedFiles` as small thumbnails. It uses the grid's thumbnail size and therefore its caches, scrolls to the current file, and opens another through `FileBrowserViewModel.showInZoom(_:)`. Image-only view (H) removes it. Its height is fixed. The soft-frame status (`SoftFrameStatusView`) and `SoftFrameHighlightMenu` are in the window toolbar with fixed widths, so a new photo does not move the layout.

## 11. RAW 9 editing and export

```mermaid
flowchart LR
    UI["Zoom RAW 9 controls"] --> Session["RAW9EditingSession<br/>(current adjustments)"]
    Session -- "save after 300 ms" --> Store["RAW9SidecarStore (actor)<br/>photo.ARW.rawcull-raw9.json"]
    Session --> Zoom["ZoomModel.refreshRAW9Preview"]
    Zoom --> Renderer["RAW9PreviewRenderer (actor)<br/>CIRAWFilter, decoder version 9"]
    Renderer --> Img["Preview CGImage"]
    UI -- "Export…" --> Queue["RAW9ExportQueue (FIFO)"]
    Queue --> Exp["@concurrent export<br/>full-resolution render + ImageIO write"]
```

- **Support check**: `RAW9Support.isSupported(for:)` asks Core Image whether a `CIRAWFilter` with decoder version 9 can open the file.
- **Adjustments**: `RAW9Adjustments` holds white balance, exposure, noise reduction, sharpness, detail contrast, contrast, saturation, vibrance, shadows, tone, straightening and crop. It also holds optional decoder options: local tone map, highlight recovery, color noise reduction, detail, moiré reduction, despeckle, lens correction and gamut mapping. `nil` keeps the photo's decoder default, so older sidecars load unchanged. Contrast is `toneContrast`, a curve around middle gray in gamma-encoded sRGB (`RAW9ContrastCurve`); saturation, vibrance and contrast are Core Image filters after the decoder. `overallContrast` is the earlier, linear-light contrast: it is still read and rendered so old edits keep their look, and moving the slider replaces it.
- **Decoder defaults and support**: `RAW9ToneDefaults` carries each photo's decoder defaults and the `CIRAWFilter` `is…Supported` flags (`isLoaded` is false until read). The renderer sets an option only when the decoder supports it, and restores the default when the adjustment is `nil`, since the filter is reused. `RAWAdjustmentControls` hides unsupported decoder sliders and keeps their saved values; unsupported lens correction and highlight recovery are dimmed with a note.
- **Edited / Unedited**: `ZoomModel.setShowsUneditedRAW(_:)` renders `ZoomModel.uneditedAdjustments(from:)`: defaults plus the current crop and straightening. `ZoomModel` keeps the latest edited and unedited fit-size renders (not native-size ones) so switching is instant, because the renderer's cache keeps one adjustment version per photo. The view turns the compare off on any adjustment change, and `openZoom` turns it off for each photo. Key: `\` (`ZoomOverlayKeyAction.toggleUneditedRAW`).
- **Session**: `RAW9EditingSession` keeps one current set of adjustments, a copy/paste buffer and pending saves per file. It tracks unsaved revisions and failed saves, and offers a retry. Undo and redo keep whole snapshots per photo, in memory only (`EditHistory`); `beginEditGroup()` and `endEditGroup()` make a slider drag one step. Pasting keeps the photo's crop and straightening unless `includingCrop` is set. Adjustments are observed per field, so a slider rebuilds only when its own value changes (see [5.5](#55-keeping-the-main-thread-free)).
- **Sidecars**: `RAW9SidecarStore` writes `<original filename>.rawcull-raw9.json` next to the photo (format version 1), validates values on load, and never modifies the RAW file.
- **Rendering**: `RAW9PreviewRenderer.zoom` reuses its `CIRAWFilter` and a small cache of rendered previews. Previews render at the display size in 8-bit or 16-bit (**Settings › Images**). Exports always render at full resolution.
- **Export**: `RAW9ExportQueue.shared` runs one job at a time. It takes security-scoped access for the source and destination when the job is queued, so a queued job keeps working after Zoom closes. Exports write supported ImageIO types plus 10-bit HEIF and OpenEXR, keep EXIF, lens and GPS data, update dimensions and orientation, and drop MakerNotes. Failures are kept for retry.

## 12. CLIP indexing and search

### 12.1 Model activation

`ModelDownloadsModel` reports installed model locations. The root calls `clip.activateModel(at:)`, and `CLIPFeatureModel` validates the bundle with `CLIPModelManager` and creates a `CoreAICLIPProvider` (PhotoAIKit). `clipModelStatus` drives the UI. Without a provider, index status is `.modelRequired`.

### 12.2 Index files and coverage

An index lives in a hidden folder inside the indexed folder:

```text
<folder>/.clipbench/clip-<first 16 bytes of SHA-256(model fingerprint)>.clipindex
```

The file is a binary property list of `CLIPPersistedIndex`: schema version, backend descriptor, `updatedAt`, and one `CLIPIndexEntry` per image (source, `SourceFingerprint` of path, size and modification date, and the embedding artifact). Each model gets its own file.

**Coverage rule:** an index covers its folder and every subfolder. `CLIPIndexScope.owner(of:root:)` walks up from a folder to the outermost granted root and returns the nearest folder that holds an index. `CLIPFeatureModel` keeps:

| Property | Meaning |
|---|---|
| `selectedFolderURL` | Folder shown in the browser. |
| `selectedRootURL` | Outermost granted root containing it; the owner search stops here. |
| `indexDirectoryURL` | The covering index, or nil. |
| `suggestedIndexRootURL` | Where "index the whole …" points when nothing covers the folder: the outermost favorite, else the folder itself. Never Home or a disk. |

```mermaid
flowchart TD
    H["Home (location)"] --> P["Pictures_raw (favorite)<br/>.clipbench ✓"]
    P --> Y1["2025"]
    P --> Y2["2026"]
    Y2 --> B["Birds"]
    H --> O["Other"]
    O --> T["Trip<br/>.clipbench ✓"]

    classDef own fill:#d9f2d9,stroke:#2e7d32
    classDef inherited fill:#eef7ee,stroke:#81c784
    class P,T own
    class Y1,Y2,B inherited
```

Here *Birds* is covered by the index in *Pictures_raw*; *Other* has no index; *Trip* has its own.

### 12.3 Validation

`validateCatalogCLIPIndex(at:)` loads the index with `CLIPSearchEngine.validateIndex` and compares it with the images on disk (`CLIPImageDiscovery.sources`, recursive). The result is a `CLIPIndexStatus`:

| Status | Meaning |
|---|---|
| `.valid(indexed, updatedAt)` | Every image matches. |
| `.needsUpdate(missing, changed, removed)` | Images were added, changed or removed. Search still works. |
| `.invalid(reason)` | Unreadable, or built with another model or schema. |
| `.notFound` | No index file. |
| `.checking`, `.modelRequired`, `.noFolderSelected` | Transitional states. |

Statuses are cached per index directory in `indexStatuses`, so sidebar rows can show the health of every index that has been checked.

CLIP indexing covers JPEG, PNG, HEIC/HEIF, TIFF and Sony ARW (`CLIPImageDiscovery.supportedExtensions`), which is narrower than the formats the browser shows.

### 12.4 Indexing and absorbing nested indexes

```mermaid
sequenceDiagram
    actor User
    participant Panel as Index popover / Settings
    participant CL as CLIPFeatureModel
    participant Scope as CLIPIndexScope
    participant Eng as CLIPSearchEngine
    participant FS as File system

    User->>Panel: Create / Update / Rebuild Index
    Panel->>CL: requestIndexing(directory, origin)
    CL->>Scope: nestedIndexDirectories(under:) (off main actor)
    alt nested indexes found
        CL-->>Panel: pendingIndexAbsorption
        Panel-->>User: "Replace indexes in subfolders?"
        User->>Panel: Index and Replace
        Panel->>CL: confirmIndexing(pending)
    end
    CL->>CL: beginIndexing (single writer)
    CL->>Eng: synchronize(directory, absorbing: nested)
    Eng->>FS: discover images, load own + nested entries
    Eng->>Eng: reuse unchanged entries, embed the rest
    Eng->>FS: save index (atomic write)
    Eng-->>CL: CLIPIndexSummary
    CL->>FS: move nested .clipbench folders to the Trash
    CL->>CL: revalidate, update sidebar presence flags
```

Details:

- **Reuse**: `CLIPIndexReuse.entriesByPath` merges the folder's own entries with the nested ones; its own entries win. An entry is reused only when its fingerprint and model descriptor still match; anything else is embedded again with `SimilarityArtifactIndexer`.
- **Writer**: `CLIPIndexStore` writes through one shared `CLIPIndexWriter` actor, with a cancellation check just before the atomic write. A cancelled run leaves the previous index untouched.
- **Removal**: absorbed `.clipbench` folders are removed only after the new index is saved. `moveIndexFolderToTrash` falls back to renaming the folder to `.clipbench-absorbed-<timestamp>` if the Trash is unavailable. Failures are reported; the new index stays valid.
- **Progress**: `indexingProgress` publishes completed and total counts and the current file name.

### 12.5 Search

- **Text search**: `CLIPSearchEngine.search(text:limit:)` embeds the query and ranks every entry by similarity. Results become `semanticFiles`, which replace the displayed files until cleared.
- **Find Similar**: `CLIPSimilaritySearch.results(in:anchorURL:limit:)` ranks entries by similarity to the selected image's stored embedding, excluding the image itself.
- **Subject labels**: `classifySubjects(in:)` scores a few prompts ("a photo of a bird", …) for Deep Review.

Text search runs from the search field in the main window's toolbar (`.searchable` in `FileBrowserView`); clearing the field returns to the folder. Find Similar is on the thumbnail context menu and in the **AI** menu.

Search always uses the index that covers the selected folder, so it searches that index's whole tree. The result limit is `semanticSearchLimit` (10–500, default 50).

### 12.6 Sidebar badges and panels

`SidebarIndexState.badge(...)` turns a folder, its owner and the owner's cached status into a `SidebarIndexBadge`:

| Badge | When |
|---|---|
| `ownIndex(.current)` green "CLIP" | Folder holds a valid index. |
| `ownIndex(.needsUpdate(n))` amber "CLIP · n new" | Folder holds an index that needs an update. |
| `ownIndex(.invalid)` red | Index cannot be used. |
| `ownIndex(.unchecked)` plain "CLIP" | Index present but not validated yet. |
| `inherited(owner)` no badge | An index above covers the folder. The row stays clean; the index popover names the covering index. |
| `notIndexed` dashed "No index" | Top-level favorite with no coverage. |
| `indexing` spinner | This folder is being indexed. |
| `hidden` | Nested folder without coverage. |

`ChecksToolbarButton` shows the state in its icon (orange: needs an update, red: can't be used, a ring while indexing). Its popover holds `CLIPIndexSection` and `SoftFramesSection`; the first shows the status of the covering index, says whether it is "in this folder" or "inherited from …", and offers Update, Rebuild or Create. `FileBrowserViewModel.clipIndexAction` decides which action applies, for the popover, the AI menu and `SearchIndexPromptView`, which appears below the toolbar while the search field is in use and the folder has no usable index (`searchIndexPrompt`). Home and disks themselves never offer to be indexed. The question about replacing nested indexes is asked in the main window, so the popover closes first. **Settings › CLIP Indexes** lists every index in the loaded tree (`CLIPIndexList`) and offers the same actions for any of them.

## 13. SAM 3 Deep Review

Deep Review ranks a burst of similar photos by how sharp the subject is. It combines whole-frame sharpness (PhotoAnalysisKit), CLIP subject labels, the camera's autofocus point and a SAM 3 subject mask. Users see it as **Find Sharpest** in the main window.

```mermaid
flowchart TD
    Sel["Selected files"] --> Prep["DeepReviewModel.startDeepReview<br/>(preparation)"]
    Prep --> L["CLIP labels (classifySubjects)"]
    Prep --> M["Metadata: AF point, ISO, aperture"]
    Prep --> Th["1024 px thumbnail"]
    Th --> BS["BurstSharpnessScorer.measure<br/>(PhotoAnalysisKit)"]
    BS --> Rel["relativeScores (1.0 = sharpest in burst)"]
    L & M & Rel --> Cand["DeepAIReviewInputCandidate[]"]
    Cand --> Pick["selectedCandidates by scope<br/>Automatic: 12 sharpest · Fast: first 8 · Full: all"]
    Pick --> Loop["For each candidate (@concurrent pipeline)"]
    Loop --> Dec["Decode image ≤ 2048 px"]
    Dec --> Mask["SAM 3 mask via SubjectMaskSelector<br/>prompts from preset and label"]
    Mask --> Score["SubjectMaskFocusScorer v3<br/>(edge energy inside the mask, ISO-aware)"]
    Score --> Outline["SubjectOutlineMeasurer<br/>animal and head in the full-size preview<br/>(skipped for people and cars)"]
    Outline --> Scale["comparable: one scale for the burst"]
    Scale --> Res["DeepAIReviewResult<br/>ranked candidates"]
    Res --> Ver["DeepAIReviewAssessor<br/>verdicts + focus warnings"]
    Ver --> Grid["Thumbnail badges<br/>sharpest frame focused"]
```

Main types:

- `DeepReviewModel`: activates SAM 3, prepares candidates and starts a run.
- `DeepAIReviewRuntime`: validates and loads the SAM 3 bundle off the main actor (`loadSAM3`, `@concurrent`; validation hashes every file), ignores the result if the activation was cancelled, and installs `CoreAISAM3Provider` into a `SegmentationService` with memory and disk mask stores (`SubjectMaskRepository`, `SubjectMaskSelector`). Masks are cached at `~/Library/Caches/RawBrowse/SubjectMasks-v2`.
- `DeepAIReviewController`: the observable state machine (`idle → preparing → running → completing → completed`, or `cancelled` / `failed`). It owns cancellation and run generations, and serves masks for the Zoom subject outline. It also exposes what the main window shows: `runProgress` for the bottom bar, `failureMessage`, and `latestAssessmentsByFileID` for the thumbnail badges.
- `RawBrowseDeepAIReviewPipeline` (in `DeepAIReviewFeature.swift`): the `@concurrent` loop that decodes each image, chooses prompt attempts (`promptAttempts(preset:subjectLabel:)`), gets the mask and scores it. Issues such as `poorMaskQuality` or `backgroundDetailDominated` are recorded per candidate.
- `SubjectOutlineMeasurer`: finds the animal and its head with SAM 3 (`SAM3SubjectOutlineFinder`, 2048 px) and measures both in the full-size preview. Results are kept in memory until the model changes; a fallback after a model error is not kept.
  - The outline score compares frames within the review. The head score has a fixed limit (`SubjectHeadDetail.possiblySoftLimit`), so it also finds bursts that are soft throughout. The limit comes from tagged photos of animals, mostly birds; see `Docs/Results` in RawCull-test.
  - `mayShowAnimals` skips the measurement when CLIP mostly sees people or cars. `comparable` uses outline scores for the whole review when at least half the frames show an animal, and subject detail for the whole review otherwise, so the two scales never mix.
- `DeepAIReviewAssessor` (in `DeepAIReviewVerdict.swift`): turns scores into verdicts relative to the sharpest frame. **Sharpest**; **Nearly as sharp** at 95 % or more (too close to call); **Slightly softer** at 80 % or more; **Soft** below that; **No subject** when no score could be measured. With outline scores, **Possibly soft** replaces **Soft**: a head below the limit, or without a clear head, a score under half the highest one. Possibly soft frames rank after the others, unlike in RawCull, which only labels them. It adds two focus warnings: background detail dominates, or the AF point lies outside a whole-subject mask (head and face masks are skipped, since an AF point on the body is expected there). `DeepAIReviewVerdictBadge` draws the verdict on the thumbnail.
- **Confidence** (high, medium or low, from the winner's lead and mask evidence) is still computed in the result but is not shown; the verdicts replace it.
- `SubjectMaskFocusScorer`, `SubjectOutlineDetail`, `SubjectHeadDetail`, `SubjectOutlineMeasurement` and `SAM3SubjectOutlineFinder` are ported from RawCull; keep them in step.

The pipeline supports presets (Auto, Full Subject, Head/Face) and scopes (Automatic, Fast, Full), but the app always uses Auto and Automatic, so there are no settings to choose.

## 14. Close-ups

The close-ups panel (toolbar **Close-ups**) shows manual close-up regions, detected faces and animal landmarks for the selected images. In zoom it floats over the photo, next to the RAW 9 panel; beside the grid and Compare it takes its own width. The views and evidence engine come from PhotoEvidenceKit (`PhotoEvidenceUI`, `PhotoEvidenceEngine`, `PhotoEvidenceContracts`). The app supplies adapters:

- `BrowserCloseUpRenderer` (in `BrowserCloseUpAdapter.swift`): access leases and image services.
- `BrowserCloseUpDecodedSource`: decoding, matching the RAW 9 straighten-then-crop pipeline without changing the editing session.
- `BrowserCloseUpFrameAdapter`: metadata read off the main actor, and stable revisions across launches.
- `BrowserCloseUpRegionStore`: small saved region preferences.

The package never reads the browser's environment directly.

Detected faces and animal landmarks are loaded by `BrowserDetectedFacesView.swift`. Its `BrowserDetectedFaceLoader` actor decodes a 2048 px preview through `BrowserImageLoader`, runs PhotoAnalysisKit's `FaceEvidenceAnalyzer` and `AnimalCloseUpDetector` (both through `VisionRequestGate.shared`), and checks `ImageSourceFingerprint` before and after so a file that changes mid-load is rejected.

### 14.1 Eye state

Each human face crop carries an `EyeStateBadge`: open (green), closed (red) or unclear. The code in `Features/EyeState` is a port of RawCull's `Intelligence/EyeState` and keeps its result and cache formats.

```mermaid
flowchart LR
    V["BrowserDetectedFacesView"] -->|"after crops show"| L["BrowserDetectedFaceLoader.eyeStates"]
    L --> ES["EyeStateLoader"]
    ES -->|"hit"| C["EyeStateCache"]
    ES -->|"miss"| A["EyeStateAnalyzer"]
    A --> VG["VisionRequestGate<br/>VNDetectFaceLandmarksRequest"]
    ES -.->|"preview + face evidence"| R["recent loads<br/>(16, by URL + fingerprint)"]
```

- **Measurement**: `EyeStateAnalyzer` runs `VNDetectFaceLandmarksRequest` on the same preview the faces were found in, with the known face boxes as input, and matches results back by overlap so face IDs survive reordering. `EyeGeometry` measures each eye contour along its longest axis, so the aperture (opening ÷ width) doesn't depend on head roll.
- **Classification**: `EyeStateThresholds.initial` (version 2, calibrated in RawCull) calls an eye closed below 0.13 and open from 0.17; between them, or when the eye is under 8 px wide or the head is turned more than 0.6 rad, it is unknown with a reason. A face is closed if either eye is closed, otherwise open if either is open (`EyeStatePolicy`).
- **No Qwen**: RawCull can also ask its installed Qwen model about an eye-line crop (`EyeStateModel`). RawBrowse has no Qwen, so `EyeStateSources.model` is always nil and results are contour-only. `EyeStateModel` is kept so the result format and tests match RawCull.
- **Sources**: `BrowserDetectedFaceLoader.eyeStateLoader` supplies `ImageSourceFingerprint.key` as the revision, and the preview and face evidence from the loader's last 16 loads (`recent`). An entry is reused only while the fingerprint matches; otherwise the preview is decoded and faces detected again. This avoids a second decode and face pass for every badge.
- **Cache**: `EyeStateCache` writes one JSON record per file under `Caches/RawBrowse/EyeState`. A record is used only when its signature (source revision, algorithm version, thresholds, landmarks revision, OS version, model) and the face detector revision and preview size all match. The loader prunes records unused for 30 days at most once a day. A result is not cached if the file changed during analysis.
- **UI**: the view loads eye state after the crops appear, holds a catalog access lease while loading, and hides the badges if eye state fails. Frames without faces never decode a preview for eye state.

## 15. AI model downloads

```mermaid
sequenceDiagram
    actor User
    participant UI as Download AI Models
    participant DM as ModelDownloadsModel
    participant Svc as GitHubCLIPModelDownloadService
    participant GH as GitHub (rsyncOSX/AI-models)
    participant VM as FileBrowserViewModel

    User->>UI: Download (accept licence for SAM 3)
    UI->>DM: startCLIPModelDownload(id)
    DM->>Svc: download(descriptor)
    Svc->>GH: GET manifest.json (main branch)
    loop each file in the model
        Svc->>GH: download file (allowed URLs only)
        Svc->>Svc: verify byte count and SHA-256
    end
    Svc->>Svc: install into Application Support/RawBrowse/AI-models/<id>
    DM-->>VM: locationsChanged
    VM->>VM: activate CLIP / SAM 3
```

- **Catalog**: `CLIPModelDownloadCatalog` holds app-owned metadata per model (`clip-datacomp`, `sam3`): names, model card and licence links, and the SHA-256 of the bundled licence text.
- **Manifest**: `https://raw.githubusercontent.com/rsyncOSX/AI-models/main/manifest.json`. Only `github.com/rsyncOSX/AI-models/releases/download/…` and `raw.githubusercontent.com/rsyncOSX/AI-models/…` URLs are allowed.
- **Install**: a model becomes visible only after every file is verified. Progress is reported per download attempt and never moves backwards.
- **Licence**: SAM 3 needs licence acceptance first (`RawBrowseAIModelLicenceAcceptance`).
- **Removal**: removing a model first stops whatever uses it (`prepareForRemoval`): Deep Review and CLIP for the CLIP model, Deep Review for SAM 3.

See `ModelAssets/README.md` for publishing models.

## 16. Settings and persisted data

`SettingsModel` loads and saves `BrowserSettings` through `BrowserSettingsStore`. Saves are serialised; `finishSaving()` waits for them and shutdown checks `hasUnsavedChanges`. Main settings:

| Setting | Default | Used by |
|---|---|---|
| `gridCacheSizeMB` | 768 | `MemoryImageCache` |
| `memoryCacheSizeMB`, `maxCachedExtractedJPGs` | 768, 4 | `PreviewMemoryCache` |
| `thumbnailSizeGrid` | 200 | grid thumbnails |
| `thumbnailSizePreview` | 1616 | preview size |
| `rawPreviewBitDepth` | 8-bit | RAW 9 previews |
| `selectedCLIPModel` | DataComp | CLIP activation |
| `semanticSearchLimit` | 50 | CLIP search |

Everything RawBrowse writes:

| Data | Location |
|---|---|
| Settings | `Application Support/RawBrowse/settings.json` (in the app container) |
| Favorites and folder grants | `Application Support/RawBrowse/catalogs.json` |
| AI models | `Application Support/RawBrowse/AI-models/<id>/` |
| Thumbnail and preview caches | `Caches/RawBrowse/Thumbnails`, `Caches/RawBrowse/FullsizeJPGs` |
| SAM 3 masks | `Caches/RawBrowse/SubjectMasks-v2` |
| Eye states | `Caches/RawBrowse/EyeState` |
| CLIP indexes | `<folder>/.clipbench/` next to the photos |
| RAW 9 adjustments | `<photo>.rawcull-raw9.json` next to the photo |
| Exports | Where the user chooses |

RawBrowse never modifies original photos and never writes XMP.

## 17. Diagnostics

- **Performance log**: set `RAWBROWSE_PERFORMANCE_LOG` to an absolute path (or `-` for stderr) when launching the app. `BrowserPerformance` then writes JSON lines with interval timings (`begin`/`end`) and events: scan, thumbnail and preview stages, cache hits and misses, and task counts. It measures delivery, not painted frames. It is off by default and costs nothing when off. The helpers in `Scripts/` and the reports in `Docs/Performance/` use it.
- **Logging**: `Logger.process` for general messages, plus the `FolderAccess` category for access grants.
- **Memory**: **Settings › Memory** (`MemoryViewModel`) shows the app's memory use next to the cache limits.

## 18. Testing

Tests use Swift Testing (`@Test`, `#expect`) in `RawBrowseTests/`. They run inside the sandboxed app host, so they can only write to the app's temporary directory.

```sh
make test-full       # all suites
make test-smoke      # CLIPFeatureTests only
```

Models take their dependencies as closures with production defaults, so tests can replace file access, bookmarks, model loading and panels:

| Type | Injection points |
|---|---|
| `CatalogStore` | `load`, `save`, `clear`, `resolve`, `remember`, `openAccess`, `closeAccess`, `lease`, `discoverFolders`, `locations` |
| `BrowserContentsModel` | `discover` |
| `FileBrowserViewModel` | `requestFolderAccess` (access panel) |
| `CLIPFeatureModel` | `folderHasIndex`, `findNestedIndexes`, `removeIndexFolder`, `beginIndexing(operation:)` |
| `RAW9EditingSession` | `load`, `save` |
| `BrowserImageLoader` | `fullSizeCache`, `extractPreview` |
| Disk caches | `cacheDirectory`, `maximumBytes` |

Main suites: catalog persistence and sidebar locations; sidebar keyboard navigation; feature ownership and cancellation (`FeatureOwnershipTests`, `ConcurrencyOwnershipTests`); thumbnails and caches; CLIP (`CLIPFeatureTests`, `CLIPIndexScopeTests`, `CLIPIndexAbsorptionTests`, `CLIPIndexListTests`, `SidebarIndexStateTests`); Deep Review scoring and Find Sharpest verdicts (`DeepAIReviewVerdictTests`); RAW 9 sidecars, previews, the export queue and per-field adjustment observation (`RAW9AdjustmentObservationTests`); model downloads; close-ups; eye state (`EyeStateTests`, `EyeStateModelTests`, `EyeStateIntegrationTests`, ported from RawCull without its Qwen and People Ranking suites); Zoom keyboard and focus-point handling.

## 19. Package dependencies

Pinned to exact versions in the Xcode project; resolved revisions are in `RawBrowse.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`.

| Package | Version | Used for |
|---|---|---|
| [RawParserKit](https://github.com/rsyncOSX/RawParserKit) | 1.3.4 | RAW formats, thumbnails, embedded previews, metadata, focus points, developed full-size JPEGs |
| [PhotoAIKit](https://github.com/rsyncOSX/PhotoAIKit) | 3.1.0 | Core AI CLIP and SAM 3 providers, embeddings, segmentation and mask storage, workflow contracts |
| [PhotoAnalysisKit](https://github.com/rsyncOSX/PhotoAnalysisKit) | 1.4.4 | Whole-frame sharpness for Deep Review preselection; face evidence for close-ups and eye state |
| [PhotoEvidenceKit](https://github.com/rsyncOSX/PhotoEvidenceKit) | 1.1.7 | Close-ups, detected faces and animal landmarks |
| [RawCullCore](https://github.com/rsyncOSX/RawCullCore) | 1.1.5 | Luminance histogram |

PhotoAIKit pulls in Apple's `coreai-models` and its tokenizer and model tooling (`swift-transformers`, `swift-huggingface`, `swift-jinja`, `xgrammar`, `yyjson`, `swift-crypto`, `swift-asn1`, `swift-collections`, `eventsource`).

## 20. Extending RawBrowse

### Add a feature model

1. Create `@Observable @MainActor final class MyFeatureModel` in `RawBrowse/Features/MyFeature/`.
2. Take dependencies as closures with production defaults, so tests can replace them.
3. Create it in `FileBrowserViewModel.init` and connect callbacks there. Don't give it a reference to another feature model.
4. Add it to the environment in `BrowserWorkspaceEnvironment`.
5. If it runs background work, use `LatestTaskRunner` or a token, hold a `CatalogAccessLease` while reading files, and add it to `prepareForTermination()` if it must finish or cancel before quitting.

### Read files from a background task

Always take a lease before leaving the main actor, and keep it alive until the work ends:

```swift
let access = CatalogAccess.shared.lease(for: url)
Task.detached {
    defer { withExtendedLifetime(access) {} }
    // read url
}
```

### Add a setting

Add a property with a default to `BrowserSettings` (old files decode with the default), use it through `SettingsModel.values`, and call `persistSettings()` after changing it.

### Add a cache

Make it an actor, key it with `ImageSourceFingerprint.key(for:)`, use `DiskCachePolicy` for disk storage, and clear it from `BrowserImageLoader.clearImageCaches()` so the cache generation stays consistent.

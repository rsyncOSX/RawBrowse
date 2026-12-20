import Foundation
@testable import RawBrowse
import Testing

@Suite("CLIP index action")
@MainActor
struct CLIPIndexActionTests {
    private let home = SidebarLocation(url: URL(filePath: "/tmp/index-action/home"), name: "home", kind: .home)
    private var photos: URL {
        home.url.appending(path: "Photos")
    }

    private var birds: URL {
        photos.appending(path: "Birds")
    }

    @Test
    func `A folder without an index offers to create one, also at the search field`() throws {
        let model = makeModel(folder: birds)
        model.clip.clipIndexStatus = .notFound(birds)

        #expect(model.clipIndexAction == .create(birds))
        #expect(try #require(model.searchIndexPrompt).action == .create(birds))
    }

    @Test
    func `Home and whole disks are never offered for indexing`() throws {
        let model = makeModel(folder: home.url)
        model.clip.clipIndexStatus = .notFound(home.url)

        #expect(model.clipIndexAction == nil)
        let prompt = try #require(model.searchIndexPrompt)
        #expect(prompt.action == nil)
        #expect(prompt.message.contains("home"))
    }

    @Test
    func `Update and rebuild act on the index that covers the folder`() throws {
        let model = makeModel(folder: birds, indexed: photos)
        let owner = try #require(model.clip.indexDirectoryURL)
        #expect(owner.path == photos.path)

        model.clip.clipIndexStatus = .needsUpdate(directory: photos, indexed: 5, missing: 2, changed: 0,
                                                  removed: 0, updatedAt: .now)
        #expect(model.clipIndexAction == .update(owner))
        // An outdated index can still be searched.
        #expect(model.searchIndexPrompt == nil)

        model.clip.clipIndexStatus = .invalid(directory: photos, reason: "damaged")
        #expect(model.clipIndexAction == .rebuild(owner))
        #expect(try #require(model.searchIndexPrompt).action == .rebuild(owner))

        model.clip.clipIndexStatus = .valid(directory: photos, indexed: 5, updatedAt: .now)
        #expect(model.clipIndexAction == nil)
        #expect(model.searchIndexPrompt == nil)
    }

    @Test
    func `Searching a folder without an index shows the prompt instead of an alert`() {
        let model = makeModel(folder: birds)
        model.clip.clipIndexStatus = .notFound(birds)
        model.clip.semanticSearchQuery = "owl"

        model.searchByDescription()

        #expect(model.searchIndexPrompt != nil)
        #expect(model.clip.clipFeatureError == nil)
    }

    @Test
    func `Without a CLIP model nothing is offered and searching says why`() {
        let model = makeModel(folder: birds)
        model.clip.clipModelStatus = .notConfigured
        model.clip.clipIndexStatus = .modelRequired
        model.clip.semanticSearchQuery = "owl"

        model.searchByDescription()

        #expect(model.clipIndexAction == nil)
        #expect(model.searchIndexPrompt == nil)
        #expect(model.clip.clipFeatureError != nil)
    }

    @Test
    func `Indexing progress is a share between zero and one`() {
        let clip = CLIPFeatureModel(settings: SettingsModel())
        #expect(clip.indexingFraction == 0)
        clip.indexingProgress = CLIPIndexingProgress(completed: 0, total: 0, currentFileName: nil)
        #expect(clip.indexingFraction == 0)
        clip.indexingProgress = CLIPIndexingProgress(completed: 3, total: 12, currentFileName: nil)
        #expect(clip.indexingFraction == 0.25)
    }

    /// A model showing `folder`, with a verified CLIP model and at most one index.
    private func makeModel(folder: URL, indexed: URL? = nil) -> FileBrowserViewModel {
        let locations = [home]
        let catalog = CatalogStore(
            save: { _ in }, clear: {},
            resolve: { (URL(filePath: $0.path), false) },
            remember: { RememberedCatalog(path: $0.path, bookmarkData: Data([1])) },
            openAccess: { _ in true }, closeAccess: { _ in }, lease: { _ in nil },
            discoverFolders: { _ in [] },
            locations: { locations },
        )
        let model = FileBrowserViewModel(catalog: catalog, contents: BrowserContentsModel(discover: { _ in ([], []) }))
        catalog.refreshLocations()
        model.clip.folderHasIndex = { $0.path == indexed?.path }
        model.clip.selectFolder(folder, root: home.url)
        model.clip.clipModelStatus = .available(url: URL(filePath: "/tmp/model"), fingerprint: "test", modelName: "Test")
        return model
    }
}

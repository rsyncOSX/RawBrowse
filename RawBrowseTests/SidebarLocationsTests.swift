import Foundation
@testable import RawBrowse
import Testing

@Suite("Sidebar locations")
@MainActor
struct SidebarLocationsTests {
    private let home = SidebarLocation(url: URL(filePath: "/tmp/locations/home"), name: "home", kind: .home)
    private let disk = SidebarLocation(url: URL(filePath: "/tmp/locations/Volumes/Photos"), name: "Photos",
                                       kind: .volume(isRemovable: true))

    @Test
    func `Locations follow favorites, and grants are not favorites`() {
        let model = makeModel()
        let favorite = BrowserFolderItem(url: URL(filePath: "/tmp/locations/home/Pictures_raw"))
        _ = model.catalog.addRootFolder(favorite.url)
        _ = model.catalog.addRootFolder(home.url, asLocationGrant: true)
        model.catalog.refreshLocations()

        #expect(model.catalog.grantURLs == [home.url])
        #expect(model.catalog.favoriteFolders.map(\.url) == [favorite.url.standardizedFileURL])
        #expect(model.sidebar.favoriteRows.map(\.folder.url) == [favorite.url.standardizedFileURL])
        #expect(model.sidebar.locationRows.map(\.folder.url) == [home.url, disk.url])
        #expect(model.sidebar.locationRows.map(\.location?.name) == ["home", "Photos"])
        #expect(model.catalog.isAccessible(home.url.appending(path: "Trips")))
        #expect(!model.catalog.isAccessible(disk.url))
    }

    @Test
    func `A folder under Home can also be a favorite, shown in both sections`() {
        let model = makeModel()
        let pictures = BrowserFolderItem(url: home.url.appending(path: "Pictures_raw"))
        _ = model.catalog.addRootFolder(home.url, asLocationGrant: true)
        model.catalog.refreshLocations()
        model.catalog.setLoadedChildren([pictures], for: model.catalog.folder(for: home))
        model.sidebar.setFolder(model.catalog.folder(for: home), expanded: true)
        model.addFavorite(pictures)

        #expect(model.sidebar.favoriteRows.map(\.folder.id) == [pictures.id])
        #expect(model.sidebar.locationRows.map(\.folder.id).contains(pictures.id))
        #expect(Set(model.sidebar.favoriteRows.map(\.id)).isDisjoint(with: model.sidebar.locationRows.map(\.id)))
        // Indexing suggestions stop at the favorite, never at Home.
        #expect(model.catalog.favoriteRootURL(containing: pictures.url.appending(path: "2026")) == pictures.url)
        #expect(model.catalog.favoriteRootURL(containing: home.url.appending(path: "Other")) == nil)
    }

    @Test
    func `A subfolder of Home without its own scope is added through a bookmark`() {
        // Only URLs from an open panel or a resolved bookmark can start access.
        var scoped: Set<URL> = [home.url]
        let model = makeModel(
            resolve: { catalog in
                let url = URL(filePath: catalog.path).standardizedFileURL
                scoped.insert(url)
                return (url, false)
            },
            openAccess: { scoped.contains($0.standardizedFileURL) },
        )
        let pictures = BrowserFolderItem(url: home.url.appending(path: "Pictures_raw"))
        _ = model.catalog.addRootFolder(home.url, asLocationGrant: true)
        model.catalog.refreshLocations()
        model.addFavorite(pictures)

        #expect(model.catalog.favoriteFolders.map(\.url) == [pictures.url.standardizedFileURL])
        #expect(model.folderAccessFailure == nil)

        // A folder outside every grant is still refused.
        model.addFavorite(BrowserFolderItem(url: disk.url.appending(path: "Shoot")))
        #expect(model.catalog.favoriteFolders.count == 1)
    }

    @Test
    func `Opening a locked location asks for access instead of expanding`() async {
        let model = makeModel()
        var asked: [URL] = []
        model.requestFolderAccess = { url, _ in
            asked.append(url)
            return nil
        }
        model.catalog.refreshLocations()
        let locked = model.catalog.folder(for: disk)

        model.sidebar.setFolder(locked, expanded: true)
        await Task.yield()
        await Task.yield()

        #expect(asked == [disk.url])
        #expect(!model.sidebar.isFolderExpanded(locked))
        #expect(model.catalog.rootFolders.isEmpty)

        // Selecting it asks too, and never scans a folder it cannot read.
        #expect(!model.selectFolder(locked))
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        #expect(asked == [disk.url, disk.url])
        #expect(model.contents.selectedFolder == nil)
    }

    @Test
    func `Allowing the location unlocks, expands and selects it`() async throws {
        let model = makeModel()
        model.requestFolderAccess = { url, _ in url }
        model.catalog.refreshLocations()

        let request = try #require(model.requestAccess(to: model.catalog.folder(for: disk)))
        await request.value

        #expect(model.catalog.grantURLs == [disk.url])
        #expect(model.catalog.favoriteFolders.isEmpty)
        #expect(model.sidebar.isFolderExpanded(model.catalog.folder(for: disk)))
        #expect(model.contents.selectedFolder?.url == disk.url)
        #expect(model.clip.suggestedIndexRootURL == disk.url)
    }

    @Test
    func `Allowing a different folder keeps it as a favorite`() async throws {
        let model = makeModel()
        let elsewhere = URL(filePath: "/tmp/locations/elsewhere")
        model.requestFolderAccess = { _, _ in elsewhere }
        model.catalog.refreshLocations()

        let request = try #require(model.requestAccess(to: model.catalog.folder(for: home)))
        await request.value

        #expect(model.catalog.grantURLs.isEmpty)
        #expect(model.catalog.favoriteFolders.map(\.url) == [elsewhere])
        #expect(!model.catalog.isAccessible(home.url))
    }

    @Test
    func `Launch opens a favorite rather than Home`() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).standardizedFileURL
        let homeURL = base.appending(path: "home")
        let favorite = homeURL.appending(path: "Pictures_raw")
        try FileManager.default.createDirectory(at: favorite, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let catalog = CatalogStore(
            load: { [
                RememberedCatalog(path: homeURL.path, bookmarkData: Data([1]), isLocationGrant: true),
                RememberedCatalog(path: favorite.path, bookmarkData: Data([1])),
            ] },
            save: { _ in }, clear: {},
            resolve: { (URL(filePath: $0.path), false) },
            remember: { RememberedCatalog(path: $0.path, bookmarkData: Data([1])) },
            openAccess: { _ in true }, closeAccess: { _ in }, lease: { _ in nil },
            discoverFolders: { _ in [] },
            locations: { [] },
        )
        let model = FileBrowserViewModel(catalog: catalog, contents: BrowserContentsModel(discover: { _ in ([], []) }))
        model.clip.folderHasIndex = { _ in false }

        await model.loadIfNeeded()

        #expect(catalog.favoriteFolders.map(\.url.path) == [favorite.path])
        #expect(model.contents.selectedFolder?.url.path == favorite.path)
    }

    @Test
    func `Grants survive a save and reload`() async throws {
        var saved: [RememberedCatalog] = []
        let first = CatalogStore(load: { [] }, save: { saved = $0 }, clear: {},
                                 remember: { RememberedCatalog(path: $0.path, bookmarkData: Data([1])) },
                                 openAccess: { _ in true }, closeAccess: { _ in },
                                 lease: { _ in nil }, discoverFolders: { _ in [] }, locations: { [] })
        await first.loadRememberedCatalogs()
        _ = first.addRootFolder(home.url, asLocationGrant: true)
        await first.saveRememberedCatalogs()
        #expect(saved.map(\.isGrant) == [true])

        let data = try JSONEncoder().encode(saved)
        let decoded = try JSONDecoder().decode([RememberedCatalog].self, from: data)
        #expect(decoded == saved)
        // Files written before grants existed decode as favorites.
        let legacy = try JSONDecoder().decode([RememberedCatalog].self,
                                              from: Data(#"[{"path":"/tmp/old","bookmarkData":null}]"#.utf8))
        #expect(legacy.first?.isGrant == false)
    }

    private func makeModel(
        resolve: @escaping @MainActor (RememberedCatalog) throws -> (url: URL, isStale: Bool) = { (URL(filePath: $0.path), false) },
        openAccess: @escaping @MainActor (URL) -> Bool = { _ in true },
    ) -> FileBrowserViewModel {
        let locations = [home, disk]
        let catalog = CatalogStore(
            save: { _ in }, clear: {},
            resolve: resolve,
            remember: { RememberedCatalog(path: $0.path, bookmarkData: Data([1])) },
            openAccess: openAccess, closeAccess: { _ in }, lease: { _ in nil },
            discoverFolders: { _ in [] },
            locations: { locations },
        )
        let contents = BrowserContentsModel(discover: { _ in ([], []) })
        let model = FileBrowserViewModel(catalog: catalog, contents: contents)
        model.clip.folderHasIndex = { _ in false }
        return model
    }
}

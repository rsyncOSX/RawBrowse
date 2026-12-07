import Foundation
@testable import RawBrowse
import Testing

@Suite("Sidebar index state")
struct SidebarIndexStateTests {
    private let root = URL(filePath: "/photos")
    private let birds = URL(filePath: "/photos/birds")

    @Test
    func `A folder holding the covering index shows its own health`() {
        let status = CLIPIndexStatus.needsUpdate(directory: birds, indexed: 10, missing: 3, changed: 2,
                                                 removed: 1, updatedAt: .now)
        let badge = SidebarIndexState.badge(folder: birds, isRootCatalog: false, owner: birds,
                                            ownerStatus: status, indexingDirectory: nil)
        #expect(badge == .ownIndex(.needsUpdate(count: 5)))
    }

    @Test
    func `An unvalidated index shows as unchecked`() {
        let badge = SidebarIndexState.badge(folder: birds, isRootCatalog: false, owner: birds,
                                            ownerStatus: nil, indexingDirectory: nil)
        #expect(badge == .ownIndex(.unchecked))
    }

    @Test
    func `A subfolder under an index is inherited`() {
        let badge = SidebarIndexState.badge(folder: URL(filePath: "/photos/birds/kingfisher"),
                                            isRootCatalog: false, owner: root,
                                            ownerStatus: .valid(directory: root, indexed: 4, updatedAt: .now),
                                            indexingDirectory: nil)
        #expect(badge == .inherited(owner: root))
    }

    @Test
    func `Uncovered folders show only on top-level catalogs`() {
        #expect(SidebarIndexState.badge(folder: root, isRootCatalog: true, owner: nil,
                                        ownerStatus: nil, indexingDirectory: nil) == .notIndexed)
        #expect(SidebarIndexState.badge(folder: birds, isRootCatalog: false, owner: nil,
                                        ownerStatus: nil, indexingDirectory: nil) == .hidden)
    }

    @Test
    func `The folder being indexed shows progress`() {
        let badge = SidebarIndexState.badge(folder: root, isRootCatalog: true, owner: nil,
                                            ownerStatus: nil, indexingDirectory: root)
        #expect(badge == .indexing)
    }

    @Test
    func `Health maps every validated status`() {
        #expect(SidebarIndexState.health(.valid(directory: root, indexed: 1, updatedAt: .now)) == .current)
        #expect(SidebarIndexState.health(.invalid(directory: root, reason: "x")) == .invalid)
        #expect(SidebarIndexState.health(.checking(root)) == .unchecked)
    }

    @Test
    func `Display path starts at the top-level catalog`() {
        #expect(SidebarIndexState.displayPath(of: URL(filePath: "/photos/birds/kingfisher"), root: root)
            == "photos › birds › kingfisher")
        #expect(SidebarIndexState.displayPath(of: root, root: root) == "photos")
        #expect(SidebarIndexState.displayPath(of: URL(filePath: "/other/a"), root: root) == "a")
    }
}

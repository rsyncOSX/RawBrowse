import CoreServices
import Foundation
@testable import RawBrowse
import Testing

@MainActor
struct FolderWatcherTests {
    @Test
    func `only images and subfolders directly inside the folder count`() {
        let created = kFSEventStreamEventFlagItemCreated
        let isDirectory = kFSEventStreamEventFlagItemIsDir
        let change = FolderChange.make(root: "/photos", events: [
            ("/photos/a.ARW", created),
            ("/photos/a.ARW.json", created),
            ("/photos/a.xmp", created),
            ("/photos/.hidden.jpg", created),
            ("/photos/sub/b.jpg", created),
            ("/photos/new", created | isDirectory),
            ("/photos/touched", kFSEventStreamEventFlagItemXattrMod | isDirectory),
            ("/photos/sub", kFSEventStreamEventFlagMustScanSubDirs),
        ])
        #expect(change == FolderChange(names: ["a.ARW", "a.xmp", "new"]))
        #expect(FolderChange.make(root: "/photos", events: [("/", kFSEventStreamEventFlagMustScanSubDirs)]).affectsEverything)
    }

    @Test
    func `rewritten file keeps its identity but is revised`() async {
        let url = URL(filePath: "/tmp/watched/a.jpg")
        let contents = BrowserContentsModel(discover: { _ in ([], [BrowserFileItem(url: url)]) }, watch: { _, _, _ in nil })
        await contents.scan(BrowserFolderItem(url: URL(filePath: "/tmp/watched")), access: nil).value
        let original = contents.files[0]
        await contents.applyDiskChange(FolderChange(names: ["other.jpg"]), access: nil)?.value
        #expect(contents.files == [original])
        await contents.applyDiskChange(FolderChange(names: ["a.jpg"]), access: nil)?.value
        #expect(contents.files[0].id == original.id)
        #expect(contents.files[0] != original)
    }

    @Test(.timeLimit(.minutes(1)))
    func `deleting and adding files on disk updates the open folder`() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a.jpg", "b.jpg", "c.jpg"] {
            try Data().write(to: root.appending(path: name))
        }
        let catalog = CatalogStore(openAccess: { _ in true }, closeAccess: { _ in }, lease: { _ in nil })
        let model = FileBrowserViewModel(settings: SettingsModel(initialValues: BrowserSettings(), save: { _ in }),
                                         catalog: catalog)
        model.selectFolder(BrowserFolderItem(url: root))
        try await wait { model.contents.files.count == 3 }
        let b = model.contents.files[1]
        let c = model.contents.files[2]
        model.selection.selectOnlyFile(b)

        try FileManager.default.removeItem(at: b.url)
        try await wait { model.selection.displayedFiles.map(\.name) == ["a.jpg", "c.jpg"] }
        #expect(model.contents.files[1].id == c.id)
        #expect(model.selection.selectedFile?.id == c.id)
        #expect(model.selection.selectedFileIDs == [c.id])

        try Data().write(to: root.appending(path: "d.jpg"))
        try await wait { model.contents.files.map(\.name) == ["a.jpg", "c.jpg", "d.jpg"] }
        #expect(model.selection.selectedFile?.id == c.id)
        #expect(!model.contents.isScanning)
        model.contents.clear()
    }

    private func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}

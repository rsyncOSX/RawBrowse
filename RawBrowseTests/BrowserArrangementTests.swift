import CoreGraphics
import Foundation
import ImageIO
@testable import RawBrowse
import Testing
import UniformTypeIdentifiers

@MainActor
struct BrowserArrangementTests {
    @Test
    func `Capture time sorts by subseconds and puts undated files last`() {
        let files = ["a", "b", "c", "d"].map { BrowserFileItem(url: URL(filePath: "/tmp/\($0).arw")) }
        let metadata = [
            files[0].url: BrowserFileMetadata(captureTime: "2026:12:17 10:00:00.5"),
            files[2].url: BrowserFileMetadata(captureTime: "2026:12:17 10:00:00.25"),
            files[3].url: BrowserFileMetadata(captureTime: "2025:01:01 00:00:00"),
        ]
        let arrangement = BrowserArrangement()
        #expect(arrangement.arrange(files, metadata: metadata) == files)
        arrangement.sortKey = .captureTime
        #expect(arrangement.arrange(files, metadata: metadata).map(\.name) == ["d.arw", "c.arw", "a.arw", "b.arw"])
        arrangement.isDescending = true
        #expect(arrangement.arrange(files, metadata: metadata).map(\.name) == ["a.arw", "c.arw", "d.arw", "b.arw"])
    }

    @Test
    func `Rating filters treat unrated and rejected files separately`() {
        let files = (0 ..< 4).map { BrowserFileItem(url: URL(filePath: "/tmp/\($0).arw")) }
        let metadata = [
            files[0].url: BrowserFileMetadata(rating: -1),
            files[1].url: BrowserFileMetadata(rating: 3),
            files[2].url: BrowserFileMetadata(rating: 5),
        ]
        let arrangement = BrowserArrangement()
        arrangement.hidesRejects = true
        #expect(arrangement.arrange(files, metadata: metadata) == [files[1], files[2], files[3]])
        arrangement.minimumRating = 4
        #expect(arrangement.arrange(files, metadata: metadata) == [files[2]])
        arrangement.showAll()
        #expect(arrangement.arrange(files, metadata: metadata) == files)
    }

    @Test
    func `Only the sort order is remembered`() throws {
        let suite = "BrowserArrangementTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = BrowserArrangement(defaults: defaults)
        first.sortKey = .captureTime
        first.isDescending = true
        first.minimumRating = 3
        let second = BrowserArrangement(defaults: defaults)
        #expect(second.sortKey == .captureTime)
        #expect(second.isDescending)
        #expect(!second.isFiltering)
    }

    @Test
    func `Blank and zero capture dates are ignored`() {
        #expect(BrowserFileMetadata.captureTime(original: "2026:12:17 10:15:30", subseconds: "07") == "2026:12:17 10:15:30.07")
        #expect(BrowserFileMetadata.captureTime(original: "2026:12:17 10:15:30", subseconds: nil) == "2026:12:17 10:15:30")
        #expect(BrowserFileMetadata.captureTime(original: "0000:00:00 00:00:00", subseconds: nil) == nil)
        #expect(BrowserFileMetadata.captureTime(original: "    :  :     :  :  ", subseconds: nil) == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func `Filtering a folder moves a hidden selection and follows sidecar edits`() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a", "b", "c"] {
            try Data([0]).write(to: root.appending(path: "\(name).arw"))
        }
        try writeRating(4, to: root.appending(path: "b.xmp"))
        let catalog = CatalogStore(openAccess: { _ in true }, closeAccess: { _ in }, lease: { _ in nil })
        let model = FileBrowserViewModel(settings: SettingsModel(initialValues: BrowserSettings(), save: { _ in }), catalog: catalog)
        model.selectFolder(BrowserFolderItem(url: root))
        try await wait { model.metadata.completedFolder == root }
        // Opening a folder selects nothing, and reading its metadata doesn't either.
        #expect(model.selection.selectedFile == nil)
        #expect(model.selection.selectedFileIDs.isEmpty)
        try model.selection.selectOnlyFile(#require(model.selection.displayedFiles.first))

        model.arrangement.minimumRating = 3
        #expect(model.selection.displayedFiles.map(\.name) == ["b.arw"])
        #expect(model.selection.selectedFile?.name == "b.arw")
        #expect(model.hiddenFileCount == 2)

        // Another editor rates a second photo.
        try writeRating(5, to: root.appending(path: "c.xmp"))
        try await wait { model.selection.displayedFiles.map(\.name) == ["b.arw", "c.arw"] }
        #expect(model.selection.selectedFile?.name == "b.arw")
        model.contents.clear()
    }

    @Test
    func `HEIC files are listed and get thumbnails and previews`() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "photo.HEIC")
        let context = try #require(CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 1, green: 0.5, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))

        let loader = BrowserImageLoader(fullSizeCache: FullSizeJPGDiskCache(cacheDirectory: root.appending(path: "cache")))
        #expect(try await loader.discoverSupportedFiles(at: root).map(\.name) == ["photo.HEIC"])
        let thumbnail = try #require(await loader.thumbnail(for: url, targetSize: 200))
        #expect(thumbnail.size == CGSize(width: 200, height: 150))
        #expect(await loader.previewImage(for: url)?.width == 640)
    }

    private func writeRating(_ rating: Int, to url: URL) throws {
        try Data("""
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmp:Rating="\(rating)"/>
        </rdf:RDF></x:xmpmeta>
        """.utf8).write(to: url)
    }

    private func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}

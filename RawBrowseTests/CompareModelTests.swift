import CoreGraphics
import Foundation
@testable import RawBrowse
import Testing

@MainActor
struct CompareModelTests {
    private let files = (0 ..< 5).map { BrowserFileItem(url: URL(filePath: "/tmp/compare-\($0).jpg")) }

    @Test
    func `Compare needs two to four photos`() {
        let model = FileBrowserViewModel()
        model.contents.files = files
        for count in 0 ... 5 {
            model.selection.selectedFileIDs = Set(files.prefix(count).map(\.id))
            #expect(model.canCompare == (2 ... 4).contains(count))
        }
        model.compareSelected()
        #expect(!model.compare.isVisible)
    }

    @Test
    func `Setting photos aside narrows the selection and then closes`() {
        let model = FileBrowserViewModel()
        model.contents.files = files
        model.selection.selectedFileIDs = Set(files.prefix(3).map(\.id))
        model.compareSelected()
        model.setAsideFromComparison(files[0])
        #expect(model.compare.files == [files[1], files[2]])
        #expect(model.selection.selectedFileIDs == [files[1].id, files[2].id])
        model.setAsideFromComparison(files[1])
        #expect(!model.compare.isVisible)
        #expect(model.selection.selectedFile == files[2])
    }

    @Test
    func `Photos deleted on disk leave the comparison`() {
        let model = FileBrowserViewModel()
        model.contents.files = files
        model.selection.selectedFileIDs = Set(files.prefix(3).map(\.id))
        model.compareSelected()
        model.contents.files = Array(files.dropFirst())
        #expect(model.compare.files == [files[1], files[2]])
        model.contents.files = []
        #expect(!model.compare.isVisible)
    }

    @Test
    func `Zoom is shared and each photo pans on its own`() {
        let compare = CompareModel()
        compare.open(Array(files.prefix(2)))
        compare.setScale(4)
        compare.setCenter(CGPoint(x: 0.3, y: 0.5), for: files[0].id)
        compare.setCenter(CGPoint(x: 0.5, y: 0.6), for: files[1].id)
        #expect(compare.center(for: files[0].id) == CGPoint(x: 0.3, y: 0.5))
        #expect(compare.center(for: files[1].id) == CGPoint(x: 0.5, y: 0.6))
        compare.setScale(8)
        #expect(compare.center(for: files[0].id) == CGPoint(x: 0.3, y: 0.5))
        compare.setScale(0.5)
        #expect(compare.scale == 1)
        #expect(compare.centers.isEmpty)
    }

    @Test
    func `RAW needs a RAW file and starts off in each comparison`() {
        let compare = CompareModel()
        compare.open(Array(files.prefix(2)))
        compare.setShowsRAW(true)
        #expect(!compare.showsRAW)
        let raw = BrowserFileItem(url: URL(filePath: "/tmp/compare.arw"))
        compare.open([files[0], raw])
        compare.setShowsRAW(true)
        #expect(compare.showsRAW)
        compare.close()
        compare.open([files[0], raw])
        #expect(!compare.showsRAW)
    }

    @Test
    func `RAW uses unsaved edits, then the sidecar, then defaults`() async throws {
        let url = URL(filePath: "/tmp/compare.arw")
        let saved = RAW9Adjustments(exposure: 1)
        let unsaved = RAW9Adjustments(exposure: 2)
        let pixel = try Self.image(width: 1)

        func develop(sidecar: Result<RAW9Adjustments?, any Error>, unsaved: RAW9Adjustments? = nil,
                     rendering expected: RAW9Adjustments) async throws -> CompareImage.Source
        {
            let loader = CompareImageLoader(
                supportsRAW9: { _ in true },
                loadSidecar: { _ in try sidecar.get() },
                renderRAW9: { _, adjustments, _ in
                    #expect(adjustments == expected)
                    return pixel
                },
                renderRAW: { _ in throw CocoaError(.featureUnsupported) },
            )
            return try await loader.develop(url, unsaved: unsaved, bitDepth: .eightBit).source
        }

        #expect(try await develop(sidecar: .success(saved), rendering: saved) == .raw9(.saved))
        #expect(try await develop(sidecar: .success(saved), unsaved: unsaved, rendering: unsaved) == .raw9(.saved))
        #expect(try await develop(sidecar: .success(nil), rendering: RAW9Adjustments()) == .raw9(.defaults))
        #expect(try await develop(sidecar: .failure(CocoaError(.fileReadCorruptFile)), rendering: RAW9Adjustments())
            == .raw9(.unreadableSidecar))
    }

    @Test
    func `RAW without RAW 9 support uses the other decoder`() async throws {
        let pixel = try Self.image(width: 3)
        let loader = CompareImageLoader(supportsRAW9: { _ in false },
                                        loadSidecar: { _ in throw CocoaError(.featureUnsupported) },
                                        renderRAW9: { _, _, _ in throw CocoaError(.featureUnsupported) },
                                        renderRAW: { _ in pixel })
        let result = try await loader.develop(URL(filePath: "/tmp/compare.nef"), unsaved: nil, bitDepth: .eightBit)
        #expect(result.source == .raw)
        #expect(result.image.width == 3)
    }

    private static func image(width: Int) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try #require(context.makeImage())
    }

    @Test
    func `Arrow keys start at the first photo after clearing the selection`() {
        let selection = SelectionModel()
        selection.replaceDisplayedFiles(files)
        selection.selectOnlyFile(files[2])
        selection.clear()
        #expect(selection.selectedFiles.isEmpty)
        #expect(selection.selectedFile == nil)
        selection.navigateSelection(by: 1)
        #expect(selection.selectedFileIDs == [files[0].id])
        #expect(selection.selectedFileID == files[0].id)
    }

    @Test
    func `Filmstrip selection keeps the zoomed photo`() {
        let selection = SelectionModel()
        selection.replaceDisplayedFiles(files)
        selection.selectOnlyFile(files[2])
        selection.toggleFileSelectionKeepingCurrent(files[0])
        #expect(selection.selectedFileID == files[2].id)
        #expect(selection.selectedFileIDs == [files[0].id, files[2].id])
        selection.toggleFileSelectionKeepingCurrent(files[2])
        #expect(selection.selectedFileIDs == [files[0].id, files[2].id])
        selection.extendFileSelectionKeepingCurrent(to: files[4])
        #expect(selection.selectedFileID == files[2].id)
        #expect(selection.selectedFileIDs == Set(files[2 ... 4].map(\.id)))
    }

    @Test
    func `Offset keeps photo edges outside the pane`() {
        let pane = CGSize(width: 100, height: 100)
        let content = CGSize(width: 400, height: 80)
        #expect(CompareModel.offset(center: CGPoint(x: 0, y: 0), content: content, pane: pane) == CGSize(width: 150, height: 0))
        #expect(CompareModel.offset(center: CGPoint(x: 1, y: 1), content: content, pane: pane) == CGSize(width: -150, height: 0))
    }
}

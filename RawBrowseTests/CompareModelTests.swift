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

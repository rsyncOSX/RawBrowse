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
    func `Position is shared except for photos moved on their own`() {
        let compare = CompareModel()
        compare.open(Array(files.prefix(2)))
        compare.setScale(4)
        compare.setCenter(CGPoint(x: 0.4, y: 0.5))
        compare.setCenter(CGPoint(x: 0.5, y: 0.6), only: files[1].id)
        compare.setCenter(CGPoint(x: 0.3, y: 0.5))
        #expect(compare.center(for: files[0].id) == CGPoint(x: 0.3, y: 0.5))
        #expect(abs(compare.center(for: files[1].id).x - 0.4) < 0.0001)
        #expect(abs(compare.center(for: files[1].id).y - 0.6) < 0.0001)
        compare.setScale(0.5)
        #expect(compare.scale == 1)
        #expect(compare.adjustments.isEmpty)
    }

    @Test
    func `Offset keeps photo edges outside the pane`() {
        let pane = CGSize(width: 100, height: 100)
        let content = CGSize(width: 400, height: 80)
        #expect(CompareModel.offset(center: CGPoint(x: 0, y: 0), content: content, pane: pane) == CGSize(width: 150, height: 0))
        #expect(CompareModel.offset(center: CGPoint(x: 1, y: 1), content: content, pane: pane) == CGSize(width: -150, height: 0))
    }
}

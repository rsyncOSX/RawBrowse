import Foundation
@testable import RawBrowse
import Testing

@Suite("Browser transitions")
@MainActor
struct BrowserTransitionTests {
    @Test
    func `Range selection follows displayed search order`() {
        let model = FileBrowserViewModel()
        let files = (0 ..< 4).map { BrowserFileItem(url: URL(filePath: "/tmp/photo-\($0).jpg")) }
        model.contents.files = files
        model.selection.selectOnlyFile(files[1])
        model.selection.extendFileSelection(to: files[3])
        #expect(model.selection.selectedFileIDs == Set(files[1 ... 3].map(\.id)))
        model.selection.toggleFileSelection(files[3])
        #expect(model.selection.selectedFileID == files[1].id)
        model.selection.toggleFileSelection(files[1])
        model.selection.toggleFileSelection(files[2])
        #expect(model.selection.selectedFileID == nil)
        #expect(model.selection.selectedFileIDs.isEmpty)
    }

    @Test
    func `Clearing search shows the folder with nothing selected`() {
        let model = FileBrowserViewModel()
        let file = BrowserFileItem(url: URL(filePath: "/tmp/folder-photo.jpg"))
        model.contents.files = [file]
        model.clip.semanticSearchActive = true
        model.clip.semanticSearchQuery = "birds"
        model.clip.similaritySearchAnchorName = "anchor"
        model.clip.clearSemanticSearchResults(keepingQuery: true)
        #expect(model.selection.displayedFiles == [file])
        #expect(model.selection.selectedFileID == nil)
        #expect(model.selection.selectedFileIDs.isEmpty)
        #expect(!model.clip.semanticSearchActive)
        #expect(model.clip.similaritySearchAnchorName == nil)
        #expect(model.clip.semanticSearchQuery == "birds")
    }

    @Test
    func `Navigation bounds preserve selection`() {
        let model = FileBrowserViewModel()
        let file = BrowserFileItem(url: URL(filePath: "/tmp/only-photo.jpg"))
        model.contents.files = [file]
        model.selection.selectOnlyFile(file)
        model.navigateSelection(by: -1)
        model.navigateSelection(by: 1)
        #expect(model.selection.selectedFileID == file.id)
        #expect(model.selection.selectedFileIDs == [file.id])
    }

    @Test
    func `Choosing a thumbnail in Zoom moves the selection and the zoomed image`() {
        let model = FileBrowserViewModel()
        let files = (0 ..< 5).map { BrowserFileItem(url: URL(filePath: "/tmp/strip-\($0).jpg")) }
        model.contents.files = files
        model.selection.selectOnlyFile(files[0])
        model.openZoom()
        model.showInZoom(files[3])
        #expect(model.selection.selectedFileID == files[3].id)
        #expect(model.selection.selectedFileIDs == [files[3].id])
        #expect(model.zoom.presentation.zoomOverlayVisible)
        // The arrow keys continue from the chosen image.
        model.navigateSelection(by: 1)
        #expect(model.selection.selectedFileID == files[4].id)
        model.zoom.closeZoom()
    }

    /// Close-ups, Copy and Find Sharpest follow the selection, so it has to
    /// include the photo Zoom shows.
    @Test
    func `Opening a photo outside the selection selects it`() {
        let model = FileBrowserViewModel()
        let files = (0 ..< 3).map { BrowserFileItem(url: URL(filePath: "/tmp/open-\($0).jpg")) }
        model.contents.files = files
        model.openZoom(for: files[0])
        model.zoom.closeZoom()
        model.openZoom(for: files[2])
        #expect(model.zoom.file == files[2])
        #expect(model.selection.selectedFile == files[2])
        #expect(model.selection.selectedFiles == [files[2]])
        model.zoom.closeZoom()

        // Opening one of several selected photos keeps the others.
        model.selection.extendFileSelection(to: files[1])
        model.openZoom(for: files[2])
        #expect(model.selection.selectedFile == files[2])
        #expect(model.selection.selectedFiles == [files[1], files[2]])
        model.zoom.closeZoom()
    }

    @Test
    func `Preview shows only the photo until Zoom closes`() {
        let model = FileBrowserViewModel()
        let files = (0 ..< 2).map { BrowserFileItem(url: URL(filePath: "/tmp/preview-\($0).jpg")) }
        let presentation = model.zoom.presentation
        model.togglePreview()
        #expect(!presentation.zoomOverlayVisible)
        #expect(!presentation.isImageOnlyPreview)

        model.contents.files = files
        model.selection.selectOnlyFile(files[0])
        model.togglePreview()
        #expect(presentation.zoomOverlayVisible)
        #expect(presentation.isImageOnlyPreview)
        // The next photo keeps the view.
        model.navigateSelection(by: 1)
        #expect(presentation.isImageOnlyPreview)
        // In an open Zoom it brings the controls back.
        model.togglePreview()
        #expect(presentation.zoomOverlayVisible)
        #expect(!presentation.isImageOnlyPreview)
        model.togglePreview()
        model.zoom.closeZoom()
        // Double-click still opens Zoom with its controls.
        model.openZoom(for: files[0])
        #expect(!presentation.isImageOnlyPreview)
        model.zoom.closeZoom()
    }

    @Test func `Return shows only the photo in full screen until Zoom closes`() {
        let model = FileBrowserViewModel()
        let files = (0 ..< 2).map { BrowserFileItem(url: URL(filePath: "/tmp/fullscreen-\($0).jpg")) }
        let presentation = model.zoom.presentation
        model.toggleFullScreenPhoto()
        #expect(!presentation.isFullScreen)

        model.contents.files = files
        model.selection.selectOnlyFile(files[0])
        model.toggleFullScreenPhoto()
        #expect(presentation.zoomOverlayVisible)
        #expect(presentation.isImageOnlyPreview)
        #expect(presentation.isFullScreen)
        // The next photo stays in full screen.
        model.navigateSelection(by: 1)
        #expect(presentation.isFullScreen)
        model.toggleFullScreenPhoto()
        #expect(!presentation.zoomOverlayVisible)
        #expect(!presentation.isFullScreen)

        // From an open Zoom, and closed like Escape does.
        model.openZoom(for: files[0])
        model.toggleFullScreenPhoto()
        #expect(presentation.isFullScreen)
        #expect(presentation.isImageOnlyPreview)
        model.zoom.closeZoom()
        #expect(!presentation.isFullScreen)
        #expect(!presentation.isImageOnlyPreview)
    }
}

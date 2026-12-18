import Foundation

/// Sorting, filtering, comparing and handing photos to other apps.
extension FileBrowserViewModel {
    /// The open folder's files as the grid shows them. Until every file has
    /// been read, they stay sorted by name and unfiltered.
    var arrangedFolderFiles: [BrowserFileItem] {
        let folder = contents.selectedFolder?.url
        guard !arrangement.needsMetadata || (folder != nil && metadata.completedFolder == folder) else { return contents.files }
        return arrangement.arrange(contents.files, metadata: metadata.metadata)
    }

    /// How many files the filter hides in the open folder.
    var hiddenFileCount: Int {
        guard arrangement.isFiltering, !clip.semanticSearchActive else { return 0 }
        return contents.files.count - selection.displayedFiles.count
    }

    func updateDisplayedFiles(selectFirst: Bool = false) {
        selection.replaceDisplayedFiles(clip.semanticSearchActive ? clip.semanticFiles : arrangedFolderFiles,
                                        selectFirst: selectFirst)
        if compare.isVisible {
            let displayed = Set(selection.displayedFiles.map(\.id))
            compare.keep { displayed.contains($0.id) }
        }
    }

    func loadMetadata() {
        guard let folder = contents.selectedFolder else { return }
        metadata.load(contents.files.map(\.url), in: folder.url, access: catalog.lease(for: folder.url))
    }

    /// Applies a new order, filter or rating, keeping the selection if it is
    /// still shown. A photo the app itself selected gives way to the new first one.
    func rearrange() {
        guard !clip.semanticSearchActive else { return }
        let isAutomatic = automaticSelectionID != nil && selection.selectedFileIDs == Set([automaticSelectionID].compactMap(\.self))
            && !zoom.presentation.zoomOverlayVisible
        if isAutomatic {
            updateDisplayedFiles(selectFirst: true)
            automaticSelectionID = selection.selectedFileID
        } else {
            let previous = selection.displayedFiles
            let selected = selection.selectedFileID
            updateDisplayedFiles()
            reconcileSelection(previousFiles: previous, selectedID: selected)
        }
    }

    /// When the selected photo was deleted or filtered out, selects the nearest
    /// remaining one and closes Zoom if it was showing the lost photo.
    func reconcileSelection(previousFiles: [BrowserFileItem], selectedID: BrowserFileItem.ID?) {
        guard !clip.semanticSearchActive else { return }
        let remaining = Set(selection.displayedFiles.map(\.id))
        if let selectedID, !remaining.contains(selectedID),
           let index = previousFiles.firstIndex(where: { $0.id == selectedID })
        {
            if zoom.presentation.zoomOverlayVisible {
                zoom.closeZoom()
            }
            if selection.selectedFile == nil {
                let next = previousFiles[index...].first { remaining.contains($0.id) }
                    ?? previousFiles[..<index].last { remaining.contains($0.id) }
                if let next = next ?? selection.displayedFiles.first {
                    selection.selectOnlyFile(next)
                }
            }
        } else if selection.selectedFile == nil, previousFiles.isEmpty, let first = selection.displayedFiles.first {
            selection.selectOnlyFile(first)
        }
    }

    // MARK: - Compare

    /// Also from Zoom, where the filmstrip selects the photos; Zoom closes first.
    var canCompare: Bool {
        CompareModel.allowedCounts.contains(selection.selectedFiles.count) && !compare.isVisible
    }

    func compareSelected() {
        guard canCompare else { return }
        if zoom.presentation.zoomOverlayVisible {
            zoom.closeZoom()
        }
        compare.open(selection.selectedFiles)
    }

    /// Takes a photo out of the comparison and the selection. With one photo
    /// left the comparison closes and that photo stays selected.
    func setAsideFromComparison(_ file: BrowserFileItem) {
        let kept = compare.files.filter { $0.id != file.id }
        compare.keep { $0.id != file.id }
        if let first = kept.first {
            selection.selectOnlyFile(first)
            selection.selectedFileIDs = Set(kept.map(\.id))
        }
    }

    // MARK: - Other apps

    /// All selected photos when `file` is one of them, otherwise only `file`.
    func actionFiles(for file: BrowserFileItem? = nil) -> [URL] {
        guard let file, !selection.selectedFileIDs.contains(file.id) else { return selection.selectedFiles.map(\.url) }
        return [file.url]
    }

    func showInFinder(_ file: BrowserFileItem? = nil) {
        let files = actionFiles(for: file)
        guard !files.isEmpty else { return }
        ExternalApplications.showInFinder(files)
    }

    func open(_ files: [URL], with application: ExternalApplication) {
        guard !files.isEmpty else { return }
        Task {
            do {
                try await ExternalApplications.open(files, with: application)
            } catch {
                externalOpenError = "Could not open \(files.count == 1 ? files[0].lastPathComponent : "the photos") in \(application.name): \(error.localizedDescription)"
            }
        }
    }
}

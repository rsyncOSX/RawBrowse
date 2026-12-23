import Foundation

/// Connects the soft-frame check to the open folder, the model and the grid.
extension FileBrowserViewModel {
    func bindSoftFrames() {
        softFrames.foundBursts = { [weak self] in
            guard let self, !softFrames.bursts.isEmpty else { return }
            // Bursts are runs in capture order, so their headers need that order.
            if arrangement.sortKey != .captureTime {
                arrangement.sortKey = .captureTime
            }
        }
        softFrames.blockedReason = { [weak self] in
            guard let self else { return nil }
            if deepReview.deepAIReviewController.isRunning {
                return String(localized: "Available when Find Sharpest finishes.")
            }
            if clip.isIndexing {
                return String(localized: "Available when indexing finishes.")
            }
            return nil
        }
        clip.isBlockedByOtherAIWork = { [weak self] in self?.softFrames.isRunning == true }
        deepReview.sam3StatusChanged = { [weak self] in
            guard let self else { return }
            switch deepReview.sam3ModelStatus {
            case .available:
                softFrames.restore()

            // A run that just started waits for this check itself.
            case .checking where softFrames.phase == .preparing:
                break

            default:
                softFrames.cancel()
            }
        }
    }

    /// Shows the saved results of the open folder.
    func openSoftFrames() {
        guard let folder = contents.selectedFolder else { return }
        softFrames.open(folder.url, files: contents.files.map { SoftFrameFile(id: $0.id, url: $0.url) })
    }

    /// Whether the grid heads each burst: in capture order, when a check has found bursts.
    var showsBurstHeaders: Bool {
        !softFrames.bursts.isEmpty && arrangement.sortKey == .captureTime && !clip.semanticSearchActive
    }

    var gridSections: [SoftFrameGridSection<BrowserFileItem>] {
        SoftFrameGridSection.sections(selection.displayedFiles) { softFrames.burstIndex[$0] }
    }

    /// Up and down in the grid. A burst header starts a new row.
    func navigateSelection(rows delta: Int, columns: Int) {
        guard showsBurstHeaders, !zoom.presentation.zoomOverlayVisible, let current = selection.selectedFileID else {
            navigateSelection(by: delta * columns)
            return
        }
        if let next = SoftFrameGridSection.neighbor(of: current, rows: delta, columns: columns, in: gridSections) {
            selection.selectOnlyFile(next)
        }
    }

    func selectNextPossiblySoft() {
        let shown = selection.displayedFiles
        guard let id = softFrames.nextPossiblySoft(after: selection.selectedFileID, in: shown.map(\.id)),
              let file = shown.first(where: { $0.id == id })
        else { return }
        if zoom.presentation.zoomOverlayVisible {
            showInZoom(file)
        } else {
            selection.selectOnlyFile(file)
        }
    }
}

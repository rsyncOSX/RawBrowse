import Foundation

/// The AI actions offered in the browser: text search, Find Similar and Find Sharpest.
extension FileBrowserViewModel {
    var canFindSimilar: Bool {
        selection.selectedFile != nil && clip.canSearch
    }

    /// The subject model is installed, so Find Sharpest can be offered at all.
    var isFindSharpestAvailable: Bool {
        deepReview.sam3ModelStatus.isAvailable
    }

    /// Find Sharpest compares two or more selected frames.
    var canFindSharpest: Bool {
        selection.selectedFileIDs.count >= 2 && isFindSharpestAvailable && !softFrames.isRunning
            && !deepReview.deepAIReviewController.isActionUnavailable
    }

    /// Ranks the indexed folder by similarity to `file`, or to the focused image.
    func findSimilar(to file: BrowserFileItem? = nil) {
        if let file {
            selection.selectedFileID = file.id
        }
        guard let anchor = selection.selectedFile else { return }
        if let reason = clip.searchUnavailableReason {
            clip.clipFeatureError = reason
            return
        }
        clip.semanticSearchQuery = ""
        clip.startSimilaritySearch(anchor: anchor)
    }

    /// Runs the text search typed in the toolbar search field.
    func searchByDescription() {
        guard !clip.semanticSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // The prompt below the toolbar already explains the missing index.
        guard searchIndexPrompt == nil else { return }
        if let reason = clip.searchUnavailableReason {
            clip.clipFeatureError = reason
            return
        }
        clip.startSemanticSearch()
    }

    func focusSearchField() {
        searchFieldFocusRequest &+= 1
    }

    /// Compares the selected frames' subject sharpness. Verdicts appear on the
    /// thumbnails, and the sharpest frame is focused if the selection is unchanged.
    func findSharpest() {
        guard canFindSharpest else { return }
        let files = selection.selectedFiles
        let reviewedIDs = selection.selectedFileIDs
        let signature = BurstGroupSignature(files: files, catalog: contents.selectedFolder?.url)
        let started = Date()
        Task { [self] in
            await startDeepReview(groupID: signature.hashValue, groupSignature: signature, files: files)
            guard let result = deepReview.deepAIReviewController.result(for: signature),
                  result.timestamp >= started,
                  let sharpest = result.recommendedFileID,
                  selection.selectedFileIDs == reviewedIDs
            else { return }
            selection.selectedFileID = sharpest
        }
    }

    func cancelFindSharpest() {
        deepReview.deepAIReviewController.cancel()
    }

    private func startDeepReview(groupID: Int, groupSignature: BurstGroupSignature, files: [BrowserFileItem]) async {
        let access = files.compactMap { catalog.lease(for: $0.url) }
        defer { withExtendedLifetime(access) {} }
        await deepReview.startDeepReview(groupID: groupID, groupSignature: groupSignature, files: files) { [clip] urls in
            await clip.classifySubjects(in: urls)
        }
    }
}

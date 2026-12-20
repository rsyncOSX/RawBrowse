import Foundation

/// What can be done about the CLIP index of the selected folder.
enum CLIPIndexAction: Equatable, Sendable {
    case create(URL)
    case update(URL)
    case rebuild(URL)

    var directory: URL {
        switch self {
        case let .create(url), let .update(url), let .rebuild(url): url
        }
    }

    var title: String {
        switch self {
        case .create: String(localized: "Create Index")
        case .update: String(localized: "Update Index")
        case .rebuild: String(localized: "Rebuild Index")
        }
    }
}

/// Shown at the search field when the selected folder can't be searched yet.
struct CLIPSearchIndexPrompt: Equatable, Sendable {
    let message: String
    /// Nil when the folder itself can't be indexed, such as Home or a disk.
    let action: CLIPIndexAction?
}

extension FileBrowserViewModel {
    /// Home or a whole disk, which are never offered for indexing.
    var isSelectedFolderLocation: Bool {
        catalog.locations.contains { $0.url == clip.selectedFolderURL }
    }

    /// The action the selected folder's index needs, or nil when it needs none.
    var clipIndexAction: CLIPIndexAction? {
        guard let folder = clip.selectedFolderURL, clip.clipIndexStatus != .modelRequired else { return nil }
        guard let owner = clip.indexDirectoryURL else {
            return isSelectedFolderLocation ? nil : .create(folder)
        }
        return switch clip.clipIndexStatus {
        case .needsUpdate: .update(owner)
        case .invalid: .rebuild(owner)
        case .notFound: .create(owner)
        case .noFolderSelected, .modelRequired, .checking, .valid: nil
        }
    }

    /// Explains a missing or unusable index where the user tries to search.
    var searchIndexPrompt: CLIPSearchIndexPrompt? {
        guard let folder = clip.selectedFolderURL, clip.clipModelStatus.isAvailable, !clip.isIndexing else { return nil }
        switch clip.clipIndexStatus {
        case .notFound:
            guard let action = clipIndexAction else {
                return CLIPSearchIndexPrompt(
                    message: String(localized: "Search needs an index. Select a photo folder inside \(folder.lastPathComponent) to create one."),
                    action: nil,
                )
            }
            return CLIPSearchIndexPrompt(
                message: String(localized: "Search needs an index for this folder and its subfolders."),
                action: action,
            )

        case .invalid:
            return CLIPSearchIndexPrompt(
                message: String(localized: "The index for this folder can't be used."),
                action: clipIndexAction,
            )

        case .noFolderSelected, .modelRequired, .checking, .valid, .needsUpdate:
            return nil
        }
    }

    func performIndexAction(_ action: CLIPIndexAction) {
        clip.requestIndexing(directory: action.directory)
    }
}

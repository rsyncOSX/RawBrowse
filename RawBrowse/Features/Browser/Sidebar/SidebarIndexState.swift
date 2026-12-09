import Foundation

/// Health of an index stored in a folder, as far as it has been validated.
nonisolated enum SidebarIndexHealth: Equatable, Sendable {
    /// Present on disk but not validated yet (shown as a plain "CLIP" badge).
    case unchecked
    case current
    /// `count` images are new or changed; zero when only removals are pending.
    case needsUpdate(count: Int)
    case invalid
}

/// What a sidebar row shows about CLIP index coverage.
nonisolated enum SidebarIndexBadge: Equatable, Sendable {
    /// Nested folder that nothing covers: no badge, to keep the tree quiet.
    case hidden
    /// This folder's index is being built or updated.
    case indexing
    /// The folder holds its own index.
    case ownIndex(SidebarIndexHealth)
    /// An index in `owner`, above this folder, covers it.
    case inherited(owner: URL)
    /// Top-level catalog that nothing covers.
    case notIndexed
}

nonisolated enum SidebarIndexState {
    static func badge(
        folder: URL,
        isRootCatalog: Bool,
        owner: URL?,
        ownerStatus: CLIPIndexStatus?,
        indexingDirectory: URL?,
    ) -> SidebarIndexBadge {
        let folder = folder.cachedStandardizedFileURL
        if indexingDirectory?.cachedStandardizedFileURL == folder {
            return .indexing
        }
        if let owner = owner?.cachedStandardizedFileURL {
            return owner == folder ? .ownIndex(health(ownerStatus)) : .inherited(owner: owner)
        }
        return isRootCatalog ? .notIndexed : .hidden
    }

    static func health(_ status: CLIPIndexStatus?) -> SidebarIndexHealth {
        switch status {
        case .valid: .current
        case let .needsUpdate(_, _, missing, changed, _, _): .needsUpdate(count: missing + changed)
        case .invalid: .invalid
        case .noFolderSelected, .modelRequired, .checking, .notFound, nil: .unchecked
        }
    }

    /// `folder` as a path from its top-level catalog, such as "Photos 2026 › Birds".
    static func displayPath(of folder: URL, root: URL?) -> String {
        let components = folder.cachedStandardizedFileURL.pathComponents
        guard let root = root?.cachedStandardizedFileURL, folder.isEqualOrDescendant(of: root) else {
            return folder.lastPathComponent
        }
        let start = max(0, root.pathComponents.count - 1)
        return components[start...].joined(separator: " › ")
    }
}

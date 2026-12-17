import SwiftUI

struct FolderOutlineRow: View {
    @Environment(SidebarPresentationModel.self) private var sidebar

    @Environment(BrowserContentsModel.self) private var contents

    @Environment(CatalogStore.self) private var catalog

    @Environment(FileBrowserViewModel.self) private var viewModel

    @Environment(CLIPFeatureModel.self) private var clip
    let row: SidebarRow

    private var folder: BrowserFolderItem {
        row.folder
    }

    /// Top row of a favorite: gets the "No index" badge and Remove.
    private var isRootCatalog: Bool {
        row.section == .favorites && row.depth == 0
    }

    /// Home or a disk the user has not granted access to yet.
    private var isLocked: Bool {
        row.location != nil && !catalog.isAccessible(folder.url)
    }

    var body: some View {
        HStack(spacing: 4) {
            if shouldShowDisclosure {
                Button {
                    sidebar.setFolder(folder, expanded: !sidebar.isFolderExpanded(folder))
                } label: {
                    Image(systemName: sidebar.isFolderExpanded(folder) ? "chevron.down" : "chevron.right")
                        .font(.caption)
                        .frame(width: 14)
                }
                .buttonStyle(.plain)
                .disabled(!contents.isSidebarSelectionEnabled)
                .accessibilityLabel(sidebar.isFolderExpanded(folder) ? "Collapse \(folder.name)" : "Expand \(folder.name)")
            } else {
                Color.clear.frame(width: 14, height: 1)
            }
            folderLabel
                .contentShape(.rect)
                // Runs beside the list's own selection. Expanding here, not on
                // selection, keeps ↑ ↓ from opening every folder they pass.
                .simultaneousGesture(TapGesture().onEnded(expandOnClick))
        }
        .padding(.leading, CGFloat(row.depth) * 16)
        .tag(folder.id)
        .selectionDisabled(!contents.isSidebarSelectionEnabled)
        .contextMenu { contextMenu }
    }

    /// A click opens the folder's subfolders; only the arrow closes them. A
    /// locked location is expanded once access is granted.
    private func expandOnClick() {
        guard !isLocked else { return }
        sidebar.expandSelectedSidebarFolder(folder, enabled: contents.isSidebarSelectionEnabled)
    }

    private var shouldShowDisclosure: Bool {
        isLocked || !catalog.hasLoadedChildren(for: folder) || !catalog.children(of: folder).isEmpty
    }

    private var folderLabel: some View {
        Label {
            HStack {
                Text(displayName)
                    .lineLimit(1)
                Spacer()
                if isLocked {
                    Image(systemName: "lock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Click to allow RawBrowse to browse \(displayName)")
                        .accessibilityLabel("Access not granted")
                }
                SidebarIndexBadgeView(badge: indexBadge)
                if let imageCountText {
                    Text(imageCountText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        } icon: {
            if let location = row.location {
                Image(systemName: location.systemImage)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: folder.supportedFileCount > 0 ? "folder.fill" : "folder")
                    .foregroundStyle(folder.supportedFileCount > 0 ? .blue : .secondary)
            }
        }
    }

    private var displayName: String {
        row.location?.name ?? folder.name
    }

    private var imageCountText: String? {
        guard folder.supportedFileCount > 0 else { return nil }
        return "\(folder.supportedFileCount)"
    }

    private var indexBadge: SidebarIndexBadge {
        let url = folder.url.cachedStandardizedFileURL
        let owner = CLIPIndexScope.owner(of: url, root: catalog.outermostRootURL(containing: url)) {
            catalog.indexedFolderURLs.contains($0)
        }
        return SidebarIndexState.badge(
            folder: url,
            isRootCatalog: isRootCatalog,
            owner: owner,
            ownerStatus: owner.flatMap { clip.indexStatus(for: $0) },
            indexingDirectory: clip.indexingDirectoryURL,
        )
    }

    @ViewBuilder
    private var contextMenu: some View {
        if isLocked {
            Button("Allow Access…") {
                viewModel.requestAccess(to: folder)
            }
        } else if isRootCatalog {
            Button("Remove from Favorites", role: .destructive) {
                Task {
                    await viewModel.removeRootCatalog(folder)
                }
            }
        } else if row.location == nil, !catalog.isFavorite(folder) {
            Button("Add to Favorites") {
                viewModel.addFavorite(folder)
            }
        }
    }
}

/// Compact CLIP index marker shown at the trailing edge of a sidebar row.
struct SidebarIndexBadgeView: View {
    let badge: SidebarIndexBadge
    @AppStorage(SidebarBadgeColor.storageKey) private var badgeColorHex = SidebarBadgeColor.defaultHex

    private var badgeColor: Color {
        SidebarBadgeColor.color(fromHex: badgeColorHex)
    }

    var body: some View {
        switch badge {
        case .hidden, .inherited:
            // Folders covered by an index higher up show no marker; the
            // sidebar footer says which index they inherit from.
            EmptyView()

        case .indexing:
            ProgressView()
                .controlSize(.mini)
                .help("Indexing…")

        case let .ownIndex(health):
            ownIndexLabel(health)

        case .notIndexed:
            Text("No index")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                }
                .help("No CLIP index covers this catalog")
        }
    }

    private func ownIndexLabel(_ health: SidebarIndexHealth) -> some View {
        let (title, color, help): (String, Color, String) = switch health {
        case .unchecked:
            ("CLIP", .secondary, "This folder holds a CLIP index")

        case .current:
            ("CLIP", badgeColor, "CLIP index is up to date")

        case let .needsUpdate(count):
            (count > 0 ? "CLIP · \(count) new" : "CLIP · update", .orange, "CLIP index needs an update")

        case .invalid:
            ("CLIP · invalid", .red, "CLIP index can't be used; rebuild it")
        }
        return Text(title)
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
            .help(help)
    }
}

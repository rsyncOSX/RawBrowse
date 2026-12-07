import SwiftUI

struct FolderOutlineRow: View {
    @Environment(SidebarPresentationModel.self) private var sidebar

    @Environment(BrowserContentsModel.self) private var contents

    @Environment(CatalogStore.self) private var catalog

    @Environment(FileBrowserViewModel.self) private var viewModel

    @Environment(CLIPFeatureModel.self) private var clip
    let folder: BrowserFolderItem
    let isRootCatalog: Bool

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
        }
        .padding(.leading, CGFloat(sidebar.depthByID[folder.id] ?? 0) * 16)
        .tag(folder.id)
        .selectionDisabled(!contents.isSidebarSelectionEnabled)
        .contextMenu { rootCatalogDeleteButton }
    }

    private var shouldShowDisclosure: Bool {
        !catalog.hasLoadedChildren(for: folder) || !catalog.children(of: folder).isEmpty
    }

    private var folderLabel: some View {
        Label {
            HStack {
                Text(displayName)
                    .lineLimit(1)
                Spacer()
                SidebarIndexBadgeView(badge: indexBadge)
                if let imageCountText {
                    Text(imageCountText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        } icon: {
            Image(systemName: folder.supportedFileCount > 0 ? "folder.fill" : "folder")
                .foregroundStyle(folder.supportedFileCount > 0 ? .blue : .secondary)
        }
    }

    private var displayName: String {
        guard isRootCatalog, !catalog.children(of: folder).isEmpty else { return folder.name }
        return folder.name
    }

    private var imageCountText: String? {
        guard folder.supportedFileCount > 0 else { return nil }
        return "\(folder.supportedFileCount)"
    }

    private var indexBadge: SidebarIndexBadge {
        let url = folder.url.standardizedFileURL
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
    private var rootCatalogDeleteButton: some View {
        if isRootCatalog {
            Button("Delete Catalog from Sidebar", role: .destructive) {
                Task {
                    await viewModel.removeRootCatalog(folder)
                }
            }
        }
    }
}

/// Compact CLIP index marker shown at the trailing edge of a sidebar row.
struct SidebarIndexBadgeView: View {
    let badge: SidebarIndexBadge

    var body: some View {
        switch badge {
        case .hidden:
            EmptyView()

        case .indexing:
            ProgressView()
                .controlSize(.mini)
                .help("Indexing…")

        case let .ownIndex(health):
            ownIndexLabel(health)

        case let .inherited(owner):
            Image(systemName: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.green)
                .help("Covered by the CLIP index in \(owner.lastPathComponent)")
                .accessibilityLabel("Covered by the CLIP index in \(owner.lastPathComponent)")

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
            ("CLIP", .green, "CLIP index is up to date")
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

import SwiftUI

/// Lists every remembered folder, including ones on disconnected disks that
/// the sidebar cannot show, so they can be deleted.
struct SavedCatalogsSettingsTab: View {
    @Environment(CatalogStore.self) private var catalog
    @Environment(FileBrowserViewModel.self) private var viewModel
    @State private var pendingDeletion: SavedCatalog?
    @State private var isConfirmingForgetAll = false

    var body: some View {
        Form {
            Section {
                if catalog.savedCatalogs.isEmpty {
                    ContentUnavailableView(
                        "No Saved Catalogs",
                        systemImage: "folder",
                        description: Text("Folders you open in RawBrowse are saved here."),
                    )
                } else {
                    ForEach(catalog.savedCatalogs) { saved in
                        row(saved)
                    }
                }
            } header: {
                Text("Saved Catalogs")
            } footer: {
                Text("Deleting a saved catalog only makes RawBrowse forget the folder. No files are deleted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("Forget Favorites and Folder Access…", role: .destructive) {
                    isConfirmingForgetAll = true
                }
                .disabled(catalog.savedCatalogs.isEmpty)
                .confirmationDialog(
                    "Forget favorites and folder access?",
                    isPresented: $isConfirmingForgetAll,
                ) {
                    Button("Forget", role: .destructive) {
                        Task { await viewModel.clearRememberedCatalogs() }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This removes your favorites and the access you granted to Home and disks. RawBrowse asks again the next time you open them. No files are deleted.")
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Delete the saved catalog “\(pendingDeletion?.name ?? "")”?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: {
                    if !$0 {
                        pendingDeletion = nil
                    }
                },
            ),
            presenting: pendingDeletion,
        ) { saved in
            Button("Delete", role: .destructive) {
                Task { await viewModel.removeRootCatalog(BrowserFolderItem(url: saved.url)) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { saved in
            Text("RawBrowse forgets \(saved.url.path). No files are deleted.")
        }
    }

    private func row(_ saved: SavedCatalog) -> some View {
        HStack(spacing: 8) {
            Image(systemName: saved.isAvailable ? "folder" : "externaldrive.badge.xmark")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(saved.name)
                    .lineLimit(1)
                Text(saved.url.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if !saved.isAvailable {
                Text("Not available")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if saved.isLocationGrant {
                Text("Location access")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Delete \(saved.name)", systemImage: "trash", role: .destructive) {
                pendingDeletion = saved
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Delete this saved catalog")
        }
        .help(saved.url.path)
    }
}

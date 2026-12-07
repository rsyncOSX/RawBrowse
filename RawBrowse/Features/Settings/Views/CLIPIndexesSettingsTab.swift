import SwiftUI

struct CLIPIndexesSettingsTab: View {
    @Environment(CatalogStore.self) private var catalog

    @Environment(CLIPFeatureModel.self) private var clip
    @State private var chosenURL: URL?
    @AppStorage(SidebarBadgeColor.storageKey) private var badgeColorHex = SidebarBadgeColor.defaultHex

    var body: some View {
        Form {
            CLIPIndexListSection(
                entries: entries,
                chosenURL: chosen?.url,
                status: { listedStatus(for: $0) },
                choose: { chosenURL = $0 },
            )

            if let chosen {
                Section("Selected Index") {
                    LabeledContent("Folder", value: chosen.url.lastPathComponent)
                    LabeledContent("Location") {
                        Text(chosen.url.path)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .help(chosen.url.path)
                    }
                }

                CLIPIndexStatusSection(
                    status: chosenStatus,
                    isIndexing: clip.isIndexing,
                    progress: clip.indexingProgress,
                    indexingDirectory: clip.indexingDirectoryURL,
                )

                CLIPIndexReasonSection(
                    status: chosenStatus,
                    modelName: clip.activeCLIPModelName,
                )

                Section {
                    HStack {
                        Button("Check Again", systemImage: "arrow.clockwise") {
                            clip.validateCatalogCLIPIndex(at: chosen.url)
                        }
                        .disabled(!chosen.hasIndex || clip.isIndexing)

                        if clip.isIndexing {
                            Button("Cancel Indexing", role: .cancel) {
                                clip.cancelIndexing()
                            }
                        } else {
                            Button(indexButtonTitle, systemImage: "square.stack.3d.up") {
                                clip.requestIndexing(directory: chosen.url, origin: .settings)
                            }
                            .disabled(!clip.canStartIndexing)
                        }

                        Spacer()
                    }
                }
            }

            Section("Sidebar") {
                HStack {
                    ColorPicker("Index badge color", selection: badgeColor, supportsOpacity: false)
                    Spacer()
                    Button("Reset") {
                        badgeColorHex = SidebarBadgeColor.defaultHex
                    }
                    .disabled(badgeColorHex == SidebarBadgeColor.defaultHex)
                }
                Text("Used for the CLIP badge of an up-to-date index and the checkmark on folders it covers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .clipAbsorptionConfirmation(origin: .settings)
        .task(id: chosen?.url) {
            // Validate an index the first time it is shown; results are cached.
            guard let chosen, chosen.hasIndex, !clip.isIndexing,
                  clip.indexStatus(for: chosen.url) == nil else { return }
            clip.validateCatalogCLIPIndex(at: chosen.url)
        }
    }

    private var badgeColor: Binding<Color> {
        Binding(
            get: { SidebarBadgeColor.color(fromHex: badgeColorHex) },
            set: { badgeColorHex = SidebarBadgeColor.hex(from: $0) },
        )
    }

    private var entries: [CLIPIndexListEntry] {
        CLIPIndexList.entries(
            indexedFolders: catalog.indexedFolderURLs,
            roots: catalog.rootFolders.map(\.url),
            coveringIndex: clip.indexDirectoryURL,
            suggestedTarget: clip.defaultIndexingDirectoryURL.flatMap { url in
                catalog.locations.contains { $0.url == url } ? nil : url
            },
        )
    }

    private var chosen: CLIPIndexListEntry? {
        let entries = entries
        let url = chosenURL.flatMap { url in entries.first { $0.url == url }?.url }
            ?? CLIPIndexList.defaultSelection(in: entries)
        return entries.first { $0.url == url }
    }

    private var chosenStatus: CLIPIndexStatus {
        guard let chosen else { return .noFolderSelected }
        return listedStatus(for: chosen)
    }

    private func listedStatus(for entry: CLIPIndexListEntry) -> CLIPIndexStatus {
        if !clip.clipModelStatus.isAvailable { return .modelRequired }
        guard entry.hasIndex else { return .notFound(entry.url) }
        return clip.indexStatus(for: entry.url) ?? .checking(entry.url)
    }

    private var indexButtonTitle: LocalizedStringKey {
        switch chosenStatus {
        case .notFound:
            "Create Index"

        case .needsUpdate:
            "Update Index"

        case .invalid:
            "Rebuild Index"

        case .noFolderSelected, .modelRequired, .checking, .valid:
            "Index Folder"
        }
    }
}

private struct CLIPIndexListSection: View {
    let entries: [CLIPIndexListEntry]
    let chosenURL: URL?
    let status: (CLIPIndexListEntry) -> CLIPIndexStatus
    let choose: (URL) -> Void

    var body: some View {
        Section {
            if entries.isEmpty {
                ContentUnavailableView(
                    "No Indexes Found",
                    systemImage: "folder.badge.questionmark",
                    description: Text("Select a folder in the main window to create an index for its catalog."),
                )
            } else {
                ForEach(entries) { entry in
                    Button {
                        choose(entry.url)
                    } label: {
                        row(entry)
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            Text("Indexes")
        } footer: {
            Text("An index covers its folder and all subfolders. Folders not yet loaded in the sidebar are not listed.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ entry: CLIPIndexListEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: entry.url == chosenURL ? "largecircle.fill.circle" : "circle")
                .foregroundStyle(entry.url == chosenURL ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if entry.coversSelection {
                    Text("Serves the selected folder")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            statusText(status(entry))
        }
        .contentShape(Rectangle())
        .help(entry.url.path)
        .accessibilityAddTraits(entry.url == chosenURL ? .isSelected : [])
    }

    private func statusText(_ status: CLIPIndexStatus) -> some View {
        let (title, color): (LocalizedStringKey, Color) = switch status {
        case .valid: ("Up to date", .green)
        case let .needsUpdate(_, _, missing, changed, _, _):
            (missing + changed > 0 ? "\(missing + changed) new" : "Update", .orange)
        case .invalid: ("Invalid", .red)
        case .notFound: ("No index yet", .secondary)
        case .modelRequired: ("Model required", .orange)
        case .checking, .noFolderSelected: ("Not checked", .secondary)
        }
        return Text(title)
            .font(.caption)
            .foregroundStyle(color)
    }
}

private struct CLIPIndexStatusSection: View {
    let status: CLIPIndexStatus
    let isIndexing: Bool
    let progress: CLIPIndexingProgress?
    let indexingDirectory: URL?

    var body: some View {
        Section("Index Status") {
            if isIndexing {
                indexingStatus
            } else {
                currentStatus
            }
        }
    }

    private var indexingStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Indexing \(indexingDirectory?.lastPathComponent ?? "catalog")…", systemImage: "square.stack.3d.up.fill")
                .foregroundStyle(.blue)

            if let progress {
                ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1)))
                Text("Indexed \(progress.completed) of \(progress.total)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let currentFileName = progress.currentFileName {
                    Text(currentFileName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var currentStatus: some View {
        switch status {
        case .noFolderSelected:
            statusLabel("No index selected", systemImage: "folder", color: .secondary)

        case .modelRequired:
            statusLabel("CLIP model required", systemImage: "exclamationmark.triangle.fill", color: .orange)

        case .checking:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking the index…")
            }
            .foregroundStyle(.secondary)

        case .notFound:
            statusLabel("Not indexed", systemImage: "circle.dashed", color: .secondary)

        case let .valid(_, indexed, updatedAt):
            statusDetails(
                title: "Up to date",
                systemImage: "checkmark.circle.fill",
                color: .green,
                indexed: indexed,
                updatedAt: updatedAt,
            )

        case let .needsUpdate(_, indexed, _, _, _, updatedAt):
            statusDetails(
                title: "Reindex recommended",
                systemImage: "exclamationmark.triangle.fill",
                color: .orange,
                indexed: indexed,
                updatedAt: updatedAt,
            )

        case .invalid:
            statusLabel("Index cannot be used", systemImage: "xmark.octagon.fill", color: .red)
        }
    }

    private func statusLabel(
        _ title: LocalizedStringKey,
        systemImage: String,
        color: Color,
    ) -> some View {
        Label(title, systemImage: systemImage)
            .foregroundStyle(color)
    }

    private func statusDetails(
        title: LocalizedStringKey,
        systemImage: String,
        color: Color,
        indexed: Int,
        updatedAt: Date,
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            statusLabel(title, systemImage: systemImage, color: color)
            LabeledContent("Indexed images") {
                Text(indexed, format: .number)
            }
            LabeledContent("Last updated") {
                Text(updatedAt, format: .dateTime.year().month().day().hour().minute())
            }
        }
    }
}

private struct CLIPIndexReasonSection: View {
    let status: CLIPIndexStatus
    let modelName: String

    var body: some View {
        switch status {
        case .notFound:
            Section("Reason to Index") {
                Text("No index for the selected \(modelName) model covers this folder.")
            }

        case let .needsUpdate(_, _, missing, changed, removed, _):
            Section("Reason to Reindex") {
                if missing > 0 {
                    LabeledContent("New images not indexed") {
                        Text(missing, format: .number)
                    }
                }
                if changed > 0 {
                    LabeledContent("Images changed since indexing") {
                        Text(changed, format: .number)
                    }
                }
                if removed > 0 {
                    LabeledContent("Indexed images no longer present") {
                        Text(removed, format: .number)
                    }
                }

                Text("RawBrowse compares image paths, file sizes, modification dates, and index compatibility when checking the index.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case let .invalid(_, reason):
            Section("Reason to Reindex") {
                Text(reason)
                    .textSelection(.enabled)
                Text("Rebuilding the index will replace the unusable index with one compatible with the selected model and current index format.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .noFolderSelected, .modelRequired, .checking, .valid:
            EmptyView()
        }
    }
}

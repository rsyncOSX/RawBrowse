import SwiftUI

/// Small scrollable row of thumbnails below the zoomed image. It marks the
/// image on screen, names it, and opens another one on click. Command-click
/// and Shift-click add photos to the selection, to compare them.
struct ZoomFilmstripView: View {
    @Environment(SelectionModel.self) private var selection
    @Environment(FileBrowserViewModel.self) private var viewModel

    var body: some View {
        VStack(spacing: 4) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        // Cells read the selection themselves, so moving to the
                        // next image does not rebuild the whole row.
                        ForEach(selection.displayedFiles) { file in
                            ZoomFilmstripCell(file: file)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .scrollIndicators(.hidden)
                .frame(height: ZoomFilmstripCell.size + 4)
                .background {
                    ObservationScope {
                        Color.clear
                            .onAppear { proxy.scrollTo(selection.selectedFileID, anchor: .center) }
                            .onChange(of: selection.selectedFileID) { _, id in
                                withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
                            }
                    }
                }
            }
            ObservationScope { caption }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.black)
    }

    @ViewBuilder
    private var caption: some View {
        if let file = selection.selectedFile, let index = selection.displayedFiles.firstIndex(of: file) {
            HStack(spacing: 10) {
                Text("\(file.name)  ·  \(index + 1) of \(selection.displayedFiles.count)")
                    .lineLimit(1)
                    .truncationMode(.middle)
                if selection.selectedFileIDs.count > 1 {
                    Text("\(selection.selectedFileIDs.count) selected")
                    Button("Compare", systemImage: "rectangle.split.2x1", action: viewModel.compareSelected)
                        .buttonStyle(.plain)
                        .foregroundStyle(viewModel.canCompare ? Color.accentColor : .white.opacity(0.4))
                        .disabled(!viewModel.canCompare)
                        .help(viewModel.canCompare
                            ? "Show the selected photos side by side (⌘K)"
                            : "Compare needs two to four selected photos")
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 12)
        }
    }
}

private struct ZoomFilmstripCell: View {
    static let size: CGFloat = 52

    @Environment(SelectionModel.self) private var selection
    @Environment(SettingsModel.self) private var settings
    @Environment(FileBrowserViewModel.self) private var viewModel
    let file: BrowserFileItem

    @State private var presentation = ThumbnailPresentationModel()

    var body: some View {
        let isCurrent = selection.selectedFileID == file.id
        let isSelected = selection.selectedFileIDs.contains(file.id)
        // The grid's size, so both use the same cached thumbnails.
        let request = ThumbnailRequest(url: file.url, targetSize: settings.values.thumbnailSizeGrid)
        Button {
            let modifiers = NSEvent.modifierFlags
            if modifiers.contains(.command) {
                selection.toggleFileSelectionKeepingCurrent(file)
            } else if modifiers.contains(.shift) {
                selection.extendFileSelectionKeepingCurrent(to: file)
            } else if !isCurrent || selection.selectedFileIDs.count > 1 {
                viewModel.showInZoom(file)
            }
        } label: {
            thumbnail
                .frame(width: Self.size, height: Self.size)
                .background(.white.opacity(0.08))
                .clipShape(.rect(cornerRadius: 4))
                .opacity(isCurrent || isSelected ? 1 : 0.55)
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(isCurrent ? Color.accentColor : isSelected ? .white.opacity(0.85) : .clear,
                                      lineWidth: isCurrent ? 3 : 2)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("\(file.name)\nCommand-click or Shift-click to select more photos to compare")
        .accessibilityLabel(file.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: request) {
            await presentation.load(request: request) {
                await BrowserImageLoader.shared.thumbnail(for: request.url, targetSize: request.targetSize)
            }
        }
        .onDisappear { presentation.invalidate() }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = presentation.image {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
        } else {
            Image(systemName: "photo")
                .foregroundStyle(.white.opacity(0.4))
        }
    }
}

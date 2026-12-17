import SwiftUI

/// Small scrollable row of thumbnails below the zoomed image. It marks the
/// image on screen, names it, and opens another one on click.
struct ZoomFilmstripView: View {
    @Environment(SelectionModel.self) private var selection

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
            Text("\(file.name)  ·  \(index + 1) of \(selection.displayedFiles.count)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.middle)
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
        // The grid's size, so both use the same cached thumbnails.
        let request = ThumbnailRequest(url: file.url, targetSize: settings.values.thumbnailSizeGrid)
        Button {
            guard !isCurrent else { return }
            viewModel.showInZoom(file)
        } label: {
            thumbnail
                .frame(width: Self.size, height: Self.size)
                .background(.white.opacity(0.08))
                .clipShape(.rect(cornerRadius: 4))
                .opacity(isCurrent ? 1 : 0.55)
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(isCurrent ? Color.accentColor : .clear, lineWidth: 3)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(file.name)
        .accessibilityLabel(file.name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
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

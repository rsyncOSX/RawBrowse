import SwiftUI

/// Small scrollable row of thumbnails below the zoomed image. It marks the
/// image on screen, names it, and opens another one on click. Command-click
/// and Shift-click add photos to the selection, to compare them.
struct ZoomFilmstripView: View {
    @Environment(SelectionModel.self) private var selection
    @Environment(FileBrowserViewModel.self) private var viewModel
    @Environment(SoftFrameCheck.self) private var softFrames

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                // Half a row of space at each end lets the first and last
                // images reach the middle too.
                let endSpace = max(0, (geometry.size.width - ZoomFilmstripCell.size) / 2)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 6) {
                            // Cells read the selection themselves, so moving to the
                            // next image does not rebuild the whole row.
                            ForEach(selection.displayedFiles) { file in
                                ZoomFilmstripCell(file: file)
                            }
                        }
                        .padding(.horizontal, endSpace)
                    }
                    .scrollIndicators(.hidden)
                    .background {
                        ObservationScope {
                            Color.clear
                                .onAppear { center(proxy) }
                                .onChange(of: selection.selectedFileID) {
                                    withAnimation(.snappy) { center(proxy) }
                                }
                                // Resizing or re-sorting moves the image without a new selection.
                                .onChange(of: endSpace) { center(proxy) }
                                .onChange(of: selection.displayedFiles) { center(proxy) }
                        }
                    }
                }
            }
            .frame(height: ZoomFilmstripCell.size + 4)
            ObservationScope { caption }
            ObservationScope { evidence }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.black)
    }

    private func center(_ proxy: ScrollViewProxy) {
        // Unwrapped: an optional ID matches no thumbnail, and the row stays put.
        guard let id = selection.selectedFileID else { return }
        proxy.scrollTo(id, anchor: .center)
    }

    /// What the soft-frame check says about the image on screen.
    @ViewBuilder
    private var evidence: some View {
        if let id = selection.selectedFile?.id, let frame = softFrames.frames[id] {
            HStack(spacing: 12) {
                Label(frame.evidence, systemImage: frame.label == .possiblySoft ? "circle.dotted" : "checkmark.circle")
                    .help(frame.evidenceHelp)
                if let focus = frame.focus {
                    Label(focus, systemImage: frame.landing == .offSubject ? "scope" : "viewfinder")
                        .help(SoftFrame.focusHelp)
                }
                if !softFrames.marks.isEmpty {
                    SoftFrameHighlightMenu()
                        .controlSize(.small)
                }
            }
            .font(.caption)
            .lineLimit(1)
            .foregroundStyle(.white.opacity(frame.label == .possiblySoft || frame.landing == .offSubject ? 0.95 : 0.65))
            .padding(.horizontal, 12)
        }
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
    @Environment(SoftFrameCheck.self) private var softFrames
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
                .overlay(alignment: .bottomLeading) { badges }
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

    /// The cells are small, so the marks are symbols; the line below names them.
    @ViewBuilder
    private var badges: some View {
        if let marks = softFrames.marks[file.id] {
            let mark = marks.shownMark(highlighting: softFrames.highlightedMark)
            HStack(spacing: 2) {
                if let mark {
                    badge(symbol(mark), isHighlighted: mark == softFrames.highlightedMark, help: mark.title)
                }
            }
            .padding(2)
        }
    }

    private func symbol(_ mark: SoftFrameMarkKind) -> String {
        switch mark {
        case .possiblySoft: "circle.dotted"
        case .noSubject: "eye.slash"
        case .offSubject: "scope"
        }
    }

    private func badge(_ symbol: String, isHighlighted: Bool = false, help: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(isHighlighted ? Color.black : .white)
            .padding(2)
            .background(isHighlighted ? Color.yellow : .black.opacity(0.65), in: .rect(cornerRadius: 3))
            .help(help)
            .accessibilityLabel(help)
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

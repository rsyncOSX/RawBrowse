import SwiftUI

/// Full-window comparison of two to four photos. Zoom applies to all of them;
/// each photo is dragged on its own.
struct CompareView: View {
    @Environment(CompareModel.self) private var compare
    @Environment(BrowserPresentationState.self) private var presentation
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                ForEach(rows, id: \.first?.id) { row in
                    GridRow {
                        ForEach(row) { file in
                            ComparePane(file: file)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            ObservationScope { controls }
        }
        .background(.black)
        .contentShape(.rect)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled(true)
        .onAppear { isFocused = true }
        .simultaneousGesture(TapGesture().onEnded { isFocused = true })
        .onKeyPress(.escape) {
            compare.close()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "+-0jJrR?")) { press in
            switch press.characters {
            case "+": zoom(by: 1.5)
            case "-": zoom(by: 1 / 1.5)
            case "0": withAnimation(.snappy) { compare.fit() }
            case "j", "J": compare.setShowsRAW(false)
            case "r", "R": compare.setShowsRAW(true)
            case "?": presentation.isShortcutSheetPresented = true
            default: return .ignored
            }
            return .handled
        }
    }

    /// Side by side for two or three photos, two rows for four.
    private var rows: [[BrowserFileItem]] {
        let files = compare.files
        return files.count == 4 ? [Array(files[0 ..< 2]), Array(files[2 ..< 4])] : [files]
    }

    private func zoom(by factor: CGFloat) {
        withAnimation(.snappy) { compare.setScale(compare.scale * factor) }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Text("Zoom applies to all photos, drag to move each one")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            Spacer()
            Toggle("RAW", isOn: Binding(get: { compare.showsRAW }, set: { compare.setShowsRAW($0) }))
                .toggleStyle(.button)
                .buttonStyle(.bordered)
                .labelStyle(.titleOnly)
                .font(.callout)
                .disabled(!compare.canShowRAW)
                .help("Develop the RAW files with their saved RAW 9 settings, or the defaults (R). Press J for the camera previews.")
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom(by: 1 / 1.5) }
                .disabled(compare.scale <= 1)
                .help("Zoom out (−)")
            Button { withAnimation(.snappy) { compare.fit() } } label: {
                Text("Fit").font(.callout)
            }
            .help("Fit all photos and center them again (0)")
            Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom(by: 1.5) }
                .disabled(compare.scale >= CompareModel.maximumScale)
                .help("Zoom in (+)")
            Button("Close", systemImage: "xmark.circle") { compare.close() }
                .help("Close (Esc)")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

private struct ComparePane: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(CompareModel.self) private var compare
    @Environment(BrowserMetadataModel.self) private var metadata
    @Environment(DeepReviewModel.self) private var deepReview
    @Environment(FileBrowserViewModel.self) private var viewModel
    @Environment(RAW9EditingSession.self) private var raw9
    @Environment(SettingsModel.self) private var settingsModel
    let file: BrowserFileItem

    @State private var loaded: CompareImage?
    @State private var isLoading = false
    @State private var isUnavailable = false
    @State private var developmentError: String?
    @State private var dragStart: CGPoint?
    @State private var magnifyStart: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
                photo(in: geometry.size)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .contentShape(.rect)
                    .gesture(dragGesture(pane: geometry.size))
                    .simultaneousGesture(magnifyGesture)
                    .onTapGesture(count: 2) { toggleActualPixels(pane: geometry.size) }
            }
        }
        .background(Color(white: 0.08))
        .task(id: LoadRequest(photo: ThumbnailRequest(url: file.url, targetSize: 1), developsRAW: developsRAW)) {
            await load()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(file.name)
    }

    private struct LoadRequest: Hashable {
        let photo: ThumbnailRequest
        let developsRAW: Bool
    }

    private var image: CGImage? {
        loaded?.image
    }

    private var developsRAW: Bool {
        compare.showsRAW && !SupportedFileType.isRenderedImage(file.url)
    }

    /// The photo already on screen stays until the new one is ready.
    private func load() async {
        isUnavailable = false
        developmentError = nil
        isLoading = true
        if developsRAW {
            do {
                let developed = try await CompareImageLoader().develop(
                    file.url, unsaved: raw9.adjustmentsSnapshot(for: file.url),
                    bitDepth: settingsModel.values.rawPreviewBitDepth,
                )
                guard !Task.isCancelled else { return }
                loaded = developed
                isLoading = false
                return
            } catch {
                guard !Task.isCancelled else { return }
                developmentError = error.localizedDescription
            }
        }
        // Also when development failed, so the pane is not left empty.
        let preview = await BrowserImageLoader.shared.previewImage(for: file.url)
        guard !Task.isCancelled else { return }
        loaded = preview.map { CompareImage(image: $0, source: .preview) }
        isUnavailable = preview == nil
        isLoading = false
    }

    @ViewBuilder
    private func photo(in pane: CGSize) -> some View {
        if let image {
            let content = contentSize(of: image, in: pane)
            Image(decorative: image, scale: 1)
                .resizable()
                .frame(width: content.width, height: content.height)
                .offset(CompareModel.offset(center: compare.center(for: file.id), content: content, pane: pane))
        } else if isUnavailable {
            Label("Unable to load this image.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.white.opacity(0.7))
        } else {
            ProgressView()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(file.name)
                .lineLimit(1)
                .truncationMode(.middle)
            if let rating = metadata.metadata[file.url]?.rating {
                RatingBadge(rating: rating)
            }
            if let assessment = deepReview.deepAIReviewController.latestAssessmentsByFileID[file.id] {
                DeepAIReviewVerdictBadge(assessment: assessment)
            }
            developmentStatus
            Spacer(minLength: 4)
            Button("Open in Zoom", systemImage: "arrow.up.left.and.arrow.down.right") {
                compare.close()
                viewModel.showInZoom(file)
            }
            .help("Close the comparison and open this photo in zoom")
            Button("Set Aside", systemImage: "xmark") { viewModel.setAsideFromComparison(file) }
                .help("Remove this photo from the comparison. The file is not changed.")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 10)
        .frame(height: 28)
    }

    /// What the RAW button did for this photo: at work, which settings, or why not.
    @ViewBuilder
    private var developmentStatus: some View {
        if developsRAW {
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .accessibilityLabel("Developing RAW")
            } else if let developmentError {
                Label("RAW failed, showing JPG", systemImage: "exclamationmark.triangle")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .help(developmentError)
            } else if let source = loaded?.source {
                developmentLabel(for: source)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func developmentLabel(for source: CompareImage.Source) -> some View {
        switch source {
        case .preview:
            EmptyView()

        case .raw:
            Text("RAW")
                .help("This Mac's RAW 9 decoder does not support this photo")

        case .raw9(.saved):
            Text("RAW 9 · Saved settings")

        case .raw9(.defaults):
            Text("RAW 9 · Default settings")

        case .raw9(.unreadableSidecar):
            Label("RAW 9 · Default settings", systemImage: "exclamationmark.triangle")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.orange)
                .help("The saved RAW 9 settings could not be read")
        }
    }

    private func contentSize(of image: CGImage, in pane: CGSize) -> CGSize {
        let fitted = fittedImageRect(imageSize: CGSize(width: image.width, height: image.height), containerSize: pane)
        return CGSize(width: fitted.width * compare.scale, height: fitted.height * compare.scale)
    }

    private func dragGesture(pane: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard let image else { return }
                let content = contentSize(of: image, in: pane)
                guard content.width > 0, content.height > 0 else { return }
                if dragStart == nil {
                    dragStart = CompareModel.clampedCenter(compare.center(for: file.id), content: content, pane: pane)
                }
                guard let start = dragStart else { return }
                let moved = CompareModel.clampedCenter(
                    CGPoint(x: start.x - value.translation.width / content.width,
                            y: start.y - value.translation.height / content.height),
                    content: content, pane: pane,
                )
                compare.setCenter(moved, for: file.id)
            }
            .onEnded { _ in dragStart = nil }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = magnifyStart ?? compare.scale
                magnifyStart = start
                // Stay just above fit until the pinch ends, so lining up is not lost midway.
                compare.setScale(max(start * value.magnification, 1.001))
            }
            .onEnded { _ in
                magnifyStart = nil
                if compare.scale < 1.02 {
                    withAnimation(.snappy) { compare.fit() }
                }
            }
    }

    /// Double-click: one photo pixel per screen pixel, or back to fit.
    private func toggleActualPixels(pane: CGSize) {
        guard let image else { return }
        withAnimation(.snappy) {
            if compare.scale > 1 {
                compare.fit()
            } else {
                let fitted = fittedImageRect(imageSize: CGSize(width: image.width, height: image.height), containerSize: pane)
                guard fitted.width > 0 else { return }
                compare.setScale(CGFloat(image.width) / (fitted.width * displayScale))
            }
        }
    }
}

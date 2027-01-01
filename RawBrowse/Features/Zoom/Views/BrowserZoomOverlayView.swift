import PhotoEvidenceUI
import RawParserKit
import SwiftUI
import UniformTypeIdentifiers

struct BrowserZoomOverlayView: View {
    let closeUps: CloseUpModel
    let closeUpRenderer: BrowserCloseUpRenderer
    let showsCloseUps: Bool
    let onCloseCloseUps: () -> Void

    @Environment(\.displayScale) private var displayScale

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(SelectionModel.self) private var selection

    @Environment(DeepReviewModel.self) private var deepReview

    @Environment(ZoomPresentationState.self) private var zoomPresentation

    @Environment(ZoomModel.self) private var zoom

    @Environment(RAW9EditingSession.self) private var raw9

    @Environment(FileBrowserViewModel.self) private var viewModel

    private var supportsRAW9: Bool {
        raw9SupportedURL != nil && raw9SupportedURL == selection.selectedFile?.url
    }

    private var raw9SupportedURL: URL? {
        zoom.raw9SupportedURL
    }

    private var raw9DefaultsURL: URL? {
        zoom.useDevelopedRAW && supportsRAW9 ? raw9SupportedURL : nil
    }

    private static let whiteBalanceCursor: NSCursor = {
        let image = NSImage(systemSymbolName: "eyedropper", accessibilityDescription: "White balance picker")!
        image.size = NSSize(width: 24, height: 24)
        return NSCursor(image: image, hotSpot: NSPoint(x: 2, y: 22))
    }()

    private var copyAction: (() -> [NSItemProvider])? {
        guard let file = selection.selectedFile else { return nil }

        return {
            [NSItemProvider(object: file.url as NSURL)]
        }
    }

    private struct SubjectOutlineTaskID: Hashable {
        // Used by synthesized Hashable and Equatable to restart the subject outline task.
        // periphery:ignore
        let fileID: BrowserFileItem.ID?
        // Used by synthesized Hashable and Equatable to restart the subject outline task.
        // periphery:ignore
        let prompt: String?
        // Used by synthesized Hashable and Equatable to restart the subject outline task.
        // periphery:ignore
        let isPresented: Bool
    }

    @State private var isRAWPanelCollapsed = false
    @State private var cropSource: RAW9CropSource?
    @State private var isPreparingCrop = false
    private let exportQueue = RAW9ExportQueue.shared
    @State private var rawExportError: String?
    @State private var isPickingWhiteBalance = false
    @State private var isSamplingWhiteBalance = false
    @State private var whiteBalanceTask: Task<Void, Never>?
    @State private var cameraTemperature: Double = 6500
    @State private var cameraTint: Double = 0
    @State private var toneDefaults = RAW9ToneDefaults()
    @State private var isEditingRAWAdjustment = false
    @State private var isRAWAdjustmentRefreshPending = false
    @State private var adjustmentRefreshTask: Task<Void, Never>?
    @State private var lastScale: CGFloat = 1.0
    @State private var lastOffset: CGSize = .zero
    @State private var lastMetadataOffset: CGSize = .zero
    @FocusState private var isFocused: Bool

    @State private var idleControls = IdleControls()
    @State private var keyboardScope = ReviewKeyboardScope()
    @State private var keyMonitor: Any?
    @State private var pendingInitialZoomMode: BrowserZoomInitialMode?
    @State private var viewportSize: CGSize = .zero
    @State private var subjectOutline: CGImage?
    @State private var showSubjectOutline = false
    @State private var isLoadingSubjectOutline = false

    private var isImageOnlyPreview: Bool {
        zoomPresentation.isImageOnlyPreview
    }

    private var subjectOutlineCandidate: DeepAIReviewCandidate? {
        guard let fileID = selection.selectedFile?.id else { return nil }
        return deepReview.deepAIReviewController.maskCandidate(for: fileID)
    }

    private var subjectOutlineTaskID: SubjectOutlineTaskID {
        SubjectOutlineTaskID(
            fileID: selection.selectedFile?.id,
            prompt: subjectOutlineCandidate?.maskPromptUsed?.rawValue,
            isPresented: showSubjectOutline,
        )
    }

    var body: some View {
        @Bindable var zoomPresentation = zoomPresentation

        return ZStack {
            Color.black.opacity(0.98)
                .ignoresSafeArea()

            GeometryReader { geometry in
                // Pan, zoom and RAW crop changes rebuild only the image layer.
                ObservationScope {
                    if let image = zoom.zoomImage {
                        ZStack {
                            Image(decorative: image, scale: 1.0, orientation: .up)
                                .resizable()
                                .scaledToFit()
                                .frame(width: geometry.size.width, height: geometry.size.height)

                            if !isImageOnlyPreview, showSubjectOutline, !zoom.useDevelopedRAW || (raw9.adjustment(\.crop) == nil && (raw9.adjustment(\.straightenAngle) ?? 0) == 0), let subjectOutline {
                                Image(decorative: subjectOutline, scale: 1, orientation: .up)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: geometry.size.width, height: geometry.size.height)
                                    .colorMultiply(.orange)
                                    .blendMode(.screen)
                                    .opacity(0.95)
                                    .allowsHitTesting(false)
                                    .transition(.opacity)
                            }

                            if !isImageOnlyPreview, zoomPresentation.isZoomFocusPointVisible,
                               let focusPoint = normalizedFocusPoint
                            {
                                FocusPointMarker(
                                    normalizedFocusPoint: focusPoint,
                                    imageSize: CGSize(width: image.width, height: image.height),
                                    containerSize: geometry.size,
                                )
                            }
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .scaleEffect(zoomPresentation.zoomScale)
                        .offset(zoomPresentation.zoomOffset)
                        .onContinuousHover { phase in
                            switch phase {
                            case .active:
                                (isPickingWhiteBalance ? Self.whiteBalanceCursor : NSCursor.arrow).set()

                            case .ended:
                                NSCursor.arrow.set()
                            }
                        }
                        .gesture(zoomPanGesture)
                        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                            guard isPickingWhiteBalance else { return }
                            pickWhiteBalance(at: tap.location, image: image, containerSize: geometry.size)
                        })
                        .onAppear {
                            viewportSize = geometry.size
                            applyPendingInitialZoomIfNeeded(
                                imageSize: CGSize(width: image.width, height: image.height),
                                viewportSize: geometry.size,
                            )
                        }
                        .onChange(of: geometry.size) { _, size in
                            viewportSize = size
                            applyPendingInitialZoomIfNeeded(
                                imageSize: CGSize(width: image.width, height: image.height),
                                viewportSize: size,
                            )
                        }
                        .onChange(of: zoom.zoomImage?.hashValue) { _, _ in
                            applyPendingInitialZoomIfNeeded(
                                imageSize: CGSize(width: image.width, height: image.height),
                                viewportSize: geometry.size,
                            )
                        }
                        .onChange(of: zoom.zoomExifInfo?.focusPoint) { _, _ in
                            applyPendingInitialZoomIfNeeded(
                                imageSize: CGSize(width: image.width, height: image.height),
                                viewportSize: geometry.size,
                            )
                        }
                        .onTapGesture(count: 2) {
                            guard !isPickingWhiteBalance else { return }
                            withAnimation(.spring()) {
                                zoomPresentation.zoomScale > 1.0 ? resetToFit() : zoomToTwoX()
                            }
                        }
                    } else {
                        HStack(spacing: 10) {
                            if zoom.zoomImageError == nil {
                                ProgressView().controlSize(.large)
                            }
                            Text(zoom.zoomImageError ?? "Loading image...")
                                .font(.title3)
                        }
                        .padding(18)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                viewportSize = size
                updateRAWPreviewViewport()
            }
            .onChange(of: displayScale) { updateRAWPreviewViewport() }

            VStack {
                ObservationScope {
                    ZStack(alignment: .top) {
                        if !isImageOnlyPreview, zoom.displayedRAWIsReduced != nil || zoom.isApplyingRAW9 {
                            RAWDecodeBadgeView(
                                isReduced: zoom.displayedRAWIsReduced ?? true,
                                renderSeconds: zoom.displayedRAWRenderSeconds,
                                isPreparing: zoom.isApplyingRAW9,
                                isPreparingPreview: zoom.rawPreviewMaximumDimension != nil,
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if zoomPresentation.isZoomMetadataVisible {
                            ZoomMetadataPanel(
                                fileName: selection.selectedFile?.name,
                                exifInfo: zoom.zoomExifInfo,
                                xmpRating: zoom.zoomXMPRating,
                                image: zoom.zoomImage,
                                isCollapsed: $zoomPresentation.isZoomMetadataCollapsed,
                            )
                            .padding(.top, (zoom.displayedRAWIsReduced == nil && !zoom.isApplyingRAW9) || isImageOnlyPreview ? 0 : 34)
                            .offset(zoomPresentation.zoomMetadataOffset)
                            .gesture(metadataDragGesture)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }

                        Button {
                            close()
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .help("Close (Space or Esc)")
                        .accessibilityLabel("Close")
                        .opacity(idleControls.isIdle ? 0 : 1)
                        .font(.title2)
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity, alignment: .topTrailing)
                    }
                    .padding()
                }

                Spacer()

                VStack(spacing: 8) {
                    if isPickingWhiteBalance {
                        Text("Click a neutral white or gray area in the photo. Escape cancels.")
                            .font(.callout)
                            .padding(8)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                    }
                    centeredControlRow(height: 52) {
                        ObservationScope { zoomControlRow }
                    }
                    .opacity(idleControls.isIdle && !isPickingWhiteBalance ? 0 : 1)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
            // Keeps the navigation and zoom buttons clear of the floating panels.
            .modifier(TrailingClearance {
                (showsRAWPanel ? rawPanelWidth : 0) + (showsCloseUps ? FloatingCloseUpsStyle.clearance : 0)
            })
            // Keep the JPG/RAW change handler and export/crop presentations mounted in preview mode.
            .opacity(isImageOnlyPreview ? 0 : 1)
            .allowsHitTesting(!isImageOnlyPreview)
            .accessibilityHidden(isImageOnlyPreview)

            Button("Close") { close() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
        }
        // An overlay, so showing or hiding a panel never moves or resizes the photo.
        .overlay(alignment: .trailing) {
            HStack(spacing: 0) {
                if showsCloseUps {
                    BrowserCloseUpsView(model: closeUps, renderer: closeUpRenderer, onClose: onCloseCloseUps)
                        .modifier(FloatingCloseUpsStyle())
                        .transition(.opacity)
                }
                ObservationScope {
                    if showsRAWPanel {
                        rawAdjustmentPanel
                            .frame(width: rawPanelWidth)
                            .clipped()
                            .opacity(isImageOnlyPreview ? 0 : 1)
                            // Inert while the next photo's RAW 9 support is being checked.
                            .allowsHitTesting(!isImageOnlyPreview && supportsRAW9)
                            .accessibilityHidden(isImageOnlyPreview)
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: showsCloseUps)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isImageOnlyPreview {
                ZoomFilmstripView()
            }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled(true)
        .onCopyCommand(perform: copyAction)
        .onKeyPress(.leftArrow) {
            handleKeyAction(ZoomOverlayKeyAction.resolve(
                characters: nil,
                keyCode: 123,
                navigationAxis: zoomPresentation.zoomOverlayNavigationAxis,
            ))
        }
        .onKeyPress(.rightArrow) {
            handleKeyAction(ZoomOverlayKeyAction.resolve(
                characters: nil,
                keyCode: 124,
                navigationAxis: zoomPresentation.zoomOverlayNavigationAxis,
            ))
        }
        .onKeyPress(.upArrow) {
            handleKeyAction(ZoomOverlayKeyAction.resolve(
                characters: nil,
                keyCode: 126,
                navigationAxis: zoomPresentation.zoomOverlayNavigationAxis,
            ))
        }
        .onKeyPress(.downArrow) {
            handleKeyAction(ZoomOverlayKeyAction.resolve(
                characters: nil,
                keyCode: 125,
                navigationAxis: zoomPresentation.zoomOverlayNavigationAxis,
            ))
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "+-0 ?\rjJrRsSaAeEhHcCvV\\")) { press in
            handleKeyAction(ZoomOverlayKeyAction.resolve(
                characters: press.characters,
                keyCode: 0,
                navigationAxis: zoomPresentation.zoomOverlayNavigationAxis,
            ))
        }
        .onContinuousHover { phase in
            if case .active = phase {
                idleControls.pointerMoved()
            }
        }
        .background(ReviewKeyboardScopeReader(scope: keyboardScope))
        .onAppear {
            pendingInitialZoomMode = zoomPresentation.zoomLaunchContext.initialZoomMode
            updateRAWPreviewViewport()
            installKeyMonitor()
            idleControls.pointerMoved()
        }
        .onDisappear {
            adjustmentRefreshTask?.cancel()
            isRAWAdjustmentRefreshPending = false
            isEditingRAWAdjustment = false
            whiteBalanceTask?.cancel()
            removeKeyMonitor()
            idleControls.stop()
            NSCursor.arrow.set()
            subjectOutline = nil
            isLoadingSubjectOutline = false
        }
        // Observers of model state live in their own scope, so a slider tick or
        // a zoom-scale change does not rebuild the whole overlay.
        .background {
            ObservationScope {
                Color.clear
                    .onChange(of: zoomPresentation.zoomScale) { updateRAWPreviewViewport() }
                    .onChange(of: zoomPresentation.menuRequest) { _, request in
                        if let request {
                            _ = handleKeyAction(request.action)
                        }
                    }
                    .task(id: selection.selectedFile?.url) {
                        adjustmentRefreshTask?.cancel()
                        isRAWAdjustmentRefreshPending = false
                        isEditingRAWAdjustment = false
                        whiteBalanceTask?.cancel()
                        isPickingWhiteBalance = false
                        isSamplingWhiteBalance = false
                        toneDefaults = RAW9ToneDefaults()
                        cameraTemperature = 6500
                        cameraTint = 0
                    }
                    .task(id: raw9DefaultsURL) {
                        // JPG browsing needs neither white balance nor tone decoder setup.
                        guard let url = raw9DefaultsURL else { return }
                        if let balance = try? await raw9.raw9WhiteBalance() {
                            guard !Task.isCancelled, selection.selectedFile?.url == url else { return }
                            cameraTemperature = balance.temperature
                            cameraTint = balance.tint
                        }
                        guard !Task.isCancelled else { return }
                        if let defaults = try? await raw9.raw9ToneSettings() {
                            guard !Task.isCancelled, selection.selectedFile?.url == url else { return }
                            toneDefaults = defaults
                        }
                    }
                    .onChange(of: raw9.raw9Adjustments) {
                        if zoom.showsUneditedRAW {
                            // An edit should be visible, so return to the edited view; this refreshes the preview.
                            zoom.setShowsUneditedRAW(false)
                            return
                        }
                        guard !isEditingRAWAdjustment else { return }
                        scheduleRAWAdjustmentRefresh()
                    }
                    .task(id: subjectOutlineTaskID) {
                        await loadSubjectOutline()
                    }
            }
        }
        .onChange(of: zoomPresentation.isImageOnlyPreview) { _, isImageOnly in
            if isImageOnly {
                isPickingWhiteBalance = false
            }
        }
        .onChange(of: isPickingWhiteBalance) {
            if !isPickingWhiteBalance {
                NSCursor.arrow.set()
            }
        }
    }

    /// Crop and straightening are kept in the unedited view, so they do not count as edits here.
    private var hasRAWEdits: Bool {
        raw9.raw9Adjustments != ZoomModel.uneditedAdjustments(from: raw9.raw9Adjustments)
    }

    private func scheduleRAWAdjustmentRefresh() {
        adjustmentRefreshTask?.cancel()
        guard zoom.useDevelopedRAW,
              raw9SupportedURL == selection.selectedFile?.url, raw9SupportedURL != nil else { return }
        isRAWAdjustmentRefreshPending = true
        adjustmentRefreshTask = Task {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard !Task.isCancelled else { return }
            zoom.refreshRAW9Preview()
            isRAWAdjustmentRefreshPending = false
        }
    }

    private func centeredControlRow(height: CGFloat, @ViewBuilder content: @escaping () -> some View) -> some View {
        GeometryReader { geometry in
            ScrollView(.horizontal) {
                content()
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
            }
            .scrollIndicators(.hidden)
        }
        .frame(height: height)
    }

    private var rawAdjustmentControls: some View {
        RAWAdjustmentControls(
            cameraTemperature: cameraTemperature,
            cameraTint: cameraTint,
            toneDefaults: toneDefaults,
            isPickingWhiteBalance: $isPickingWhiteBalance,
            isWhiteBalancePickerDisabled: isSamplingWhiteBalance || zoom.zoomImage == nil,
            onEditingChanged: adjustmentEditingChanged,
        )
    }

    private func adjustmentEditingChanged(_ editing: Bool) {
        isEditingRAWAdjustment = editing
        if editing {
            raw9.beginEditGroup()
        } else {
            raw9.endEditGroup()
        }
        adjustmentRefreshTask?.cancel()
        isRAWAdjustmentRefreshPending = false
        if !editing {
            scheduleRAWAdjustmentRefresh()
        }
    }

    private var showsRAWPanel: Bool {
        zoom.useDevelopedRAW && (supportsRAW9 || zoom.isAwaitingRAW9Support)
    }

    private var rawPanelWidth: CGFloat {
        isImageOnlyPreview ? 0 : (isRAWPanelCollapsed ? 60 : 220)
    }

    private var rawAdjustmentPanel: some View {
        VStack(spacing: 12) {
            HStack {
                if !isRAWPanelCollapsed {
                    Text("RAW 9").font(.headline)
                    ObservationScope { rawBusyIndicator }
                    Spacer()
                    ObservationScope { rawUndoButtons }
                }
                Button { isRAWPanelCollapsed.toggle() } label: {
                    Image(systemName: isRAWPanelCollapsed ? "sidebar.right" : "chevron.right")
                }
                .help(isRAWPanelCollapsed ? "Show RAW 9 controls" : "Collapse RAW 9 controls")
                .accessibilityLabel(isRAWPanelCollapsed ? "Show RAW 9 controls" : "Collapse RAW 9 controls")
            }
            if !isRAWPanelCollapsed {
                ScrollView {
                    rawAdjustmentControls.padding(.bottom, 8)
                }
            }
            Divider()
            // Reset reads every adjustment and the busy state; keep those reads
            // out of the panel so a slider tick does not rebuild all sliders.
            ObservationScope { rawEditingActions }
                .frame(height: isRAWPanelCollapsed ? 0 : nil)
                .clipped()
                .opacity(isRAWPanelCollapsed ? 0 : 1)
                .allowsHitTesting(!isRAWPanelCollapsed)
                .accessibilityHidden(isRAWPanelCollapsed)
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .buttonStyle(.borderless)
        .padding(8)
    }

    private var rawBusyIndicator: some View {
        ProgressView()
            .controlSize(.mini)
            .frame(width: 16, height: 16)
            .opacity(isRAW9ControlBusy ? 1 : 0)
            .accessibilityLabel("Applying RAW 9 changes")
            .accessibilityHidden(!isRAW9ControlBusy)
    }

    private var rawUndoButtons: some View {
        HStack(spacing: 8) {
            Button("Undo", systemImage: "arrow.uturn.backward") { raw9.undo() }
                .help("Undo the last edit to this photo (⌘Z)")
                .disabled(!raw9.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { raw9.redo() }
                .help("Redo (⇧⌘Z)")
                .disabled(!raw9.canRedo)
        }
        .labelStyle(.iconOnly)
        .controlSize(.small)
    }

    private var rawEditingActions: some View {
        HStack(spacing: 8) {
            Button { prepareCrop() } label: {
                Label("Crop", systemImage: "crop")
                    .fixedSize(horizontal: true, vertical: false)
            }
            .disabled(isPreparingCrop)
            .sheet(item: $cropSource) { source in
                RAW9CropEditor(source: source)
            }
            Menu {
                ForEach(RAW9PreviewRenderer.exportTypes, id: \.self) { identifier in
                    if let type = UTType(identifier) {
                        Button(type.localizedDescription ?? identifier) { exportRAW(type: type) }
                    }
                }
                Button("HEIF (10-bit)") { exportRAW(type: .heic, heif10: true) }
                if !RAW9PreviewRenderer.exportTypes.contains("com.ilm.openexr-image") {
                    Button("OpenEXR") {
                        exportRAW(type: UTType(filenameExtension: "exr") ?? UTType(exportedAs: "com.ilm.openexr-image"))
                    }
                }
            } label: {
                Label(exportQueue.outstandingCount > 0 ? "Export (\(exportQueue.outstandingCount))" : "Export", systemImage: "square.and.arrow.up")
            }
            .disabled(isPreparingCrop)
            .help("Exports run in the background in request order, even after Zoom View closes.")
            .alert("RAW 9", isPresented: Binding(get: { rawExportError != nil }, set: {
                if !$0 {
                    rawExportError = nil
                }
            })) {
                Button("OK") { rawExportError = nil }
            } message: { Text(rawExportError ?? "") }
            if let error = raw9.raw9SidecarError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help(error)
                    .accessibilityLabel(error)
            }
            Button {
                whiteBalanceTask?.cancel()
                isSamplingWhiteBalance = false
                isPickingWhiteBalance = false
                raw9.raw9Adjustments = RAW9Adjustments()
            } label: {
                Label("Reset adjustments", systemImage: "arrow.counterclockwise")
            }
            .help("Reset adjustments")
            .disabled(raw9.raw9Adjustments == RAW9Adjustments())
            Button { raw9.copyRAW9Adjustments() } label: {
                Label("Copy adjustments", systemImage: "doc.on.doc")
            }
            .help("Copy adjustments")
            Menu {
                Button("Paste Adjustments  (⌘V)") { zoom.pasteRAW9Adjustments() }
                Button("Paste with Crop and Straightening  (⇧⌘V)") { zoom.pasteRAW9Adjustments(includingCrop: true) }
            } label: {
                Label("Paste adjustments", systemImage: "doc.on.clipboard")
            } primaryAction: {
                zoom.pasteRAW9Adjustments()
            }
            .disabled(raw9.copiedRAW9Adjustments == nil)
            .help("Paste adjustments and keep this photo’s crop. The menu also pastes the crop.")
        }
        .labelStyle(.iconOnly)
        .controlSize(.small)
        .font(.caption)
    }

    private var isRAW9ControlBusy: Bool {
        isEditingRAWAdjustment || isRAWAdjustmentRefreshPending || zoom.isApplyingRAW9
            || isPreparingCrop || isSamplingWhiteBalance || exportQueue.outstandingCount > 0
    }

    private func prepareCrop() {
        guard let url = selection.selectedFile?.url else { return }
        isPickingWhiteBalance = false
        var adjustments = raw9.raw9Adjustments
        adjustments.crop = nil
        adjustments.straightenAngle = nil
        isPreparingCrop = true
        Task {
            defer { isPreparingCrop = false }
            do {
                let image = try await RAW9PreviewRenderer().render(url: url, adjustments: adjustments, maximumDimension: 1280)
                guard selection.selectedFile?.url == url else { return }
                cropSource = RAW9CropSource(url: url, image: image, crop: raw9.raw9Adjustments.crop, straightenAngle: raw9.raw9Adjustments.straightenAngle)
            } catch { rawExportError = error.localizedDescription }
        }
    }

    private func exportRAW(type: UTType, heif10: Bool = false) {
        guard let url = selection.selectedFile?.url else { return }
        let adjustments = raw9.raw9Adjustments
        let sourceAccessURL = viewModel.catalogAccessURL
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + "-edited." + (type.preferredFilenameExtension ?? "img")
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            guard destination.resolvingSymlinksInPath() != url.resolvingSymlinksInPath(),
                  destination.resolvingSymlinksInPath() != RAW9SidecarStore.sidecarURL(for: url).resolvingSymlinksInPath()
            else {
                rawExportError = "Choose a destination other than the original RAW or its sidecar."
                return
            }
            exportQueue.enqueue(RAW9ExportJob(
                source: url, adjustments: adjustments, destination: destination,
                type: type.identifier, heif10: heif10, sourceAccessURL: sourceAccessURL,
            ))
        }
    }

    private var zoomControlRow: some View {
        @Bindable var zoom = zoom

        return HStack(spacing: 10) {
            Picker("Image source", selection: $zoom.useDevelopedRAW) {
                Text("JPG").tag(false)
                Text(raw9SupportedURL != nil && raw9SupportedURL == selection.selectedFile?.url ? "RAW 9" : "RAW").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 130)
            .disabled(selection.selectedFile.map { SupportedFileType.isRenderedImage($0.url) } ?? true)
            .help("J: show JPG. R: develop the full-size RAW image. RAW 9 is preferred when supported.")
            .onChange(of: zoom.useDevelopedRAW) {
                whiteBalanceTask?.cancel()
                isPickingWhiteBalance = false
                isSamplingWhiteBalance = false
                viewModel.openZoom()
            }
            Button { decreaseZoom() } label: {
                Image(systemName: "minus.magnifyingglass")
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .help("Zoom out (−)")
            .accessibilityLabel("Zoom Out")
            Button { fit() } label: {
                Text("Fit")
                    .font(.callout.weight(.semibold))
                    .frame(width: 34, height: 28)
                    .contentShape(.rect)
            }
            .help("Fit the photo (0)")
            Button { increaseZoom() } label: {
                Image(systemName: "plus.magnifyingglass")
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .help("Zoom in (+)")
            .accessibilityLabel("Zoom In")
            overlayMenu
        }
        .font(.system(size: 16, weight: .semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(ZoomBadgeStyle.fill, in: Capsule())
        .environment(\.colorScheme, .dark)
        .onHover { idleControls.isPointerOverControls = $0 }
    }

    /// What can be drawn over the photo. Each entry also has a key.
    private var overlayMenu: some View {
        @Bindable var zoomPresentation = zoomPresentation

        return Menu {
            Toggle("Info and Histogram  (E)", isOn: $zoomPresentation.isZoomMetadataVisible)
            Toggle("Focus Point  (A)", isOn: $zoomPresentation.isZoomFocusPointVisible)
                .disabled(zoom.zoomExifInfo?.focusPoint == nil)
            Toggle(subjectOutlineCandidate == nil ? "Subject Outline  (run Find Sharpest first)" : "Subject Outline  (S)",
                   isOn: $showSubjectOutline)
                .disabled(subjectOutlineCandidate == nil)
            Toggle("Unedited RAW  (\\)", isOn: Binding(get: { zoom.showsUneditedRAW }, set: { zoom.setShowsUneditedRAW($0) }))
                .disabled(!zoom.canCompareUneditedRAW || !hasRAWEdits)
        } label: {
            // The unedited view looks like an edit that failed, so it is named.
            Label(zoom.showsUneditedRAW ? "Unedited" : "Overlays",
                  systemImage: zoom.showsUneditedRAW ? "eye.slash" : "eye")
        }
        .menuStyle(.button)
        .labelStyle(OverlayMenuLabelStyle(showsTitle: zoom.showsUneditedRAW))
        .fixedSize()
        .help("Show info, focus point, subject outline or the unedited RAW")
        .overlay(alignment: .topTrailing) {
            if isLoadingSubjectOutline {
                ProgressView().controlSize(.mini)
            }
        }
    }

    private func pickWhiteBalance(at location: CGPoint, image: CGImage, containerSize: CGSize) {
        guard !isSamplingWhiteBalance, let url = selection.selectedFile?.url,
              zoom.useDevelopedRAW, raw9SupportedURL == url else { return }
        // The tap is in the image container's local coordinates, before zoom and pan.
        let scale = min(containerSize.width / CGFloat(image.width), containerSize.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let origin = CGPoint(x: (containerSize.width - size.width) / 2, y: (containerSize.height - size.height) / 2)
        var point = CGPoint(x: (location.x - origin.x) / size.width, y: (location.y - origin.y) / size.height)
        guard (0 ... 1).contains(point.x), (0 ... 1).contains(point.y) else { return }
        if let crop = raw9.raw9Adjustments.crop {
            point = CGPoint(x: crop.x + point.x * crop.width, y: crop.y + point.y * crop.height)
        }
        let crop = raw9.raw9Adjustments.crop
        point = RAW9Straightening.sourcePoint(point, imageSize: CGSize(
            width: Double(image.width) / (crop?.width ?? 1),
            height: Double(image.height) / (crop?.height ?? 1),
        ), degrees: raw9.raw9Adjustments.straightenAngle ?? 0)
        isPickingWhiteBalance = false
        isSamplingWhiteBalance = true
        let originalAdjustments = raw9.raw9Adjustments
        whiteBalanceTask = Task {
            defer { isSamplingWhiteBalance = false }
            do {
                let balance = try await raw9.raw9WhiteBalance(normalizedPoint: point)
                guard !Task.isCancelled, selection.selectedFile?.url == url,
                      zoom.useDevelopedRAW, raw9.raw9Adjustments == originalAdjustments else { return }
                var adjustments = originalAdjustments
                adjustments.temperature = balance.temperature
                adjustments.tint = balance.tint
                raw9.raw9Adjustments = adjustments
            } catch {
                guard !Task.isCancelled, selection.selectedFile?.url == url else { return }
                raw9.raw9SidecarError = "Could not sample white balance: \(error.localizedDescription)"
            }
        }
    }

    private var zoomPanGesture: some Gesture {
        SimultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    zoomPresentation.zoomScale = min(max(lastScale * value.magnification, 0.5), 5.0)
                }
                .onEnded { _ in
                    lastScale = zoomPresentation.zoomScale
                    if zoomPresentation.zoomScale < 1.0 {
                        withAnimation(.spring()) { resetToFit() }
                    }
                },
            DragGesture()
                .onChanged { value in
                    guard zoomPresentation.zoomScale > 1.0 else { return }
                    zoomPresentation.zoomOffset = CGSize(
                        width: lastOffset.width + value.translation.width,
                        height: lastOffset.height + value.translation.height,
                    )
                }
                .onEnded { _ in
                    lastOffset = zoomPresentation.zoomOffset
                },
        )
    }

    private var metadataDragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                zoomPresentation.zoomMetadataOffset = CGSize(
                    width: lastMetadataOffset.width + value.translation.width,
                    height: lastMetadataOffset.height + value.translation.height,
                )
            }
            .onEnded { _ in
                lastMetadataOffset = zoomPresentation.zoomMetadataOffset
            }
    }

    private func increaseZoom() {
        withAnimation(.spring()) {
            zoomPresentation.zoomScale = min(zoomPresentation.zoomScale + 0.25, 5.0)
            lastScale = zoomPresentation.zoomScale
        }
    }

    private func toggleFocusPoint() {
        guard zoom.zoomExifInfo?.focusPoint != nil else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            zoomPresentation.isZoomFocusPointVisible.toggle()
        }
    }

    private func decreaseZoom() {
        withAnimation(.spring()) {
            zoomPresentation.zoomScale = max(zoomPresentation.zoomScale - 0.25, 0.5)
            lastScale = zoomPresentation.zoomScale
            if zoomPresentation.zoomScale <= 1.0 {
                zoomPresentation.zoomOffset = .zero
                lastOffset = .zero
            }
        }
    }

    private func updateRAWPreviewViewport() {
        // An actual-pixels launch must finish its native render before deriving zoom from image size.
        guard pendingInitialZoomMode != .actualPixels,
              zoom.zoomImage != nil || zoomPresentation.zoomLaunchContext.initialZoomMode != .actualPixels else { return }
        zoom.updateRAWPreviewViewport(size: viewportSize, displayScale: displayScale,
                                      zoomScale: zoomPresentation.zoomScale)
    }

    private func zoomToTwoX() {
        zoomPresentation.zoomScale = 2.0
        lastScale = 2.0
    }

    private func fit() {
        withAnimation(.spring()) { resetToFit() }
    }

    private func resetToFit() {
        zoomPresentation.zoomScale = 1.0
        lastScale = 1.0
        zoomPresentation.zoomOffset = .zero
        lastOffset = .zero
    }

    private func applyPendingInitialZoomIfNeeded(imageSize: CGSize, viewportSize: CGSize) {
        guard pendingInitialZoomMode == .actualPixels,
              viewportSize.width > 0,
              viewportSize.height > 0
        else { return }
        if zoomPresentation.zoomLaunchContext.showFocusPointOnOpen,
           !zoom.isZoomExifInfoLoaded
        {
            return
        }
        applyActualPixelsZoom(imageSize: imageSize, viewportSize: viewportSize)
        pendingInitialZoomMode = nil
    }

    private func applyActualPixelsZoom(imageSize: CGSize, viewportSize: CGSize) {
        let transform = BrowserZoomViewportMath.actualPixelsTransform(
            imageSize: imageSize,
            viewportSize: viewportSize,
            normalizedFocusPoint: normalizedFocusPoint,
        )
        zoomPresentation.zoomScale = transform.scale
        lastScale = transform.scale
        zoomPresentation.zoomOffset = transform.offset
        lastOffset = transform.offset
    }

    private var normalizedFocusPoint: CGPoint? {
        guard let focusPoint = zoom.zoomExifInfo?.focusPoint else { return nil }
        var point = CGPoint(x: CGFloat(focusPoint.normalizedX), y: CGFloat(focusPoint.normalizedY))
        // Per-field reads: the image layer calls this, and slider edits to other
        // adjustments must not rebuild it.
        if zoom.useDevelopedRAW, let image = zoom.zoomImage {
            let crop = raw9.adjustment(\.crop)
            point = RAW9Straightening.displayedPoint(point, imageSize: CGSize(
                width: Double(image.width) / (crop?.width ?? 1),
                height: Double(image.height) / (crop?.height ?? 1),
            ), degrees: raw9.adjustment(\.straightenAngle) ?? 0)
        }
        guard (0 ... 1).contains(point.x), (0 ... 1).contains(point.y) else { return nil }
        return BrowserZoomViewportMath.displayedFocusPoint(
            point, crop: zoom.useDevelopedRAW ? raw9.adjustment(\.crop) : nil,
        )
    }

    private func close() {
        zoom.closeZoom()
    }

    private func handleKeyAction(_ action: ZoomOverlayKeyAction?) -> KeyPress.Result {
        guard cropSource == nil, !isPreparingCrop, NSApp.keyWindow?.attachedSheet == nil,
              let action else { return .ignored }

        switch action {
        case .navigatePrevious:
            viewModel.navigateSelection(by: -1)
            return .handled

        case .navigateNext:
            viewModel.navigateSelection(by: 1)
            return .handled

        case .escape:
            dismiss()
            return .handled

        case .zoomIn:
            increaseZoom()
            return .handled

        case .zoomOut:
            decreaseZoom()
            return .handled

        case .selectJPG:
            guard selection.selectedFile != nil else { return .ignored }
            zoom.useDevelopedRAW = false
            return .handled

        case .selectRAW:
            guard let file = selection.selectedFile,
                  !SupportedFileType.isRenderedImage(file.url) else { return .ignored }
            zoom.useDevelopedRAW = true
            return .handled

        case .toggleSubjectOutline:
            guard subjectOutlineCandidate != nil else { return .ignored }
            showSubjectOutline.toggle()
            return .handled

        case .toggleMetadata:
            zoomPresentation.isZoomMetadataVisible.toggle()
            return .handled

        case .toggleControls:
            viewModel.togglePreview()
            return .handled

        case .fit:
            fit()
            return .handled

        case .toggleFullScreen:
            viewModel.toggleFullScreenPhoto()
            return .handled

        case .toggleCloseUps:
            viewModel.toggleCloseUps()
            return .handled

        case .showShortcuts:
            viewModel.browserPresentation.isShortcutSheetPresented = true
            return .handled

        case .toggleFocusPoints:
            toggleFocusPoint()
            return .handled

        case .nextPossiblySoft:
            viewModel.selectNextPossiblySoft()
            return .handled

        case .toggleUneditedRAW:
            guard zoom.canCompareUneditedRAW, hasRAWEdits else { return .ignored }
            zoom.setShowsUneditedRAW(!zoom.showsUneditedRAW)
            return .handled
        }
    }

    private func dismiss() {
        if isPickingWhiteBalance {
            isPickingWhiteBalance = false
            return
        }
        zoom.closeZoom()
        resetToFit()
        subjectOutline = nil
    }

    private func loadSubjectOutline() async {
        subjectOutline = nil
        isLoadingSubjectOutline = false
        guard showSubjectOutline,
              let file = selection.selectedFile,
              let candidate = subjectOutlineCandidate
        else { return }

        isLoadingSubjectOutline = true
        let mask = await deepReview.deepAIReviewController.mask(
            for: candidate,
            in: [file],
        )
        guard !Task.isCancelled,
              selection.selectedFile?.id == file.id
        else {
            isLoadingSubjectOutline = false
            return
        }

        if let mask {
            subjectOutline = await DeepAIReviewMaskOutlineRenderer.outline(from: mask) ?? mask
        }
        guard !Task.isCancelled,
              selection.selectedFile?.id == file.id
        else {
            subjectOutline = nil
            isLoadingSubjectOutline = false
            return
        }
        isLoadingSubjectOutline = false
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard keyboardScope.accepts(event),
                  zoomPresentation.zoomOverlayVisible,
                  !(NSApp.keyWindow?.firstResponder is NSText) else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if modifiers == .command, supportsRAW9 {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "c":
                    raw9.copyRAW9Adjustments()
                    return nil

                case "v" where raw9.copiedRAW9Adjustments != nil:
                    zoom.pasteRAW9Adjustments()
                    return nil

                case "z" where zoom.useDevelopedRAW && raw9.canUndo:
                    raw9.undo()
                    return nil

                default:
                    return event
                }
            }
            if modifiers == [.command, .shift], supportsRAW9 {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "v" where raw9.copiedRAW9Adjustments != nil:
                    zoom.pasteRAW9Adjustments(includingCrop: true)
                    return nil

                case "z" where zoom.useDevelopedRAW && raw9.canRedo:
                    raw9.redo()
                    return nil

                default:
                    return event
                }
            }
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  !(NSApp.keyWindow?.firstResponder is NSText) else { return event }

            // Holding Return must not switch full screen on and off.
            if event.isARepeat, event.characters == "\r" {
                return nil
            }
            return handleKeyEvent(event) == .handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> KeyPress.Result {
        handleKeyAction(ZoomOverlayKeyAction.resolve(
            characters: event.characters,
            keyCode: event.keyCode,
            navigationAxis: zoomPresentation.zoomOverlayNavigationAxis,
        ))
    }
}

private struct OverlayMenuLabelStyle: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            if showsTitle {
                configuration.title.foregroundStyle(.yellow)
            }
        }
    }
}

/// Reads the width in its own body, so a change does not rebuild the padded content.
private struct TrailingClearance: ViewModifier {
    let width: () -> CGFloat

    func body(content: Content) -> some View {
        content.padding(.trailing, width())
    }
}

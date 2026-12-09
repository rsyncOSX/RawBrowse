import AppKit
import CoreGraphics
import Foundation
import Observation
import RawParserKit

@Observable @MainActor
final class ZoomModel {
    let settingsModel: SettingsModel
    let raw9: RAW9EditingSession
    let presentation = ZoomPresentationState()
    private(set) var file: BrowserFileItem?
    private(set) var raw9SupportedURL: URL?
    var useDevelopedRAW = false
    /// Shows the RAW 9 defaults instead of the user's adjustments, keeping crop and straightening.
    private(set) var showsUneditedRAW = false
    // A bounded fallback is used until the overlay reports its actual backing-pixel size.
    private var fitPreviewDimension: CGFloat = 2560
    private var needsNativeRAWPreview = false
    var rawPreviewMaximumDimension: CGFloat? {
        needsNativeRAWPreview ? nil : fitPreviewDimension
    }

    func updateRAWPreviewViewport(size: CGSize, displayScale: CGFloat, zoomScale: CGFloat) {
        guard size.width > 0, size.height > 0, displayScale > 0 else { return }
        let previous = rawPreviewMaximumDimension
        // Bucket resize events to avoid a new expensive render for every window pixel.
        fitPreviewDimension = ceil(max(size.width, size.height) * displayScale / 256) * 256
        needsNativeRAWPreview = zoomScale > 1
        guard previous != rawPreviewMaximumDimension, zoomImage != nil, !isApplyingRAW9,
              isZoomExifInfoLoaded else { return }
        refreshRAW9Preview()
    }

    private(set) var displayedRAWIsReduced: Bool?
    private(set) var displayedRAWRenderSeconds: Double?
    var zoomImageError: String?
    var zoomImage: CGImage?
    var zoomExifInfo: RawImageMetadata?
    /// Read-only rating another editor wrote in XMP; RawBrowse never writes it.
    var zoomXMPRating: XMPRatingInfo?
    var isZoomExifInfoLoaded = false
    private(set) var isApplyingRAW9 = false
    @ObservationIgnored private var renderOperationID = UUID()
    /// The latest edited and unedited renders, so switching between them is instant.
    /// The renderer's own cache keeps only one adjustment version per photo.
    private struct RenderedRAWPreview {
        let url: URL
        let adjustments: RAW9Adjustments
        let bitDepth: RAWPreviewBitDepth
        let maximumDimension: CGFloat?
        let image: CGImage
        let isReduced: Bool
        let seconds: Double?
    }

    @ObservationIgnored private var comparisonRenders: [Bool: RenderedRAWPreview] = [:]
    @ObservationIgnored private var isOpeningZoom = false
    @ObservationIgnored private var zoomTask: Task<Void, Never>?
    @ObservationIgnored private let imageLoader: BrowserImageLoader
    @ObservationIgnored private let renderRAWPreview: @MainActor (URL, RAW9Adjustments, RAWPreviewBitDepth, CGFloat?) async throws -> (image: CGImage, isReduced: Bool)
    @ObservationIgnored private let supportsRAW9: @Sendable (URL) async -> Bool
    var rawPreviewBitDepth: RAWPreviewBitDepth {
        get { settingsModel.values.rawPreviewBitDepth }
        set {
            guard settingsModel.values.rawPreviewBitDepth != newValue else { return }
            settingsModel.values.rawPreviewBitDepth = newValue
            settingsModel.persistSettings()
            if presentation.zoomOverlayVisible, useDevelopedRAW, raw9.hasRestored(file?.url) {
                refreshRAW9Preview()
            }
        }
    }

    init(settings: SettingsModel, raw9: RAW9EditingSession,
         imageLoader: BrowserImageLoader = .shared,
         supportsRAW9: @escaping @Sendable (URL) async -> Bool = { await RAW9Support.isSupported(for: $0) },
         renderRAWPreview: (@MainActor (URL, RAW9Adjustments, RAWPreviewBitDepth, CGFloat?) async throws -> (image: CGImage, isReduced: Bool))? = nil) {
        settingsModel = settings
        self.raw9 = raw9
        self.imageLoader = imageLoader
        self.supportsRAW9 = supportsRAW9
        self.renderRAWPreview = renderRAWPreview ?? { url, adjustments, bitDepth, maximumDimension in
            try await raw9.renderWithDecodeStatus(url: url, adjustments: adjustments, bitDepth: bitDepth, maximumDimension: maximumDimension)
        }
    }

    /// RAW 9 defaults with the current crop and straightening, so both views line up.
    nonisolated static func uneditedAdjustments(from adjustments: RAW9Adjustments) -> RAW9Adjustments {
        var unedited = RAW9Adjustments()
        unedited.crop = adjustments.crop
        unedited.straightenAngle = adjustments.straightenAngle
        return unedited
    }

    private var displayedAdjustments: RAW9Adjustments {
        showsUneditedRAW ? Self.uneditedAdjustments(from: raw9.raw9Adjustments) : raw9.raw9Adjustments
    }

    var canCompareUneditedRAW: Bool {
        useDevelopedRAW && file != nil && raw9SupportedURL == file?.url
    }

    func setShowsUneditedRAW(_ value: Bool) {
        guard showsUneditedRAW != value, !value || canCompareUneditedRAW else { return }
        showsUneditedRAW = value
        refreshRAW9Preview()
    }

    func pasteRAW9Adjustments() {
        guard raw9.pasteRAW9Adjustments() else { return }
        useDevelopedRAW = true
        refreshRAW9Preview()
    }

    func openZoom(
        for selectedFile: BrowserFileItem,
        initialZoomMode: BrowserZoomInitialMode = .fit,
        showFocusPointOnOpen: Bool = false,
        preserveViewport: Bool = false,
    ) {
        needsNativeRAWPreview = initialZoomMode == .actualPixels || presentation.zoomScale > 1
        if file?.url != selectedFile.url {
            comparisonRenders.removeAll()
        }
        showsUneditedRAW = false
        file = selectedFile
        raw9SupportedURL = nil

        zoomTask?.cancel()
        isOpeningZoom = true
        let operationID = UUID()
        renderOperationID = operationID
        isApplyingRAW9 = useDevelopedRAW
        if !preserveViewport {
            zoomImage = nil
            displayedRAWIsReduced = nil
            displayedRAWRenderSeconds = nil
        }
        zoomImageError = nil
        zoomExifInfo = nil
        zoomXMPRating = nil
        isZoomExifInfoLoaded = false
        if !preserveViewport {
            presentation.zoomLaunchContext = BrowserZoomLaunchContext(
                initialZoomMode: initialZoomMode,
                showFocusPointOnOpen: showFocusPointOnOpen,
            )
        }
        presentation.zoomOverlayVisible = true
        let cacheSettings = settingsModel.values
        let access = CatalogAccess.shared.lease(for: selectedFile.url)
        zoomTask = Task {
            var renderedDimension = rawPreviewMaximumDimension
            var renderedAdjustments: RAW9Adjustments?
            var renderedBitDepth = settingsModel.values.rawPreviewBitDepth
            let diagnostic = BrowserPerformance.begin("preview.presentationDelivery", selectedFile.url,
                                                      details: ["target_pixels": rawPreviewMaximumDimension.map { String(Int($0)) } ?? "native"])
            var delivered = false
            defer {
                if !delivered {
                    diagnostic?.end(Task.isCancelled ? "cancelled" : "failed")
                }
            }
            defer {
                withExtendedLifetime(access) {}
                if renderOperationID == operationID {
                    isOpeningZoom = false
                    isApplyingRAW9 = false
                    if !Task.isCancelled, raw9SupportedURL == selectedFile.url,
                       let renderedAdjustments,
                       renderedDimension != rawPreviewMaximumDimension
                       || renderedAdjustments != displayedAdjustments
                       || renderedBitDepth != settingsModel.values.rawPreviewBitDepth {
                        refreshRAW9Preview()
                    }
                }
            }
            guard !Task.isCancelled else { return }
            async let exifInfo = imageLoader.metadata(for: selectedFile.url)
            async let xmpRating = XMPRatingReader.rating(for: selectedFile.url)
            let developRAW = useDevelopedRAW && !SupportedFileType.isRenderedImage(selectedFile.url)
            do {
                let loadedImage: CGImage?
                var loadedRAWIsReduced = false
                var loadedRAWRenderSeconds: Double?
                if developRAW {
                    // Decoder probing and editing state are lazy: JPG navigation never needs them.
                    let shouldLoadSidecar = raw9.prepare(for: selectedFile.url)
                    let initialAdjustments = raw9.raw9Adjustments
                    if try await prepareRAW9(for: selectedFile.url, shouldLoadSidecar: shouldLoadSidecar,
                                             initialAdjustments: initialAdjustments) {
                        renderedDimension = rawPreviewMaximumDimension
                        renderedAdjustments = raw9.raw9Adjustments
                        renderedBitDepth = settingsModel.values.rawPreviewBitDepth
                        let started = ContinuousClock.now
                        let preview = try await renderRAWPreview(selectedFile.url, raw9.raw9Adjustments,
                                                                 renderedBitDepth, renderedDimension)
                        let displayImage = await Self.displayReady(preview.image)
                        loadedImage = displayImage
                        loadedRAWIsReduced = preview.isReduced
                        loadedRAWRenderSeconds = Self.seconds(started.duration(to: .now))
                        remember(RenderedRAWPreview(url: selectedFile.url, adjustments: raw9.raw9Adjustments,
                                                    bitDepth: renderedBitDepth, maximumDimension: renderedDimension,
                                                    image: displayImage, isReduced: preview.isReduced,
                                                    seconds: loadedRAWRenderSeconds), unedited: false)
                    } else {
                        loadedImage = try await Self.displayReady(imageLoader.developedPreview(for: selectedFile.url))
                    }
                } else {
                    await imageLoader.apply(settings: cacheSettings)
                    loadedImage = await Self.displayReady(imageLoader.previewImage(for: selectedFile.url))
                }
                guard !Task.isCancelled else { return }
                zoomImage = loadedImage
                displayedRAWRenderSeconds = loadedRAWRenderSeconds
                displayedRAWIsReduced = developRAW && loadedImage != nil
                    ? loadedRAWIsReduced : nil
                diagnostic?.end(loadedImage == nil ? "unavailable" : "image")
                delivered = true
                if loadedImage == nil {
                    zoomImageError = "Unable to load this image."
                }
            } catch {
                guard !Task.isCancelled else { return }
                zoomImageError = "RAW development failed: \(error.localizedDescription)"
            }
            let loadedExifInfo = await exifInfo
            let loadedXMPRating = await xmpRating
            guard !Task.isCancelled else { return }
            zoomExifInfo = loadedExifInfo
            zoomXMPRating = loadedXMPRating
            isZoomExifInfoLoaded = true
        }
    }

    private func prepareRAW9(for url: URL, shouldLoadSidecar: Bool,
                             initialAdjustments: RAW9Adjustments) async throws -> Bool {
        let probe = BrowserPerformance.begin("preview.raw9Support", url)
        let supported = await supportsRAW9(url)
        probe?.end(supported ? "supported" : "unsupported")
        try Task.checkCancellation()
        if shouldLoadSidecar, supported {
            let restoration = BrowserPerformance.begin("preview.raw9Sidecar", url)
            defer { restoration?.end(Task.isCancelled ? "cancelled" : "finished") }
            try await raw9.restore(for: url, initialAdjustments: initialAdjustments)
        }
        try Task.checkCancellation()
        // Publish only after restoration, so RAW controls use the selected file's state.
        raw9SupportedURL = supported ? url : nil
        return supported
    }

    func refreshRAW9Preview() {
        guard presentation.zoomOverlayVisible, useDevelopedRAW,
              let url = file?.url, raw9.isEditing(url) else { return }
        // Restoration and viewport changes must not cancel the initial image/metadata load.
        // Its completion compares the rendered inputs with the latest requested inputs.
        guard !isOpeningZoom else { return }
        let unedited = showsUneditedRAW
        let adjustments = displayedAdjustments
        let bitDepth = settingsModel.values.rawPreviewBitDepth
        let maximumDimension = rawPreviewMaximumDimension
        zoomTask?.cancel()
        let operationID = UUID()
        renderOperationID = operationID
        if let cached = comparisonRenders[unedited], cached.url == url, cached.adjustments == adjustments,
           cached.bitDepth == bitDepth, cached.maximumDimension == maximumDimension {
            isApplyingRAW9 = false
            zoomImage = cached.image
            displayedRAWIsReduced = cached.isReduced
            displayedRAWRenderSeconds = cached.seconds
            zoomImageError = nil
            return
        }
        isApplyingRAW9 = true
        let access = CatalogAccess.shared.lease(for: url)
        zoomTask = Task {
            defer {
                withExtendedLifetime(access) {}
                if renderOperationID == operationID {
                    isApplyingRAW9 = false
                    if !Task.isCancelled, maximumDimension != rawPreviewMaximumDimension {
                        refreshRAW9Preview()
                    }
                }
            }
            do {
                let started = ContinuousClock.now
                let preview = try await renderRAWPreview(url, adjustments, bitDepth, maximumDimension)
                let seconds = Self.seconds(started.duration(to: .now))
                let displayImage = await Self.displayReady(preview.image)
                guard !Task.isCancelled, file?.url == url, useDevelopedRAW else { return }
                remember(RenderedRAWPreview(url: url, adjustments: adjustments, bitDepth: bitDepth,
                                            maximumDimension: maximumDimension, image: displayImage,
                                            isReduced: preview.isReduced, seconds: seconds), unedited: unedited)
                zoomImage = displayImage
                displayedRAWIsReduced = preview.isReduced
                displayedRAWRenderSeconds = seconds
                zoomImageError = nil
            } catch {
                guard !Task.isCancelled, file?.url == url else { return }
                zoomImageError = "RAW development failed: \(error.localizedDescription)"
            }
        }
    }

    private func remember(_ preview: RenderedRAWPreview, unedited: Bool) {
        // Native-size renders can be hundreds of megabytes; keep only fit-size previews.
        guard preview.maximumDimension != nil else {
            comparisonRenders[unedited] = nil
            return
        }
        comparisonRenders[unedited] = preview
    }

    /// Decodes and color-converts an image for the main screen off the main
    /// thread; see DisplayReadyImage.
    private static func displayReady(_ image: CGImage) async -> CGImage {
        let colorSpace = NSScreen.main?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return await DisplayReadyImage.prepare(image, colorSpace: colorSpace)
    }

    private static func displayReady(_ image: CGImage?) async -> CGImage? {
        guard let image else { return nil }
        return await displayReady(image)
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    func closeZoom() {
        raw9.close()
        file = nil
        raw9SupportedURL = nil
        zoomTask?.cancel()
        zoomTask = nil
        isOpeningZoom = false
        renderOperationID = UUID()
        isApplyingRAW9 = false
        showsUneditedRAW = false
        comparisonRenders.removeAll()
        presentation.zoomOverlayVisible = false
        zoomImage = nil
        displayedRAWIsReduced = nil
        displayedRAWRenderSeconds = nil
        zoomImageError = nil
        zoomExifInfo = nil
        zoomXMPRating = nil
        isZoomExifInfoLoaded = false
        presentation.zoomLaunchContext = .default
    }
}

import CoreGraphics
import Foundation

/// A photo as Compare shows it, and where its pixels came from.
nonisolated struct CompareImage: Sendable {
    enum Source: Equatable, Sendable {
        /// The camera's preview, or the file itself when it is not RAW.
        case preview
        /// Developed RAW for cameras the RAW 9 decoder does not support.
        case raw
        case raw9(RAW9Settings)
    }

    enum RAW9Settings: Equatable, Sendable {
        case saved, defaults
        /// There is a sidecar, but it could not be read; defaults are shown.
        case unreadableSidecar
    }

    let image: CGImage
    let source: Source
}

/// Develops RAW files for Compare. It only reads sidecars and never touches
/// the RAW 9 editing session.
nonisolated struct CompareImageLoader: Sendable {
    var supportsRAW9: @Sendable (URL) async -> Bool = { await RAW9Support.isSupported(for: $0) }
    var loadSidecar: @Sendable (URL) async throws -> RAW9Adjustments? = { try await RAW9SidecarStore().load(for: $0) }
    /// Native size, so actual pixels means the same for RAW and JPG.
    var renderRAW9: @Sendable (URL, RAW9Adjustments, RAWPreviewBitDepth) async throws -> CGImage = {
        try await RAW9PreviewRenderer.zoom.render(url: $0, adjustments: $1, bitDepth: $2, maximumDimension: nil)
    }

    var renderRAW: @Sendable (URL) async throws -> CGImage = {
        try await BrowserImageLoader.shared.developedPreview(for: $0)
    }

    /// - Parameter unsaved: edits still on their way to the sidecar; they win over it.
    @concurrent
    func develop(_ url: URL, unsaved: RAW9Adjustments?, bitDepth: RAWPreviewBitDepth) async throws -> CompareImage {
        let access = await CatalogAccess.shared.lease(for: url)
        defer { withExtendedLifetime(access) {} }
        let isSupported = await supportsRAW9(url)
        // A cancelled probe reports false; do not act on it.
        try Task.checkCancellation()
        guard isSupported else {
            return try await CompareImage(image: renderRAW(url), source: .raw)
        }

        var adjustments = RAW9Adjustments()
        var settings = CompareImage.RAW9Settings.defaults
        if let unsaved {
            adjustments = unsaved
            settings = .saved
        } else {
            do {
                if let saved = try await loadSidecar(url) {
                    adjustments = saved
                    settings = .saved
                }
            } catch {
                settings = .unreadableSidecar
            }
        }
        try Task.checkCancellation()
        return try await CompareImage(image: renderRAW9(url, adjustments, bitDepth), source: .raw9(settings))
    }
}

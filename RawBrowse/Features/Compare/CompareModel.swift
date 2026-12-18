import CoreGraphics
import Foundation
import Observation

/// Two to four photos shown side by side at the same zoom. Each photo pans on
/// its own, to look at the same subject even when it moved between frames.
@Observable @MainActor
final class CompareModel {
    static let allowedCounts = 2 ... 4
    static let maximumScale: CGFloat = 16

    private(set) var files: [BrowserFileItem] = []
    /// Shows developed RAW instead of the camera previews. Each comparison
    /// starts with the previews, because developing takes seconds per photo.
    private(set) var showsRAW = false
    private(set) var scale: CGFloat = 1
    /// The point of each photo shown mid-pane, as a fraction of its size.
    /// Photos not moved yet show their middle.
    private(set) var centers: [BrowserFileItem.ID: CGPoint] = [:]

    private static let middle = CGPoint(x: 0.5, y: 0.5)

    var isVisible: Bool {
        !files.isEmpty
    }

    func open(_ files: [BrowserFileItem]) {
        guard Self.allowedCounts.contains(files.count) else { return }
        self.files = files
        showsRAW = false
        fit()
    }

    func close() {
        files = []
        showsRAW = false
        fit()
    }

    /// At least one compared photo is a RAW file.
    var canShowRAW: Bool {
        files.contains { !SupportedFileType.isRenderedImage($0.url) }
    }

    func setShowsRAW(_ value: Bool) {
        guard !value || canShowRAW else { return }
        showsRAW = value
    }

    /// Drops photos that are gone or were set aside; one photo alone is no
    /// comparison, so that closes the view.
    func keep(where isKept: (BrowserFileItem) -> Bool) {
        let kept = files.filter(isKept)
        guard kept != files else { return }
        if kept.count < Self.allowedCounts.lowerBound {
            close()
        } else {
            files = kept
            centers = centers.filter { id, _ in kept.contains { $0.id == id } }
        }
    }

    func fit() {
        scale = 1
        centers = [:]
    }

    func setScale(_ value: CGFloat) {
        scale = min(max(value, 1), Self.maximumScale)
        if scale == 1 {
            fit()
        }
    }

    func center(for id: BrowserFileItem.ID) -> CGPoint {
        centers[id] ?? Self.middle
    }

    /// Centers one photo on a point and leaves the others where they are.
    func setCenter(_ point: CGPoint, for id: BrowserFileItem.ID) {
        centers[id] = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
    }

    /// Keeps the photo's edges outside the pane, or centers it when it fits.
    static func clampedCenter(_ center: CGPoint, content: CGSize, pane: CGSize) -> CGPoint {
        func clamp(_ value: CGFloat, content: CGFloat, pane: CGFloat) -> CGFloat {
            guard content > pane, content > 0 else { return 0.5 }
            let margin = pane / 2 / content
            return min(max(value, margin), 1 - margin)
        }
        return CGPoint(x: clamp(center.x, content: content.width, pane: pane.width),
                       y: clamp(center.y, content: content.height, pane: pane.height))
    }

    /// How far to move a photo so that `center` ends up in the pane's middle.
    static func offset(center: CGPoint, content: CGSize, pane: CGSize) -> CGSize {
        let center = clampedCenter(center, content: content, pane: pane)
        return CGSize(width: (0.5 - center.x) * content.width, height: (0.5 - center.y) * content.height)
    }
}

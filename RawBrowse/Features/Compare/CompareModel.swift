import CoreGraphics
import Foundation
import Observation

/// Two to four photos shown side by side with the same zoom and position.
@Observable @MainActor
final class CompareModel {
    static let allowedCounts = 2 ... 4
    static let maximumScale: CGFloat = 16

    private(set) var files: [BrowserFileItem] = []
    private(set) var scale: CGFloat = 1
    /// The point of every photo shown mid-pane, as a fraction of its size, so
    /// frames with different pixel sizes still show the same part.
    private(set) var center = CompareModel.middle
    /// Moves of single photos, to line up a subject that moved between frames.
    private(set) var adjustments: [BrowserFileItem.ID: CGSize] = [:]

    private static let middle = CGPoint(x: 0.5, y: 0.5)

    var isVisible: Bool {
        !files.isEmpty
    }

    func open(_ files: [BrowserFileItem]) {
        guard Self.allowedCounts.contains(files.count) else { return }
        self.files = files
        fit()
    }

    func close() {
        files = []
        fit()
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
        }
    }

    func fit() {
        scale = 1
        center = Self.middle
        adjustments = [:]
    }

    func setScale(_ value: CGFloat) {
        scale = min(max(value, 1), Self.maximumScale)
        if scale == 1 {
            fit()
        }
    }

    func center(for id: BrowserFileItem.ID) -> CGPoint {
        let adjustment = adjustments[id] ?? .zero
        return CGPoint(x: center.x + adjustment.width, y: center.y + adjustment.height)
    }

    /// Centers all photos on one point.
    func setCenter(_ point: CGPoint) {
        center = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
    }

    /// Centers one photo on a point and leaves the others where they are.
    func setCenter(_ point: CGPoint, only id: BrowserFileItem.ID) {
        adjustments[id] = CGSize(width: point.x - center.x, height: point.y - center.y)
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

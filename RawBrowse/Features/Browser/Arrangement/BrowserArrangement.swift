import Foundation
import Observation

nonisolated enum BrowserSortKey: String, CaseIterable, Sendable {
    case name
    case captureTime
}

/// How the grid orders and filters the open folder. The sort order is
/// remembered between launches; filters are not, so photos never seem to be
/// missing at the next launch. Search results keep their ranking.
@Observable @MainActor
final class BrowserArrangement {
    var sortKey: BrowserSortKey {
        didSet { save(); changed?() }
    }

    var isDescending: Bool {
        didSet { save(); changed?() }
    }

    /// Fewest stars to show; `0` shows every photo.
    var minimumRating = 0 {
        didSet { changed?() }
    }

    var hidesRejects = false {
        didSet { changed?() }
    }

    @ObservationIgnored var changed: (@MainActor () -> Void)?
    @ObservationIgnored private let defaults: UserDefaults?

    private static let sortKeyName = "browserSortKey"
    private static let descendingName = "browserSortDescending"

    /// Without `defaults` nothing is remembered.
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        sortKey = defaults?.string(forKey: Self.sortKeyName).flatMap(BrowserSortKey.init) ?? .name
        isDescending = defaults?.bool(forKey: Self.descendingName) ?? false
    }

    var isFiltering: Bool {
        minimumRating > 0 || hidesRejects
    }

    /// Whether files must be read before this arrangement can be applied.
    var needsMetadata: Bool {
        isFiltering || sortKey != .name
    }

    func showAll() {
        if minimumRating != 0 {
            minimumRating = 0
        }
        if hidesRejects {
            hidesRejects = false
        }
    }

    /// `files` arrive sorted by name. Files without a capture time come last
    /// in either direction, by name, because their place is unknown.
    func arrange(_ files: [BrowserFileItem], metadata: [URL: BrowserFileMetadata]) -> [BrowserFileItem] {
        let visible = !isFiltering ? files : files.filter { file in
            let rating = metadata[file.url]?.rating ?? 0
            return !(hidesRejects && rating == -1) && (minimumRating == 0 || rating >= minimumRating)
        }
        switch sortKey {
        case .name:
            return isDescending ? visible.reversed() : visible

        case .captureTime:
            let entries = visible.enumerated().map { (index: $0.offset, file: $0.element, time: metadata[$0.element.url]?.captureTime) }
            let dated = entries.filter { $0.time != nil }.sorted { first, second in
                guard let firstTime = first.time, let secondTime = second.time, firstTime != secondTime else {
                    return first.index < second.index
                }
                return isDescending ? firstTime > secondTime : firstTime < secondTime
            }
            return (dated + entries.filter { $0.time == nil }).map(\.file)
        }
    }

    private func save() {
        defaults?.set(sortKey.rawValue, forKey: Self.sortKeyName)
        defaults?.set(isDescending, forKey: Self.descendingName)
    }
}

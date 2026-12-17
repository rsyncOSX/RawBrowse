import Foundation

/// A remembered folder as listed in Settings, whether or not it can be opened.
struct SavedCatalog: Identifiable, Equatable {
    let url: URL
    let isLocationGrant: Bool
    let isAvailable: Bool

    var id: URL {
        url
    }

    var name: String {
        url.lastPathComponent
    }
}

struct RememberedCatalog: Codable, Identifiable, Equatable {
    var id: String {
        path
    }

    let path: String
    let bookmarkData: Data?
    /// True for access granted to a sidebar location (Home or a disk), which is
    /// not listed under Favorites. Missing in files written before 1.1.8.
    var isLocationGrant: Bool?

    var isGrant: Bool {
        isLocationGrant == true
    }
}

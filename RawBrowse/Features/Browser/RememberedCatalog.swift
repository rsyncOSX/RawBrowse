import Foundation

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

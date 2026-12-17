import Foundation

struct BrowserFileItem: Identifiable, Hashable {
    let id: UUID
    let url: URL
    let name: String
    /// Increases when the file is rewritten on disk, so its cell asks for a
    /// new thumbnail while the selection keeps its identity.
    private(set) var revision = 0

    nonisolated init(url: URL) {
        self.id = UUID()
        self.url = url
        self.name = url.lastPathComponent
    }

    func revised() -> BrowserFileItem {
        var item = self
        item.revision += 1
        return item
    }
}

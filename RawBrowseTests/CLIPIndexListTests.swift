import Foundation
@testable import RawBrowse
import Testing

@Suite("CLIP index list")
struct CLIPIndexListTests {
    private let photos = URL(filePath: "/photos")
    private let birds = URL(filePath: "/photos/2026/birds")
    private let travel = URL(filePath: "/photos/travel")
    private let other = URL(filePath: "/other")

    @Test
    func `Indexes in the loaded tree are listed by path from their outermost catalog`() {
        let entries = CLIPIndexList.entries(
            indexedFolders: [birds, photos],
            roots: [photos, travel],
            coveringIndex: birds,
            suggestedTarget: photos,
        )
        #expect(entries.map(\.url) == [photos, birds])
        #expect(entries.map(\.displayPath) == ["photos", "photos › 2026 › birds"])
        #expect(entries.map(\.hasIndex) == [true, true])
        #expect(entries.map(\.coversSelection) == [false, true])
        #expect(CLIPIndexList.defaultSelection(in: entries) == birds)
    }

    @Test
    func `An uncovered selection adds its top-level catalog as a target`() {
        let entries = CLIPIndexList.entries(
            indexedFolders: [birds],
            roots: [photos, other],
            coveringIndex: nil,
            suggestedTarget: other,
        )
        #expect(entries.map(\.url) == [other, birds])
        #expect(entries.first?.hasIndex == false)
        #expect(CLIPIndexList.defaultSelection(in: entries) == other)
    }

    @Test
    func `Nothing is listed without catalogs or indexes`() {
        let entries = CLIPIndexList.entries(indexedFolders: [], roots: [], coveringIndex: nil, suggestedTarget: nil)
        #expect(entries.isEmpty)
        #expect(CLIPIndexList.defaultSelection(in: entries) == nil)
    }
}

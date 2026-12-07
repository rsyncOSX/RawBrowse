import Foundation
@testable import RawBrowse
import Testing

@Suite("CLIP index scope")
struct CLIPIndexScopeTests {
    private let root = URL(filePath: "/photos")

    @Test
    func `A folder with its own index owns it`() {
        let owner = CLIPIndexScope.owner(of: URL(filePath: "/photos/birds"), root: root) {
            $0.path == "/photos/birds"
        }
        #expect(owner?.path == "/photos/birds")
    }

    @Test
    func `The nearest indexed ancestor covers a subfolder`() {
        let indexed: Set = ["/photos", "/photos/birds"]
        let owner = CLIPIndexScope.owner(of: URL(filePath: "/photos/birds/kingfisher/day1"), root: root) {
            indexed.contains($0.path)
        }
        #expect(owner?.path == "/photos/birds")
    }

    @Test
    func `The root index covers folders several levels down`() {
        let owner = CLIPIndexScope.owner(of: URL(filePath: "/photos/a/b/c"), root: root) {
            $0.path == "/photos"
        }
        #expect(owner?.path == "/photos")
    }

    @Test
    func `Nothing above the root is checked`() {
        var checked: [String] = []
        let owner = CLIPIndexScope.owner(of: URL(filePath: "/photos/a"), root: root) {
            checked.append($0.path)
            return $0.path == "/"
        }
        #expect(owner == nil)
        #expect(checked == ["/photos/a", "/photos"])
    }

    @Test
    func `A folder outside the root only checks itself`() {
        var checked: [String] = []
        let owner = CLIPIndexScope.owner(of: URL(filePath: "/elsewhere/a"), root: root) {
            checked.append($0.path)
            return false
        }
        #expect(owner == nil)
        #expect(checked == ["/elsewhere/a"])
    }

    @Test
    func `Nested indexes are found below a folder but not in it`() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("CLIPIndexScopeTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        for path in ["", "birds", "birds/kingfisher", "travel", "travel/.hidden"] {
            try FileManager.default.createDirectory(
                at: base.appendingPathComponent(path, isDirectory: true), withIntermediateDirectories: true,
            )
        }
        for path in ["", "birds/kingfisher", "travel"] {
            let index = base.appendingPathComponent(path, isDirectory: true)
                .appendingPathComponent(".clipbench", isDirectory: true)
            try FileManager.default.createDirectory(at: index, withIntermediateDirectories: true)
            try Data().write(to: index.appendingPathComponent("clip-test.clipindex"))
        }

        let nested = try CLIPIndexScope.nestedIndexDirectories(under: base)

        let standardizedBase = base.standardizedFileURL
        #expect(nested == [
            standardizedBase.appendingPathComponent("birds/kingfisher", isDirectory: true).standardizedFileURL,
            standardizedBase.appendingPathComponent("travel", isDirectory: true).standardizedFileURL,
        ])
        #expect(CLIPIndexScope.owner(
            of: standardizedBase.appendingPathComponent("birds"), root: standardizedBase,
        ) == standardizedBase)
    }
}

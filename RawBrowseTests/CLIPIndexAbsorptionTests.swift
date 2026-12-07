import Foundation
import PhotoAIContracts
@testable import RawBrowse
import Testing

@Suite("CLIP index absorption")
@MainActor
struct CLIPIndexAbsorptionTests {
    private let parent = URL(filePath: "/tmp/absorb/photos")
    private let birds = URL(filePath: "/tmp/absorb/photos/birds")
    private let iceland = URL(filePath: "/tmp/absorb/photos/2026/iceland")

    // MARK: Reuse

    @Test
    func `Absorbed entries are reused and the parent's own entries win`() throws {
        let own = try entry("/p/a.jpg", tag: "own")
        let absorbedA = try entry("/p/a.jpg", tag: "nested")
        let absorbedB = try entry("/p/birds/b.jpg", tag: "first")
        let duplicateB = try entry("/p/birds/b.jpg", tag: "second")

        let merged = CLIPIndexReuse.entriesByPath(own: [own], absorbed: [[absorbedA, absorbedB], [duplicateB]])

        #expect(merged.count == 2)
        #expect(merged["/p/a.jpg"] == own)
        #expect(merged["/p/birds/b.jpg"] == absorbedB)
    }

    // MARK: Confirmation

    @Test
    func `Nested indexes ask for confirmation before indexing`() async throws {
        let clip = makeModel()
        let nested = [birds, iceland]
        clip.findNestedIndexes = { _ in nested }

        await clip.requestIndexing(directory: parent, origin: .settings)?.value

        let pending = try #require(clip.pendingIndexAbsorption)
        #expect(pending.directory == parent)
        #expect(pending.nestedDirectories == nested)
        #expect(pending.origin == .settings)
        #expect(!clip.isIndexing)
        #expect(!clip.isPreparingIndexing)

        clip.cancelPendingIndexing()
        #expect(clip.pendingIndexAbsorption == nil)
        #expect(!clip.isIndexing)
    }

    @Test
    func `Without nested indexes indexing starts directly`() async {
        let clip = makeModel()
        clip.findNestedIndexes = { _ in [] }

        await clip.requestIndexing(directory: parent)?.value

        #expect(clip.pendingIndexAbsorption == nil)
        // No CLIP model in tests, so the start reports that instead of indexing.
        #expect(clip.clipFeatureError == CLIPFeatureError.modelNotConfigured.description)
    }

    @Test
    func `Nested folders are listed relative to the indexed folder`() {
        let pending = CLIPPendingIndexAbsorption(directory: parent, nestedDirectories: [iceland, birds],
                                                 origin: .sidebar)
        #expect(pending.nestedFolderList() == "2026/iceland, birds")

        let many = CLIPPendingIndexAbsorption(
            directory: parent,
            nestedDirectories: ["a", "b", "c", "d", "e"].map { parent.appending(path: $0) },
            origin: .sidebar,
        )
        #expect(many.nestedFolderList() == "a, b, c and 2 more")
    }

    // MARK: Removal

    @Test
    func `Nested indexes are removed only after the parent index is saved`() async throws {
        let clip = makeModel()
        let removed = Recorder()
        clip.removeIndexFolder = { removed.urls.append($0) }
        clip.indexPresenceChanged = { url, present in removed.presence[url] = present }

        let writer = try #require(clip.beginIndexing(directory: parent, absorbing: [birds, iceland]) {
            CLIPIndexSummary(discovered: 2, indexed: 0, failures: [])
        })
        await writer.value

        #expect(removed.urls.map(\.path) == ["/tmp/absorb/photos/birds/.clipbench",
                                             "/tmp/absorb/photos/2026/iceland/.clipbench"])
        #expect(removed.presence == [birds: false, iceland: false])
        #expect(clip.clipFeatureError == nil)
    }

    @Test(arguments: [true, false])
    func `A cancelled or failed run keeps nested indexes`(cancelled: Bool) async throws {
        let clip = makeModel()
        let removed = Recorder()
        clip.removeIndexFolder = { removed.urls.append($0) }

        let writer = try #require(clip.beginIndexing(directory: parent, absorbing: [birds]) {
            if cancelled {
                throw CancellationError()
            }
            throw CLIPFeatureError.cannotReadDirectory(parent.path)
        })
        await writer.value

        #expect(removed.urls.isEmpty)
    }

    @Test
    func `A failed removal is reported and leaves the presence flag`() async throws {
        let clip = makeModel()
        let presence = Recorder()
        clip.removeIndexFolder = { _ in throw CocoaError(.fileWriteNoPermission) }
        clip.indexPresenceChanged = { url, present in presence.presence[url] = present }

        let writer = try #require(clip.beginIndexing(directory: parent, absorbing: [birds]) {
            CLIPIndexSummary(discovered: 1, indexed: 0, failures: [])
        })
        await writer.value

        #expect(presence.presence[birds] == nil)
        #expect(clip.clipFeatureError?.contains(birds.path) == true)
    }

    // MARK: Helpers

    private func makeModel() -> CLIPFeatureModel {
        let clip = CLIPFeatureModel(settings: SettingsModel(initialValues: BrowserSettings(), save: { _ in }))
        clip.folderHasIndex = { _ in false }
        return clip
    }

    private func entry(_ path: String, tag: String) throws -> CLIPIndexEntry {
        let url = URL(filePath: path)
        let source = AIImageSource(id: UUID(), url: url, displayName: tag)
        let fingerprint = SourceFingerprint(standardizedPath: url.standardizedFileURL.path,
                                            fileSize: nil, modificationDate: nil)
        let model = ModelIdentity(family: "clip", name: "test", assetName: "test")
        let backend = SimilarityBackendDescriptor(
            backend: "clip",
            modelFingerprint: model.artifactIdentifier,
            representation: "embedding",
            preprocessingVersion: "1",
            normalizationVersion: "1",
            configurationVersion: "1",
        )
        let embedding = ImageEmbedding(backend: backend.backend, modelIdentity: model, values: [1, 0])
        let artifact = try SimilarityArtifact(
            descriptor: SimilarityArtifactDescriptor(backend: backend, dimensions: 2, sourceFingerprint: fingerprint),
            payload: JSONEncoder().encode(embedding),
        )
        return CLIPIndexEntry(source: source, fingerprint: fingerprint, artifact: artifact)
    }
}

@MainActor
private final class Recorder {
    var urls: [URL] = []
    var presence: [URL: Bool] = [:]
}

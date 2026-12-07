import Foundation
@testable import RawBrowse
import Synchronization
import Testing

/// Serves a fixed manifest and counts requests, without touching the network.
private final nonisolated class ManifestStubProtocol: URLProtocol {
    struct Reply: Sendable {
        var body = Data()
        var status = 200
        var responseURL: URL?
    }

    static let reply = Mutex(Reply())
    static let requestCount = Mutex(0)

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.requestCount.withLock { $0 += 1 }
        let reply = Self.reply.withLock { $0 }
        guard let url = reply.responseURL ?? request.url,
              let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

// Serialized: the stub's reply and counter are shared.
@Suite("Model download hardening", .serialized)
struct ModelDownloadHardeningTests {
    @Test(arguments: [
        "https://github.com/rsyncOSX/AI-models/releases/download/v1/weights",
        "https://objects.githubusercontent.com/github-production-release-asset/1",
        "https://release-assets.githubusercontent.com/asset/1",
    ])
    func `redirects to GitHub hosts are followed`(_ url: String) throws {
        #expect(try GitHubAIModelManifest.File.isAllowedRedirect(#require(URL(string: url))))
    }

    @Test(arguments: [
        "http://objects.githubusercontent.com/asset",
        "https://example.com/weights",
        "https://githubusercontent.com.example.com/weights",
        "https://user:secret@objects.githubusercontent.com/asset",
        "https://objects.githubusercontent.com:8443/asset",
    ])
    func `redirects elsewhere are refused`(_ url: String) throws {
        #expect(try !GitHubAIModelManifest.File.isAllowedRedirect(#require(URL(string: url))))
    }

    @Test
    func `one refresh fetches the manifest once for every model`() async throws {
        let (service, root) = try makeService(body: manifestData())
        defer { try? FileManager.default.removeItem(at: root) }

        for id in [CLIPModelDownloadID.clipDataComp, .sam3] {
            let descriptor = try #require(CLIPModelDownloadCatalog.prepared.descriptor(for: id))
            #expect(await service.state(for: descriptor) == .ready)
        }

        #expect(ManifestStubProtocol.requestCount.withLock { $0 } == 1)
    }

    @Test
    func `a manifest served from another host is rejected`() async throws {
        let (service, root) = try makeService(body: manifestData(),
                                              responseURL: URL(string: "https://example.com/manifest.json"))
        defer { try? FileManager.default.removeItem(at: root) }
        let descriptor = try #require(CLIPModelDownloadCatalog.prepared.descriptor(for: .clipDataComp))

        let state = await service.state(for: descriptor)

        #expect(state == .failed(message: GitHubAIModelDownloadError.invalidManifest.localizedDescription))
    }

    private func makeService(body: Data, responseURL: URL? = nil) throws -> (GitHubCLIPModelDownloadService, URL) {
        ManifestStubProtocol.reply.withLock { $0 = .init(body: body, responseURL: responseURL) }
        ManifestStubProtocol.requestCount.withLock { $0 = 0 }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ManifestStubProtocol.self]
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let service = GitHubCLIPModelDownloadService(root: root, session: URLSession(configuration: configuration),
                                                     isEnabled: true)
        return (service, root)
    }

    private func manifestData() throws -> Data {
        let file = GitHubAIModelManifest.File(
            path: "weights",
            url: URL(string: "https://github.com/rsyncOSX/AI-models/releases/download/v1/weights")!,
            byteCount: 1,
            sha256: String(repeating: "a", count: 64),
        )
        return try JSONEncoder().encode(GitHubAIModelManifest(schemaVersion: 1, models: [
            .init(id: .clipDataComp, files: [file]),
            .init(id: .sam3, files: [file]),
        ]))
    }
}

@Suite("Cache and bookmark recovery")
@MainActor
struct CacheAndBookmarkRecoveryTests {
    @Test
    func `an unreadable cache file is skipped instead of disabling the cache`() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let good = directory.appending(path: "good.jpg")
        let bad = directory.appending(path: "bad.jpg")
        try Data([1, 2, 3]).write(to: good)
        try Data([4, 5, 6]).write(to: bad)

        let policy = try DiskCachePolicy(directory: directory, maximumBytes: 1024) { url in
            if url.lastPathComponent == "bad.jpg" {
                throw CocoaError(.fileReadNoPermission)
            }
            return try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
        }

        #expect(policy.entryCount == 1)
    }

    @Test
    func `a folder whose stale bookmark cannot be renewed still opens without an error`() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let catalog = CatalogStore(
            load: { [RememberedCatalog(path: folder.path, bookmarkData: Data([1]))] },
            save: { _ in }, clear: {},
            resolve: { (URL(filePath: $0.path), true) },
            remember: { _ in nil },
            openAccess: { _ in true }, closeAccess: { _ in }, lease: { _ in nil },
            discoverFolders: { _ in [] },
            locations: { [] },
        )

        await catalog.loadRememberedCatalogs()

        #expect(catalog.rootFolders.map(\.url.path) == [folder.path])
        #expect(catalog.catalogError == nil)
    }
}

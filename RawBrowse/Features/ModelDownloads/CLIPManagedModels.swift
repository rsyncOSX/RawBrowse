import CryptoKit
import Foundation
import Synchronization

nonisolated enum CLIPManagedModel: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case dataComp = "data-comp"
    // case openAI = "openai"

    static let defaultSelection = Self.dataComp

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .dataComp: "DataComp"
            // case .openAI: "OpenAI"
        }
    }

    var downloadID: CLIPModelDownloadID {
        switch self {
        case .dataComp: .clipDataComp
            // case .openAI: .clipOpenAI
        }
    }
}

nonisolated enum CLIPModelDownloadState: Equatable, Sendable {
    case checking
    case unavailable(reason: LocalizedStringResource)
    case licenceRequired
    case notConfigured
    case ready
    case downloading(progress: Double)
    case validating
    case installed(location: URL)
    case removing
    case failed(message: String)

    var isInstalled: Bool {
        if case .installed = self {
            true
        } else {
            false
        }
    }

    var installedLocation: URL? {
        guard case let .installed(location) = self else { return nil }
        return location
    }

    var canStartDownload: Bool {
        switch self {
        case .ready, .failed: true
        case .unavailable, .licenceRequired, .checking, .notConfigured, .downloading, .validating, .installed, .removing: false
        }
    }
}

nonisolated struct CLIPModelDownloadsSnapshot: Equatable, Sendable {
    let states: [CLIPModelDownloadID: CLIPModelDownloadState]
    let managedModelLocations: [CLIPModelDownloadID: URL]
}

nonisolated enum CLIPModelDownloadError: Error, LocalizedError, Sendable {
    case serviceNotConfigured
    case releaseBlocked(String)
    case assetPackNotFound(String)
    case downloadedModelNotFound(String)
    case licenceAcceptanceRequired(String)
    case missingVerifiedLicenceText(String)

    var errorDescription: String? {
        switch self {
        case .serviceNotConfigured:
            "The AI model download service has not been configured."

        case let .releaseBlocked(modelName):
            "\(modelName) is not approved for redistribution yet."

        case let .assetPackNotFound(assetPackID):
            "The model asset pack \(assetPackID) is not present in the download manifest."

        case let .downloadedModelNotFound(path):
            "The downloaded asset pack does not contain the expected model at \(path)."

        case let .licenceAcceptanceRequired(modelName):
            "Accept the verified licence for \(modelName) before downloading it."

        case let .missingVerifiedLicenceText(modelName):
            "A verified complete licence document has not been packaged for \(modelName)."
        }
    }
}

nonisolated protocol CLIPModelDownloadServicing: Sendable {
    func state(
        for descriptor: CLIPModelDownloadDescriptor,
    ) async -> CLIPModelDownloadState

    func download(
        _ descriptor: CLIPModelDownloadDescriptor,
        progress: @escaping @MainActor @Sendable (Double) -> Void,
    ) async throws -> URL

    func remove(
        _ descriptor: CLIPModelDownloadDescriptor,
    ) async throws
}

/// Downloads individually checksummed files without loading model weights into memory.
/// A model becomes visible only after every file has been verified and installed.
nonisolated struct GitHubAIModelManifest: Codable, Sendable {
    let schemaVersion: Int
    let models: [Model]

    struct Model: Codable, Sendable {
        let id: CLIPModelDownloadID
        let files: [File]
    }

    struct File: Codable, Sendable {
        let path: String
        let url: URL
        let byteCount: Int64
        let sha256: String

        func validate() throws {
            let components = path.split(separator: "/", omittingEmptySubsequences: false)
            guard !components.isEmpty,
                  components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                  !path.contains("\\"), !path.contains(":"),
                  path != ".rawbrowse-installed.json",
                  byteCount > 0,
                  sha256.count == 64,
                  sha256.allSatisfy({ "0123456789abcdef".contains($0) }),
                  Self.isAllowedURL(url)
            else { throw GitHubAIModelDownloadError.invalidManifest }
        }

        static func isAllowedURL(_ url: URL) -> Bool {
            guard url.scheme == "https", url.user == nil, url.password == nil,
                  url.port == nil || url.port == 443 else { return false }
            switch url.host {
            case "github.com": return url.path.hasPrefix("/rsyncOSX/AI-models/releases/download/")
            case "raw.githubusercontent.com": return url.path.hasPrefix("/rsyncOSX/AI-models/")
            default: return false
            }
        }

        /// Hosts a download may be redirected to. GitHub serves release assets
        /// from its own CDN (`*.githubusercontent.com`); anything else is refused
        /// even though the SHA-256 check would also reject a tampered file.
        static func isAllowedRedirect(_ url: URL) -> Bool {
            guard url.scheme == "https", url.user == nil, url.password == nil,
                  url.port == nil || url.port == 443,
                  let host = url.host?.lowercased() else { return false }
            return host == "github.com" || host.hasSuffix(".githubusercontent.com")
        }
    }

    func model(for id: CLIPModelDownloadID) throws -> Model {
        guard schemaVersion == 1,
              models.filter({ $0.id == id }).count == 1,
              let model = models.first(where: { $0.id == id }),
              !model.files.isEmpty,
              Set(model.files.map(\.path)).count == model.files.count
        else { throw GitHubAIModelDownloadError.invalidManifest }
        for file in model.files {
            try file.validate()
        }
        // A file cannot also be the parent directory of another file.
        let paths = Set(model.files.map(\.path))
        for file in model.files {
            var components = file.path.split(separator: "/")
            while components.count > 1 {
                components.removeLast()
                guard !paths.contains(components.joined(separator: "/")) else {
                    throw GitHubAIModelDownloadError.invalidManifest
                }
            }
        }
        return model
    }
}

nonisolated enum GitHubAIModelDownloadError: Error, LocalizedError {
    case manifestPending
    case invalidManifest
    case httpStatus(Int)
    case checksumMismatch(String)

    var errorDescription: String? {
        switch self {
        case .manifestPending:
            "AI model downloads are not published yet. Create rsyncOSX/AI-models and publish manifest.json on its main branch."

        case .invalidManifest:
            "The GitHub AI model manifest is invalid or unsupported."

        case let .httpStatus(status):
            "GitHub model download failed (HTTP \(status))."

        case let .checksumMismatch(path):
            "The downloaded model file failed size or SHA-256 verification: \(path)."
        }
    }
}

actor GitHubCLIPModelDownloadService: CLIPModelDownloadServicing {
    static let manifestURL = URL(string: "https://raw.githubusercontent.com/rsyncOSX/AI-models/main/manifest.json")!
    private let root: URL
    private let session: URLSession
    private let manifestURL: URL
    private let isEnabled: Bool
    /// How long a fetched manifest answers status checks. Downloads always fetch afresh.
    private let manifestLifetime: Duration
    private var cachedManifest: (result: Result<GitHubAIModelManifest, any Error>, fetchedAt: ContinuousClock.Instant)?
    private var manifestFetch: Task<GitHubAIModelManifest, any Error>?

    init(
        root: URL = URL.applicationSupportDirectory.appending(path: "RawBrowse/AI-models", directoryHint: .isDirectory),
        session: URLSession = .shared,
        manifestURL: URL = GitHubCLIPModelDownloadService.manifestURL,
        isEnabled: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
        manifestLifetime: Duration = .seconds(60),
    ) {
        self.root = root
        self.session = session
        self.manifestURL = manifestURL
        self.isEnabled = isEnabled
        self.manifestLifetime = manifestLifetime
    }

    func state(for descriptor: CLIPModelDownloadDescriptor) async -> CLIPModelDownloadState {
        let directory = installedDirectory(for: descriptor)
        if FileManager.default.fileExists(atPath: directory.appending(path: ".rawbrowse-installed.json").path) {
            return .installed(location: directory)
        }
        guard isEnabled else { return .notConfigured }
        do {
            // One manifest answers the status of every model in a refresh.
            _ = try await manifest(maxAge: manifestLifetime).model(for: descriptor.id)
            return .ready
        } catch {
            return .failed(message: error.localizedDescription)
        }
    }

    func download(
        _ descriptor: CLIPModelDownloadDescriptor,
        progress: @escaping @MainActor @Sendable (Double) -> Void,
    ) async throws -> URL {
        guard isEnabled else { throw CLIPModelDownloadError.serviceNotConfigured }
        let model = try await manifest(maxAge: nil).model(for: descriptor.id)
        let staging = root.appending(path: ".staging-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let total = model.files.reduce(0.0) { $0 + Double($1.byteCount) }
        var completed = 0.0
        for file in model.files {
            try Task.checkCancellation()
            let delegate = GitHubModelDownloadProgress(completed: completed, total: total, progress: progress)
            let (temporary, response) = try await delegate.download(from: file.url, session: session)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try Self.checkResponse(response, isManifest: false)
            try Task.checkCancellation()
            try Self.verify(temporary, file: file)
            let destination = staging.appending(path: file.path)
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: temporary, to: destination)
            completed += Double(file.byteCount)
            await progress(completed / total)
        }
        try Task.checkCancellation()
        try JSONEncoder().encode(model).write(to: staging.appending(path: ".rawbrowse-installed.json"), options: .atomic)
        let destination = installedDirectory(for: descriptor)
        // Existing models stay usable while files download. Installation is a same-volume rename.
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
        } else {
            do {
                try FileManager.default.moveItem(at: staging, to: destination)
            } catch CocoaError.fileWriteFileExists {
                // Another download of this model installed first while this one
                // was suspended; replace it with these verified files.
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
            }
        }
        return destination
    }

    func remove(_ descriptor: CLIPModelDownloadDescriptor) throws {
        try Task.checkCancellation()
        let directory = installedDirectory(for: descriptor)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private func installedDirectory(for descriptor: CLIPModelDownloadDescriptor) -> URL {
        root.appending(path: descriptor.id.rawValue, directoryHint: .isDirectory)
    }

    /// The manifest, from the cache when it is younger than `maxAge` (nil: always
    /// fetch). Concurrent callers share one request.
    private func manifest(maxAge: Duration?) async throws -> GitHubAIModelManifest {
        if let maxAge, let cachedManifest, cachedManifest.fetchedAt.duration(to: .now) < maxAge {
            return try cachedManifest.result.get()
        }
        if let manifestFetch {
            return try await manifestFetch.value
        }
        let session = session
        let manifestURL = manifestURL
        let fetch = Task { try await Self.fetchManifest(from: manifestURL, session: session) }
        manifestFetch = fetch
        let result = await fetch.result
        manifestFetch = nil
        cachedManifest = (result, .now)
        return try result.get()
    }

    private static func fetchManifest(from url: URL, session: URLSession) async throws -> GitHubAIModelManifest {
        let (data, response) = try await session.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        // URLSession follows redirects; only accept a manifest served by GitHub.
        guard let finalURL = response.url, GitHubAIModelManifest.File.isAllowedRedirect(finalURL) else {
            throw GitHubAIModelDownloadError.invalidManifest
        }
        try checkResponse(response)
        return try JSONDecoder().decode(GitHubAIModelManifest.self, from: data)
    }

    private static func checkResponse(_ response: URLResponse, isManifest: Bool = true) throws {
        guard let http = response as? HTTPURLResponse else { throw GitHubAIModelDownloadError.invalidManifest }
        if http.statusCode == 404, isManifest {
            throw GitHubAIModelDownloadError.manifestPending
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw GitHubAIModelDownloadError.httpStatus(http.statusCode)
        }
    }

    static func verify(_ url: URL, file: GitHubAIModelManifest.File) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        var count: Int64 = 0
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            count += Int64(chunk.count)
            hash.update(data: chunk)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard count == file.byteCount, digest == file.sha256 else {
            throw GitHubAIModelDownloadError.checksumMismatch(file.path)
        }
    }
}

/// One delegate per file; the mutex protects continuation completion across cancellation and callbacks.
final nonisolated class GitHubModelDownloadProgress: NSObject, URLSessionDownloadDelegate, Sendable {
    let completed: Double
    let total: Double
    let progress: @MainActor @Sendable (Double) -> Void

    init(completed: Double, total: Double, progress: @escaping @MainActor @Sendable (Double) -> Void) {
        self.completed = completed
        self.total = total
        self.progress = progress
    }

    private let continuation = Mutex<CheckedContinuation<(URL, URLResponse), any Error>?>(nil)

    /// A delegate-driven session delivers byte callbacks; async and completion-handler downloads do not.
    func download(from url: URL, session: URLSession) async throws -> (URL, URLResponse) {
        let downloadSession = URLSession(configuration: session.configuration, delegate: self, delegateQueue: nil)
        defer { downloadSession.invalidateAndCancel() }
        let task = downloadSession.downloadTask(with: url)
        let cancellation = Mutex<(task: URLSessionDownloadTask?, cancelled: Bool)>((nil, false))
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.continuation.withLock { $0 = continuation }
                cancellation.withLock { state in
                    // Cancellation must not complete the task before its continuation is installed.
                    state.task = task
                    task.resume()
                    if state.cancelled {
                        task.cancel()
                    }
                }
            }
        } onCancel: {
            cancellation.withLock { state in
                state.cancelled = true
                state.task?.cancel()
            }
        }
    }

    /// Follow redirects only to GitHub hosts. Refusing one leaves the 3xx
    /// response as the result, which the service reports as an HTTP error.
    func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void)
    {
        let allowed = request.url.map(GitHubAIModelManifest.File.isAllowedRedirect) ?? false
        completionHandler(allowed ? request : nil)
    }

    private func finish(_ result: Result<(URL, URLResponse), any Error>) {
        let pending = continuation.withLock { continuation in
            let pending = continuation
            continuation = nil
            return pending
        }
        pending?.resume(with: result)
    }

    func urlSession(_: URLSession, downloadTask _: URLSessionDownloadTask,
                    didWriteData _: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite _: Int64)
    {
        let value = min(1, (completed + Double(totalBytesWritten)) / total)
        Task { @MainActor [progress] in progress(value) }
    }

    func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let response = downloadTask.response else {
            finish(.failure(URLError(.badServerResponse)))
            return
        }
        // URLSession removes its temporary file when this callback returns.
        let preserved = URL.temporaryDirectory.appending(path: "rawbrowse-model-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: preserved)
            finish(.success((preserved, response)))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error {
            if (error as? URLError)?.code == .cancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(error))
            }
        } else {
            // Successful downloads already resumed in didFinishDownloadingTo.
            finish(.failure(URLError(.badServerResponse)))
        }
    }
}

actor CLIPModelDownloadCoordinator {
    private let catalog: CLIPModelDownloadCatalog
    private let service: any CLIPModelDownloadServicing
    private let acceptanceStore: any RawBrowseAIModelLicenceAcceptanceStoring

    init(
        catalog: CLIPModelDownloadCatalog = .production,
        service: any CLIPModelDownloadServicing = GitHubCLIPModelDownloadService(),
        acceptanceStore: any RawBrowseAIModelLicenceAcceptanceStoring = RawBrowseAIModelLicenceAcceptanceFileStore(
            fileURL: URL.applicationSupportDirectory.appending(path: "RawBrowse/model-licence-acceptances.json"),
        ),
    ) {
        self.catalog = catalog
        self.service = service
        self.acceptanceStore = acceptanceStore
    }

    func snapshot() async -> CLIPModelDownloadsSnapshot {
        var states: [
            CLIPModelDownloadID: CLIPModelDownloadState
        ] = [:]
        var locations: [CLIPModelDownloadID: URL] = [:]

        for descriptor in catalog.models {
            if case let .blocked(reason) = descriptor.releaseReadiness {
                states[descriptor.id] = .unavailable(reason: reason)
                continue
            }

            let serviceState = await service.state(for: descriptor)
            if let location = serviceState.installedLocation {
                states[descriptor.id] = serviceState
                locations[descriptor.id] = location
                continue
            }

            if descriptor.licence.requiresExplicitAcceptance {
                do {
                    if try await acceptanceStore.acceptance(
                        for: descriptor,
                    ) != nil {
                        states[descriptor.id] = serviceState
                    } else {
                        states[descriptor.id] = .licenceRequired
                    }
                } catch {
                    states[descriptor.id] = .failed(
                        message: error.localizedDescription,
                    )
                }
            } else {
                states[descriptor.id] = serviceState
            }
        }

        return CLIPModelDownloadsSnapshot(
            states: states,
            managedModelLocations: locations,
        )
    }

    func acceptLicence(
        for id: CLIPModelDownloadID,
        rawCullBrowseVersion: String,
    ) async throws {
        let descriptor = try requiredDescriptor(for: id)
        guard descriptor.releaseReadiness.isReady else {
            throw CLIPModelDownloadError.releaseBlocked(
                descriptor.displayName,
            )
        }
        guard descriptor.licence.textSHA256 != nil else {
            throw CLIPModelDownloadError.missingVerifiedLicenceText(
                descriptor.displayName,
            )
        }
        try await acceptanceStore.recordAcceptance(
            for: descriptor,
            rawCullBrowseVersion: rawCullBrowseVersion,
        )
    }

    func download(
        _ id: CLIPModelDownloadID,
        progress: @escaping @MainActor @Sendable (Double) -> Void,
    ) async throws -> URL {
        let descriptor = try requiredDescriptor(for: id)
        guard descriptor.releaseReadiness.isReady else {
            throw CLIPModelDownloadError.releaseBlocked(
                descriptor.displayName,
            )
        }
        if descriptor.licence.requiresExplicitAcceptance {
            guard try await acceptanceStore.acceptance(
                for: descriptor,
            ) != nil else {
                throw CLIPModelDownloadError.licenceAcceptanceRequired(
                    descriptor.displayName,
                )
            }
        }
        return try await service.download(descriptor, progress: progress)
    }

    func remove(
        _ id: CLIPModelDownloadID,
    ) async throws {
        let descriptor = try requiredDescriptor(for: id)
        try await service.remove(descriptor)
    }

    private func requiredDescriptor(
        for id: CLIPModelDownloadID,
    ) throws -> CLIPModelDownloadDescriptor {
        guard let descriptor = catalog.descriptor(for: id) else {
            throw CLIPModelDownloadError.assetPackNotFound(id.rawValue)
        }
        return descriptor
    }
}

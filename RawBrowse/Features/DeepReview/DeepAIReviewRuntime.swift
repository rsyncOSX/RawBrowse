import CoreAISAM3Backend
import CoreGraphics
import Foundation
import PhotoAIContracts
import PhotoAIStorage
import PhotoAIWorkflows

@MainActor
final class DeepAIReviewRuntime {
    private let memoryStore = SubjectMaskMemoryStore()
    private let diskStore: SubjectMaskDiskStore?
    private let inputMaxSide = 4320
    private let deepReviewMaximumPixelSize = 2048
    private var subjectMaskStores: [any SubjectMaskStoring]
    private var subjectMaskRepository: SubjectMaskRepository
    private var subjectMaskSelector: SubjectMaskSelector
    private var activeModelIdentity: ModelIdentity?
    private var outlineMeasurer: SubjectOutlineMeasurer?
    /// The SAM 3 outline finder, shared with the soft-frame check. Nil without the model.
    private(set) var outlineFinder: (any SubjectOutlineFinding)?

    /// Identifies the installed model, so saved results from another one are not reused.
    var outlineModelIdentity: String? {
        outlineFinder == nil ? nil : activeModelIdentity?.artifactIdentifier
    }

    init() {
        let maskDirectory = Self.defaultMaskDirectory()
        let diskStore = try? SubjectMaskDiskStore(cacheDirectory: maskDirectory)
        self.diskStore = diskStore
        self.subjectMaskStores = [memoryStore] + (diskStore.map { [$0] } ?? [])
        let provider = UnavailableSegmentationProvider()
        let configuration = SubjectMaskRepositoryConfiguration(
            defaultPrompt: .subject,
            modelIdentity: provider.modelIdentity,
            inputMaxSide: inputMaxSide,
        )
        let repository = SubjectMaskRepository(
            configuration: configuration,
            stores: subjectMaskStores,
        )
        self.subjectMaskRepository = repository
        let segmentation = SegmentationService(
            provider: provider,
            stores: subjectMaskStores,
            maxSide: inputMaxSide,
        )
        self.subjectMaskSelector = SubjectMaskSelector(
            repository: repository,
            segmentationService: segmentation,
        )
    }

    func activateSAM3(
        at url: URL?,
        controller: DeepAIReviewController,
    ) async -> RawBrowseAICapabilityStatus {
        guard let url else {
            let availability = RawBrowseAICapabilityStatus.missing(
                expectedLocations: [Self.defaultSAM3Directory()],
            )
            installUnavailable(
                controller: controller,
                availability: availability,
            )
            return availability
        }

        let standardizedURL = url.standardizedFileURL
        let load = await Self.loadSAM3(at: standardizedURL)
        // A newer activation cancels this one while it loads. Installing now
        // could replace the newer model with this older one.
        guard !Task.isCancelled else {
            return .checking(expectedLocations: [standardizedURL])
        }
        switch load {
        case let .loaded(provider, location):
            let availability = RawBrowseAICapabilityStatus.available(location: location)
            install(
                provider: provider,
                controller: controller,
                availability: availability,
            )
            return availability

        case let .failedToLoad(reason):
            let availability = RawBrowseAICapabilityStatus.invalid(
                location: standardizedURL,
                reason: reason,
            )
            installUnavailable(
                controller: controller,
                availability: availability,
            )
            return availability

        case .missing:
            let availability = RawBrowseAICapabilityStatus.missing(
                expectedLocations: [standardizedURL],
            )
            installUnavailable(
                controller: controller,
                availability: availability,
            )
            return availability

        case let .invalid(url, reason):
            let availability = RawBrowseAICapabilityStatus.invalid(location: url, reason: reason)
            installUnavailable(
                controller: controller,
                availability: availability,
            )
            return availability
        }
    }

    private nonisolated enum SAM3Load: Sendable {
        case loaded(CoreAISAM3Provider, location: URL)
        case failedToLoad(reason: String)
        case missing
        case invalid(location: URL, reason: String)
    }

    /// Validates and loads the SAM3 bundle off the main actor. Validation
    /// SHA-256-hashes every file in the bundle and loading builds the model;
    /// together they blocked the main thread for about 1.7 s at launch.
    @concurrent
    private nonisolated static func loadSAM3(at url: URL) async -> SAM3Load {
        switch CoreAISAM3Provider.factory.capability(in: [url]) {
        case let .available(resource):
            do {
                let provider = try CoreAISAM3Provider.factory.makeProvider(from: resource)
                return .loaded(provider, location: resource.bundleURL)
            } catch {
                return .failedToLoad(reason: String(describing: error))
            }

        case .missing:
            return .missing

        case let .invalid(url, reason):
            return .invalid(location: url, reason: reason)
        }
    }

    private func install(
        provider: any SubjectSegmenting,
        controller: DeepAIReviewController,
        availability: RawBrowseAICapabilityStatus,
    ) {
        if activeModelIdentity != provider.modelIdentity {
            activeModelIdentity = provider.modelIdentity
            let configuration = SubjectMaskRepositoryConfiguration(
                defaultPrompt: .subject,
                modelIdentity: provider.modelIdentity,
                inputMaxSide: inputMaxSide,
            )
            let repository = SubjectMaskRepository(
                configuration: configuration,
                stores: subjectMaskStores,
            )
            let segmentation = SegmentationService(
                provider: provider,
                stores: subjectMaskStores,
                maxSide: inputMaxSide,
            )
            outlineFinder = Self.makeOutlineFinder(provider: provider)
            outlineMeasurer = outlineFinder.map { SubjectOutlineMeasurer(finder: $0) }
            subjectMaskRepository = repository
            subjectMaskSelector = SubjectMaskSelector(
                repository: repository,
                segmentationService: segmentation,
            )
        }

        controller.install(
            service: RawBrowseDeepAIReviewPipeline(
                selector: subjectMaskSelector,
                maximumPixelSize: min(inputMaxSide, deepReviewMaximumPixelSize),
                outlineMeasurer: outlineMeasurer,
            ),
            maskLoader: diskStore.map {
                DeepAIReviewDiskMaskLoader(
                    repository: subjectMaskRepository,
                    diskStore: $0,
                )
            },
            availability: availability,
        )
    }

    private static func makeOutlineFinder(provider: any SubjectSegmenting) -> (any SubjectOutlineFinding)? {
        guard let provider = provider as? any ObjectInstanceSegmenting,
              let service = try? ObjectSegmentationService(
                  provider: provider, maxSide: SubjectOutlineDetail.outlineImageSize, maximumInstanceCount: 4,
              )
        else { return nil }
        return SAM3SubjectOutlineFinder(service: service)
    }

    private func installUnavailable(
        controller: DeepAIReviewController,
        availability: RawBrowseAICapabilityStatus,
    ) {
        let provider = UnavailableSegmentationProvider()
        let repository = SubjectMaskRepository(
            configuration: SubjectMaskRepositoryConfiguration(defaultPrompt: .subject,
                                                              modelIdentity: provider.modelIdentity, inputMaxSide: inputMaxSide), stores: subjectMaskStores,
        )
        subjectMaskRepository = repository
        subjectMaskSelector = SubjectMaskSelector(repository: repository,
                                                  segmentationService: SegmentationService(provider: provider, stores: subjectMaskStores, maxSide: inputMaxSide))
        activeModelIdentity = nil
        outlineMeasurer = nil
        outlineFinder = nil
        controller.install(
            service: nil,
            maskLoader: nil,
            availability: availability,
        )
    }

    private static func defaultSAM3Directory() -> URL {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
        )[0]
            .appendingPathComponent("RawBrowse", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent("SAM3", isDirectory: true)
    }

    private static func defaultMaskDirectory() -> URL {
        FileManager.default.urls(
            for: .cachesDirectory,
            in: .userDomainMask,
        )[0]
            .appendingPathComponent("RawBrowse", isDirectory: true)
            // Earlier builds decoded the full RAW preview despite requesting a
            // bounded analysis image, so their cached masks can be tens of
            // megapixels. Use a new cache generation rather than loading those
            // oversized artifacts into the subject-outline UI.
            .appendingPathComponent("SubjectMasks-v2", isDirectory: true)
    }
}

private struct UnavailableSegmentationProvider: SubjectSegmenting {
    let modelIdentity = ModelIdentity(
        family: "sam3",
        name: "unavailable",
        assetName: "",
        cacheIdentifier: "coreai-sam3-local",
    )

    func segment(_: SubjectSegmentationRequest) async throws -> SubjectSegmentationResult {
        throw SubjectSegmentationError.providerFailure(
            "The selected segmentation model resources are not installed.",
        )
    }
}

nonisolated struct DeepAIReviewDiskMaskLoader: DeepAIReviewMaskLoading, Sendable {
    let repository: SubjectMaskRepository
    let diskStore: SubjectMaskDiskStore

    func mask(
        for source: AIImageSource,
        prompt: SubjectSegmentationPrompt,
    ) async -> CGImage? {
        let key = await repository.storageKey(for: source, prompt: prompt)
        return await diskStore.load(for: key)?.mask
    }
}

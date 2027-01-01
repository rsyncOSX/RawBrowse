import CoreGraphics
import Foundation
import Observation
import OSLog

/// The SAM 3 model as the soft-frame check sees it.
struct SoftFrameModelAccess {
    /// The outline finder, after any pending model check. Nil when the model can't be used.
    let finder: @MainActor () async -> (any SubjectOutlineFinding)?
    /// Identifies the installed model; changes with a new model pack. Nil while it can't be used.
    let identity: @MainActor () -> String?
    /// Replaced in tests.
    var loadImage: @Sendable (URL) async -> CGImage? = SubjectOutlineMeasurer.fullSizeImage
    /// The focus point in the upright photo, 0…1 from the top left. Replaced in tests.
    var focusPoint: @Sendable (URL) async -> CGPoint? = { url in
        await BrowserImageLoader.shared.metadata(for: url)?.focusPoint
            .map { CGPoint(x: $0.normalizedX, y: $0.normalizedY) }
    }
}

/// Ported from RawCull; keep the rules in step.
///
/// Measures every photo of the open folder inside the subject's outline, and its head,
/// and points out the possibly soft ones. No photo is rated, hidden or moved.
@Observable @MainActor
final class SoftFrameCheck {
    enum Phase: Equatable {
        case idle
        case preparing
        case measuring
        case cancelling
        case finished
        case cancelled
        case failed(String)
    }

    private nonisolated struct Result: Sendable, Equatable {
        /// Nil when the photo has no readable preview.
        let measurement: SubjectOutlineMeasurement?
        let signature: SoftFrameCache.Signature?
    }

    /// Stop when this many files in a row fail before any succeeds: then it's the model, not the photo.
    private static let failuresBeforeGivingUp = 3

    private(set) var phase: Phase = .idle
    /// Frames of the current run that have a result, including saved ones.
    private(set) var completedPhotos = 0
    private(set) var totalPhotos = 0
    /// Measured while checking; the first value is RawCull's for an M3 Pro.
    private(set) var secondsPerPhoto = 4.0
    /// The mark drawn in color on the thumbnails.
    var highlightedMark: SoftFrameMarkKind?

    /// The marks of every checked photo.
    private(set) var marks: [UUID: SoftFrameMarks] = [:]
    private(set) var frames: [UUID: SoftFrame] = [:]
    /// True when any photo has marks. Kept apart from `marks`, so the toolbar is not rebuilt for each measured photo.
    private(set) var hasMarks = false
    private(set) var folder: URL?
    private(set) var files: [SoftFrameFile] = []

    /// Why no run can start now, or nil.
    @ObservationIgnored var blockedReason: @MainActor () -> String? = { nil }

    @ObservationIgnored private var results: [UUID: Result] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var restoreTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let access: SoftFrameModelAccess
    @ObservationIgnored private let cache: SoftFrameCache

    init(access: SoftFrameModelAccess, cache: SoftFrameCache = SoftFrameCache()) {
        self.access = access
        self.cache = cache
    }

    var isRunning: Bool {
        switch phase {
        case .preparing, .measuring, .cancelling: true
        default: false
        }
    }

    /// Photos a run would have to measure.
    var photosToMeasure: Int {
        files.count { results[$0.id]?.measurement == nil }
    }

    /// Photos with a result, including unreadable ones.
    var checkedCount: Int {
        files.count { results[$0.id] != nil }
    }

    /// True when every photo in the folder is checked.
    var isComplete: Bool {
        !files.isEmpty && checkedCount == files.count
    }

    /// Checked photos with an animal but no clear head.
    var notJudgedCount: Int {
        frames.values.count { $0.label == .notJudged }
    }

    func count(of mark: SoftFrameMarkKind) -> Int {
        marks.values.count { $0.has(mark) }
    }

    /// The next possibly soft frame after `current` in `shown`, starting over at the end.
    func nextPossiblySoft(after current: UUID?, in shown: [UUID]) -> UUID? {
        let start = current.flatMap { shown.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        return (shown[start...] + shown[..<start]).first { marks[$0]?.isPossiblySoft == true }
    }

    // MARK: Folder

    /// Shows the saved results of `folder`. Another folder stops the run and drops everything.
    func open(_ folder: URL, files: [SoftFrameFile]) {
        if folder != self.folder {
            reset()
            self.folder = folder
        }
        self.files = files
        restore()
    }

    /// Drops everything about the folder.
    func reset() {
        generation &+= 1
        task?.cancel()
        task = nil
        restoreTask?.cancel()
        folder = nil
        files = []
        results = [:]
        completedPhotos = 0
        totalPhotos = 0
        phase = .idle
        publish()
    }

    /// Reads the saved measurements, and drops those whose photo or model has changed.
    /// Does nothing while the model hasn't been identified yet.
    @discardableResult
    func restore() -> Task<Void, Never>? {
        restoreTask?.cancel()
        guard !isRunning, folder != nil, let model = access.identity() else { return nil }
        let files = files, generation = generation, cache = cache
        let task = Task {
            let saved = await Self.saved(files: files, model: model, cache: cache)
            guard !Task.isCancelled, generation == self.generation, !isRunning, files == self.files else { return }
            results = saved
            publish()
        }
        restoreTask = task
        return task
    }

    @concurrent private nonisolated static func saved(
        files: [SoftFrameFile], model: String, cache: SoftFrameCache,
    ) async -> [UUID: Result] {
        var results: [UUID: Result] = [:]
        for file in files {
            guard let signature = SoftFrameCache.Signature(url: file.url, model: model),
                  let measurement = cache.load(for: file.url, signature: signature)
            else { continue }
            results[file.id] = Result(measurement: measurement, signature: signature)
        }
        return results
    }

    // MARK: Run

    /// Measures the photos that have no saved result.
    @discardableResult
    func start() -> Task<Void, Never>? {
        guard !isRunning, let folder, !files.isEmpty else { return nil }
        if let reason = blockedReason() {
            phase = .failed(reason)
            return nil
        }
        restoreTask?.cancel()
        phase = .preparing
        completedPhotos = 0
        totalPhotos = 0
        generation &+= 1
        let generation = generation, files = files
        let lease = CatalogAccess.shared.lease(for: folder)
        let task = Task {
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep], reason: "RawBrowse soft-frame check",
            )
            let outcome = await run(files, generation: generation)
            withExtendedLifetime(lease) {}
            ProcessInfo.processInfo.endActivity(activity)
            // A reset has already cleared the state.
            guard generation == self.generation else { return }
            self.task = nil
            phase = outcome
            publish()
            // The folder changed on disk during the run.
            if files != self.files {
                restore()
            }
        }
        self.task = task
        return task
    }

    /// Stops after the current photo. Photos already measured stay saved.
    func cancel() {
        guard isRunning, let task else { return }
        phase = .cancelling
        task.cancel()
    }

    func cancelAndWait() async {
        let task = task
        cancel()
        await task?.value
    }

    /// Returns the phase the run ended in.
    private func run(_ files: [SoftFrameFile], generation: Int) async -> Phase {
        let outlines = await access.finder()
        guard !Task.isCancelled, generation == self.generation else { return .cancelled }
        guard let outlines, let model = access.identity() else { return .failed(Self.missingModelMessage) }
        do {
            await Self.prune(cache)
            let saved = await Self.saved(files: files, model: model, cache: cache)
            try check(generation)
            results.merge(saved) { _, new in new }
            // An unreadable photo is tried again; it may have been a temporary problem.
            let pending = files.filter {
                results[$0.id]?.measurement == nil
                    || results[$0.id]?.signature != SoftFrameCache.Signature(url: $0.url, model: model)
            }
            for file in pending {
                results[file.id] = nil
            }
            totalPhotos = files.count
            completedPhotos = files.count - pending.count
            phase = .measuring
            publish()
            try await measure(pending, outlines: outlines, model: model, generation: generation)
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed(error.localizedDescription)
        }
        return .finished
    }

    /// Measures the files one at a time, because the model handles one image at a time.
    private func measure(
        _ pending: [SoftFrameFile], outlines: any SubjectOutlineFinding, model: String, generation: Int,
    ) async throws {
        var failures = 0, modelWorks = false
        // A model error on one photo gives a fallback measurement. It is saved only when the
        // model worked for other photos; otherwise the next run should try again.
        var fallbacks: [(url: URL, measurement: SubjectOutlineMeasurement, signature: SoftFrameCache.Signature)] = []
        for file in pending {
            try check(generation)
            let started = ContinuousClock.now
            let signature = SoftFrameCache.Signature(url: file.url, model: model)
            var measurement: SubjectOutlineMeasurement?
            var modelFailed = false
            if let image = await access.loadImage(file.url),
               let small = await SubjectOutlineDetail.outlineImage(from: image)
            {
                var animals: [CGImage] = []
                var head: CGImage?
                do {
                    animals = try await outlines.outlines(in: small, fileID: file.id, url: file.url)
                    head = try await outlines.head(in: small, fileID: file.id, url: file.url)
                    modelWorks = true
                } catch {
                    // SAM 3 can wrap a cancellation in its own error.
                    try check(generation)
                    modelFailed = true
                    failures += 1
                    Logger.process.warning(
                        "SoftFrameCheck: no outline for \(file.url.lastPathComponent, privacy: .private): \(error.localizedDescription, privacy: .public)",
                    )
                    if !modelWorks, failures >= min(Self.failuresBeforeGivingUp, pending.count) {
                        // No photo in this run got an answer from the model, so its results mean nothing.
                        for file in pending {
                            results[file.id] = nil
                        }
                        throw ModelFailure(reason: error.localizedDescription)
                    }
                }
                measurement = await SubjectOutlineMeasurement.measure(
                    image, outline: animals.first, otherOutlines: Array(animals.dropFirst()), head: head,
                    focusPoint: access.focusPoint(file.url), modelAnswered: !modelFailed,
                )
            }
            try check(generation)
            results[file.id] = Result(measurement: measurement, signature: signature)
            // Not saved when the file changed while it was measured.
            if let measurement, let signature, SoftFrameCache.Signature(url: file.url, model: model) == signature {
                if modelFailed {
                    fallbacks.append((file.url, measurement, signature))
                } else {
                    save(measurement, for: file.url, signature: signature)
                }
            }
            completedPhotos += 1
            let seconds = started.duration(to: .now) / .seconds(1)
            // Follows a slower or faster Mac within a few photos without jumping.
            secondsPerPhoto += (seconds - secondsPerPhoto) * 0.2
            publish()
        }
        for fallback in fallbacks {
            save(fallback.measurement, for: fallback.url, signature: fallback.signature)
        }
    }

    private struct ModelFailure: LocalizedError {
        let reason: String
        var errorDescription: String? {
            String(localized: "SAM 3 could not be used, so the frames were not checked. \(reason)")
        }
    }

    private func check(_ generation: Int) throws {
        try Task.checkCancellation()
        guard generation == self.generation else { throw CancellationError() }
    }

    @concurrent private nonisolated static func prune(_ cache: SoftFrameCache) async {
        cache.pruneExpiredRecords()
    }

    private func save(_ measurement: SubjectOutlineMeasurement, for url: URL, signature: SoftFrameCache.Signature) {
        do {
            try cache.save(measurement, for: url, signature: signature)
        } catch {
            Logger.process.warning("SoftFrameCheck: result not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Results

    /// Works out the labels of the photos measured so far.
    private func publish() {
        var frames: [UUID: SoftFrame] = [:]
        var marks: [UUID: SoftFrameMarks] = [:]
        for file in files {
            guard let measurement = results[file.id]?.measurement else { continue }
            let frame = SoftFrame(
                headScore: measurement.headScore, subjectIsMissing: measurement.subjectIsMissing,
                landing: measurement.landing,
            )
            frames[file.id] = frame
            marks[file.id] = SoftFrameMarks(
                isPossiblySoft: frame.label == .possiblySoft,
                hasNoSubject: frame.label == .noSubject,
                isFocusOffSubject: frame.landing == .offSubject,
            )
        }
        self.frames = frames
        self.marks = marks
        if hasMarks == marks.isEmpty {
            hasMarks = !marks.isEmpty
        }
    }

    private static let missingModelMessage = String(
        localized: "Checking for soft frames needs the SAM 3 model. Install it in Settings → AI.",
    )
}

import CoreGraphics
import Foundation
@testable import RawBrowse
import RawParserKit
import Testing

/// Ported from RawCull, with the bursts found by a stand-in instead of Vision.
@MainActor
struct SoftFrameCheckTests {
    private let folder: URL

    init() throws {
        folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("SoftFrameCheck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    @Test func `a checked burst points out the soft frame and leaves single photos alone`() async throws {
        let files = try makeFiles(["sharp", "soft", "sharp", "single"])
        let check = makeCheck(bursts: [Array(files.prefix(3))])
        await run(check, files)
        #expect(check.phase == .finished)
        #expect(check.isComplete)
        #expect(check.completedPhotos == 3)
        #expect(check.marks[files[1].id]?.isPossiblySoft == true)
        #expect(check.marks[files[0].id]?.isPossiblySoft == false)
        #expect(check.marks[files[3].id] == nil)
        #expect(check.frames[files[0].id]?.landing == .onSubject)
        #expect(check.summaries.map(\.title) == ["Burst 1 · 3 frames · 1 possibly soft"])
        #expect(check.count(of: .possiblySoft) == 1)
        #expect(check.count(of: .offSubject) == 0)
    }

    @Test func `a focus point beside the subject is marked`() async throws {
        let files = try makeFiles(["sharp", "sharp"])
        let check = makeCheck(bursts: [files], focusPoint: CGPoint(x: 0.95, y: 0.05))
        await run(check, files)
        #expect(check.count(of: .offSubject) == 2)
        #expect(check.frames[files[0].id]?.focus == "Focus landed off the subject")
    }

    @Test func `a burst that is soft throughout is marked by its heads`() async throws {
        let files = try makeFiles(["soft", "soft"])
        let check = makeCheck(bursts: [files], head: { _ in makeOutline() })
        await run(check, files)
        #expect(check.count(of: .possiblySoft) == 2)
        #expect(check.frames[files[0].id]?.evidence.contains("in the head") == true)
    }

    @Test func `a photo without an animal says so`() async throws {
        let files = try makeFiles(["sharp", "sharp"])
        let check = makeCheck(bursts: [files]) { $0 == files[0].url ? nil : makeOutline() }
        await run(check, files)
        #expect(files.map { check.marks[$0.id]?.hasNoSubject } == [true, false])
    }

    @Test func `the highlighted mark takes the thumbnail's one place`() {
        let marks = SoftFrameMarks(isPossiblySoft: true, isFocusOffSubject: true)
        #expect(marks.shownMark(highlighting: nil) == .possiblySoft)
        #expect(marks.shownMark(highlighting: .offSubject) == .offSubject)
        #expect(marks.shownMark(highlighting: .noSubject) == .possiblySoft)
        #expect(SoftFrameMarks().shownMark(highlighting: .offSubject) == nil)
    }

    @Test func `a new instance restores saved bursts and results without the model`() async throws {
        let files = try makeFiles(["sharp", "soft"])
        await run(makeCheck(bursts: [files]), files)

        // A new scan gives the same photos new identifiers.
        let reloaded = files.map { SoftFrameFile(id: UUID(), url: $0.url) }
        let restored = makeCheck(bursts: []) { _ in throw CocoaError(.featureUnsupported) }
        restored.open(folder, files: reloaded)
        await restored.restore()?.value
        #expect(restored.isComplete)
        #expect(restored.marks[reloaded[1].id]?.isPossiblySoft == true)
    }

    @Test func `a changed photo or model makes results stale`() async throws {
        let files = try makeFiles(["sharp", "soft"])
        let check = makeCheck(bursts: [files])
        await run(check, files)

        let newModel = makeCheck(bursts: [files], model: "sam3-b")
        newModel.open(folder, files: files)
        await newModel.restore()?.value
        #expect(newModel.marks.isEmpty)
        #expect(!newModel.isComplete)

        try Data("changed".utf8).write(to: files[0].url)
        await check.restore()?.value
        #expect(check.marks.isEmpty, "A result on screen goes away when its photo changes")
        #expect(!check.isComplete)
    }

    @Test func `cancelling keeps finished bursts and the next run measures only the rest`() async throws {
        let first = try makeFiles(["sharp", "soft"]), second = try makeFiles(["sharp", "soft"])
        let measured = Recorder()
        // Holds the first run in the second burst until it is cancelled.
        let check = makeCheck(bursts: [first, second]) { url in
            measured.add(url)
            if url == second[1].url, measured.count(url) == 1 {
                try await Task.sleep(for: .seconds(60))
            }
            return makeOutline()
        }
        check.open(folder, files: first + second)
        let task = check.start()
        while measured.count(second[1].url) == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        check.cancel()
        await task?.value
        #expect(check.phase == .cancelled)
        #expect(check.summaries.map(\.isChecked) == [true, false])
        #expect(check.marks[second[0].id] == nil, "A half-measured burst has no labels")

        await check.start()?.value
        #expect(check.phase == .finished)
        #expect(check.isComplete)
        #expect((first + second).map { measured.count($0.url) } == [1, 1, 1, 2])
    }

    @Test func `a model that always fails gives no results`() async throws {
        let files = try makeFiles(["sharp", "soft"])
        let check = makeCheck(bursts: [files]) { _ in throw CocoaError(.featureUnsupported) }
        await run(check, files)
        expectFailure(check, containing: "SAM 3 could not be used")
        #expect(check.marks.isEmpty)
    }

    @Test func `opening another folder stops the run and drops its results`() async throws {
        let files = try makeFiles(["sharp", "soft"])
        let check = makeCheck(bursts: [files]) { _ in
            try await Task.sleep(for: .seconds(60))
            return nil
        }
        check.open(folder, files: files)
        let task = check.start()
        while check.phase != .measuring {
            try await Task.sleep(for: .milliseconds(5))
        }
        check.open(folder.appendingPathComponent("other"), files: [])
        await task?.value
        #expect(check.phase == .idle)
        #expect(check.bursts.isEmpty && check.marks.isEmpty)
    }

    @Test func `a check that is blocked says why`() throws {
        let files = try makeFiles(["sharp", "soft"])
        let check = makeCheck(bursts: [files])
        check.blockedReason = { "Available when indexing finishes." }
        check.open(folder, files: files)
        #expect(check.start() == nil)
        expectFailure(check, containing: "indexing")
    }

    @Test func `next possibly soft goes forward and starts over`() async throws {
        let files = try makeFiles(["soft", "sharp", "soft", "sharp"])
        let check = makeCheck(bursts: [files])
        await run(check, files)
        let ids = files.map(\.id)
        #expect(check.nextPossiblySoft(after: nil, in: ids) == ids[0])
        #expect(check.nextPossiblySoft(after: ids[0], in: ids) == ids[2])
        #expect(check.nextPossiblySoft(after: ids[3], in: ids) == ids[0])
    }

    @Test func `grid sections follow the bursts and arrows move by row`() {
        let files = (0 ..< 7).map { BrowserFileItem(url: URL(fileURLWithPath: "/tmp/\($0).arw")) }
        // Frames 0–4 are one burst, 5 and 6 are single photos.
        let burst = Set(files.prefix(5).map(\.id))
        let sections = SoftFrameGridSection.sections(files) { burst.contains($0) ? 0 : nil }
        #expect(sections.map(\.files.count) == [5, 2])
        #expect(sections.map(\.burst) == [0, nil])
        func move(_ index: Int, _ rows: Int) -> String? {
            SoftFrameGridSection.neighbor(of: files[index].id, rows: rows, columns: 3, in: sections)?.name
        }
        #expect(move(0, 1) == "3.arw")
        #expect(move(2, 1) == "4.arw", "The shorter row keeps the last column")
        #expect(move(4, 1) == "6.arw")
        #expect(move(5, -1) == "3.arw")
        #expect(move(0, -1) == nil)
    }

    @Test func `focus points are turned upright`() {
        let point = CGPoint(x: 0.2, y: 0.3)
        #expect(FocusPointOrientation.oriented(point, orientation: 1) == point)
        #expect(FocusPointOrientation.oriented(point, orientation: 6) == CGPoint(x: 0.7, y: 0.2))
        #expect(FocusPointOrientation.oriented(point, orientation: 8) == CGPoint(x: 0.3, y: 0.8))

        let recorded = RawImageMetadata(
            camera: "Camera", lens: nil, exposure: nil, aperture: nil, focalLength: nil, iso: nil, capturedAt: nil,
            dimensions: nil, focusPoint: RawFocusPoint(normalizedX: 0.2, normalizedY: 0.3),
        )
        let upright = FocusPointOrientation.upright(recorded, orientation: 6)
        #expect(upright.focusPoint == RawFocusPoint(normalizedX: 0.7, normalizedY: 0.2))
        #expect(upright.camera == "Camera")
    }

    @Test(arguments: [
        (CGPoint(x: 0.5, y: 0.6), FocusLanding.onSubject),
        (CGPoint(x: 0.9, y: 0.1), FocusLanding.offSubject),
        (CGPoint(x: 1.0 / 3, y: 0.6), FocusLanding.unclear),
        (CGPoint(x: 0.5, y: 0.5), FocusLanding.noFocusPoint),
    ])
    func `the focus point is placed against the outline`(point: CGPoint, expected: FocusLanding) throws {
        let mask = try #require(makeOutline())
        #expect(FocusLanding(focusPoint: point, masks: [mask]) == expected)
    }

    // MARK: Support

    private func makeCheck(
        bursts: [[SoftFrameFile]], model: String = "sam3-a", focusPoint: CGPoint = CGPoint(x: 0.4, y: 0.4),
        outline: @escaping @Sendable (URL) async throws -> CGImage? = { _ in makeOutline() },
        head: @escaping @Sendable (URL) -> CGImage? = { _ in nil },
    ) -> SoftFrameCheck {
        let finder = FakeOutlines(result: outline, headResult: head)
        let access = SoftFrameModelAccess(finder: { finder }, identity: { model }, loadImage: { url in
            makeImage(stripe: url.lastPathComponent.hasPrefix("soft") ? 24 : 2)
        })
        return SoftFrameCheck(
            access: access,
            finder: FakeBursts(bursts: bursts.map { $0.map(\.url) }, point: focusPoint),
            cache: SoftFrameCache(directory: folder.appendingPathComponent("cache")),
        )
    }

    private func makeFiles(_ kinds: [String]) throws -> [SoftFrameFile] {
        try kinds.map { kind in
            let url = folder.appendingPathComponent("\(kind)-\(UUID().uuidString).arw")
            try Data(kind.utf8).write(to: url)
            return SoftFrameFile(id: UUID(), url: url)
        }
    }

    private func run(_ check: SoftFrameCheck, _ files: [SoftFrameFile]) async {
        check.open(folder, files: files)
        await check.start()?.value
    }

    private func expectFailure(_ check: SoftFrameCheck, containing text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        guard case let .failed(message) = check.phase else {
            Issue.record("Expected a failure, got \(check.phase)", sourceLocation: sourceLocation)
            return
        }
        #expect(message.contains(text), sourceLocation: sourceLocation)
    }
}

private nonisolated struct FakeBursts: SoftFrameBurstFinding {
    let bursts: [[URL]]
    let point: CGPoint

    func bursts(in files: [SoftFrameFile], progress: nonisolated(nonsending) @escaping @Sendable (Int) async -> Void) async throws -> [[UUID]] {
        await progress(files.count)
        return bursts.map { urls in urls.compactMap { url in files.first { $0.url == url }?.id } }
    }

    func focusPoint(for _: URL) async -> CGPoint? {
        point
    }
}

private nonisolated struct FakeOutlines: SubjectOutlineFinding {
    let result: @Sendable (URL) async throws -> CGImage?
    let headResult: @Sendable (URL) -> CGImage?

    func outline(in _: CGImage, fileID _: UUID, url: URL) async throws -> CGImage? {
        try await result(url)
    }

    func head(in _: CGImage, fileID _: UUID, url: URL) async throws -> CGImage? {
        headResult(url)
    }
}

/// Counts how often each photo was seen.
private final nonisolated class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [URL: Int] = [:]

    func add(_ url: URL) {
        lock.withLock { counts[url, default: 0] += 1 }
    }

    func count(_ url: URL) -> Int {
        lock.withLock { counts[url] ?? 0 }
    }
}

private nonisolated func makeOutline() -> CGImage? {
    draw { context in
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 200, y: 50, width: 200, height: 250))
    }
}

/// Smooth gray stripes; a narrow stripe means fine detail.
private nonisolated func makeImage(stripe: Int) -> CGImage? {
    draw { context in
        for x in 0 ..< 600 {
            context.setFillColor(gray: 0.5 + 0.4 * CGFloat(sin(Double(x) * .pi / Double(stripe * 2))), alpha: 1)
            context.fill(CGRect(x: x, y: 0, width: 1, height: 450))
        }
    }
}

private nonisolated func draw(_ body: (CGContext) -> Void) -> CGImage? {
    guard let context = CGContext(
        data: nil, width: 600, height: 450, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue,
    ) else { return nil }
    body(context)
    return context.makeImage()
}

import CoreGraphics
import Foundation
@testable import RawBrowse
import RawParserKit
import Testing

/// Ported from RawCull, without its bursts.
@MainActor
struct SoftFrameCheckTests {
    private let folder: URL

    init() throws {
        folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("SoftFrameCheck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    @Test func `every photo is checked and a soft head is pointed out`() async throws {
        let files = try makeFiles(["sharp", "soft", "sharp"])
        let check = makeCheck(head: { _ in makeOutline() })
        await run(check, files)
        #expect(check.phase == .finished)
        #expect(check.isComplete)
        #expect(check.completedPhotos == 3)
        #expect(files.map { check.marks[$0.id]?.isPossiblySoft } == [false, true, false])
        #expect(check.frames[files[0].id]?.landing == .onSubject)
        #expect(check.count(of: .possiblySoft) == 1)
        #expect(check.count(of: .offSubject) == 0)
    }

    @Test func `a photo without a clear head is not judged`() async throws {
        let files = try makeFiles(["soft"])
        let check = makeCheck()
        await run(check, files)
        #expect(check.count(of: .possiblySoft) == 0)
        #expect(check.notJudgedCount == 1)
        #expect(check.frames[files[0].id]?.label == .notJudged)
    }

    @Test func `a focus point beside the subject is marked`() async throws {
        let files = try makeFiles(["sharp", "sharp"])
        let check = makeCheck(focusPoint: CGPoint(x: 0.95, y: 0.05))
        await run(check, files)
        #expect(check.count(of: .offSubject) == 2)
        #expect(check.frames[files[0].id]?.focus == "Focus landed off the subject")
    }

    @Test func `a photo without an animal says so`() async throws {
        let files = try makeFiles(["sharp", "sharp"])
        let check = makeCheck { $0 == files[0].url ? nil : makeOutline() }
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

    @Test func `a new instance restores saved results without the model`() async throws {
        let files = try makeFiles(["sharp", "soft"])
        await run(makeCheck(head: { _ in makeOutline() }), files)

        // A new scan gives the same photos new identifiers.
        let reloaded = files.map { SoftFrameFile(id: UUID(), url: $0.url) }
        let restored = makeCheck { _ in throw CocoaError(.featureUnsupported) }
        restored.open(folder, files: reloaded)
        await restored.restore()?.value
        #expect(restored.isComplete)
        #expect(restored.marks[reloaded[1].id]?.isPossiblySoft == true)
    }

    @Test func `a changed photo or model makes results stale`() async throws {
        let files = try makeFiles(["sharp", "soft"])
        let check = makeCheck()
        await run(check, files)

        let newModel = makeCheck(model: "sam3-b")
        newModel.open(folder, files: files)
        await newModel.restore()?.value
        #expect(newModel.marks.isEmpty)
        #expect(!newModel.isComplete)

        try Data("changed".utf8).write(to: files[0].url)
        await check.restore()?.value
        #expect(check.marks[files[0].id] == nil, "A result on screen goes away when its photo changes")
        #expect(check.marks[files[1].id] != nil)
        #expect(!check.isComplete)
    }

    @Test func `cancelling keeps measured photos and the next run measures only the rest`() async throws {
        let files = try makeFiles(["sharp", "soft", "sharp"])
        let measured = Recorder()
        // Holds the first run on the last photo until it is cancelled.
        let check = makeCheck { url in
            measured.add(url)
            if url == files[2].url, measured.count(url) == 1 {
                try await Task.sleep(for: .seconds(60))
            }
            return makeOutline()
        }
        check.open(folder, files: files)
        let task = check.start()
        while measured.count(files[2].url) == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        check.cancel()
        await task?.value
        #expect(check.phase == .cancelled)
        #expect(check.checkedCount == 2)
        #expect(check.marks[files[2].id] == nil)

        await check.start()?.value
        #expect(check.phase == .finished)
        #expect(check.isComplete)
        #expect(files.map { measured.count($0.url) } == [1, 1, 2])
    }

    @Test func `a model that always fails gives no results`() async throws {
        let files = try makeFiles(["sharp", "soft"])
        let check = makeCheck { _ in throw CocoaError(.featureUnsupported) }
        await run(check, files)
        expectFailure(check, containing: "SAM 3 could not be used")
        #expect(check.marks.isEmpty)
    }

    @Test func `opening another folder stops the run and drops its results`() async throws {
        let files = try makeFiles(["sharp", "soft"])
        let check = makeCheck { _ in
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
        #expect(check.files.isEmpty && check.marks.isEmpty)
    }

    @Test func `a check that is blocked says why`() throws {
        let files = try makeFiles(["sharp", "soft"])
        let check = makeCheck()
        check.blockedReason = { "Available when indexing finishes." }
        check.open(folder, files: files)
        #expect(check.start() == nil)
        expectFailure(check, containing: "indexing")
    }

    @Test func `next possibly soft goes forward and starts over`() async throws {
        let files = try makeFiles(["soft", "sharp", "soft", "sharp"])
        let check = makeCheck(head: { _ in makeOutline() })
        await run(check, files)
        let ids = files.map(\.id)
        #expect(check.nextPossiblySoft(after: nil, in: ids) == ids[0])
        #expect(check.nextPossiblySoft(after: ids[0], in: ids) == ids[2])
        #expect(check.nextPossiblySoft(after: ids[3], in: ids) == ids[0])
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
        model: String = "sam3-a", focusPoint: CGPoint = CGPoint(x: 0.4, y: 0.4),
        outline: @escaping @Sendable (URL) async throws -> CGImage? = { _ in makeOutline() },
        head: @escaping @Sendable (URL) -> CGImage? = { _ in nil },
    ) -> SoftFrameCheck {
        let finder = FakeOutlines(result: outline, headResult: head)
        let access = SoftFrameModelAccess(finder: { finder }, identity: { model }, loadImage: { url in
            makeImage(stripe: url.lastPathComponent.hasPrefix("soft") ? 24 : 2)
        }, focusPoint: { _ in focusPoint })
        return SoftFrameCheck(access: access, cache: SoftFrameCache(directory: folder.appendingPathComponent("cache")))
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

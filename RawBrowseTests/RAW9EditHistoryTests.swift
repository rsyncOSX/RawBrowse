import Foundation
@testable import RawBrowse
import Testing

@MainActor
struct RAW9EditHistoryTests {
    private let first = URL(fileURLWithPath: "/tmp/history-first.ARW")
    private let second = URL(fileURLWithPath: "/tmp/history-second.ARW")

    private final class Saves {
        var last: [URL: RAW9Adjustments] = [:]
    }

    private func session(saves: Saves = Saves()) -> RAW9EditingSession {
        let session = RAW9EditingSession(load: { _ in nil }, save: { saves.last[$1] = $0 })
        _ = session.prepare(for: first)
        return session
    }

    @Test func `undo and redo step through edits and save the result`() async {
        let saves = Saves()
        let session = session(saves: saves)
        #expect(!session.canUndo)
        session.raw9Adjustments.exposure = 1
        session.raw9Adjustments.saturation = 1.5
        session.undo()
        #expect(session.raw9Adjustments == RAW9Adjustments(exposure: 1))
        session.undo()
        #expect(session.raw9Adjustments == RAW9Adjustments())
        #expect(!session.canUndo)
        session.redo()
        #expect(session.raw9Adjustments == RAW9Adjustments(exposure: 1))
        await session.finishSaving()
        #expect(saves.last[first] == RAW9Adjustments(exposure: 1))
        // A new edit drops what was undone.
        session.raw9Adjustments.exposure = 2
        #expect(!session.canRedo)
    }

    @Test func `one drag is one step and an unchanged drag is none`() {
        let session = session()
        session.beginEditGroup()
        for value in [0.1, 0.2, 0.3] {
            session.raw9Adjustments.exposure = value
        }
        session.endEditGroup()
        session.beginEditGroup()
        session.raw9Adjustments.exposure = 0.5
        session.raw9Adjustments.exposure = 0.3
        session.endEditGroup()
        session.undo()
        #expect(session.raw9Adjustments == RAW9Adjustments())
        #expect(!session.canUndo)
    }

    @Test func `each photo has its own history and loading is not an edit`() async throws {
        let saved = RAW9Adjustments(exposure: 3)
        let session = RAW9EditingSession(load: { [second] in $0 == second ? saved : nil }, save: { _, _ in })
        _ = session.prepare(for: first)
        session.raw9Adjustments.exposure = 1
        await session.finishSaving()
        _ = session.prepare(for: second)
        try await session.restore(for: second, initialAdjustments: RAW9Adjustments())
        #expect(session.raw9Adjustments == saved)
        #expect(!session.canUndo)
        session.undo()
        #expect(session.raw9Adjustments == saved)
        _ = session.prepare(for: first)
        #expect(session.canUndo)
    }

    @Test(arguments: [false, true])
    func `paste keeps the photo's crop unless asked and can be undone`(includingCrop: Bool) {
        let session = session()
        let source = RAW9Adjustments(exposure: 1, crop: RAW9Crop(width: 0.5), straightenAngle: 2)
        session.raw9Adjustments = source
        session.copyRAW9Adjustments()
        _ = session.prepare(for: second)
        let original = RAW9Adjustments(crop: RAW9Crop(height: 0.8), saturation: 1.2)
        session.raw9Adjustments = original
        #expect(session.pasteRAW9Adjustments(includingCrop: includingCrop))
        #expect(session.raw9Adjustments.exposure == 1)
        #expect(session.raw9Adjustments.saturation == nil)
        #expect(session.raw9Adjustments.crop == (includingCrop ? source.crop : original.crop))
        #expect(session.raw9Adjustments.straightenAngle == (includingCrop ? 2 : nil))
        session.undo()
        #expect(session.raw9Adjustments == original)
    }

    @Test func `temperature slider gives most of its travel to common values`() {
        let range = RAW9TemperatureScale.range
        let common = RAW9TemperatureScale.position(kelvin: 10000) - RAW9TemperatureScale.position(kelvin: 2500)
        #expect(common / (range.upperBound - range.lowerBound) > 0.6)
        #expect(RAW9TemperatureScale.kelvin(position: range.lowerBound) == 2000)
        #expect(RAW9TemperatureScale.kelvin(position: range.upperBound) == 50000)
        for kelvin in [2500.0, 5200, 6500, 10000] {
            #expect(RAW9TemperatureScale.kelvin(position: RAW9TemperatureScale.position(kelvin: kelvin)) == kelvin)
        }
    }
}

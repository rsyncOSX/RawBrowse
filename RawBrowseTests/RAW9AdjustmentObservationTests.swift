import Foundation
import Observation
@testable import RawBrowse
import Synchronization
import Testing

@Suite("RAW 9 per-adjustment observation")
@MainActor
struct RAW9AdjustmentObservationTests {
    /// Records whether an observation's onChange fired.
    private final nonisolated class Flag: Sendable {
        private let fired = Mutex(false)
        var value: Bool { fired.withLock { $0 } }
        func set() { fired.withLock { $0 = true } }
    }

    private func observe(_ read: () -> Void) -> Flag {
        let flag = Flag()
        withObservationTracking(read) { flag.set() }
        return flag
    }

    private func makeSession() -> RAW9EditingSession {
        RAW9EditingSession(load: { _ in nil }, save: { _, _ in })
    }

    @Test
    func `Observed fields cover every RAW9Adjustments property`() {
        let properties = Mirror(reflecting: RAW9Adjustments()).children.compactMap(\.label)
        let names = RAW9EditingSession.observedFields.map(\.name)
        #expect(Set(names) == Set(properties))
        #expect(names.count == properties.count)
    }

    @Test
    func `Editing one adjustment notifies only its own readers and whole-value readers`() {
        let session = makeSession()
        let exposure = observe { _ = session.adjustment(\.exposure) }
        let tint = observe { _ = session.adjustment(\.tint) }
        let crop = observe { _ = session.adjustment(\.crop) }
        let whole = observe { _ = session.raw9Adjustments }

        session.raw9Adjustments.exposure = 1

        #expect(exposure.value)
        #expect(!tint.value)
        #expect(!crop.value)
        #expect(whole.value)
        #expect(session.adjustment(\.exposure) == 1)
    }

    @Test
    func `Replacing all adjustments notifies every changed field`() {
        let session = makeSession()
        session.raw9Adjustments = RAW9Adjustments(exposure: 1)
        let exposure = observe { _ = session.adjustment(\.exposure) }
        let tint = observe { _ = session.adjustment(\.tint) }
        let saturation = observe { _ = session.adjustment(\.saturation) }

        session.raw9Adjustments = RAW9Adjustments(tint: 10, saturation: 1.5)

        #expect(exposure.value)
        #expect(tint.value)
        #expect(saturation.value)
        #expect(session.adjustment(\.tint) == 10)
    }

    @Test
    func `Setting the same adjustments notifies nobody`() {
        let session = makeSession()
        session.raw9Adjustments = RAW9Adjustments(exposure: 1)
        let exposure = observe { _ = session.adjustment(\.exposure) }
        let whole = observe { _ = session.raw9Adjustments }

        session.raw9Adjustments = RAW9Adjustments(exposure: 1)

        #expect(!exposure.value)
        #expect(!whole.value)
    }
}

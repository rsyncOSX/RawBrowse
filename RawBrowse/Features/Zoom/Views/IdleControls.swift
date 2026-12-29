import AppKit
import Observation

/// Says when the pointer has rested long enough for the Zoom controls to fade.
/// Only `isIdle` is observed, so moving the pointer redraws nothing.
@Observable @MainActor
final class IdleControls {
    private(set) var isIdle = false
    @ObservationIgnored var isPointerOverControls = false
    @ObservationIgnored private var lastMove = ContinuousClock.now
    @ObservationIgnored private var task: Task<Void, Never>?

    private static let delay = Duration.seconds(3)

    func pointerMoved() {
        lastMove = .now
        if isIdle {
            isIdle = false
        }
        guard task == nil else { return }
        task = Task {
            while ContinuousClock.now < lastMove + Self.delay {
                do { try await Task.sleep(until: lastMove + Self.delay) } catch { return }
            }
            task = nil
            // VoiceOver users do not move the pointer, so nothing fades for them.
            isIdle = !isPointerOverControls && !NSWorkspace.shared.isVoiceOverEnabled
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isPointerOverControls = false
        isIdle = false
    }
}

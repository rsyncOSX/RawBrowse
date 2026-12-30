import AppKit
import SwiftUI

/// Puts the window in macOS full screen while a photo is shown full screen, and
/// takes it out again, unless the window already was in full screen before.
@MainActor
final class PhotoFullScreen {
    /// The person left full screen with the window's own button or menu command.
    var onLeave: () -> Void = {}
    private weak var window: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var isWanted = false
    private var enteredHere = false
    private var isChanging = false

    func attach(to window: NSWindow?) {
        guard window !== self.window else { return }
        detach()
        guard let window else { return }
        self.window = window
        observe(NSWindow.willEnterFullScreenNotification) { $0.isChanging = true }
        observe(NSWindow.didEnterFullScreenNotification) {
            $0.isChanging = false
            $0.update()
        }
        observe(NSWindow.willExitFullScreenNotification) {
            $0.isChanging = true
            if $0.isWanted {
                $0.isWanted = false
                $0.onLeave()
            }
        }
        observe(NSWindow.didExitFullScreenNotification) {
            $0.isChanging = false
            $0.enteredHere = false
            $0.update()
        }
        update()
    }

    func detach() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        window = nil
        isChanging = false
        enteredHere = false
    }

    func show(_ isWanted: Bool) {
        guard isWanted != self.isWanted else { return }
        self.isWanted = isWanted
        update()
    }

    /// macOS ignores changes during its animation, so a change asked for then
    /// is made when the animation ends.
    private func update() {
        guard let window, !isChanging else { return }
        let isFullScreen = window.styleMask.contains(.fullScreen)
        if isWanted, !isFullScreen {
            enteredHere = true
            window.toggleFullScreen(nil)
        } else if !isWanted, isFullScreen, enteredHere {
            window.toggleFullScreen(nil)
        }
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (PhotoFullScreen) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self {
                    action(self)
                }
            }
        })
    }
}

/// Connects `PhotoFullScreen` to the window this view is in.
struct PhotoFullScreenReader: NSViewRepresentable {
    let isFullScreen: Bool
    let onLeave: () -> Void

    func makeCoordinator() -> PhotoFullScreen {
        PhotoFullScreen()
    }

    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        view.fullScreen = context.coordinator
        return view
    }

    func updateNSView(_: Anchor, context: Context) {
        let fullScreen = context.coordinator
        fullScreen.onLeave = onLeave
        let isFullScreen = isFullScreen
        // After this view update, since entering full screen lays out the window.
        Task { fullScreen.show(isFullScreen) }
    }

    static func dismantleNSView(_: Anchor, coordinator: PhotoFullScreen) {
        coordinator.detach()
    }

    final class Anchor: NSView {
        weak var fullScreen: PhotoFullScreen?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            fullScreen?.attach(to: window)
        }
    }
}

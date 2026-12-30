import CoreGraphics
import Observation

@Observable @MainActor
final class ZoomPresentationState {
    var zoomOverlayVisible = false
    /// A Zoom command chosen in the menu bar, for the Zoom view to carry out.
    private(set) var menuRequest: ZoomMenuRequest?
    /// Hides everything in Zoom but the photo, until Zoom closes.
    var isImageOnlyPreview = false
    /// The photo fills the whole screen, until Zoom closes.
    var isFullScreen = false
    var zoomScale: CGFloat = 1.0
    var zoomOffset: CGSize = .zero
    var isZoomMetadataVisible = true
    var isZoomMetadataCollapsed = false
    var zoomMetadataOffset: CGSize = .zero
    var isZoomFocusPointVisible = false
    var zoomLaunchContext: BrowserZoomLaunchContext = .default
    var zoomOverlayNavigationAxis: ZoomOverlayNavigationAxis = .horizontal

    func request(_ action: ZoomOverlayKeyAction) {
        menuRequest = ZoomMenuRequest(action: action, serial: (menuRequest?.serial ?? 0) &+ 1)
    }

    func resetZoomInterfaceState() {
        zoomScale = 1.0
        zoomOffset = .zero
        isZoomMetadataCollapsed = false
        zoomMetadataOffset = .zero
        zoomLaunchContext = .default
    }
}

/// The serial number makes choosing the same command twice two requests.
struct ZoomMenuRequest: Equatable {
    let action: ZoomOverlayKeyAction
    let serial: Int
}

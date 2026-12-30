import Foundation

nonisolated enum ZoomOverlayKeyAction: Equatable {
    case navigatePrevious
    case navigateNext
    case escape
    case zoomIn
    case zoomOut
    case selectJPG
    case selectRAW
    case toggleSubjectOutline
    case toggleMetadata
    case toggleControls
    case toggleFocusPoints
    case toggleUneditedRAW
    case nextPossiblySoft
    case fit
    case toggleFullScreen
    case toggleCloseUps
    case showShortcuts

    nonisolated static func resolve(
        characters: String?,
        keyCode: UInt16,
        navigationAxis: ZoomOverlayNavigationAxis,
    ) -> ZoomOverlayKeyAction? {
        if let action = action(for: characters) {
            return action
        }

        return switch (navigationAxis, keyCode) {
        case (.horizontal, 123), (.vertical, 126):
            .navigatePrevious

        case (.horizontal, 124), (.vertical, 125):
            .navigateNext

        case (_, 53):
            .escape

        default:
            nil
        }
    }

    private nonisolated static let characterActions: [String: ZoomOverlayKeyAction] = [
        "+": .zoomIn, "-": .zoomOut, "0": .fit,
        " ": .escape, "\r": .toggleFullScreen, "?": .showShortcuts,
        "j": .selectJPG, "J": .selectJPG,
        "r": .selectRAW, "R": .selectRAW,
        "s": .toggleSubjectOutline, "S": .toggleSubjectOutline,
        "e": .toggleMetadata, "E": .toggleMetadata,
        "h": .toggleControls, "H": .toggleControls,
        "a": .toggleFocusPoints, "A": .toggleFocusPoints,
        "c": .toggleCloseUps, "C": .toggleCloseUps,
        "\\": .toggleUneditedRAW,
        "v": .nextPossiblySoft, "V": .nextPossiblySoft,
    ]

    private nonisolated static func action(for characters: String?) -> ZoomOverlayKeyAction? {
        characters.flatMap { characterActions[$0] }
    }
}

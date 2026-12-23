import Foundation

/// One photo to check.
nonisolated struct SoftFrameFile: Sendable, Equatable {
    let id: UUID
    let url: URL
}

/// What the soft-frame check says about one checked photo.
nonisolated struct SoftFrame: Equatable, Sendable {
    /// Sharpness of the head on a fixed scale. Nil without a clear head.
    var headScore: Float?
    var subjectIsMissing = false
    var landing: FocusLanding?

    var label: SoftFrameLabel {
        SoftFrameLabel(headScore: headScore, subjectIsMissing: subjectIsMissing)
    }

    /// The line beside the image, for example "Possibly soft · little fine detail in the head".
    var evidence: String {
        let reason: String? = switch label {
        case .sharp: String(localized: "fine detail in the head")
        case .possiblySoft: String(localized: "little fine detail in the head")
        case .notJudged: String(localized: "no clear head was found")
        case .noSubject: nil
        }
        return [label.title, reason].compactMap(\.self).joined(separator: " · ")
    }

    var evidenceHelp: String {
        switch label {
        case .sharp, .possiblySoft: String(localized: "Fine detail in the animal’s head, against a fixed limit.")
        case .notJudged: String(localized: "Sharpness is only judged from the head, and no clear head was found in this photo.")
        case .noSubject: SoftFrameMarkKind.noSubject.help
        }
    }

    /// Where the focus point landed; nil when it could not be compared with a subject.
    var focus: String? {
        landing?.title(isSoft: label == .possiblySoft)
    }

    static let focusHelp = String(localized: "The camera’s focus point compared with the animals found in this frame. It says where the camera focused, not that focus succeeded.")
}

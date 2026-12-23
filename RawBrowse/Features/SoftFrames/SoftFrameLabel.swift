import Foundation

/// Ported from RawCull (`OutlineSharpnessLabel`); keep the two in step.
///
/// What the soft-frame check says about a frame. It is a hint and must not reject anything.
///
/// Only a clear head is judged, because its sharpness has a fixed scale. The photos of a folder
/// show different scenes, so they are not compared with each other.
nonisolated enum SoftFrameLabel: Equatable, Sendable {
    case sharp
    case possiblySoft
    /// An animal was found, but no clear head.
    case notJudged
    /// The photo shows no animal.
    case noSubject

    init(headScore: Float?, subjectIsMissing: Bool) {
        self = if subjectIsMissing {
            .noSubject
        } else if let headScore {
            headScore < SubjectHeadDetail.possiblySoftLimit ? .possiblySoft : .sharp
        } else {
            .notJudged
        }
    }

    var title: String {
        switch self {
        case .sharp: String(localized: "Sharp")
        case .possiblySoft: String(localized: "Possibly soft")
        case .notJudged: String(localized: "Not judged")
        case .noSubject: String(localized: "No subject")
        }
    }
}

/// The marks the soft-frame check can put on a thumbnail, in the order they take its one place.
nonisolated enum SoftFrameMarkKind: CaseIterable, Sendable {
    case possiblySoft
    case noSubject
    case offSubject

    var title: String {
        switch self {
        case .possiblySoft: String(localized: "Possibly soft")
        case .noSubject: String(localized: "No subject")
        case .offSubject: String(localized: "Off subject")
        }
    }

    var help: String {
        switch self {
        case .possiblySoft: String(localized: "Possibly soft: little fine detail in the head. Worth a look before you decide.")
        case .noSubject: String(localized: "No bird or animal was found in this frame.")
        case .offSubject: String(localized: "The camera’s focus point landed beside the subject.")
        }
    }
}

/// The measured markers of one checked photo.
nonisolated struct SoftFrameMarks: Equatable, Sendable {
    var isPossiblySoft = false
    /// The soft-frame check found no animal.
    var hasNoSubject = false
    /// The focus point landed beside every animal in the frame.
    var isFocusOffSubject = false

    func has(_ mark: SoftFrameMarkKind) -> Bool {
        switch mark {
        case .possiblySoft: isPossiblySoft
        case .noSubject: hasNoSubject
        case .offSubject: isFocusOffSubject
        }
    }

    /// A thumbnail has room for one mark from the check. The highlighted one wins when
    /// the frame has it, so every frame it counts shows it.
    func shownMark(highlighting highlight: SoftFrameMarkKind?) -> SoftFrameMarkKind? {
        if let highlight, has(highlight) { return highlight }
        return SoftFrameMarkKind.allCases.first(where: has)
    }
}

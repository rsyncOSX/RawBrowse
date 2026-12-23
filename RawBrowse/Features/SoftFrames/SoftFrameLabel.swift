import Foundation

/// Ported from RawCull (`OutlineSharpnessLabel`); keep the two in step.
///
/// What the soft-frame check says about a frame. It is a hint and must not reject anything.
///
/// A clear head decides on its own, because its sharpness has a fixed scale. Otherwise the frame
/// is compared with its burst, inside the subject's outline. That share varies more between sharp
/// frames than the standard score, because pose and distance change the visible detail.
nonisolated enum SoftFrameLabel: Equatable, Sendable {
    case sharp
    case good
    case possiblySoft
    /// The photo shows no animal.
    case noSubject

    /// Without a clear head, a photo below this share of the burst's sharpest frame is worth a look.
    static let possiblySoftLimit: Float = 0.5

    init(burstRelative: Float, headScore: Float?, subjectIsMissing: Bool) {
        let isSoft = headScore.map { $0 < SubjectHeadDetail.possiblySoftLimit } ?? (burstRelative < Self.possiblySoftLimit)
        self = if subjectIsMissing {
            .noSubject
        } else if isSoft {
            .possiblySoft
        } else {
            burstRelative >= 0.75 ? .sharp : .good
        }
    }

    var title: String {
        switch self {
        case .sharp: String(localized: "Sharp")
        case .good: String(localized: "Good")
        case .possiblySoft: String(localized: "Possibly soft")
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
        case .possiblySoft: String(localized: "Possibly soft: little fine detail in the head, or less than half of the burst’s sharpest frame when no head was found. Worth a look before you decide.")
        case .noSubject: String(localized: "No bird or animal was found in this frame.")
        case .offSubject: String(localized: "The camera’s focus point landed beside the subject.")
        }
    }
}

/// The measured markers of one frame in a checked burst.
nonisolated struct SoftFrameMarks: Equatable, Sendable {
    /// Highest measured sharpness in the burst.
    var isSharpest = false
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

import Foundation

/// What the soft-frame check says about one checked frame.
nonisolated struct SoftFrame: Equatable, Sendable {
    /// Share of the burst's sharpest checked frame, 0…1.
    let burstRelative: Float
    let region: SubjectOutlineMeasurement.Region
    /// Sharpness of the head on a fixed scale. Nil without a clear head.
    var headScore: Float?
    var subjectIsMissing = false
    var landing: FocusLanding?

    var label: SoftFrameLabel {
        SoftFrameLabel(burstRelative: burstRelative, headScore: headScore, subjectIsMissing: subjectIsMissing)
    }

    /// The line beside the image, for example "Possibly soft · 42 % of the burst's sharpest · on the subject".
    var evidence: String {
        let share = burstRelative.formatted(.percent.precision(.fractionLength(0)))
        var parts = [label.title]
        if label == .possiblySoft, headScore != nil {
            parts.append(String(localized: "little fine detail in the head"))
        }
        parts.append(String(localized: "\(share) of the burst’s sharpest"))
        let place = switch region {
        case .outline: String(localized: "measured on the subject")
        case .focusPoint: String(localized: "measured around the focus point")
        case .wholeFrame: String(localized: "measured over the whole frame")
        }
        parts.append(place)
        return parts.joined(separator: " · ")
    }

    var evidenceHelp: String {
        switch region {
        case .outline: String(localized: "Fine detail inside the subject’s outline, compared with the sharpest frame in this burst.")
        case .focusPoint: String(localized: "No usable subject outline was found in this frame, so it was measured around the focus point. Compare it with care.")
        case .wholeFrame: String(localized: "No usable subject outline or focus point was found in this frame, so it was measured over the whole frame. Compare it with care.")
        }
    }

    /// Where the focus point landed; nil when it could not be compared with a subject.
    var focus: String? {
        landing?.title(isSoft: label == .possiblySoft)
    }

    static let focusHelp = String(localized: "The camera’s focus point compared with the animals found in this frame. It says where the camera focused, not that focus succeeded.")
}

/// One burst of the open folder, as the grid heads it.
nonisolated struct SoftFrameBurstSummary: Equatable, Sendable {
    /// Position of the burst in capture order, from 1.
    let number: Int
    let frameCount: Int
    /// True when every frame was measured or found unreadable.
    let isChecked: Bool
    var possiblySoft = 0
    var noSubject = 0
    var offSubject = 0

    var hasMarks: Bool {
        possiblySoft + noSubject + offSubject > 0
    }

    var title: String {
        var parts = [String(localized: "Burst \(number)"), String(localized: "\(frameCount) frames")]
        if possiblySoft > 0 {
            parts.append(String(localized: "\(possiblySoft) possibly soft"))
        }
        if noSubject > 0 {
            parts.append(String(localized: "\(noSubject) with no subject"))
        }
        if offSubject > 0 {
            parts.append(String(localized: "\(offSubject) off subject"))
        }
        if !isChecked {
            parts.append(String(localized: "not checked"))
        } else if !hasMarks {
            parts.append(String(localized: "soft frames checked"))
        }
        return parts.joined(separator: " · ")
    }
}

/// A run of grid files that belong together: one burst, or the photos between bursts.
nonisolated struct SoftFrameGridSection<File: Identifiable>: Identifiable {
    let id: File.ID
    /// Nil for photos outside a burst.
    let burst: Int?
    var files: [File]

    /// Splits `files`, keeping their order, wherever the burst changes.
    static func sections(_ files: [File], burstOf: (File.ID) -> Int?) -> [SoftFrameGridSection] {
        var sections: [SoftFrameGridSection] = []
        for file in files {
            let burst = burstOf(file.id)
            if sections.last?.burst == burst, !sections.isEmpty {
                sections[sections.count - 1].files.append(file)
            } else {
                sections.append(SoftFrameGridSection(id: file.id, burst: burst, files: [file]))
            }
        }
        return sections
    }

    /// The photo one row above or below `id`, keeping the column, when every section
    /// starts a new row of `columns` photos. Nil at the top or bottom.
    static func neighbor(of id: File.ID, rows delta: Int, columns: Int, in sections: [SoftFrameGridSection]) -> File? {
        let columns = max(1, columns)
        let rows = sections.flatMap { section in
            stride(from: 0, to: section.files.count, by: columns).map {
                Array(section.files[$0 ..< min($0 + columns, section.files.count)])
            }
        }
        for (rowIndex, row) in rows.enumerated() {
            guard let column = row.firstIndex(where: { $0.id == id }) else { continue }
            let target = rowIndex + delta
            guard rows.indices.contains(target) else { return nil }
            return rows[target][min(column, rows[target].count - 1)]
        }
        return nil
    }
}

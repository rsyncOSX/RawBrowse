import PhotoAnalysisKit
import PhotoEvidenceContracts
import PhotoEvidenceEngine
import SwiftUI

private nonisolated struct BrowserDetectedCrop: Identifiable, Sendable {
    let id: Int
    let crop: CGImage
    let animalKind: AnimalCloseUpDetector.Kind?
}

private nonisolated enum BrowserFaceStatus: Sendable {
    case ready
    case noFace
    case multipleFaces
    case detailUnavailable
    case unavailable
}

private actor BrowserDetectedFaceLoader {
    static let shared = BrowserDetectedFaceLoader()
    private let analyzer = FaceEvidenceAnalyzer()

    /// The preview and face evidence from the latest loads, keyed by URL, so eye state measures
    /// the same faces on the same preview without a second decode or face pass.
    private var recent: [URL: (revision: String, preview: CGImage, evidence: FaceEvidenceResult)] = [:]
    private var recentOrder: [URL] = []
    private static let recentLimit = 16

    /// Eye state for the face strip (Features/EyeState), ported from RawCull. RawBrowse has no
    /// Qwen, so it comes from the eye contours alone.
    static let eyeStateLoader = EyeStateLoader(sources: EyeStateSources(
        revision: { ImageSourceFingerprint.key(for: $0) },
        preview: { url in try await BrowserDetectedFaceLoader.shared.analyzed(url).preview },
        faceEvidence: { url in try await BrowserDetectedFaceLoader.shared.analyzed(url).evidence },
    ))

    /// Eye states for every detected face in `url`, cache-first.
    func eyeStates(for url: URL) async throws -> EyeStateResult {
        let access = await CatalogAccess.shared.lease(for: url)
        defer { withExtendedLifetime(access) {} }
        return try await Self.eyeStateLoader.eyeStates(for: url)
    }

    /// The preview and face evidence for `url`: the ones `load` measured when the file is
    /// unchanged, otherwise measured again.
    private func analyzed(_ url: URL) async throws -> (preview: CGImage, evidence: FaceEvidenceResult) {
        let revision = ImageSourceFingerprint.key(for: url)
        if let entry = recent[url], entry.revision == revision {
            return (entry.preview, entry.evidence)
        }
        guard let preview = await BrowserImageLoader.shared.previewImage(for: url, maxPixelSize: 2048) else {
            throw CloseUpRenderError.unavailable
        }
        try Task.checkCancellation()
        let evidence = try await analyzer.analyze(preview)
        guard ImageSourceFingerprint.key(for: url) == revision else { throw CloseUpRenderError.sourceChanged }
        remember(url, revision: revision, preview: preview, evidence: evidence)
        return (preview, evidence)
    }

    private func remember(_ url: URL, revision: String, preview: CGImage, evidence: FaceEvidenceResult) {
        recent[url] = (revision, preview, evidence)
        recentOrder.removeAll { $0 == url }
        recentOrder.append(url)
        while recentOrder.count > Self.recentLimit {
            recent[recentOrder.removeFirst()] = nil
        }
    }

    func load(_ url: URL) async throws -> (faces: [BrowserDetectedCrop], animals: [BrowserDetectedCrop]?, status: BrowserFaceStatus) {
        let access = await CatalogAccess.shared.lease(for: url)
        defer { withExtendedLifetime(access) {} }
        try Task.checkCancellation()
        let revision = ImageSourceFingerprint.key(for: url)
        guard let preview = await BrowserImageLoader.shared.previewImage(for: url, maxPixelSize: 2048) else {
            throw CloseUpRenderError.unavailable
        }

        try Task.checkCancellation()

        // Both PhotoAnalysisKit APIs submit Vision work to VisionRequestGate.shared.
        let result = try? await analyzer.analyze(preview)
        try Task.checkCancellation()
        let animalRegions = try? await AnimalCloseUpDetector.regions(in: preview)
        try Task.checkCancellation()
        guard ImageSourceFingerprint.key(for: url) == revision else {
            throw CloseUpRenderError.sourceChanged
        }
        if let result {
            remember(url, revision: revision, preview: preview, evidence: result)
        }
        let faces: [BrowserDetectedCrop] = (result?.faces ?? []).compactMap { face in
            let target = DetectedFaceCloseUp(id: face.id, normalizedBounds: face.normalizedBounds,
                                             localDetail: face.localDetail)
            guard let crop = DetectedFaceRasterizer.crop(target, from: preview) else { return nil }
            return BrowserDetectedCrop(id: face.id, crop: crop, animalKind: nil)
        }
        let animals: [BrowserDetectedCrop]? = animalRegions.map { regions in
            regions.enumerated().compactMap { index, region in
                let target = DetectedFaceCloseUp(id: index, normalizedBounds: region.bounds, localDetail: nil)
                guard let crop = DetectedFaceRasterizer.crop(target, from: preview) else { return nil }
                return BrowserDetectedCrop(id: index, crop: crop, animalKind: region.kind)
            }
        }
        let status: BrowserFaceStatus = switch result?.faces.count {
        case nil:
            .unavailable

        case 0:
            .noFace

        case 1:
            if let detail = result?.faces.first?.localDetail, detail.isFinite, detail > 0 {
                .ready
            } else {
                .detailUnavailable
            }

        default:
            .multipleFaces
        }
        return (faces, animals, status)
    }
}

/// Whether the close-ups panel has detected crops, or a problem, to show above the frames.
nonisolated enum BrowserDetectedFacesPresence: Equatable, Sendable {
    case empty
    case content

    /// One frame stays hidden until something is found, so checking a photo without a
    /// face does not move the close-up. Several frames stay until every one is empty.
    static func showsSection(urls: [URL], presence: [URL: Self]) -> Bool {
        if urls.count == 1 { return presence[urls[0]] == .content }
        return urls.contains { presence[$0] != .empty }
    }
}

private struct BrowserDetectedFacesView: View {
    let url: URL
    let onPresence: (BrowserDetectedFacesPresence) -> Void

    private enum State {
        case loading
        case loaded(faces: [BrowserDetectedCrop], animals: [BrowserDetectedCrop]?, status: BrowserFaceStatus)
        case unavailable
    }

    /// Eye state loads after the crops are shown.
    private enum EyeStates {
        case loading
        case loaded(EyeStateResult)
        case unavailable
    }

    @State private var state = State.loading
    @State private var eyes = EyeStates.loading
    @State private var retry = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch state {
            case .loading:
                Label("Checking…", systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.yellow)

            case let .loaded(faces, animals, status):
                if !faces.isEmpty || animals?.isEmpty == false {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(faces) { face in
                                cropTile(face)
                            }
                            ForEach(animals ?? []) { animal in
                                cropTile(animal)
                            }
                        }
                    }
                }
                if status != .noFace || animals == nil {
                    HStack {
                        if status != .noFace { faceStatusLabel(status) }
                        if status == .unavailable || animals == nil {
                            Button("Retry") { retry += 1 }.controlSize(.small)
                        }
                    }
                }
                if animals == nil {
                    Text("Animal close-ups unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

            case .unavailable:
                HStack {
                    faceStatusLabel(.unavailable)
                    Button("Retry") { retry += 1 }.controlSize(.small)
                }
            }
        }
        .task(id: retry) {
            state = .loading
            eyes = .loading
            do {
                try await Task.sleep(for: .milliseconds(150))
                let detections = try await BrowserDetectedFaceLoader.shared.load(url)
                try Task.checkCancellation()
                state = .loaded(faces: detections.faces, animals: detections.animals, status: detections.status)
                let isEmpty = detections.status == .noFace && detections.animals?.isEmpty == true
                onPresence(isEmpty ? .empty : .content)
                guard !detections.faces.isEmpty else { return }
            } catch {
                guard !Task.isCancelled else { return }
                state = .unavailable
                onPresence(.content)
                return
            }
            do {
                let result = try await BrowserDetectedFaceLoader.shared.eyeStates(for: url)
                try Task.checkCancellation()
                eyes = .loaded(result)
            } catch {
                guard !Task.isCancelled else { return }
                eyes = .unavailable
            }
        }
    }

    private func cropTile(_ detection: BrowserDetectedCrop) -> some View {
        let label: LocalizedStringKey = switch detection.animalKind {
        case .head: "Animal head"
        case .eye: "Animal eye"
        case nil: "Detected face \(detection.id + 1)"
        }
        return VStack(alignment: .leading, spacing: 3) {
            Image(detection.crop, scale: 1, label: Text(label))
                .resizable()
                .scaledToFit()
                .frame(width: 118, height: 92)
                .background(.black)
            if detection.animalKind != nil {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                switch eyes {
                case .loading: EyeStateBadge(face: nil)
                case let .loaded(result): EyeStateBadge(face: result.face(detection.id))
                case .unavailable: EmptyView()
                }
            }
        }
    }

    private func faceStatusLabel(_ status: BrowserFaceStatus) -> some View {
        let title: LocalizedStringKey = switch status {
        case .ready: "Face ready"
        case .noFace: "No face detected"
        case .multipleFaces: "Multiple faces detected"
        case .detailUnavailable: "Face detail unavailable"
        case .unavailable: "Face check unavailable"
        }
        return Label(title, systemImage: status == .ready ? "checkmark.circle" : "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(status == .ready ? Color.green : Color.red)
            .help("Face evidence for this frame, measured from the browser preview.")
    }
}

/// Hidden, but still loading, until there is a detected crop or a problem to show.
struct BrowserDetectedFacesSection: View {
    let files: [BrowserCloseUpFile]
    @State private var presence: [URL: BrowserDetectedFacesPresence] = [:]

    private var isShown: Bool {
        BrowserDetectedFacesPresence.showsSection(urls: files.map(\.url), presence: presence)
    }

    var body: some View {
        VStack(spacing: 0) {
            faces
            Divider()
        }
        .frame(height: isShown ? nil : 0, alignment: .top)
        .clipped()
        .allowsHitTesting(isShown)
        .accessibilityHidden(!isShown)
    }

    private var faces: some View {
        VStack(alignment: .leading, spacing: 6) {
            if files.count > 1 {
                ScrollViewReader { proxy in
                    let listed = files.filter { presence[$0.url] != .empty }
                    Menu("Jump to image (\(listed.count))") {
                        ForEach(listed, id: \.url) { file in
                            Button(file.url.lastPathComponent) {
                                proxy.scrollTo(file.url, anchor: .top)
                            }
                        }
                    }
                    .controlSize(.small)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(files, id: \.url) { file in
                                let isEmpty = presence[file.url] == .empty
                                VStack(alignment: .leading, spacing: isEmpty ? 0 : 4) {
                                    if !isEmpty {
                                        Text(file.url.lastPathComponent)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                            .help(file.url.lastPathComponent)
                                    }
                                    BrowserDetectedFacesView(url: file.url) { presence[file.url] = $0 }
                                        .id(file.refreshRevision)
                                }
                                .padding(.bottom, isEmpty ? 0 : 10)
                                .id(file.url)
                            }
                        }
                    }
                    .frame(maxHeight: 260)
                }
            } else if let file = files.first {
                BrowserDetectedFacesView(url: file.url) { presence[file.url] = $0 }
                    .id(file.refreshRevision)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

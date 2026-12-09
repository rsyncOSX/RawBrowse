import CoreGraphics
import Foundation
import Observation

@Observable @MainActor
final class RAW9EditingSession {
    /// Observation is managed by hand: readers of `raw9Adjustments` see every
    /// change, while readers of `adjustment(_:)` see only their own field.
    @ObservationIgnored private var currentRAW9Adjustments = RAW9Adjustments()
    var raw9Adjustments: RAW9Adjustments {
        get {
            access(keyPath: \.raw9Adjustments)
            return currentRAW9Adjustments
        }
        set { setAdjustments(newValue, persist: true) }
    }

    /// One adjustment, observed on its own. A RAW slider that reads its value
    /// here is rebuilt only when that value changes, not on every edit to
    /// another slider.
    func adjustment<Value>(_ field: KeyPath<RAW9Adjustments, Value>) -> Value {
        access(keyPath: Self.observationPath(field))
        return currentRAW9Adjustments[keyPath: field]
    }

    var copiedRAW9Adjustments: RAW9Adjustments?
    var raw9SidecarError: String?
    private struct PendingSave {
        let adjustments: RAW9Adjustments
        let access: CatalogAccessLease?
    }

    private var unsavedRevisions: [URL: UUID] = [:]
    private(set) var failedSaves: [URL: String] = [:]
    @ObservationIgnored private var pendingSaves: [URL: PendingSave] = [:]
    var hasUnsavedChanges: Bool {
        !unsavedRevisions.isEmpty
    }

    @ObservationIgnored private var raw9SidecarSaveTask: Task<Void, Never>?
    @ObservationIgnored private var raw9SidecarSaveURL: URL?
    private var raw9AdjustmentURL: URL?
    private var raw9LoadedSidecarURL: URL?
    @ObservationIgnored private let raw9Renderer = RAW9PreviewRenderer.zoom

    @ObservationIgnored private let load: @MainActor (URL) async throws -> RAW9Adjustments?
    @ObservationIgnored private let save: @MainActor (RAW9Adjustments, URL) async throws -> Void

    init(
        sidecarStore: RAW9SidecarStore = RAW9SidecarStore(),
        load: (@MainActor (URL) async throws -> RAW9Adjustments?)? = nil,
        save: (@MainActor (RAW9Adjustments, URL) async throws -> Void)? = nil,
    ) {
        self.load = load ?? { try await sidecarStore.load(for: $0) }
        self.save = save ?? { try await sidecarStore.save($0, for: $1) }
    }

    func prepare(for url: URL) -> Bool {
        let shouldLoad = raw9LoadedSidecarURL != url
        if raw9AdjustmentURL != url {
            setAdjustments(RAW9Adjustments(), persist: false)
            raw9AdjustmentURL = url
            raw9SidecarError = nil
        }
        return shouldLoad
    }

    func restore(for url: URL, initialAdjustments: RAW9Adjustments) async throws {
        let pendingSave = raw9SidecarSaveTask
        await pendingSave?.value
        try Task.checkCancellation()
        if let pending = pendingSaves[url], raw9AdjustmentURL == url {
            setAdjustments(pending.adjustments, persist: false)
            raw9LoadedSidecarURL = url
            return
        }
        do {
            let saved = try await load(url)
            try Task.checkCancellation()
            guard raw9AdjustmentURL == url else { return }
            if raw9LoadedSidecarURL != url, raw9Adjustments == initialAdjustments, let saved {
                setAdjustments(saved, persist: false)
            }
            raw9LoadedSidecarURL = url
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            guard raw9AdjustmentURL == url else { return }
            raw9LoadedSidecarURL = url
            raw9SidecarError = "Could not read RAW 9 sidecar: \(error.localizedDescription)"
        }
    }

    func isEditing(_ url: URL?) -> Bool {
        raw9AdjustmentURL == url && url != nil
    }

    func hasRestored(_ url: URL?) -> Bool {
        raw9LoadedSidecarURL == url && url != nil
    }

    /// Read-only per-file snapshot for other render consumers. It never prepares
    /// another file or replaces this session's current editing state.
    func adjustmentsSnapshot(for url: URL) -> RAW9Adjustments? {
        if isEditing(url), hasRestored(url) {
            return raw9Adjustments
        }
        return pendingSaves[url]?.adjustments
    }

    func close() {
        raw9AdjustmentURL = nil
        raw9LoadedSidecarURL = nil
        // Pending writes intentionally retain the session and access after navigation.
    }

    func finishSaving() async {
        await raw9SidecarSaveTask?.value
    }

    func renderWithDecodeStatus(url: URL, adjustments: RAW9Adjustments, bitDepth: RAWPreviewBitDepth,
                                maximumDimension: CGFloat? = nil) async throws -> (image: CGImage, isReduced: Bool) {
        try await raw9Renderer.renderWithDecodeStatus(
            url: url, adjustments: adjustments, bitDepth: bitDepth, maximumDimension: maximumDimension,
        )
    }

    private func setAdjustments(_ adjustments: RAW9Adjustments, persist: Bool) {
        guard currentRAW9Adjustments != adjustments else { return }
        let previous = currentRAW9Adjustments
        withMutation(keyPath: \.raw9Adjustments) {
            currentRAW9Adjustments = adjustments
        }
        for field in Self.observedFields {
            field.notifyIfChanged(self, previous, adjustments)
        }
        if persist, let url = raw9AdjustmentURL {
            // User edits, including edits back to defaults, supersede a pending read.
            raw9LoadedSidecarURL = url
            scheduleRAW9SidecarSave(for: url)
        }
    }

    func copyRAW9Adjustments() {
        copiedRAW9Adjustments = raw9Adjustments
    }

    @discardableResult
    func pasteRAW9Adjustments() -> Bool {
        guard let adjustments = copiedRAW9Adjustments,
              let url = raw9AdjustmentURL else { return false }
        // A pending sidecar read must not replace pasted values, including defaults.
        raw9LoadedSidecarURL = url
        setAdjustments(adjustments, persist: false)
        scheduleRAW9SidecarSave(for: url)
        return true
    }

    @discardableResult
    func retrySave(for url: URL) -> Task<Void, Never>? {
        guard failedSaves[url] != nil, let pending = pendingSaves[url] else { return nil }
        return scheduleRAW9SidecarSave(for: url, adjustments: pending.adjustments)
    }

    @discardableResult
    private func scheduleRAW9SidecarSave(for url: URL, adjustments snapshot: RAW9Adjustments? = nil) -> Task<Void, Never> {
        let adjustments = snapshot ?? raw9Adjustments
        let revision = UUID()
        unsavedRevisions[url] = revision
        let access = pendingSaves[url]?.access ?? CatalogAccess.shared.lease(for: url)
        pendingSaves[url] = PendingSave(adjustments: adjustments, access: access)
        failedSaves[url] = nil
        let previousSave = raw9SidecarSaveTask
        if raw9SidecarSaveURL == url {
            previousSave?.cancel()
        }
        raw9SidecarSaveURL = url
        // Coalesce drag events, preserve write order across files, and finish
        // the final save even after navigating away or closing zoom.
        let task = Task {
            defer { withExtendedLifetime(access) {} }
            do {
                // Debounce from the edit time, independently of earlier files.
                // Only the disk write waits for the previous save to finish.
                try await Task.sleep(for: .milliseconds(300))
                try Task.checkCancellation()
                await previousSave?.value
                try Task.checkCancellation()
                try await save(adjustments, url)
                if unsavedRevisions[url] == revision {
                    unsavedRevisions[url] = nil
                    pendingSaves[url] = nil
                    failedSaves[url] = nil
                }
                if raw9AdjustmentURL == url {
                    raw9SidecarError = nil
                }
            } catch is CancellationError {
                return
            } catch {
                guard unsavedRevisions[url] == revision else { return }
                let message = "Could not save RAW 9 sidecar: \(error.localizedDescription)"
                failedSaves[url] = message
                if raw9AdjustmentURL == url {
                    raw9SidecarError = message
                }
            }
        }
        raw9SidecarSaveTask = task
        return task
    }

    func raw9ToneSettings() async throws -> RAW9ToneDefaults {
        guard let url = raw9AdjustmentURL else { throw CocoaError(.fileReadUnknown) }
        let access = CatalogAccess.shared.lease(for: url)
        defer { withExtendedLifetime(access) {} }
        return try await raw9Renderer.toneSettings(url: url)
    }

    func raw9WhiteBalance(normalizedPoint: CGPoint? = nil) async throws -> (temperature: Double, tint: Double) {
        guard let url = raw9AdjustmentURL else { throw CocoaError(.fileReadUnknown) }
        let access = CatalogAccess.shared.lease(for: url)
        defer { withExtendedLifetime(access) {} }
        return try await raw9Renderer.whiteBalance(url: url, normalizedPoint: normalizedPoint)
    }
}

// MARK: - Per-field observation

extension RAW9EditingSession {
    struct ObservedField {
        /// The RAW9Adjustments property name, used to check the list is complete.
        let name: String
        let notifyIfChanged: @MainActor (RAW9EditingSession, RAW9Adjustments, RAW9Adjustments) -> Void
    }

    static func observationPath<Value>(
        _ field: KeyPath<RAW9Adjustments, Value>,
    ) -> KeyPath<RAW9EditingSession, Value> {
        (\RAW9EditingSession.raw9Adjustments).appending(path: field)
    }

    private static func field(_ name: String, _ path: KeyPath<RAW9Adjustments, some Equatable>) -> ObservedField {
        ObservedField(name: name) { session, previous, current in
            if previous[keyPath: path] != current[keyPath: path] {
                session.withMutation(keyPath: observationPath(path)) {}
            }
        }
    }

    /// Every RAW9Adjustments property. A test checks this matches the struct.
    static let observedFields: [ObservedField] = [
        field("exposure", \.exposure),
        field("noiseReduction", \.noiseReduction),
        field("sharpness", \.sharpness),
        field("contrast", \.contrast),
        field("temperature", \.temperature),
        field("tint", \.tint),
        field("crop", \.crop),
        field("straightenAngle", \.straightenAngle),
        field("shadowBoost", \.shadowBoost),
        field("globalToneMap", \.globalToneMap),
        field("overallContrast", \.overallContrast),
        field("saturation", \.saturation),
        field("vibrance", \.vibrance),
        field("localToneMap", \.localToneMap),
        field("highlightRecovery", \.highlightRecovery),
        field("colorNoiseReduction", \.colorNoiseReduction),
        field("detail", \.detail),
        field("moireReduction", \.moireReduction),
        field("despeckle", \.despeckle),
        field("lensCorrection", \.lensCorrection),
        field("gamutMapping", \.gamutMapping)
    ]
}

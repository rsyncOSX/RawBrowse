import SwiftUI

/// The white balance, light, color and detail sliders of the RAW editing panel.
///
/// Each slider and toggle is its own view that reads only its own adjustment
/// through `RAW9EditingSession.adjustment(_:)`. This view reads none, so
/// dragging one slider rebuilds that slider instead of the whole panel.
struct RAWAdjustmentControls: View {
    let cameraTemperature: Double
    let cameraTint: Double
    let toneDefaults: RAW9ToneDefaults
    @Binding var isPickingWhiteBalance: Bool
    let isWhiteBalancePickerDisabled: Bool
    /// Called when the user starts or stops dragging a slider.
    let onEditingChanged: (Bool) -> Void
    @AppStorage("raw9.showsMoreDetailControls") private var showsMoreDetail = false

    var body: some View {
        VStack(spacing: 14) {
            rawControlGroup("White balance") {
                let temperature = cameraTemperature
                let tint = cameraTint
                slider("Temp K", range: 2000 ... 50000, fractionDigits: 0,
                       value: { $0.adjustment(\.temperature) ?? temperature },
                       set: { $0.raw9Adjustments.temperature = $1 },
                       reset: { $0.raw9Adjustments.temperature = nil })
                slider("Tint", range: -150 ... 150,
                       value: { $0.adjustment(\.tint) ?? tint },
                       set: { $0.raw9Adjustments.tint = $1 },
                       reset: { $0.raw9Adjustments.tint = nil })
                Button {
                    isPickingWhiteBalance.toggle()
                } label: {
                    Label(isPickingWhiteBalance ? "Cancel picker" : "White balance", systemImage: "eyedropper")
                }
                .font(.caption)
                .frame(minHeight: 24)
                .foregroundStyle(isPickingWhiteBalance ? .yellow : .secondary)
                .disabled(isWhiteBalancePickerDisabled)
                .help("Click a neutral white or gray area to set white balance")
            }
            rawControlGroup("Light") {
                let defaults = toneDefaults
                slider("Exposure", range: -5 ... 5,
                       value: { $0.adjustment(\.exposure) },
                       set: { $0.raw9Adjustments.exposure = $1 },
                       reset: { $0.raw9Adjustments.exposure = 0 })
                    .help("Exposure compensation in stops. Zero preserves the default; move left to darken or right to brighten.")
                slider("Contrast", range: -1 ... 1, fractionDigits: 2,
                       value: {
                           let offset = min(2, max(0, $0.adjustment(\.overallContrast) ?? 1)) - 1
                           return offset < 0 ? -sqrt(-offset) : sqrt(offset)
                       },
                       // Give small changes near neutral more slider travel.
                       set: { $0.raw9Adjustments.overallContrast = 1 + $1 * abs($1) },
                       displayedValue: { $0.adjustment(\.overallContrast) ?? 1 },
                       reset: { $0.raw9Adjustments.overallContrast = nil })
                    .help("Contrast: 1 is neutral. Fine adjustment near the center; the full range is 0 to 2.")
                slider("Shadows", range: 0 ... 2,
                       value: { $0.adjustment(\.shadowBoost) ?? defaults.shadowBoost },
                       set: { $0.raw9Adjustments.shadowBoost = $1 },
                       reset: { $0.raw9Adjustments.shadowBoost = nil },
                       isDisabled: { ($0.adjustment(\.globalToneMap) ?? defaults.globalToneMap) == 0 })
                    .help("Shadow amount starts at the photo’s decoder default. Lower values darken shadows; higher values lighten them. Requires a nonzero tone curve.")
                slider("Tone curve", range: 0 ... 1,
                       value: { $0.adjustment(\.globalToneMap) ?? defaults.globalToneMap },
                       set: { $0.raw9Adjustments.globalToneMap = $1 },
                       reset: { $0.raw9Adjustments.globalToneMap = nil })
                    .help("RAW tone curve: 0 is linear; 1 is the full default curve. This is an amount, not a centered adjustment.")
                decoderSlider("Local tone map", \.localToneMap,
                              defaultValue: toneDefaults.localToneMap, isSupported: toneDefaults.isLocalToneMapSupported)
                    .help("Local tone mapping amount: 0 disables it; 1 is the maximum. Starts at the photo’s decoder default.")
                decoderToggle("Highlight recovery", \.highlightRecovery,
                              defaultValue: toneDefaults.highlightRecovery, isSupported: toneDefaults.isHighlightRecoverySupported)
                    .help("Reconstruct clipped highlights from the remaining channels.")
            }
            rawControlGroup("Color") {
                slider("Saturation", range: 0 ... 2,
                       value: { $0.adjustment(\.saturation) ?? 1 },
                       set: { $0.raw9Adjustments.saturation = $1 },
                       reset: { $0.raw9Adjustments.saturation = nil })
                slider("Vibrance", range: -1 ... 1,
                       value: { $0.adjustment(\.vibrance) ?? 0 },
                       set: { $0.raw9Adjustments.vibrance = $1 },
                       reset: { $0.raw9Adjustments.vibrance = nil })
            }
            rawControlGroup("Detail") {
                let defaults = toneDefaults
                decoderOffsetSlider("Noise", \.noiseReduction, defaultValue: defaults.noiseReduction)
                slider("Sharpness", range: 0 ... 1, fractionDigits: 2,
                       value: { min(1, max(0, defaults.sharpness + $0.adjustment(\.sharpness))) },
                       set: { $0.raw9Adjustments.sharpness = $1 - defaults.sharpness },
                       reset: { $0.raw9Adjustments.sharpness = 0 })
                    .help("RAW sharpness amount: 0 disables sharpening; 1 is the maximum. Starts at the photo’s decoder default.")
                decoderOffsetSlider("Detail contrast", \.contrast, defaultValue: defaults.detailContrast)
                decoderSlider("Color noise", \.colorNoiseReduction,
                              defaultValue: toneDefaults.colorNoiseReduction, isSupported: toneDefaults.isColorNoiseReductionSupported,
                              unsupportedNote: "Automatic with RAW 9")
                DisclosureGroup("More detail", isExpanded: $showsMoreDetail) {
                    VStack(spacing: 10) {
                        decoderSlider("Detail", \.detail,
                                      defaultValue: toneDefaults.detail, isSupported: toneDefaults.isDetailSupported)
                        decoderSlider("Moiré reduction", \.moireReduction,
                                      defaultValue: toneDefaults.moireReduction, isSupported: toneDefaults.isMoireReductionSupported)
                        decoderSlider("Despeckle", \.despeckle,
                                      defaultValue: toneDefaults.despeckle, isSupported: toneDefaults.isDespeckleSupported)
                    }
                    .padding(.top, 8)
                }
                .font(.caption)
            }
            rawControlGroup("RAW options") {
                decoderToggle("Lens correction", \.lensCorrection,
                              defaultValue: toneDefaults.lensCorrection, isSupported: toneDefaults.isLensCorrectionSupported)
                    .help("Correct distortion and vignetting from the lens profile.")
                decoderToggle("Gamut mapping", \.gamutMapping,
                              defaultValue: toneDefaults.gamutMapping, isSupported: true)
                    .help("Compress out-of-gamut colors into the output color space instead of clipping them.")
            }
        }
        .controlSize(.small)
        .tint(.white.opacity(0.8))
    }

    private func rawControlGroup(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func slider(
        _ title: String, range: ClosedRange<Double>, fractionDigits: Int = 1,
        value: @escaping @MainActor (RAW9EditingSession) -> Double,
        set: @escaping @MainActor (RAW9EditingSession, Double) -> Void,
        displayedValue: (@MainActor (RAW9EditingSession) -> Double)? = nil,
        reset: @escaping @MainActor (RAW9EditingSession) -> Void,
        isDisabled: @escaping @MainActor (RAW9EditingSession) -> Bool = { _ in false },
    ) -> RAWAdjustmentSlider {
        RAWAdjustmentSlider(
            title: title, range: range, fractionDigits: fractionDigits, value: value, set: set,
            displayedValue: displayedValue, reset: reset, isDisabled: isDisabled, onEditingChanged: onEditingChanged,
        )
    }

    /// Older sidecars can store offsets beyond the decoder's limits. Display their
    /// effective value without rewriting the saved adjustment until the user edits it.
    private func decoderOffsetSlider(_ title: String, _ field: WritableKeyPath<RAW9Adjustments, Double>,
                                     defaultValue: Double) -> RAWAdjustmentSlider {
        slider(title, range: -defaultValue ... (1 - defaultValue),
               value: { min(1 - defaultValue, max(-defaultValue, $0.adjustment(field))) },
               set: { $0.raw9Adjustments[keyPath: field] = $1 },
               reset: { $0.raw9Adjustments[keyPath: field] = 0 })
    }

    /// A 0...1 decoder amount where nil keeps the photo's default.
    private func decoderSlider(_ title: String, _ field: WritableKeyPath<RAW9Adjustments, Double?>,
                               defaultValue: Double, isSupported: Bool,
                               unsupportedNote: String = "Unavailable with RAW 9") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            slider(title, range: 0 ... 1, fractionDigits: 2,
                   value: { min(1, max(0, $0.adjustment(field) ?? defaultValue)) },
                   set: { $0.raw9Adjustments[keyPath: field] = $1 },
                   reset: { $0.raw9Adjustments[keyPath: field] = nil })
                .disabled(!isSupported)
            unsupportedLabel(isSupported: isSupported, note: unsupportedNote)
        }
    }

    private func decoderToggle(_ title: String, _ field: WritableKeyPath<RAW9Adjustments, Bool?>,
                               defaultValue: Bool, isSupported: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            RAWAdjustmentToggle(title: title, field: field, defaultValue: defaultValue)
                .disabled(!isSupported)
            unsupportedLabel(isSupported: isSupported, note: "Unavailable with RAW 9")
        }
    }

    @ViewBuilder
    private func unsupportedLabel(isSupported: Bool, note: String) -> some View {
        if toneDefaults.isLoaded, !isSupported {
            Text(note)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

/// One RAW slider. It reads only the adjustments its closures read, so it is
/// rebuilt only when those change.
struct RAWAdjustmentSlider: View {
    @Environment(RAW9EditingSession.self) private var raw9

    let title: String
    let range: ClosedRange<Double>
    let fractionDigits: Int
    let value: @MainActor (RAW9EditingSession) -> Double
    let set: @MainActor (RAW9EditingSession, Double) -> Void
    let displayedValue: (@MainActor (RAW9EditingSession) -> Double)?
    let reset: @MainActor (RAW9EditingSession) -> Void
    let isDisabled: @MainActor (RAW9EditingSession) -> Bool
    let onEditingChanged: (Bool) -> Void

    var body: some View {
        let session = raw9
        let binding = Binding(get: { value(session) }, set: { set(session, $0) })
        let shown = displayedValue?(session) ?? value(session)
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                Text(title)
                Spacer(minLength: 8)
                Text(shown, format: .number.precision(.fractionLength(fractionDigits)))
                    .monospacedDigit()
            }
            .font(.caption)
            Slider(value: binding, in: range, onEditingChanged: onEditingChanged)
                .simultaneousGesture(TapGesture(count: 2).onEnded { reset(session) })
                .help("Double-click to reset to the default value")
                .accessibilityAction(named: Text("Reset to default")) { reset(session) }
                .accessibilityLabel(title)
                .accessibilityValue(shown.formatted(.number.precision(.fractionLength(fractionDigits))))
        }
        .frame(maxWidth: .infinity)
        .disabled(isDisabled(session))
    }
}

/// One RAW decoder switch, rebuilt only when its own adjustment changes.
struct RAWAdjustmentToggle: View {
    @Environment(RAW9EditingSession.self) private var raw9

    let title: String
    let field: WritableKeyPath<RAW9Adjustments, Bool?>
    let defaultValue: Bool

    var body: some View {
        let session = raw9
        Toggle(title, isOn: Binding(
            get: { session.adjustment(field) ?? defaultValue },
            // Storing the default as nil keeps later decoder defaults in effect.
            set: { session.raw9Adjustments[keyPath: field] = $0 == defaultValue ? nil : $0 },
        ))
        .toggleStyle(.switch)
        .font(.caption)
    }
}

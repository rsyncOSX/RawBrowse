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
    @AppStorage("raw9.showsAdvancedControls") private var showsAdvanced = false

    var body: some View {
        VStack(spacing: 14) {
            rawControlGroup("White balance") {
                let temperature = cameraTemperature
                let tint = cameraTint
                slider("Temp K", range: RAW9TemperatureScale.range, fractionDigits: 0,
                       value: { RAW9TemperatureScale.position(kelvin: $0.adjustment(\.temperature) ?? temperature) },
                       set: { $0.raw9Adjustments.temperature = RAW9TemperatureScale.kelvin(position: $1) },
                       displayedValue: { $0.adjustment(\.temperature) ?? temperature },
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
                       value: { $0.adjustment(\.toneContrast) ?? 0 },
                       set: { Self.setContrast($1, in: $0) },
                       reset: { Self.setContrast(nil, in: $0) })
                    .help("Contrast around middle gray: 0 is neutral. Black and white stay where they are.")
                EarlierContrastNote()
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
                if defaults.isLocalToneMapSupported {
                    decoderSlider("Local tone map", \.localToneMap, defaultValue: defaults.localToneMap)
                        .help("Local tone mapping amount: 0 disables it; 1 is the maximum. Starts at the photo’s decoder default.")
                }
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
                    .help("Noise reduction amount: 0 is none; 1 is the maximum. Starts at the photo’s decoder default.")
                decoderOffsetSlider("Sharpness", \.sharpness, defaultValue: defaults.sharpness)
                    .help("RAW sharpness amount: 0 disables sharpening; 1 is the maximum. Starts at the photo’s decoder default.")
                decoderOffsetSlider("Detail contrast", \.contrast, defaultValue: defaults.detailContrast)
                    .help("Local contrast at edges: 0 is none; 1 is the maximum. Starts at the photo’s decoder default.")
                // RAW 9 handles these itself on the cameras seen so far; they show only
                // when the decoder reports that it takes a value.
                if defaults.isColorNoiseReductionSupported {
                    decoderSlider("Color noise", \.colorNoiseReduction, defaultValue: defaults.colorNoiseReduction)
                }
                if defaults.isDetailSupported {
                    decoderSlider("Detail", \.detail, defaultValue: defaults.detail)
                }
                if defaults.isMoireReductionSupported {
                    decoderSlider("Moiré reduction", \.moireReduction, defaultValue: defaults.moireReduction)
                }
                if defaults.isDespeckleSupported {
                    decoderSlider("Despeckle", \.despeckle, defaultValue: defaults.despeckle)
                }
            }
            rawControlGroup("Lens") {
                decoderToggle("Lens correction", \.lensCorrection,
                              defaultValue: toneDefaults.lensCorrection, isSupported: toneDefaults.isLensCorrectionSupported)
                    .help("Correct distortion and vignetting from the lens profile.")
            }
            DisclosureGroup("Advanced", isExpanded: $showsAdvanced) {
                VStack(alignment: .leading, spacing: 10) {
                    decoderToggle("Highlight recovery", \.highlightRecovery,
                                  defaultValue: toneDefaults.highlightRecovery, isSupported: toneDefaults.isHighlightRecoverySupported)
                        .help("Reconstruct clipped highlights from the remaining channels.")
                    decoderToggle("Gamut mapping", \.gamutMapping,
                                  defaultValue: toneDefaults.gamutMapping, isSupported: true)
                        .help("Compress out-of-gamut colors into the output color space instead of clipping them.")
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption)
            .padding(.horizontal, 12)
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

    /// A 0...1 decoder amount saved as an offset from the photo's default. Older sidecars can
    /// store offsets beyond the limits; they stay as saved until the user edits them.
    private func decoderOffsetSlider(_ title: String, _ field: WritableKeyPath<RAW9Adjustments, Double>,
                                     defaultValue: Double) -> RAWAdjustmentSlider {
        slider(title, range: 0 ... 1, fractionDigits: 2,
               value: { min(1, max(0, defaultValue + $0.adjustment(field))) },
               set: { $0.raw9Adjustments[keyPath: field] = $1 - defaultValue },
               reset: { $0.raw9Adjustments[keyPath: field] = 0 })
    }

    /// A 0...1 decoder amount where nil keeps the photo's default.
    private func decoderSlider(_ title: String, _ field: WritableKeyPath<RAW9Adjustments, Double?>,
                               defaultValue: Double) -> RAWAdjustmentSlider {
        slider(title, range: 0 ... 1, fractionDigits: 2,
               value: { min(1, max(0, $0.adjustment(field) ?? defaultValue)) },
               set: { $0.raw9Adjustments[keyPath: field] = $1 },
               reset: { $0.raw9Adjustments[keyPath: field] = nil })
    }

    /// Replaces a contrast saved by an earlier version, in one edit.
    private static func setContrast(_ contrast: Double?, in session: RAW9EditingSession) {
        var adjustments = session.raw9Adjustments
        adjustments.toneContrast = contrast
        adjustments.overallContrast = nil
        session.raw9Adjustments = adjustments
    }

    private func decoderToggle(_ title: String, _ field: WritableKeyPath<RAW9Adjustments, Bool?>,
                               defaultValue: Bool, isSupported: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            RAWAdjustmentToggle(title: title, field: field, defaultValue: defaultValue)
                .disabled(!isSupported)
            if toneDefaults.isLoaded, !isSupported {
                Text("Unavailable for this photo")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Spreads color temperature evenly to the eye (in mireds, 1,000,000 / K), so daylight values
/// get most of the slider. Negative, so warmer settings stay to the right.
nonisolated enum RAW9TemperatureScale {
    static let range = position(kelvin: 2000) ... position(kelvin: 50000)

    static func position(kelvin: Double) -> Double {
        -1_000_000 / min(50000, max(2000, kelvin))
    }

    /// Rounded to 10 K.
    static func kelvin(position: Double) -> Double {
        let kelvin = -1_000_000 / min(range.upperBound, max(range.lowerBound, position))
        return min(50000, max(2000, (kelvin / 10).rounded() * 10))
    }
}

/// Says that the photo still has a contrast from before the contrast curve.
private struct EarlierContrastNote: View {
    @Environment(RAW9EditingSession.self) private var raw9

    var body: some View {
        if let contrast = raw9.adjustment(\.overallContrast), contrast != 1 {
            Text("Uses contrast from an earlier version. Move the slider to replace it, or double-click to remove it.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
    /// The number beside the title, when the slider runs on another scale.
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

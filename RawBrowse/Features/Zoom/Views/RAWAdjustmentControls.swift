import SwiftUI

/// The white balance, light, color and detail sliders of the RAW editing panel.
struct RAWAdjustmentControls: View {
    @Environment(RAW9EditingSession.self) private var raw9

    let cameraTemperature: Double
    let cameraTint: Double
    let toneDefaults: RAW9ToneDefaults
    @Binding var isPickingWhiteBalance: Bool
    let isWhiteBalancePickerDisabled: Bool
    /// Called when the user starts or stops dragging a slider.
    let onEditingChanged: (Bool) -> Void
    @AppStorage("raw9.showsMoreDetailControls") private var showsMoreDetail = false

    var body: some View {
        @Bindable var raw9 = raw9
        VStack(spacing: 14) {
            rawControlGroup("White balance") {
                adjustmentSlider("Temp K", value: Binding(
                    get: { raw9.raw9Adjustments.temperature ?? cameraTemperature },
                    set: { raw9.raw9Adjustments.temperature = $0 },
                ), range: 2000 ... 50000, fractionDigits: 0, reset: { raw9.raw9Adjustments.temperature = nil })
                adjustmentSlider("Tint", value: Binding(
                    get: { raw9.raw9Adjustments.tint ?? cameraTint },
                    set: { raw9.raw9Adjustments.tint = $0 },
                ), range: -150 ... 150, reset: { raw9.raw9Adjustments.tint = nil })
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
                adjustmentSlider("Exposure", value: $raw9.raw9Adjustments.exposure, range: -5 ... 5, reset: { raw9.raw9Adjustments.exposure = 0 })
                    .help("Exposure compensation in stops. Zero preserves the default; move left to darken or right to brighten.")
                adjustmentSlider("Contrast", value: Binding(
                    get: {
                        let offset = min(2, max(0, raw9.raw9Adjustments.overallContrast ?? 1)) - 1
                        return offset < 0 ? -sqrt(-offset) : sqrt(offset)
                    },
                    // Give small changes near neutral more slider travel.
                    set: { raw9.raw9Adjustments.overallContrast = 1 + $0 * abs($0) },
                ), range: -1 ... 1, fractionDigits: 2,
                displayedValue: raw9.raw9Adjustments.overallContrast ?? 1, reset: { raw9.raw9Adjustments.overallContrast = nil })
                    .help("Contrast: 1 is neutral. Fine adjustment near the center; the full range is 0 to 2.")
                adjustmentSlider("Shadows", value: Binding(
                    get: { raw9.raw9Adjustments.shadowBoost ?? toneDefaults.shadowBoost },
                    set: { raw9.raw9Adjustments.shadowBoost = $0 },
                ), range: 0 ... 2, reset: { raw9.raw9Adjustments.shadowBoost = nil })
                    .disabled((raw9.raw9Adjustments.globalToneMap ?? toneDefaults.globalToneMap) == 0)
                    .help("Shadow amount starts at the photo’s decoder default. Lower values darken shadows; higher values lighten them. Requires a nonzero tone curve.")
                adjustmentSlider("Tone curve", value: Binding(
                    get: { raw9.raw9Adjustments.globalToneMap ?? toneDefaults.globalToneMap },
                    set: { raw9.raw9Adjustments.globalToneMap = $0 },
                ), range: 0 ... 1, reset: { raw9.raw9Adjustments.globalToneMap = nil })
                    .help("RAW tone curve: 0 is linear; 1 is the full default curve. This is an amount, not a centered adjustment.")
                decoderSlider("Local tone map", value: $raw9.raw9Adjustments.localToneMap,
                              defaultValue: toneDefaults.localToneMap, isSupported: toneDefaults.isLocalToneMapSupported)
                    .help("Local tone mapping amount: 0 disables it; 1 is the maximum. Starts at the photo’s decoder default.")
                decoderToggle("Highlight recovery", value: $raw9.raw9Adjustments.highlightRecovery,
                              defaultValue: toneDefaults.highlightRecovery, isSupported: toneDefaults.isHighlightRecoverySupported)
                    .help("Reconstruct clipped highlights from the remaining channels.")
            }
            rawControlGroup("Color") {
                adjustmentSlider("Saturation", value: Binding(
                    get: { raw9.raw9Adjustments.saturation ?? 1 },
                    set: { raw9.raw9Adjustments.saturation = $0 },
                ), range: 0 ... 2, reset: { raw9.raw9Adjustments.saturation = nil })
                adjustmentSlider("Vibrance", value: Binding(
                    get: { raw9.raw9Adjustments.vibrance ?? 0 },
                    set: { raw9.raw9Adjustments.vibrance = $0 },
                ), range: -1 ... 1, reset: { raw9.raw9Adjustments.vibrance = nil })
            }
            rawControlGroup("Detail") {
                adjustmentSlider("Noise", value: decoderOffsetBinding($raw9.raw9Adjustments.noiseReduction, defaultValue: toneDefaults.noiseReduction),
                                 range: -toneDefaults.noiseReduction ... (1 - toneDefaults.noiseReduction), reset: { raw9.raw9Adjustments.noiseReduction = 0 })
                adjustmentSlider("Sharpness", value: Binding(
                    get: { min(1, max(0, toneDefaults.sharpness + raw9.raw9Adjustments.sharpness)) },
                    set: { raw9.raw9Adjustments.sharpness = $0 - toneDefaults.sharpness },
                ), range: 0 ... 1, fractionDigits: 2, reset: { raw9.raw9Adjustments.sharpness = 0 })
                    .help("RAW sharpness amount: 0 disables sharpening; 1 is the maximum. Starts at the photo’s decoder default.")
                adjustmentSlider("Detail contrast", value: decoderOffsetBinding($raw9.raw9Adjustments.contrast, defaultValue: toneDefaults.detailContrast),
                                 range: -toneDefaults.detailContrast ... (1 - toneDefaults.detailContrast), reset: { raw9.raw9Adjustments.contrast = 0 })
                decoderSlider("Color noise", value: $raw9.raw9Adjustments.colorNoiseReduction,
                              defaultValue: toneDefaults.colorNoiseReduction, isSupported: toneDefaults.isColorNoiseReductionSupported,
                              unsupportedNote: "Automatic with RAW 9")
                DisclosureGroup("More detail", isExpanded: $showsMoreDetail) {
                    VStack(spacing: 10) {
                        decoderSlider("Detail", value: $raw9.raw9Adjustments.detail,
                                      defaultValue: toneDefaults.detail, isSupported: toneDefaults.isDetailSupported)
                        decoderSlider("Moiré reduction", value: $raw9.raw9Adjustments.moireReduction,
                                      defaultValue: toneDefaults.moireReduction, isSupported: toneDefaults.isMoireReductionSupported)
                        decoderSlider("Despeckle", value: $raw9.raw9Adjustments.despeckle,
                                      defaultValue: toneDefaults.despeckle, isSupported: toneDefaults.isDespeckleSupported)
                    }
                    .padding(.top, 8)
                }
                .font(.caption)
            }
            rawControlGroup("RAW options") {
                decoderToggle("Lens correction", value: $raw9.raw9Adjustments.lensCorrection,
                              defaultValue: toneDefaults.lensCorrection, isSupported: toneDefaults.isLensCorrectionSupported)
                    .help("Correct distortion and vignetting from the lens profile.")
                decoderToggle("Gamut mapping", value: $raw9.raw9Adjustments.gamutMapping,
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

    /// Older sidecars can store offsets beyond the decoder's limits. Display their
    /// effective value without rewriting the saved adjustment until the user edits it.
    private func decoderOffsetBinding(_ value: Binding<Double>, defaultValue: Double) -> Binding<Double> {
        Binding(get: { min(1 - defaultValue, max(-defaultValue, value.wrappedValue)) },
                set: { value.wrappedValue = $0 })
    }

    /// A 0...1 decoder amount where nil keeps the photo's default.
    private func decoderSlider(_ title: String, value: Binding<Double?>, defaultValue: Double, isSupported: Bool,
                               unsupportedNote: String = "Unavailable with RAW 9") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            adjustmentSlider(title, value: Binding(
                get: { min(1, max(0, value.wrappedValue ?? defaultValue)) },
                set: { value.wrappedValue = $0 },
            ), range: 0 ... 1, fractionDigits: 2, reset: { value.wrappedValue = nil })
                .disabled(!isSupported)
            unsupportedLabel(isSupported: isSupported, note: unsupportedNote)
        }
    }

    private func decoderToggle(_ title: String, value: Binding<Bool?>, defaultValue: Bool, isSupported: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle(title, isOn: Binding(
                get: { value.wrappedValue ?? defaultValue },
                // Storing the default as nil keeps later decoder defaults in effect.
                set: { value.wrappedValue = $0 == defaultValue ? nil : $0 },
            ))
            .toggleStyle(.switch)
            .font(.caption)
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

    private func adjustmentSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, fractionDigits: Int = 1,
                                  displayedValue: Double? = nil, reset: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                Text(title)
                Spacer(minLength: 8)
                Text(displayedValue ?? value.wrappedValue, format: .number.precision(.fractionLength(fractionDigits)))
                    .monospacedDigit()
            }
            .font(.caption)
            Slider(value: value, in: range, onEditingChanged: onEditingChanged)
                .simultaneousGesture(TapGesture(count: 2).onEnded { reset() })
                .help("Double-click to reset to the default value")
                .accessibilityAction(named: Text("Reset to default"), reset)
                .accessibilityLabel(title)
                .accessibilityValue((displayedValue ?? value.wrappedValue).formatted(.number.precision(.fractionLength(fractionDigits))))
        }
        .frame(maxWidth: .infinity)
    }
}

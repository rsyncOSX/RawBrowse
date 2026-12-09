import CoreGraphics
import SwiftUI

struct BrowserHistogramView: View {
    let image: CGImage

    @State private var normalizedBins: [CGFloat] = []
    @State private var clipping = BrowserHistogramClipping()

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .clipShape(.rect(cornerRadius: 4))

            BrowserHistogramPath(bins: normalizedBins)
                .fill(
                    LinearGradient(
                        colors: [.cyan.opacity(0.9), .purple.opacity(0.85)],
                        startPoint: .top,
                        endPoint: .bottom,
                    ),
                )
                .padding(2)

            VStack {
                HStack {
                    clippingMarker(
                        fraction: clipping.shadows,
                        isWarning: clipping.isShadowWarning,
                        color: .blue,
                        name: "Shadow",
                    )
                    Spacer()
                    clippingMarker(
                        fraction: clipping.highlights,
                        isWarning: clipping.isHighlightWarning,
                        color: .red,
                        name: "Highlight",
                    )
                }
                Spacer()
            }
            .padding(4)
        }
        .frame(height: 82)
        .task(id: imageIdentifier) {
            async let bins = BrowserHistogramCalculator.normalizedLuminanceHistogram(from: image)
            async let clipped = BrowserHistogramCalculator.clipping(from: image)
            let (loadedBins, loadedClipping) = await (bins, clipped)
            guard !Task.isCancelled else { return }
            normalizedBins = loadedBins
            clipping = loadedClipping
        }
        .accessibilityLabel("Histogram")
    }

    private func clippingMarker(fraction: Double, isWarning: Bool, color: Color, name: String) -> some View {
        let percent = (fraction * 100).formatted(.number.precision(.fractionLength(fraction < 0.01 ? 2 : 1)))
        return HStack(spacing: 3) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "triangle")
                .foregroundStyle(isWarning ? color : .secondary.opacity(0.5))
            if isWarning {
                Text("\(percent) %")
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
        }
        .font(.system(size: 9, weight: .semibold))
        .padding(.horizontal, 3)
        .padding(.vertical, 1)
        .background(isWarning ? .black.opacity(0.45) : .clear, in: .rect(cornerRadius: 3))
        .help("\(name) clipping: \(percent) % of pixels")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) clipping")
        .accessibilityValue("\(percent) percent of pixels")
    }

    private var imageIdentifier: Int {
        ObjectIdentifier(image).hashValue
    }
}

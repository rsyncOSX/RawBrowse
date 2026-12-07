import SwiftUI

struct RAWDecodeBadgeView: View {
    let isReduced: Bool

    let renderSeconds: Double?
    let isPreparing: Bool
    let isPreparingPreview: Bool

    private var title: Text {
        if isPreparing {
            isPreparingPreview ? Text("Preparing RAW preview…") : Text("Preparing full-detail RAW…")
        } else if let renderSeconds {
            isReduced
                ? Text("RAW Preview · \(renderSeconds, format: .number.precision(.fractionLength(1))) s")
                : Text("RAW Full detail · \(renderSeconds, format: .number.precision(.fractionLength(1))) s")
        } else {
            isReduced ? Text("RAW Preview") : Text("RAW Full detail")
        }
    }

    var body: some View {
        Label {
            title
        } icon: {
            if isPreparing {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: isReduced ? "photo" : "viewfinder")
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .monospaced))
        .foregroundStyle(.white)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(ZoomBadgeStyle.fill, in: Capsule())
        .fixedSize()
        .help(isReduced
            ? Text("Processed at a resolution suited to this view to reduce processing time. Zoom in to load full detail. Time measures the latest render request, including cache retrieval.")
            : Text("Processed at native resolution for full detail. Time measures the latest render request, including cache retrieval."))
    }
}

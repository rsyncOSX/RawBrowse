import AppKit
import SwiftUI

struct BrowserThumbnailCell: View {
    let file: BrowserFileItem
    let isFocused: Bool
    let isSelected: Bool
    let thumbnailSize: Int
    let displayPath: String?
    var showsRAW9Badge = false
    /// Find Sharpest's verdict, when this frame was in the latest review.
    var assessment: DeepAIReviewAssessment?
    /// `-1` reject, `0` none, `1...5` stars.
    var rating = 0
    /// From the soft-frame check, when this frame's burst is checked.
    var softFrameMarks: SoftFrameMarks?
    var highlightedMark: SoftFrameMarkKind?

    @State private var presentation = ThumbnailPresentationModel()

    var body: some View {
        let request = ThumbnailRequest(url: file.url, targetSize: thumbnailSize)
        VStack(alignment: .leading, spacing: 6) {
            thumbnail

            Text(displayPath ?? file.name)
                .font(.caption)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect)
        .task(id: request) {
            await presentation.load(request: request) {
                if let cached = await MemoryImageCache.shared.thumbnail(for: request.url, maxPixelSize: request.targetSize) {
                    return cached
                }
                return await BrowserImageLoader.shared.thumbnail(for: request.url, targetSize: request.targetSize)
            }
        }
        .onDisappear { presentation.invalidate() }
    }

    private var thumbnail: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    thumbnailContent
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .clipShape(.rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(borderColor, lineWidth: isSelected ? 3 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: isFocused ? "checkmark.circle.fill" : "checkmark.circle")
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)
                        .padding(6)
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    if let mark = softFrameMarks?.shownMark(highlighting: highlightedMark) {
                        SoftFrameBadge(title: mark.title, help: mark.help, isHighlighted: mark == highlightedMark)
                    }
                    if let assessment {
                        DeepAIReviewVerdictBadge(assessment: assessment)
                    }
                }
                .padding(6)
            }
            .overlay(alignment: .bottomTrailing) {
                RatingBadge(rating: rating)
                    .padding(6)
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    if showsRAW9Badge {
                        RAW9ThumbnailBadge(url: file.url)
                    }
                    if softFrameMarks?.isSharpest == true {
                        SoftFrameBadge(title: String(localized: "Sharpest"),
                                       help: String(localized: "Highest measured sharpness in this burst."))
                    }
                }
                .padding(6)
            }
    }

    private var borderColor: Color {
        if isFocused {
            return .accentColor
        }
        if isSelected {
            return .accentColor.opacity(0.72)
        }
        return .primary.opacity(0.08)
    }

    @ViewBuilder
    private var thumbnailContent: some View {
        if let image = presentation.image {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .clipped()
        } else if presentation.isLoading {
            ProgressView()
                .controlSize(.small)
        } else {
            Image(systemName: "photo")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
        }
    }
}

private struct RAW9ThumbnailBadge: View {
    let url: URL

    @State private var supportedURL: URL?

    var body: some View {
        // Keep a concrete view mounted so its task runs before support is known.
        Text("RAW 9")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.black.opacity(0.7), in: .rect(cornerRadius: 4))
            .opacity(supportedURL == url ? 1 : 0)
            .accessibilityLabel("Supports RAW 9")
            .accessibilityHidden(supportedURL != url)
            .allowsHitTesting(false)
            .task(id: url) {
                supportedURL = nil
                let isSupported = await RAW9Support.isSupported(for: url)
                guard !Task.isCancelled else { return }
                supportedURL = isSupported ? url : nil
            }
    }
}

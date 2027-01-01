import SwiftUI

/// A mark from the soft-frame check on a thumbnail, in yellow when highlighted.
struct SoftFrameBadge: View {
    let title: String
    let help: String
    var isHighlighted = false

    var body: some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(isHighlighted ? Color.black : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: 4).fill(Color.yellow)
                } else {
                    RoundedRectangle(cornerRadius: 4).fill(.regularMaterial)
                }
            }
            .help(help)
    }
}

/// Picks which mark from the soft-frame check is drawn in color.
struct SoftFrameHighlightMenu: View {
    @Environment(SoftFrameCheck.self) private var check

    var body: some View {
        @Bindable var check = check
        Menu {
            Picker("Highlight", selection: $check.highlightedMark) {
                ForEach(SoftFrameMarkKind.allCases, id: \.self) { mark in
                    Text(verbatim: "\(mark.title) (\(check.count(of: mark)))")
                        .tag(SoftFrameMarkKind?.some(mark))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Reset Highlight") { check.highlightedMark = nil }
                .disabled(check.highlightedMark == nil)
        } label: {
            Label(check.highlightedMark?.title ?? String(localized: "Highlight"), systemImage: "highlighter")
                .labelStyle(.titleAndIcon)
        }
        // Fixed, so choosing another mark does not move the toolbar.
        .frame(width: 140)
        .help("Color one kind of mark on the thumbnails.")
        .accessibilityValue(check.highlightedMark?.title ?? "")
    }
}

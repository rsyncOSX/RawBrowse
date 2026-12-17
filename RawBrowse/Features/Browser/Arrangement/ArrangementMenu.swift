import SwiftUI

/// Toolbar menu that sorts and filters the open folder.
struct ArrangementMenu: View {
    @Environment(BrowserArrangement.self) private var arrangement
    @Environment(CLIPFeatureModel.self) private var clip

    var body: some View {
        @Bindable var arrangement = arrangement

        Menu {
            Picker("Sort By", selection: $arrangement.sortKey) {
                Text("Name").tag(BrowserSortKey.name)
                Text("Capture Time").tag(BrowserSortKey.captureTime)
            }
            .pickerStyle(.inline)
            Picker("Order", selection: $arrangement.isDescending) {
                Text("Ascending").tag(false)
                Text("Descending").tag(true)
            }
            .pickerStyle(.inline)
            Picker("Rating", selection: $arrangement.minimumRating) {
                Text("All Ratings").tag(0)
                ForEach(1 ... 5, id: \.self) { stars in
                    Text(stars == 5 ? "★★★★★" : "\(String(repeating: "★", count: stars)) and up").tag(stars)
                }
            }
            .pickerStyle(.inline)
            Toggle("Hide Rejected", isOn: $arrangement.hidesRejects)
        } label: {
            Label("Sort and Filter", systemImage: arrangement.isFiltering
                ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .disabled(clip.isShowingSemanticResults)
        .help(clip.isShowingSemanticResults
            ? "Search results are ordered by how well they match"
            : "Sort the folder, or show only photos with a star rating")
    }
}

/// Read-only star rating or reject mark on a thumbnail.
struct RatingBadge: View {
    let rating: Int

    var body: some View {
        if rating != 0 {
            Group {
                if rating < 0 {
                    Label("Rejected", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.red)
                } else {
                    Text(String(repeating: "★", count: rating))
                        .foregroundStyle(.yellow)
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(.black.opacity(0.7), in: .rect(cornerRadius: 4))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(XMPRatingInfo(value: rating, source: .embedded).accessibilityText)
            .allowsHitTesting(false)
        }
    }
}

import SwiftUI

/// Runs `content` in its own `body`, so the observable state it reads is
/// tracked for this view alone instead of for the view that contains it.
///
/// SwiftUI re-runs a view's whole `body` when any observable property read
/// there changes. Large views that read many models (selection, zoom, RAW
/// adjustments) were rebuilt completely for each slider tick or selection
/// change. Wrapping a section in a scope limits that rebuild to the section.
///
/// When the containing view re-runs for its own reasons, the scope re-runs
/// too (its closure always counts as changed), so behavior is unchanged.
struct ObservationScope<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
    }
}

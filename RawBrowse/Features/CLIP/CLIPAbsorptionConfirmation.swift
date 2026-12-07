import SwiftUI

/// Asks before indexing a folder whose subfolders hold their own indexes.
/// Each view that starts indexing attaches it with its own `origin`, so only
/// that view presents the dialog.
struct CLIPAbsorptionConfirmation: ViewModifier {
    @Environment(CLIPFeatureModel.self) private var clip
    let origin: CLIPIndexingOrigin

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Replace indexes in subfolders?",
            isPresented: isPresented,
            titleVisibility: .visible,
            presenting: clip.pendingIndexAbsorption,
        ) { pending in
            Button("Index and Replace") {
                clip.confirmIndexing(pending)
            }
            Button("Cancel", role: .cancel) {
                clip.cancelPendingIndexing()
            }
        } message: { pending in
            Text(message(for: pending))
        }
    }

    private var isPresented: Binding<Bool> {
        Binding {
            clip.pendingIndexAbsorption?.origin == origin
        } set: { isShown in
            if !isShown, clip.pendingIndexAbsorption?.origin == origin {
                clip.cancelPendingIndexing()
            }
        }
    }

    private func message(for pending: CLIPPendingIndexAbsorption) -> String {
        let name = pending.directory.lastPathComponent
        let count = pending.nestedDirectories.count
        let indexes = count == 1 ? String(localized: "1 index") : String(localized: "\(count) indexes")
        return String(localized: """
        Indexing \(name) replaces \(indexes) in its subfolders (\(pending.nestedFolderList())). \
        Their images are reused, and the old indexes are moved to the Trash.
        """)
    }
}

extension View {
    func clipAbsorptionConfirmation(origin: CLIPIndexingOrigin) -> some View {
        modifier(CLIPAbsorptionConfirmation(origin: origin))
    }
}

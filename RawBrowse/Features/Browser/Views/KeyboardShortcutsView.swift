import SwiftUI

/// Every function that has a key, on one sheet. Opened with ? or ⌘/.
struct KeyboardShortcutsView: View {
    @Environment(\.dismiss) private var dismiss

    private struct Section {
        let title: LocalizedStringKey
        let rows: [(name: LocalizedStringKey, keys: String)]
    }

    private let columns: [[Section]] = [
        [
            Section(title: "Browse", rows: [
                ("Move", "← → ↑ ↓"),
                ("Preview, or close the photo", "Space"),
                ("Full screen on / off", "Return"),
                ("Compare", "⌘K"),
                ("Close-ups", "C"),
                ("Copy originals", "⌘C"),
                ("Show in Finder", "⌥⌘R"),
                ("Refresh folder", "⇧⌘R"),
            ]),
        ],
        [
            Section(title: "Zoom", rows: [
                ("Show or hide controls", "H"),
                ("Fit", "0"),
                ("Zoom in / out", "+ −"),
                ("Camera JPG / RAW", "J R"),
                ("Unedited RAW", "\\"),
                ("Copy / paste RAW 9 settings", "⌘C ⌘V"),
                ("Paste with crop", "⇧⌘V"),
                ("Undo / redo RAW 9 edit", "⌘Z ⇧⌘Z"),
                ("Close", "Esc"),
            ]),
            Section(title: "Overlays", rows: [
                ("Info and histogram", "E"),
                ("Focus point", "A"),
                ("Subject outline", "S"),
            ]),
        ],
        [
            Section(title: "Find and check", rows: [
                ("Search by description", "⌘F"),
                ("Find similar images", "⇧⌘F"),
                ("Find sharpest", "⇧⌘S"),
                ("Next possibly soft frame", "V"),
            ]),
            Section(title: "Compare", rows: [
                ("Zoom in / out / fit", "+ − 0"),
                ("RAW / camera previews", "R J"),
                ("Close", "Esc"),
            ]),
            Section(title: "Help", rows: [
                ("This sheet", "? or ⌘/"),
            ]),
        ],
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Keyboard Shortcuts").font(.title2.bold())
            HStack(alignment: .top, spacing: 32) {
                ForEach(columns.indices, id: \.self) { column in
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(columns[column].indices, id: \.self) { section in
                            sectionView(columns[column][section])
                        }
                    }
                    .frame(width: 250, alignment: .leading)
                }
            }
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(24)
    }

    private func sectionView(_ section: Section) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section.title).font(.headline)
            ForEach(section.rows.indices, id: \.self) { index in
                let row = section.rows[index]
                HStack {
                    Text(row.name)
                    Spacer()
                    Text(row.keys)
                        .font(.body.monospaced())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

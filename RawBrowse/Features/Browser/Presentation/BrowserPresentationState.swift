import Observation

/// Tabs of the Settings window, so other views can open a particular one.
enum SettingsTab: Hashable {
    case memory, cache, aiModels, images, catalogs, clipIndexes
}

/// What the main window and Settings show, shared with the menu bar commands.
@Observable @MainActor
final class BrowserPresentationState {
    /// The Checks popover: CLIP index and soft frames.
    var isChecksPresented = false
    var isShortcutSheetPresented = false
    var isExportQueuePresented = false
    var isCloseUpsPresented = false
    var settingsTab = SettingsTab.memory
}

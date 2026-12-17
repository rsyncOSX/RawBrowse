import AppKit
import SwiftUI

@main
struct RawBrowseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = FileBrowserViewModel(arrangement: BrowserArrangement(defaults: .standard))

    var body: some Scene {
        Window("RawBrowse", id: "main-window") {
            FileBrowserView()
                .browserWorkspace(viewModel)
                .disabled(viewModel.isShuttingDown)
                .background(.windowBackground)
                .task {
                    appDelegate.prepareForTermination = { await viewModel.prepareForTermination() }
                    await viewModel.loadIfNeeded()
                }
        }
        .defaultSize(width: 1100, height: 760)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            RawBrowseCommands(viewModel: viewModel)
        }

        Settings {
            SettingsView()
                .browserWorkspace(viewModel)
                .disabled(viewModel.isShuttingDown)
        }

        Window("About RawBrowse", id: "about-window") {
            AboutRawBrowseView()
                .background(.windowBackground)
        }
        .windowResizability(.contentSize)
    }
}

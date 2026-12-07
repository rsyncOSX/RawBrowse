import AppKit
import Foundation

/// A fixed starting point in the sidebar: the user's home folder or a mounted
/// disk. The sandbox only lets RawBrowse list it after the user grants access
/// once through an Open panel.
nonisolated struct SidebarLocation: Equatable, Identifiable, Sendable {
    enum Kind: Equatable, Sendable {
        case home
        case volume(isRemovable: Bool)
    }

    let url: URL
    let name: String
    let kind: Kind

    var id: URL {
        url
    }

    var systemImage: String {
        switch kind {
        case .home: "house"
        case .volume(isRemovable: true): "externaldrive"
        case .volume(isRemovable: false): "internaldrive"
        }
    }

    init(url: URL, name: String, kind: Kind) {
        self.url = url.standardizedFileURL
        self.name = name
        self.kind = kind
    }

    /// Home first, then mounted disks other than the startup disk, by name.
    static func current() -> [SidebarLocation] {
        let home = realHomeDirectory()
        let keys: [URLResourceKey] = [
            .volumeLocalizedNameKey, .volumeIsRootFileSystemKey, .volumeIsBrowsableKey,
            .volumeIsRemovableKey, .volumeIsEjectableKey,
        ]
        let volumes = (FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes],
        ) ?? []).compactMap { url -> SidebarLocation? in
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.volumeIsRootFileSystem != true, values?.volumeIsBrowsable != false else { return nil }
            let removable = values?.volumeIsRemovable == true || values?.volumeIsEjectable == true
            return SidebarLocation(
                url: url,
                name: values?.volumeLocalizedName ?? url.lastPathComponent,
                kind: .volume(isRemovable: removable),
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return [SidebarLocation(url: home, name: home.lastPathComponent, kind: .home)] + volumes
    }

    /// The user's home folder. Inside the sandbox `homeDirectoryForCurrentUser`
    /// is the app container, so read the account's home instead.
    static func realHomeDirectory() -> URL {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return URL(filePath: String(cString: directory), directoryHint: .isDirectory)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }
}

/// Asks the user, once per place, to let RawBrowse read a folder.
@MainActor
enum FolderAccessPanel {
    /// Shows an Open panel already pointing at `url` and returns the folder the
    /// user allowed, or nil when they cancel.
    static func request(_ url: URL, name: String) async -> URL? {
        let panel = NSOpenPanel()
        panel.directoryURL = url
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = String(localized: "Allow Access")
        panel.message = String(localized: """
        RawBrowse needs your permission once to browse \(name). Click Allow Access \
        to show its folders and photos in the sidebar.
        """)
        let response = await withCheckedContinuation { continuation in
            panel.begin { continuation.resume(returning: $0) }
        }
        return response == .OK ? panel.url?.standardizedFileURL : nil
    }
}

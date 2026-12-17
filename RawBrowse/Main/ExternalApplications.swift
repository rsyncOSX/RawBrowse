import AppKit
import UniformTypeIdentifiers

/// An installed app that can open a photo.
struct ExternalApplication: Identifiable {
    let url: URL
    let name: String
    let icon: NSImage
    let isDefault: Bool

    var id: URL {
        url
    }
}

/// Finder and the other apps on this Mac that open photos. Nothing here
/// changes a file; the other app gets the original.
@MainActor
enum ExternalApplications {
    private static var cache: [String: (date: Date, applications: [ExternalApplication])] = [:]

    /// Apps for the type of `file`: the default one first, the rest by name.
    /// Kept for a minute, because every context menu asks.
    static func applications(for file: URL) -> [ExternalApplication] {
        let fileExtension = file.pathExtension.lowercased()
        if let cached = cache[fileExtension], cached.date.timeIntervalSinceNow > -60 {
            return cached.applications
        }
        guard let type = UTType(filenameExtension: fileExtension) else { return [] }
        let workspace = NSWorkspace.shared
        let preferred = workspace.urlForApplication(toOpen: type)?.standardizedFileURL
        var seen: Set<String> = []
        let applications = workspace.urlsForApplications(toOpen: type)
            .map(\.standardizedFileURL)
            .filter { $0 != Bundle.main.bundleURL.standardizedFileURL }
            .compactMap { url -> ExternalApplication? in
                // Copies of one app, such as backups, are listed once.
                guard seen.insert(Bundle(url: url)?.bundleIdentifier ?? url.path).inserted else { return nil }
                let icon = workspace.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                let name = FileManager.default.displayName(atPath: url.path).replacing(/\.app$/, with: "")
                return ExternalApplication(url: url, name: name, icon: icon, isDefault: url == preferred)
            }
            .sorted {
                $0.isDefault != $1.isDefault ? $0.isDefault : $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        cache[fileExtension] = (.now, applications)
        return applications
    }

    static func showInFinder(_ files: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    static func open(_ files: [URL], with application: ExternalApplication) async throws {
        _ = try await NSWorkspace.shared.open(files, withApplicationAt: application.url,
                                              configuration: NSWorkspace.OpenConfiguration())
    }
}

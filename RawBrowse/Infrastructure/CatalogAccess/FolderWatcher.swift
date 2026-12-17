import CoreServices
import Foundation
import RawParserKit

/// What changed directly inside a watched folder.
nonisolated struct FolderChange: Equatable, Sendable {
    /// Names of files and subfolders that were added, removed, renamed or written.
    var names: Set<String> = []
    /// Set when macOS could not say what changed, so every file may differ.
    var affectsEverything = false

    var isEmpty: Bool {
        names.isEmpty && !affectsEverything
    }

    mutating func formUnion(_ other: FolderChange) {
        names.formUnion(other.names)
        affectsEverything = affectsEverything || other.affectsEverything
    }

    /// Keeps supported images, XMP sidecars (they hold ratings) and visible
    /// subfolders directly inside `root`. RAW 9 sidecars, index files and anything deeper do not affect the grid.
    static func make(root: String, events: [(path: String, flags: Int)]) -> FolderChange {
        let extensions = RawFormatRegistry.allExtensions.union(SupportedFileType.renderedImageExtensions).union(["xmp"])
        let lostTrack = kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
            | kFSEventStreamEventFlagUnmount
        let entryChanged = kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved
            | kFSEventStreamEventFlagItemRenamed
        var change = FolderChange()
        for (path, flags) in events {
            if flags & lostTrack != 0 {
                if path == "/" || path == root || root.hasPrefix(path + "/") {
                    change.affectsEverything = true
                }
                continue
            }
            let item = path as NSString
            guard item.deletingLastPathComponent == root, !item.lastPathComponent.hasPrefix(".") else { continue }
            let isFolderEntry = flags & kFSEventStreamEventFlagItemIsDir != 0 && flags & entryChanged != 0
            if isFolderEntry || extensions.contains(item.pathExtension.lowercased()) {
                change.names.insert(item.lastPathComponent)
            }
        }
        return change
    }
}

/// Reports changes made to one folder by Finder, Terminal or other apps.
/// Watching stops when the watcher is released.
@MainActor
final class FolderWatcher {
    private let stream: FSEventStreamRef
    /// Keeps the sandbox grant open for as long as the folder is watched.
    private let access: CatalogAccessLease?

    init?(url: URL, access: CatalogAccessLease?, onChange: @escaping @MainActor (FolderChange) -> Void) {
        // FSEvents reports physical paths, for example /private/var for /var.
        guard let resolved = realpath(url.path, nil) else { return nil }
        defer { free(resolved) }
        let handler = FolderEventHandler(root: String(cString: resolved), onChange: onChange)
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: retainFolderEventHandler,
            release: releaseFolderEventHandler,
            copyDescription: nil,
        )
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagWatchRoot
        guard let stream = FSEventStreamCreate(
            nil, receiveFolderEvents, &context, [handler.root] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5, FSEventStreamCreateFlags(flags),
        ) else { return nil }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "no.blogspot.RawBrowse.FolderWatcher", qos: .utility))
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.stream = stream
        self.access = access
    }

    isolated deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

private final nonisolated class FolderEventHandler: Sendable {
    let root: String
    let onChange: @MainActor (FolderChange) -> Void

    init(root: String, onChange: @escaping @MainActor (FolderChange) -> Void) {
        self.root = root
        self.onChange = onChange
    }
}

/// C callbacks run on the stream's own queue, so they must not be MainActor isolated.
private nonisolated func retainFolderEventHandler(_ info: UnsafeRawPointer?) -> UnsafeRawPointer? {
    guard let info else { return nil }
    _ = Unmanaged<FolderEventHandler>.fromOpaque(info).retain()
    return info
}

private nonisolated func releaseFolderEventHandler(_ info: UnsafeRawPointer?) {
    guard let info else { return }
    Unmanaged<FolderEventHandler>.fromOpaque(info).release()
}

private nonisolated func receiveFolderEvents(
    _: ConstFSEventStreamRef,
    info: UnsafeMutableRawPointer?,
    count: Int,
    paths: UnsafeMutableRawPointer,
    flags: UnsafePointer<FSEventStreamEventFlags>,
    _: UnsafePointer<FSEventStreamEventId>,
) {
    guard let info,
          let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String]
    else { return }
    let handler = Unmanaged<FolderEventHandler>.fromOpaque(info).takeUnretainedValue()
    let events = zip(paths, UnsafeBufferPointer(start: flags, count: count)).map { (path: $0, flags: Int($1)) }
    let change = FolderChange.make(root: handler.root, events: events)
    guard !change.isEmpty else { return }
    Task { @MainActor in handler.onChange(change) }
}

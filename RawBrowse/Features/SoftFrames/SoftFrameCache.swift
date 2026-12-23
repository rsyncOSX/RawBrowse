import CryptoKit
import Foundation

/// Ported from RawCull; keep the measurement records in step.
///
/// Disposable on-disk cache of soft-frame measurements, one record per photo, and of the
/// bursts of each folder. Everything can be worked out again from the photos.
nonisolated struct SoftFrameCache: Sendable {
    let directory: URL

    init(directory: URL = URL.cachesDirectory.appendingPathComponent("RawBrowse/SoftFrames", isDirectory: true)) {
        self.directory = directory
    }

    /// What a measurement depends on. A record with another signature is stale.
    struct Signature: Codable, Equatable, Sendable {
        let size: Int64
        let modified: TimeInterval
        let methodVersion: Int
        let model: String

        /// Changes with any of the measurements.
        static let currentMethodVersion = SubjectOutlineDetail.version * 10000
            + SubjectHeadDetail.version * 100 + FocusLanding.version

        /// Nil when the file can't be found.
        init?(url: URL, model: String, methodVersion: Int = currentMethodVersion) {
            guard let file = FileStamp(url: url) else { return nil }
            size = file.size
            modified = file.modified
            self.methodVersion = methodVersion
            self.model = model
        }
    }

    /// Tells whether a file is still the one that was read.
    struct FileStamp: Codable, Hashable, Sendable {
        let name: String
        let size: Int64
        let modified: TimeInterval

        init?(url: URL) {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = attributes[.size] as? NSNumber,
                  let modified = attributes[.modificationDate] as? Date
            else { return nil }
            name = url.lastPathComponent
            self.size = size.int64Value
            self.modified = modified.timeIntervalSince1970
        }
    }

    /// The bursts found in a folder, with the files they were found among.
    struct Grouping: Codable, Equatable, Sendable {
        /// Raise it when a change alters which frames belong together.
        static let currentVersion = 1

        var version = currentVersion
        let files: [FileStamp]
        /// Bursts of two or more frames, by file name, in capture order.
        let bursts: [[String]]
    }

    private struct Record: Codable {
        let signature: Signature
        let measurement: SubjectOutlineMeasurement
    }

    func load(for url: URL, signature: Signature) -> SubjectOutlineMeasurement? {
        guard let data = try? Data(contentsOf: recordURL(for: url)),
              let record = try? JSONDecoder().decode(Record.self, from: data),
              record.signature == signature
        else { return nil }
        return record.measurement
    }

    func save(_ measurement: SubjectOutlineMeasurement, for url: URL, signature: Signature) throws {
        try write(Record(signature: signature, measurement: measurement), to: recordURL(for: url))
    }

    func loadGrouping(for folder: URL) -> Grouping? {
        guard let data = try? Data(contentsOf: groupingURL(for: folder)),
              let grouping = try? JSONDecoder().decode(Grouping.self, from: data),
              grouping.version == Grouping.currentVersion
        else { return nil }
        return grouping
    }

    func save(_ grouping: Grouping, for folder: URL) throws {
        try write(grouping, to: groupingURL(for: folder))
    }

    /// Removes records not written for 30 days, like `EyeStateCache`.
    func pruneExpiredRecords(now: Date = .now) {
        let cutoff = now.addingTimeInterval(-30 * 24 * 60 * 60)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        guard let records = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles,
        ) else { return }
        for record in records where record.pathExtension == "json" {
            guard let values = try? record.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let modified = values.contentModificationDate, modified < cutoff
            else { continue }
            try? FileManager.default.removeItem(at: record)
        }
    }

    private func write(_ value: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    private func recordURL(for url: URL) -> URL {
        directory.appendingPathComponent(Self.key(url)).appendingPathExtension("json")
    }

    private func groupingURL(for folder: URL) -> URL {
        directory.appendingPathComponent("bursts-" + Self.key(folder)).appendingPathExtension("json")
    }

    private static func key(_ url: URL) -> String {
        SHA256.hash(data: Data(url.standardizedFileURL.path.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

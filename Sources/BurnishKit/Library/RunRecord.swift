import CryptoKit
import FileKit
import Foundation

/// The SHA-256 of a file, to know it again whatever its date says.
public enum Fingerprint {
    public static func of(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    public static func of(_ url: URL) throws -> String {
        try autoreleasepool { of(try Data(contentsOf: url, options: .mappedIfSafe)) }
    }
}

/// What a run is about. Written when the run is made, and when it ends.
public struct RunInfo: Codable, Sendable, Identifiable {
    public let id: UUID
    public let created: Date
    /// The library's folder.
    public let root: URL
    /// Holds "Results" and "Originals".
    public let output: URL
    /// For JPEG and HEIC.
    public let quality: Double
    public let skipped: [SkipReason: Int]
    /// The person is done with it: the Library page shows the next run's choices.
    public var isClosed = false

    public init(id: UUID = UUID(), created: Date = .now, root: URL, output: URL, quality: Double, skipped: [SkipReason: Int]) {
        self.id = id
        self.created = created
        self.root = root
        self.output = output
        self.quality = quality
        self.skipped = skipped
    }

    public var results: URL { output.appending(path: "Results", directoryHint: .isDirectory) }
    public var originals: URL { output.appending(path: "Originals", directoryHint: .isDirectory) }
}

/// How an improved picture came out.
public struct RunResult: Codable, Sendable, Hashable {
    public let method: ImproveMethod
    public let size: SizeChoice
    public let seconds: Double
    /// How much the most changed part of the picture differs from the original, in levels of 255.
    public let change: Double
    public let bytes: Int64
    public let originalFingerprint: String
    public let fingerprint: String

    public init(method: ImproveMethod, size: SizeChoice, seconds: Double, change: Double, bytes: Int64, originalFingerprint: String, fingerprint: String) {
        self.method = method
        self.size = size
        self.seconds = seconds
        self.change = change
        self.bytes = bytes
        self.originalFingerprint = originalFingerprint
        self.fingerprint = fingerprint
    }
}

/// Why a picture of a run has no result, or couldn't be put in place or back.
public enum RunFailure: String, Codable, Sendable, Error {
    case missing, unreadable, cannotWrite, modelUnavailable, tooLarge
    /// The library's file isn't the one Burnish left there.
    case changedSince
    case resultMissing
    case backupDamaged
    case other
}

/// Something that happened to one picture of a run: a line in its journal.
public struct RunEntry: Codable, Sendable {
    public enum Event: Codable, Sendable {
        case improved(RunResult)
        case skipped(SkipReason, originalFingerprint: String)
        case failed(RunFailure)
        case kept
        case rejected
        case placed
        case putBack
        /// Its original was deleted from the backup.
        case backupDeleted
    }

    public let item: Int
    public let event: Event

    public init(_ item: Int, _ event: Event) {
        self.item = item
        self.event = event
    }
}

/// Where one picture of a run stands.
public struct RunItemState: Sendable, Hashable {
    public enum Status: Sendable, Hashable { case waiting, improved, skipped(SkipReason), failed(RunFailure) }

    public var status = Status.waiting
    public var result: RunResult?
    public var isRejected = false
    /// The result is in the library, and the original in the backup.
    public var isPlaced = false
    public var hasBackup = false
    /// The original as it was, when it was looked at and left alone.
    var skippedFingerprint: String?
    /// The person took the result out of the library again.
    var wasPutBack = false

    public init() {}

    public mutating func apply(_ event: RunEntry.Event) {
        switch event {
        case .improved(let result):
            self.result = result
            status = .improved
            isRejected = false
            wasPutBack = false
        case .skipped(let reason, let fingerprint):
            status = .skipped(reason)
            skippedFingerprint = fingerprint
        case .failed(let failure):
            // A failure to put a result in place, or a second try, leaves the result there was.
            if result == nil { status = .failed(failure) }
        case .kept: isRejected = false
        case .rejected: isRejected = true
        case .placed:
            isPlaced = true
            hasBackup = true
            wasPutBack = false
        case .putBack:
            isPlaced = false
            wasPutBack = true
        case .backupDeleted: hasBackup = false
        }
    }
}

/// A run on disk: `run.json` (what it is about), `items.json` (its pictures) and `journal.jsonl`, one line for each
/// thing that happened. Lines are only ever added, so quitting or a crash loses at most the picture being improved.
public final class RunFolder: Sendable {
    public let url: URL
    private let journal: URL
    /// One writer at a time.
    private let lock = NSLock()

    public init(_ url: URL) {
        self.url = url
        journal = url.appending(path: "journal.jsonl")
    }

    private var infoFile: JSONFile<RunInfo> { JSONFile(url.appending(path: "run.json")) }
    private var itemsFile: JSONFile<[RunItem]> { JSONFile(url.appending(path: "items.json"), pretty: false) }

    public func create(_ info: RunInfo, items: [RunItem]) throws {
        try itemsFile.save(items)
        try Data().write(to: journal)
        // Last: a folder without it isn't a run.
        try infoFile.save(info)
    }

    public func save(_ info: RunInfo) throws { try infoFile.save(info) }

    public func append(_ entry: RunEntry) throws {
        let line = try JSONEncoder().encode(entry) + Data("\n".utf8)
        try lock.withLock {
            let file = try FileHandle(forUpdating: journal)
            defer { try? file.close() }
            let end = try file.seekToEnd()
            // A line cut short by a crash must not swallow the next one.
            if end > 0 {
                try file.seek(toOffset: end - 1)
                if try file.read(upToCount: 1) != Data("\n".utf8) { try file.write(contentsOf: Data("\n".utf8)) }
            }
            try file.write(contentsOf: line)
        }
    }

    public func load() throws -> RunRecord? {
        guard let info = try infoFile.load(), let items = try itemsFile.load() else { return nil }
        var states = [RunItemState](repeating: RunItemState(), count: items.count)
        let decoder = JSONDecoder()
        for line in try Data(contentsOf: journal).split(separator: UInt8(ascii: "\n")) {
            guard let entry = try? decoder.decode(RunEntry.self, from: line), states.indices.contains(entry.item) else { continue }
            states[entry.item].apply(entry.event)
        }
        return RunRecord(info: info, items: items, states: states)
    }

    /// Every run in a folder of runs, oldest first. What can't be read is left alone.
    @concurrent
    public static func loadAll(in folder: URL) async -> [(RunFolder, RunRecord)] {
        let inside = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return inside.compactMap { url in
            let folder = RunFolder(url)
            return (try? folder.load()).flatMap { $0 }.map { (folder, $0) }
        }
        .sorted { $0.1.info.created < $1.1.info.created }
    }
}

public struct RunRecord: Sendable {
    public var info: RunInfo
    public let items: [RunItem]
    public var states: [RunItemState]

    public init(info: RunInfo, items: [RunItem], states: [RunItemState]? = nil) {
        self.info = info
        self.items = items
        self.states = states ?? [RunItemState](repeating: RunItemState(), count: items.count)
    }

    public var waiting: [Int] { states.indices.filter { states[$0].status == .waiting } }

    /// The paths among `pictures` whose files are the ones these runs already looked at, or left there. A picture
    /// whose original was put back counts as new.
    @concurrent
    public static func unchanged(_ pictures: [LibraryPicture], root: URL, in runs: [RunRecord]) async throws -> Set<String> {
        var known: [String: [Int64: Set<String>]] = [:]
        for run in runs where run.info.root.path == root.path {
            for (item, state) in zip(run.items, run.states) {
                let path = item.picture.path
                // Later runs win over earlier ones.
                if state.wasPutBack { known[path] = nil; continue }
                if let fingerprint = state.skippedFingerprint { known[path, default: [:]][item.picture.bytes, default: []].insert(fingerprint) }
                guard let result = state.result else { continue }
                known[path, default: [:]][item.picture.bytes, default: []].insert(result.originalFingerprint)
                if state.isPlaced { known[path, default: [:]][result.bytes, default: []].insert(result.fingerprint) }
            }
        }
        // Dates can't be trusted, so files of a known size are read again.
        let candidates = pictures.compactMap { picture in known[picture.path]?[picture.bytes].map { (picture.path, $0) } }
        let share = max(candidates.count / (ProcessInfo.processInfo.activeProcessorCount * 4), 16)
        return try await withThrowingTaskGroup(of: [String].self) { group in
            for start in stride(from: 0, to: candidates.count, by: share) {
                group.addTask {
                    try candidates[start..<min(start + share, candidates.count)].compactMap { path, fingerprints in
                        try Task.checkCancellation()
                        guard let found = try? Fingerprint.of(root.appending(path: path)), fingerprints.contains(found) else { return nil }
                        return path
                    }
                }
            }
            return try await group.reduce(into: Set()) { $0.formUnion($1) }
        }
    }
}

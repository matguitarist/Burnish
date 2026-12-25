import Darwin
import FileKit
import Foundation

/// Puts results in a library, and originals back. Each file is swapped in one step of the file system, after its copy
/// was read again and compared: whatever happens in the middle, the library holds the old file or the new one.
public struct Placement: Sendable {
    let info: RunInfo

    public init(info: RunInfo) { self.info = info }

    /// Copies the original to the backup, then puts the result in its place under the same name, with the same dates,
    /// tags and permissions. Doing it again changes nothing.
    public func place(_ item: RunItem, _ result: RunResult) throws {
        let target = library(item), improved = info.results.appending(path: item.picture.path), backup = backup(item)
        let current = try fingerprint(target)
        if current == result.fingerprint { return }
        guard current == result.originalFingerprint else { throw RunFailure.changedSince }
        guard (try? Fingerprint.of(improved)) == result.fingerprint else { throw RunFailure.resultMissing }
        if (try? Fingerprint.of(backup)) != result.originalFingerprint {
            // Only a copy cut short can be there: the original itself was just found in the library.
            try? FileManager.default.removeItem(at: backup)
            try copy(target, to: backup, expecting: result.originalFingerprint)
        }
        try swap(target, with: improved, expecting: result.fingerprint, like: backup)
        try? FileManager.default.removeItem(at: improved)
    }

    /// Puts the original back from the backup, which stays. The result goes back among the results.
    public func putBack(_ item: RunItem, _ result: RunResult) throws {
        let target = library(item), improved = info.results.appending(path: item.picture.path), backup = backup(item)
        let current = try fingerprint(target)
        if current == result.originalFingerprint { return }
        guard current == result.fingerprint else { throw RunFailure.changedSince }
        guard (try? Fingerprint.of(backup)) == result.originalFingerprint else { throw RunFailure.backupDamaged }
        if (try? Fingerprint.of(improved)) != result.fingerprint {
            try? FileManager.default.removeItem(at: improved)
            try copy(target, to: improved, expecting: result.fingerprint)
        }
        try swap(target, with: backup, expecting: result.originalFingerprint, like: backup)
    }

    public func library(_ item: RunItem) -> URL { info.root.appending(path: item.picture.path) }
    public func backup(_ item: RunItem) -> URL { info.originals.appending(path: item.picture.path) }

    private func fingerprint(_ url: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else { throw RunFailure.missing }
        do { return try Fingerprint.of(url) } catch { throw RunFailure.unreadable }
    }

    /// Copies, waits for the disk, and reads the copy again.
    private func copy(_ source: URL, to target: URL, expecting fingerprint: String) throws {
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileClone.copy(source, to: target, stop: { false })
            Self.copyDates(from: source, to: target)
            Self.flush(target)
            guard try Fingerprint.of(target) == fingerprint else { throw RunFailure.cannotWrite }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw RunFailure.cannotWrite
        }
    }

    /// Readies the new file beside `target`, then renames it over: there is never a moment without a file.
    private func swap(_ target: URL, with source: URL, expecting fingerprint: String, like model: URL) throws {
        let ready = target.deletingLastPathComponent().appending(path: ".burnish-\(UUID().uuidString)")
        try copy(source, to: ready, expecting: fingerprint)
        // Permissions, tags and comments are the original's.
        _ = copyfile(model.path, ready.path, nil, copyfile_flags_t(COPYFILE_METADATA))
        Self.copyDates(from: model, to: ready)
        guard rename(ready.path, target.path) == 0 else {
            try? FileManager.default.removeItem(at: ready)
            throw RunFailure.cannotWrite
        }
    }

    private static func copyDates(from source: URL, to target: URL) {
        guard let dates = try? FileManager.default.attributesOfItem(atPath: source.path) else { return }
        try? FileManager.default.setAttributes(dates.filter { $0.key == .creationDate || $0.key == .modificationDate }, ofItemAtPath: target.path)
    }

    private static func flush(_ url: URL) {
        let file = open(url.path, O_RDONLY)
        guard file >= 0 else { return }
        fsync(file)
        close(file)
    }
}

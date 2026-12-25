import DownloadKit
import Foundation

/// The Restore model's files: downloaded when the person asks, each checked by its SHA-256, and removed as one folder.
public struct RestoreModel: Sendable {
    public struct File: Sendable {
        /// In the model's folder, and on the server.
        let path: String
        let bytes: Int64
        let sha256: String

        init(_ path: String, bytes: Int64, sha256: String) {
            self.path = path
            self.bytes = bytes
            self.sha256 = sha256
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case notEnoughSpace(needed: Int64)
    }

    public static let name = "Kandinsky ImageSR 2.0"
    /// The model's, then its autoencoder's (FLUX.1-schnell).
    public static let license = "MIT, Apache 2.0"
    public static let page = URL(string: "https://huggingface.co/mflux-community/kandinsky-imagesr-2.0-mflux-q8")!
    /// One fixed version, so its files never change.
    static let source = page.appending(path: "resolve/8fac83251a51c69b911b6cd10c9b0e698c1938c4", directoryHint: .isDirectory)
    static let files = [
        File("LICENSE", bytes: 1100, sha256: "953ea2d26cdbc2f6e4f698b0fff0b3bf8c79cec96682c34fd146254a5487fbe0"),
        File("vae/0.safetensors", bytes: 165_702_737, sha256: "04c2af3c685182d742c5c0cf8905aba19be52e1dc070c26a05f6a3b72fad5457"),
        File("transformer/0.safetensors", bytes: 2_145_469_377, sha256: "34230de79c7e1ea43ed5f2b9d3946b3c23f5f6c62d98e72de2bfdba1c6f221b8"),
        File("transformer/1.safetensors", bytes: 2_098_141_642, sha256: "3af26036699d06d3c527bc929d6112d86df3aaae8342fa1090e1686c8c02fe5c"),
    ]

    public let folder: URL
    private let source: URL
    private let files: [File]
    private let options: DownloadOptions
    private let freeSpace: @Sendable (URL) -> Int64

    public init(folder: URL) {
        self.init(folder: folder, source: Self.source, files: Self.files)
    }

    /// Tests give a small model and a server of their own.
    init(folder: URL, source: URL, files: [File], options: DownloadOptions = DownloadOptions(),
         freeSpace: @escaping @Sendable (URL) -> Int64 = LibraryRunner.freeSpace) {
        self.folder = folder
        self.source = source
        self.files = files
        self.freeSpace = freeSpace
        var options = options
        // A download that was stopped goes on from there, also after a relaunch.
        options.keepsPartialFile = true
        self.options = options
    }

    public var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    /// A file only takes its place once its SHA-256 matched, so its size is enough to know it.
    public var isInstalled: Bool { files.allSatisfy { size(of: $0.path) == $0.bytes } }

    /// What is already on the disk, stopped downloads included.
    public var bytesOnDisk: Int64 {
        files.reduce(0) { total, file in
            let part = (file.path as NSString).deletingLastPathComponent + "/." + (file.path as NSString).lastPathComponent + ".part"
            return total + min(size(of: file.path) ?? size(of: part) ?? 0, file.bytes)
        }
    }

    /// Downloads what is missing. `progress` is for the whole model. Cancelled, it keeps what it has.
    @concurrent
    public func download(progress: @escaping @Sendable (DownloadProgress) -> Void) async throws {
        let needed = bytes - bytesOnDisk
        guard freeSpace(folder) > needed + 1_000_000_000 else { throw Failure.notEnoughSpace(needed: needed) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // It can always be downloaded again: Time Machine doesn't need it.
        var values = URLResourceValues(), folder = folder
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        var before: Int64 = 0
        let total = bytes
        for file in files {
            let done = before
            if size(of: file.path) != file.bytes {
                try await Download.file(source.appending(path: file.path), to: folder.appending(path: file.path), sha256: file.sha256, options: options) {
                    progress(DownloadProgress(received: done + $0.received, total: total, bytesPerSecond: $0.bytesPerSecond))
                }
            }
            before += file.bytes
            progress(DownloadProgress(received: before, total: total))
        }
    }

    /// Deletes the whole model, stopped downloads included.
    public func remove() throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    private func size(of path: String) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: path).path))?[.size] as? Int64
    }
}

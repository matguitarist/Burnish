import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture found in a library, as it was when the folder was read.
public struct LibraryPicture: Codable, Hashable, Sendable {
    /// From the library's folder: "nes/fanart/Zelda.png".
    public let path: String
    /// The folder names of an ES-DE library; nil in a plain folder.
    public let system: String?
    public let mediaType: String?
    /// Upright.
    public let width: Int
    public let height: Int
    public let bytes: Int64
    /// "PNG", "HEIC"…
    public let format: String

    public init(path: String, system: String? = nil, mediaType: String? = nil, width: Int, height: Int, bytes: Int64, format: String) {
        self.path = path
        self.system = system
        self.mediaType = mediaType
        self.width = width
        self.height = height
        self.bytes = bytes
        self.format = format
    }

    /// Smaller than a full HD screen on both sides.
    public var isSmall: Bool { width < 1920 && height < 1080 }
}

/// What a folder holds. Reading it writes nothing.
public struct LibraryScan: Sendable {
    public let root: URL
    /// In the order of their paths.
    public let pictures: [LibraryPicture]
    /// Videos, manuals and other files that aren't pictures.
    public let leftOut: Int
    /// Files named like pictures that can't be read.
    public let unreadable: [String]

    public init(root: URL, pictures: [LibraryPicture], leftOut: Int = 0, unreadable: [String] = []) {
        self.root = root
        self.pictures = pictures
        self.leftOut = leftOut
        self.unreadable = unreadable
    }

    /// Sorted by system and media type.
    public var isESDE: Bool { pictures.contains { $0.system != nil } }

    /// How many pictures each value has.
    public func counts<Value: Hashable>(by value: (LibraryPicture) -> Value?) -> [Value: Int] {
        pictures.reduce(into: [:]) { counts, picture in if let value = value(picture) { counts[value, default: 0] += 1 } }
    }
}

/// The folders of an ES-DE library: `<system>/<media type>/<name>.<ext>`, with the folders of the games under the media type.
public enum ESDELayout {
    /// What pictures lying directly in a system's folder count as.
    public static let systemArt = "system"
    public static let mediaTypes: Set<String> = [
        "3dboxes", "2dboxes", "backcovers", "bezels", "covers", "custom", "fanart", "logos", "marquees", "miximages",
        "physicalmedia", "screenshots", "titlescreens",
    ]
    /// Not pictures to improve, even when they hold some.
    static let leftOut: Set<String> = ["videos", "manuals"]

    enum Place: Equatable { case picture(system: String, mediaType: String), leftOut, elsewhere }

    /// `path` is from the library's folder, whose name is `root`: a person may add the whole library or one system.
    static func place(of path: String, root: String) -> Place {
        let folders = path.split(separator: "/").dropLast().map(String.init)
        for (index, folder) in folders.enumerated() {
            let name = folder.lowercased()
            if leftOut.contains(name) { return .leftOut }
            if mediaTypes.contains(name) { return .picture(system: index > 0 ? folders[index - 1] : root, mediaType: name) }
        }
        return .elsewhere
    }
}

public enum LibraryScanner {
    /// Reads the folder and the folders inside. `found` gets the number of files seen so far. Stops with `CancellationError`.
    @concurrent
    public static func scan(_ root: URL, found: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> LibraryScan {
        let root = root.standardizedFileURL.resolvingSymlinksInPath()
        let listing = try list(root, found: found)
        let candidates = listing.candidates
        // Only the header of each file is read, on every core: a big library has a hundred thousand files.
        let share = max(candidates.count / (ProcessInfo.processInfo.activeProcessorCount * 8), 64)
        let read = try await withThrowingTaskGroup(of: (Int, [PictureSize?]).self) { group in
            for start in stride(from: 0, to: candidates.count, by: share) {
                group.addTask {
                    let sizes = try candidates[start..<min(start + share, candidates.count)].map { file in
                        try Task.checkCancellation()
                        return autoreleasepool { PictureReader.size(at: root.appending(path: file.path)) }
                    }
                    return (start, sizes)
                }
            }
            var sizes = [PictureSize?](repeating: nil, count: candidates.count)
            for try await (start, part) in group { sizes.replaceSubrange(start..<start + part.count, with: part) }
            return sizes
        }

        let isESDE = candidates.contains { if case .picture = $0.place { true } else { false } }
        var pictures: [LibraryPicture] = [], unreadable: [String] = []
        for (file, size) in zip(candidates, read) {
            guard let size else { unreadable.append(file.path); continue }
            var system: String?, mediaType: String?
            if case .picture(let name, let type) = file.place { (system, mediaType) = (name, type) }
            // A console's own art lies beside its media folders.
            if isESDE, system == nil {
                let folders = file.path.split(separator: "/").dropLast()
                system = folders.last.map(String.init) ?? root.lastPathComponent
                mediaType = ESDELayout.systemArt
            }
            pictures.append(LibraryPicture(path: file.path, system: system, mediaType: mediaType, width: size.width, height: size.height,
                                           bytes: file.bytes, format: file.format))
        }
        return LibraryScan(root: root, pictures: pictures, leftOut: listing.leftOut, unreadable: unreadable)
    }

    private struct Candidate: Sendable {
        let path: String
        let bytes: Int64
        let format: String
        let place: ESDELayout.Place
    }

    /// The picture files, sorted by path, and how many others there are.
    private static func list(_ root: URL, found: (Int) -> Void) throws -> (candidates: [Candidate], leftOut: Int) {
        var failure: Error?
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants, .producesRelativePathURLs],
                                                          errorHandler: { url, error in
                                                              // A folder inside that can't be read is passed over; the library itself can't be.
                                                              if url.standardizedFileURL.path == root.path { failure = error; return false }
                                                              return true
                                                          })
        else { throw CocoaError(.fileReadNoSuchFile) }
        let readable = Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])
        var formats: [String: String?] = [:]
        var candidates: [Candidate] = [], leftOut = 0, seen = 0
        while let url = walker.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            seen += 1
            if seen % 500 == 0 { found(seen); try Task.checkCancellation() }
            let ending = url.pathExtension.lowercased()
            let format: String?
            if let known = formats[ending] {
                format = known
            } else {
                let type = UTType(filenameExtension: ending)
                // A PDF is a document here, though ImageIO can draw its pages.
                format = type.flatMap { $0.conforms(to: .image) && !$0.conforms(to: .pdf) && readable.contains($0.identifier) ? name(of: $0) : nil }
                formats[ending] = .some(format)
            }
            let path = url.relativePath
            let place = ESDELayout.place(of: path, root: root.lastPathComponent)
            guard let format, place != .leftOut else { leftOut += 1; continue }
            candidates.append(Candidate(path: path, bytes: Int64(values?.fileSize ?? 0), format: format, place: place))
        }
        if let failure { throw failure }
        found(seen)
        candidates.sort { $0.path < $1.path }
        return (candidates, leftOut)
    }

    private static func name(of type: UTType) -> String {
        type == .jpeg ? "JPEG" : (type.preferredFilenameExtension ?? type.identifier).uppercased()
    }
}

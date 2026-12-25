import FileKit
import Foundation
import ImageIO

/// Improves the pictures of a run one after the other, into its results folder. The library is only read.
public struct LibraryRunner: Sendable {
    /// Under this much free space, a run pauses.
    public static let leastFreeSpace: Int64 = 5_000_000_000

    /// Why a run stopped working.
    public enum Ending: Sendable, Equatable {
        case finished, paused, diskFull
        /// The library's folder or the results' is gone: a disk was unplugged.
        case folderMissing
        case modelUnavailable
    }

    let info: RunInfo
    let improver: @Sendable (ImproveMethod, PictureKind) async throws -> Improver
    let freeSpace: @Sendable (URL) -> Int64

    /// `improver` gives what a method needs for a kind of picture; a model is loaded the first time one asks for it.
    public init(info: RunInfo, freeSpace: @escaping @Sendable (URL) -> Int64 = LibraryRunner.freeSpace,
                improver: @escaping @Sendable (ImproveMethod, PictureKind) async throws -> Improver) {
        self.info = info
        self.freeSpace = freeSpace
        self.improver = improver
    }

    /// Cancel the task to pause: the picture being improved is started again next time.
    @concurrent
    public func run(_ items: [RunItem], waiting: [Int], started: @escaping @Sendable (Int) async -> Void,
                    done: @escaping @Sendable (RunEntry) async throws -> Void) async -> Ending {
        for index in waiting {
            if Task.isCancelled { return .paused }
            guard Self.isFolder(info.root), (try? FileManager.default.createDirectory(at: info.results, withIntermediateDirectories: true)) != nil
            else { return .folderMissing }
            guard freeSpace(info.results) >= Self.leastFreeSpace else { return .diskFull }
            await started(index)
            do {
                try await done(RunEntry(index, improve(items[index])))
            } catch is CancellationError {
                return .paused
            } catch RunFailure.modelUnavailable {
                return .modelUnavailable
            } catch let failure as RunFailure {
                // A whole folder that went away isn't the picture's fault.
                guard Self.isFolder(info.root) else { return .folderMissing }
                do { try await done(RunEntry(index, .failed(failure))) } catch { return .folderMissing }
            } catch {
                // The journal can't be written: going on would forget what is done.
                return .folderMissing
            }
        }
        return .finished
    }

    /// Improves one picture. Throws `RunFailure`, or `CancellationError`.
    @concurrent
    public func improve(_ item: RunItem) async throws -> RunEntry.Event {
        let start = ContinuousClock.now
        let source = info.root.appending(path: item.picture.path)
        guard let data = try? Data(contentsOf: source) else {
            throw FileManager.default.fileExists(atPath: source.path) ? RunFailure.unreadable : RunFailure.missing
        }
        let fingerprint = Fingerprint.of(data)
        guard !Self.moves(data) else { return .skipped(.cannotWrite, originalFingerprint: fingerprint) }
        do {
            let picture = try autoreleasepool { try PictureReader.read(data) }
            // Keep Pixels is the same for every kind.
            let kind = item.method == .keepPixels ? .pixelArt : await KindDetector.kind(of: picture)
            let method = item.method == .auto ? kind.method : item.method
            if method == .keepPixels, item.size == .same { return .skipped(.alreadySharp, originalFingerprint: fingerprint) }
            let improved = try await improver(method, kind).improve(picture.bitmap, method: method, size: item.size)
            try Task.checkCancellation()
            let encoded = try autoreleasepool {
                guard let image = improved.cgImage(space: picture.origin.space) else { throw ImproveError.cannotWrite }
                return try PictureWriter.encode(image, like: picture.origin, as: picture.origin.type, quality: info.quality)
            }
            let target = info.results.appending(path: item.picture.path)
            do {
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try PictureWriter.save(encoded, to: target, original: source)
            } catch { throw RunFailure.cannotWrite }
            let change = method == .keepPixels ? 0 : Change.largest(from: picture.bitmap, to: improved, factor: item.size.rawValue)
            let took = start.duration(to: .now)
            return .improved(RunResult(method: method, size: item.size, seconds: took / .seconds(1), change: change, bytes: Int64(encoded.count),
                                       originalFingerprint: fingerprint, fingerprint: Fingerprint.of(encoded)))
        } catch let error as ImproveError {
            throw switch error {
            case .unreadable: RunFailure.unreadable
            case .cannotWrite: RunFailure.cannotWrite
            case .modelUnavailable, .restoreUnavailable: RunFailure.modelUnavailable
            case .tooLarge: RunFailure.tooLarge
            }
        } catch let error as RunFailure {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw RunFailure.other
        }
    }

    /// An animated PNG, GIF… whose other frames a copy would lose. HEIC files hold several pictures for other reasons.
    private static func moves(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 1,
              let properties = CGImageSourceCopyProperties(source, nil) as? [CFString: Any] else { return false }
        return [kCGImagePropertyPNGDictionary, kCGImagePropertyGIFDictionary, kCGImagePropertyWebPDictionary].contains { properties[$0] != nil }
    }

    static func isFolder(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// What the disk holding a folder can still take, counting what macOS frees by itself.
    public static func freeSpace(_ url: URL) -> Int64 {
        var folder = url
        while !FileManager.default.fileExists(atPath: folder.path), folder.pathComponents.count > 1 { folder.deleteLastPathComponent() }
        // Asked again each time: a URL remembers what it was told.
        folder.removeAllCachedResourceValues()
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let important = values?.volumeAvailableCapacityForImportantUsage ?? 0
        // Other disks than the Mac's own answer 0 to the first question.
        return important > 0 ? important : Int64(values?.volumeAvailableCapacity ?? 0)
    }
}

/// How far a result is from its original.
enum Change {
    /// Compares brightness on a grid of 16 × 16 parts, and gives the part that changed most, so a face that went wrong
    /// in a corner counts more than fine grain removed everywhere. In levels of 255.
    static func largest(from original: Bitmap, to result: Bitmap, factor: Int) -> Double {
        let width = original.width, height = original.height, side = 16
        var sums = [Int](repeating: 0, count: side * side), counts = sums
        original.rgba.withUnsafeBufferPointer { a in
            result.rgba.withUnsafeBufferPointer { b in
                func light(_ p: UnsafeBufferPointer<UInt8>, _ i: Int) -> Int { (Int(p[i]) * 77 + Int(p[i + 1]) * 150 + Int(p[i + 2]) * 29) >> 8 }
                for y in 0..<height {
                    for x in 0..<width {
                        let i = (y * width + x) * 4
                        guard a[i + 3] > 127 else { continue }
                        var total = 0
                        for v in 0..<factor {
                            for u in 0..<factor { total += light(b, ((y * factor + v) * result.width + x * factor + u) * 4) }
                        }
                        let part = (y * side / height) * side + x * side / width
                        sums[part] += abs(light(a, i) - total / (factor * factor))
                        counts[part] += 1
                    }
                }
            }
        }
        // A part with a handful of visible pixels says nothing.
        let least = max(width * height / (side * side * 8), 1)
        return zip(sums, counts).reduce(0) { $1.1 >= least ? max($0, Double($1.0) / Double($1.1)) : $0 }
    }
}

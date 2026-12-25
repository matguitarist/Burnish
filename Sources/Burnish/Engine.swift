import BurnishKit
import BurnishRestore
import CoreGraphics
import Foundation

/// Loads each of Clean's models once, the first time a picture needs it, and keeps it for the session. Restore's is far
/// larger: `rest` lets go of it.
actor Engine {
    private var networks: [CleanModel: CleanNetwork] = [:]
    private let restorer: Restorer

    init(restoreFolder: URL) { restorer = Restorer(folder: restoreFolder) }

    func improver(for method: ImproveMethod, kind: PictureKind?) async throws -> Improver {
        guard method != .keepPixels else { return Improver(network: nil) }
        let network = try await network(CleanModel(for: kind))
        return Improver(network: network, restorer: method == .restore ? RestoreEngine(restorer: restorer) : nil)
    }

    /// Frees the 5 GB that Restore holds.
    func rest() async { await restorer.unload() }

    private func network(_ model: CleanModel) async throws -> CleanNetwork {
        if let network = networks[model] { return network }
        guard let url = Bundle.main.url(forResource: model.resource, withExtension: "mlmodelc") else { throw ImproveError.modelUnavailable }
        let loaded = try await CleanNetwork(compiled: url)
        networks[model] = loaded
        return loaded
    }
}

/// Reading files away from the main thread.
enum PictureWork {
    struct Found: Sendable {
        let source: OpenPicture.Source
        let name: String
        /// Nil when the file can't be read as a picture.
        let size: PictureSize?
    }

    /// The pictures at these places. A folder gives the pictures directly inside it.
    @concurrent
    static func find(_ urls: [URL]) async -> [Found] {
        urls.flatMap { url -> [Found] in
            var isFolder: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder)
            guard isFolder.boolValue else { return [found(url)] }
            let inside = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            return inside.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map(found).filter { $0.size != nil }
        }
    }

    private nonisolated static func found(_ url: URL) -> Found {
        Found(source: .file(url), name: url.deletingPathExtension().lastPathComponent, size: PictureReader.size(at: url))
    }

    @concurrent
    static func kind(of source: OpenPicture.Source) async -> PictureKind? {
        guard let picture = try? PictureReader.read(source.data()) else { return nil }
        return await KindDetector.kind(of: picture)
    }

    @concurrent
    static func display(_ source: OpenPicture.Source) async -> CGImage? {
        (try? source.data()).flatMap(PictureReader.display)
    }

    @concurrent
    static func upright(_ result: ImprovedPicture) async -> CGImage { result.upright }

    @concurrent
    static func improve(_ source: OpenPicture.Source, with improver: Improver, method: ImproveMethod, size: SizeChoice, folder: URL,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> ImprovedPicture {
        let picture = try PictureReader.read(source.data())
        let bitmap = try await improver.improve(picture.bitmap, method: method, size: size, progress: progress)
        return try ImprovedPicture(bitmap, origin: picture.origin, method: method, size: size, folder: folder)
    }

    @concurrent
    static func saveCopy(_ result: ImprovedPicture, name: String, suffix: String, format: SaveFormat, quality: Double,
                         in folder: URL, original: URL?) async throws -> URL {
        let type = result.type(for: format)
        return try PictureWriter.saveCopy(result.encode(as: type, quality: quality), name: name, suffix: suffix, type: type,
                                          in: folder, original: original)
    }

    @concurrent
    static func save(_ result: ImprovedPicture, format: SaveFormat, quality: Double, to target: URL, original: URL?) async throws {
        try PictureWriter.save(result.encode(as: result.type(for: format), quality: quality), to: target, original: original)
    }
}

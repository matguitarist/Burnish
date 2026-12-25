import CryptoKit
import DownloadKit
import Foundation
import os
import Testing
@testable import BurnishKit

/// A server with one body per host. The first answer of a host in `cuts` stops halfway.
private final class Server: URLProtocol, @unchecked Sendable {
    struct State { var bodies: [String: Data] = [:], cuts: Set<String> = [], ranges: [String: [String?]] = [:] }
    static let state = OSAllocatedUnfairLock(initialState: State())

    static func options() -> DownloadOptions {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Server.self]
        return DownloadOptions(session: URLSession(configuration: configuration), retry: .none)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        let range = request.value(forHTTPHeaderField: "Range")
        let (found, isCut) = Self.state.withLock { state in
            state.ranges[host, default: []].append(range)
            return (state.bodies[host], state.cuts.remove(host) != nil)
        }
        guard let body = found else { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        let first = range.flatMap { Int($0.dropFirst("bytes=".count).prefix { $0.isNumber }) } ?? 0
        var headers = ["ETag": "\"v1\"", "Content-Length": String(body.count - first)]
        if range != nil { headers["Content-Range"] = "bytes \(first)-\(body.count - 1)/\(body.count)" }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: range == nil ? 200 : 206, httpVersion: "HTTP/1.1", headerFields: headers)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body.subdata(in: first..<(isCut ? body.count / 2 : body.count)))
        if isCut {
            // Like a real connection, the bytes arrive before the cut does.
            Thread.sleep(forTimeInterval: 0.05)
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

struct RestoreModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "Restore-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let body = Data((0..<40_000).map { UInt8($0 % 251) })

    private func model(_ host: String, sha256: String? = nil, freeSpace: Int64 = .max) -> RestoreModel {
        let hash = sha256 ?? SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        return RestoreModel(folder: folder, source: URL(string: "https://\(host)/")!,
                            files: [.init("a/0.bin", bytes: 40_000, sha256: hash), .init("b.bin", bytes: 40_000, sha256: hash)],
                            options: Server.options(), freeSpace: { _ in freeSpace })
    }

    @Test func aCutDownloadGoesOnFromWhereItStopped() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let host = "cut.test"
        Server.state.withLock { $0.bodies[host] = body; $0.cuts.insert(host) }
        await #expect(throws: URLError.self) { try await model(host).download { _ in } }
        #expect(!model(host).isInstalled && model(host).bytesOnDisk == 20_000)
        // As after a relaunch.
        let last = OSAllocatedUnfairLock(initialState: 0.0)
        try await model(host).download { value in last.withLock { $0 = value.fraction ?? 0 } }
        #expect(model(host).isInstalled && last.withLock { $0 } == 1)
        #expect(Server.state.withLock { $0.ranges[host] } == [nil, "bytes=20000-", nil])
        #expect(try Data(contentsOf: folder.appending(path: "a/0.bin")) == body)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try model(host).remove()
        #expect(!model(host).isInstalled && !FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aDamagedFileIsRefused() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        Server.state.withLock { $0.bodies["damaged.test"] = body }
        let model = model("damaged.test", sha256: String(repeating: "0", count: 64))
        await #expect(throws: DownloadError.self) { try await model.download { _ in } }
        #expect(!model.isInstalled && model.bytesOnDisk == 0)
    }

    @Test func aFullDiskIsToldFirst() async throws {
        await #expect(throws: RestoreModel.Failure.notEnoughSpace(needed: 80_000)) { try await model("full.test", freeSpace: 90_000).download { _ in } }
        #expect(Server.state.withLock { $0.ranges["full.test"] } == nil && !FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func theRealModelIsFourFilesOfOneVersion() {
        #expect(RestoreModel(folder: folder).bytes == 4_409_314_856)
        #expect(RestoreModel.source.absoluteString.contains("/resolve/8fac8325"))
    }
}

/// Repeats pixels and makes them darker.
private struct DarkRestorer: PictureRestorer {
    let shift: Int
    func restore(_ picture: Bitmap, factor: Int, progress: @escaping @Sendable (Double) -> Void) async throws -> Bitmap {
        var result = PixelScaler.enlarge(picture, by: factor)
        for i in 0..<result.rgba.count where i % 4 != 3 { result.rgba[i] = UInt8(clamping: Int(result.rgba[i]) - shift) }
        progress(1)
        return result
    }
}

@Test(arguments: [0, 2, 12, 30], SizeChoice.allCases)
func restoreKeepsTheOverallColor(shift: Int, size: SizeChoice) async throws {
    let source = gradient(width: 120, height: 90)
    let result = try await Improver(network: nil, restorer: DarkRestorer(shift: shift)).improve(source, method: .restore, size: size)
    #expect(result.width == 120 * size.rawValue && result.height == 90 * size.rawValue)
    for (a, b) in zip(ColorBalance.averages(source), ColorBalance.averages(result)) { #expect(abs(a - b) <= 0.02 * 255) }
    // A small change is the model's own.
    if shift == 2, size == .same { #expect(result[60, 45].0 == source[60, 45].0 - 2) }
}

@Test func restoreKeepsClearBackgrounds() async throws {
    let logo = disc(side: 90)
    let result = try await Improver(network: PlainNetwork(smooth: true), restorer: DarkRestorer(shift: 0)).improve(logo, method: .restore, size: .double)
    #expect(result[2, 2].3 == 0 && result[90, 90].3 == 255 && result[90, 90].0 == 220)
    let same = try await Improver(network: nil, restorer: DarkRestorer(shift: 0)).improve(logo, method: .restore, size: .same)
    #expect(stride(from: 3, to: logo.rgba.count, by: 4).allSatisfy { same.rgba[$0] == logo.rgba[$0] })
    await #expect(throws: ImproveError.restoreUnavailable) { try await Improver(network: nil).improve(logo, method: .restore, size: .same) }
}

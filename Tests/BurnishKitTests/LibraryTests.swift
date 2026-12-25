import CoreGraphics
import CoreML
import Foundation
import os
import Testing
import UniformTypeIdentifiers
@testable import BurnishKit

/// A folder in the temporary directory, deleted at the end of its test.
private final class Sandbox {
    let url = URL.temporaryDirectory.resolvingSymlinksInPath().appending(path: "BurnishLibrary-\(UUID().uuidString)", directoryHint: .isDirectory)
    var root: URL { url.appending(path: "media", directoryHint: .isDirectory) }

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func add(_ path: String, width: Int = 40, height: Int = 30, type: UTType = .png, shade: UInt8 = 90) throws -> URL {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var bitmap = gradient(width: width, height: height)
        bitmap.rgba[0] = shade
        let origin = PictureOrigin(space: CGColorSpace(name: CGColorSpace.sRGB)!, type: type, orientation: 1, details: PictureDetails(properties: [:]))
        try PictureWriter.encode(#require(bitmap.cgImage(space: origin.space)), like: origin, as: type, quality: 0.9).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000), .creationDate: Date(timeIntervalSince1970: 900_000_000)],
                                              ofItemAtPath: file.path)
        return file
    }

    func info(_ skipped: [SkipReason: Int] = [:]) -> RunInfo {
        RunInfo(root: root, output: url.appending(path: "run", directoryHint: .isDirectory), quality: 0.9, skipped: skipped)
    }

    /// Every file under a folder, with its content's fingerprint and its dates.
    func contents(of folder: URL) throws -> [String: String] {
        guard let walker = FileManager.default.enumerator(atPath: folder.path) else { return [:] }
        var found: [String: String] = [:]
        for case let path as String in walker {
            let file = folder.appending(path: path)
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            found[path] = "\(try Fingerprint.of(file)) \(attributes[.modificationDate]!) \(attributes[.creationDate]!)"
        }
        return found
    }
}

/// Improves without the model.
private func runner(_ info: RunInfo, freeSpace: @escaping @Sendable (URL) -> Int64 = { _ in .max }) -> LibraryRunner {
    LibraryRunner(info: info, freeSpace: freeSpace) { _, _ in Improver(network: PlainNetwork(smooth: true)) }
}

private let plain = LibraryRule(method: .clean, size: .double)

@Test func anESDELibraryIsSortedBySystemAndMediaType() async throws {
    let box = try Sandbox()
    try box.add("nes/fanart/Zelda.png")
    try box.add("nes/screenshots/Hacks/Zelda II.jpg", type: .jpeg)
    try box.add("nes/system-picture.heic", type: .heic)
    try box.add("snes/covers/Mario.png")
    for left in ["nes/videos/Zelda.mp4", "nes/manuals/Zelda.pdf", "nes/manuals/Scan.png", "nes/fanart/notes.txt"] {
        try FileManager.default.createDirectory(at: box.root.appending(path: left).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("no picture".utf8).write(to: box.root.appending(path: left))
    }
    try Data("broken".utf8).write(to: box.root.appending(path: "snes/covers/Broken.png"))
    let before = try box.contents(of: box.root)
    let scan = try await LibraryScanner.scan(box.root)
    #expect(scan.isESDE && scan.leftOut == 4 && scan.unreadable == ["snes/covers/Broken.png"])
    #expect(scan.pictures.map(\.path) == ["nes/fanart/Zelda.png", "nes/screenshots/Hacks/Zelda II.jpg", "nes/system-picture.heic", "snes/covers/Mario.png"])
    #expect(scan.pictures.map(\.system) == ["nes", "nes", "nes", "snes"])
    #expect(scan.pictures.map(\.mediaType) == ["fanart", "screenshots", ESDELayout.systemArt, "covers"])
    #expect(scan.counts(by: \.format) == ["PNG": 2, "JPEG": 1, "HEIC": 1])
    #expect(try box.contents(of: box.root) == before)
    // One system added on its own keeps its name.
    #expect(try await LibraryScanner.scan(box.root.appending(path: "nes")).pictures.allSatisfy { $0.system == "nes" })
}

@Test func aPlainFolderHasNoSystems() async throws {
    let box = try Sandbox()
    try box.add("2024/Beach.png")
    let scan = try await LibraryScanner.scan(box.root)
    #expect(!scan.isESDE && scan.pictures.map(\.path) == ["2024/Beach.png"] && scan.pictures.first?.mediaType == nil)
    // Through a link too.
    let link = box.url.appending(path: "link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: box.root)
    #expect(try await LibraryScanner.scan(link).pictures.map(\.path) == ["2024/Beach.png"])
    await #expect(throws: (any Error).self) { try await LibraryScanner.scan(box.root.appending(path: "gone")) }
}

@Test func rulesDecideWhatIsDone() {
    func picture(_ type: String, _ width: Int, _ height: Int, _ format: String = "PNG") -> LibraryPicture {
        LibraryPicture(path: "\(type)/\(width).\(format)", system: "nes", mediaType: type, width: width, height: height, bytes: 1000, format: format)
    }
    #expect(LibraryRule.standard(for: "screenshots").method == .keepPixels)
    #expect(LibraryRule.standard(for: "fanart") == LibraryRule(method: .auto, size: .automatic, limit: .ultraHD))
    let scan = LibraryScan(root: URL(filePath: "/tmp/none"), pictures: [
        picture("fanart", 1280, 720), picture("fanart", 1920, 1080), picture("covers", 800, 1200), picture("fanart", 4096, 2160),
        picture("screenshots", 256, 224), picture("screenshots", 1920, 1080), picture("covers", 300, 300, "WEBP"), picture("bezels", 1000, 1000),
    ])
    let plan = LibraryPlan(scan) { $0.mediaType == "bezels" ? nil : .standard(for: $0.mediaType) }
    #expect(plan.items.map(\.size) == [.double, .same, .same, .double])
    #expect(plan.items.map(\.method) == [.auto, .auto, .auto, .keepPixels])
    #expect(plan.skipped == [.tooLarge: 1, .alreadySharp: 1, .cannotWrite: 1])
}

@Test func theTimeFollowsWhatIsMeasured() throws {
    func item(_ side: Int, _ method: ImproveMethod) -> RunItem {
        RunItem(picture: LibraryPicture(path: "\(side)", width: side, height: side, bytes: 10, format: "PNG"), method: method, size: .double)
    }
    let items = (1...12).map { item($0 * 100, .clean) } + [item(200, .keepPixels)]
    let samples = RunRates.samples(of: items)
    #expect(samples.count == 4)
    let rates = try #require(RunRates(samples.map { ($0, Double($0.squares) * 0.1 + $0.megapixels * 0.02, Int64($0.megapixels * 500_000)) }))
    let expected = items.reduce(0) { $0 + Double($1.squares) * 0.1 + $1.megapixels * 0.02 }
    #expect(abs(rates.seconds(for: items) - expected) < expected * 0.02)
    #expect(RunRates([]) == nil)
}

@Test func aRunAsksForTheModelOfEachKind() async throws {
    let box = try Sandbox(), space = CGColorSpace(name: CGColorSpace.sRGB)!
    let signed = PictureDetails(properties: [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Camera"]])
    for (name, bitmap, details) in [("logo", disc(side: 120), PictureDetails(properties: [:])), ("photo", gradient(width: 120, height: 90), signed)] {
        let file = box.root.appending(path: "nes/fanart/\(name).png")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let origin = PictureOrigin(space: space, type: .png, orientation: 1, details: details)
        try PictureWriter.encode(#require(bitmap.cgImage(space: space)), like: origin, as: .png, quality: 0.9).write(to: file)
    }
    let items = LibraryPlan(try await LibraryScanner.scan(box.root)) { _ in plain }.items
    let asked = OSAllocatedUnfairLock(initialState: [PictureKind]())
    let ending = await LibraryRunner(info: box.info(), freeSpace: { _ in .max }) { _, kind in
        asked.withLock { $0.append(kind) }
        return Improver(network: PlainNetwork(smooth: true))
    }.run(items, waiting: Array(items.indices), started: { _ in }, done: { _ in })
    // Clean chosen by hand still looks at the picture.
    #expect(ending == .finished && items.map(\.picture.path) == ["nes/fanart/logo.png", "nes/fanart/photo.png"] && asked.withLock { $0 } == [.artwork, .photo])
}

@Test func aRunLeavesTheLibraryAloneAndResumes() async throws {
    let box = try Sandbox()
    for n in 1...4 { try box.add("nes/fanart/\(n).png", shade: UInt8(n)) }
    try box.add("nes/fanart/5.jpg", type: .jpeg)
    let before = try box.contents(of: box.root)
    let plan = LibraryPlan(try await LibraryScanner.scan(box.root)) { _ in plain }
    let info = box.info(), folder = RunFolder(box.url.appending(path: "record"))
    try folder.create(info, items: plan.items)

    // Stopped after two pictures, in the middle of the third.
    let task = Task { () -> LibraryRunner.Ending in
        await runner(info).run(plan.items, waiting: Array(plan.items.indices), started: { index in
            if index == 2 { withUnsafeCurrentTask { $0?.cancel() } }
        }, done: { try folder.append($0) })
    }
    #expect(await task.value == .paused)
    // A crash cut the last line short.
    let journal = box.url.appending(path: "record/journal.jsonl")
    try (Data(contentsOf: journal) + Data(#"{"item":2,"ev"#.utf8)).write(to: journal)

    let reopened = try #require(try folder.load())
    #expect(reopened.waiting == [2, 3, 4])
    #expect(await runner(info).run(reopened.items, waiting: reopened.waiting, started: { _ in }, done: { try folder.append($0) }) == .finished)
    let finished = try #require(try folder.load())
    #expect(finished.states.allSatisfy { $0.status == .improved })
    #expect(try box.contents(of: box.root) == before)
    #expect(Set(try box.contents(of: info.results).keys) == Set(before.keys))
    #expect(PictureReader.size(at: info.results.appending(path: "nes/fanart/5.jpg")) == PictureSize(width: 80, height: 60))
}

@Test func aRunStopsWhenTheDiskIsFullOrGone() async throws {
    let box = try Sandbox()
    try box.add("1.png")
    let items = LibraryPlan(try await LibraryScanner.scan(box.root)) { _ in plain }.items
    let full = runner(box.info()) { _ in 4_000_000_000 }
    #expect(await full.run(items, waiting: [0], started: { _ in }, done: { _ in Issue.record("nothing may be done") }) == .diskFull)
    try FileManager.default.removeItem(at: box.root)
    #expect(await runner(box.info()).run(items, waiting: [0], started: { _ in }, done: { _ in Issue.record("nothing may be done") }) == .folderMissing)
}

@Test func aBrokenPictureDoesNotStopARun() async throws {
    let box = try Sandbox()
    for n in 1...2 { try box.add("\(n).png") }
    let items = LibraryPlan(try await LibraryScanner.scan(box.root)) { _ in plain }.items
    try Data("broken".utf8).write(to: box.root.appending(path: "1.png"))
    var record = RunRecord(info: box.info(), items: items)
    let (entries, add) = AsyncStream.makeStream(of: RunEntry.self)
    #expect(await runner(box.info()).run(items, waiting: [0, 1], started: { _ in }, done: { add.yield($0) }) == .finished)
    add.finish()
    for await entry in entries { record.states[entry.item].apply(entry.event) }
    #expect(record.states.map(\.status) == [.failed(.unreadable), .improved])
}

/// A library of three pictures, improved.
private func improved(_ box: Sandbox) async throws -> RunRecord {
    for n in 1...3 { try box.add("nes/fanart/\(n).png", shade: UInt8(n)) }
    let info = box.info()
    var record = RunRecord(info: info, items: LibraryPlan(try await LibraryScanner.scan(box.root)) { _ in plain }.items)
    for index in record.items.indices { record.states[index].apply(try await runner(info).improve(record.items[index])) }
    return record
}

@Test func resultsGoInPlaceAndOriginalsComeBack() async throws {
    let box = try Sandbox()
    var record = try await improved(box)
    // Tags and permissions stay with the picture.
    let first = box.root.appending(path: "nes/fanart/1.png")
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: first.path)
    #expect(setxattr(first.path, "com.example.note", "hello", 5, 0, 0) == 0)
    let before = try box.contents(of: box.root)
    let placement = Placement(info: record.info)
    for index in record.items.indices {
        try placement.place(record.items[index], #require(record.states[index].result))
        record.states[index].apply(.placed)
    }
    let after = try box.contents(of: box.root)
    #expect(after.keys == before.keys && after.values.allSatisfy { !before.values.contains($0) })
    func dates(_ files: [String: String]) -> [String: Substring] { files.mapValues { $0.dropFirst(64) } }
    #expect(dates(after) == dates(before))
    #expect(try box.contents(of: record.info.originals) == before)
    #expect(try FileManager.default.attributesOfItem(atPath: first.path)[.posixPermissions] as? Int == 0o640)
    #expect(getxattr(first.path, "com.example.note", nil, 0, 0, 0) == 5)
    // Once more changes nothing: above all, the backup isn't replaced by the result.
    try placement.place(record.items[0], #require(record.states[0].result))
    #expect(try box.contents(of: record.info.originals) == before)

    // A second run has nothing to do, until a picture is replaced, even by one of the same size and date.
    let scan = try await LibraryScanner.scan(box.root)
    #expect(try await RunRecord.unchanged(scan.pictures, root: scan.root, in: [record]).count == 3)
    let second = box.root.appending(path: "nes/fanart/2.png")
    var bytes = try Data(contentsOf: second)
    let kept = bytes
    bytes[bytes.count - 1] ^= 1
    let date = try #require(try FileManager.default.attributesOfItem(atPath: second.path)[.modificationDate] as? Date)
    try bytes.write(to: second)
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: second.path)
    #expect(try await RunRecord.unchanged(scan.pictures, root: scan.root, in: [record]) == ["nes/fanart/1.png", "nes/fanart/3.png"])
    // And Burnish doesn't take away a file it didn't put there.
    #expect(throws: RunFailure.changedSince) { try placement.putBack(record.items[1], #require(record.states[1].result)) }
    #expect(try Data(contentsOf: second) == bytes)
    try kept.write(to: second)

    for index in record.items.indices {
        try placement.putBack(record.items[index], #require(record.states[index].result))
        record.states[index].apply(.putBack)
    }
    #expect(try box.contents(of: box.root) == before)
    #expect(try box.contents(of: record.info.results).count == 3)
    #expect(try await RunRecord.unchanged(scan.pictures, root: scan.root, in: [record]).isEmpty)
}

@Test func aFailureLeavesTheOldFile() async throws {
    let box = try Sandbox()
    let record = try await improved(box)
    let before = try box.contents(of: box.root)
    let placement = Placement(info: record.info), result = try #require(record.states[0].result)
    // The result was damaged on the disk.
    let file = record.info.results.appending(path: record.items[0].picture.path)
    let good = try Data(contentsOf: file)
    try good.dropLast().write(to: file)
    #expect(throws: RunFailure.resultMissing) { try placement.place(record.items[0], result) }
    #expect(try box.contents(of: box.root) == before)
    try good.write(to: file)
    // The library can't be written.
    let folder = box.root.appending(path: "nes/fanart")
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
    #expect(throws: RunFailure.cannotWrite) { try placement.place(record.items[0], result) }
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    #expect(try box.contents(of: box.root) == before)
    // Half a backup from a crash is made again.
    try Data("half".utf8).write(to: placement.backup(record.items[0]))
    try placement.place(record.items[0], result)
    #expect(try Fingerprint.of(placement.backup(record.items[0])) == result.originalFingerprint)
    // A damaged backup never replaces what is there.
    let now = try box.contents(of: box.root)
    try Data("damaged".utf8).write(to: placement.backup(record.items[0]))
    #expect(throws: RunFailure.backupDamaged) { try placement.putBack(record.items[0], result) }
    #expect(try box.contents(of: box.root) == now)
}

@Test func theLargestChangeIsFound() {
    let original = Bitmap(width: 64, height: 64, color: (100, 100, 100, 255))
    var corner = Bitmap(width: 128, height: 128, color: (100, 100, 100, 255))
    #expect(Change.largest(from: original, to: corner, factor: 2) <= 1)
    for y in 0..<8 { for x in 0..<8 { for c in 0..<3 { corner.rgba[(y * 128 + x) * 4 + c] = 200 } } }
    #expect(Change.largest(from: original, to: corner, factor: 2) > 90)
}

/// The size of the owner's library: `BURNISH_FILES=90000 swift test`.
@Test(.enabled(if: ProcessInfo.processInfo.environment["BURNISH_FILES"] != nil))
func aLargeLibraryIsRead() async throws {
    let count = Int(ProcessInfo.processInfo.environment["BURNISH_FILES"] ?? "") ?? 90_000
    let box = try Sandbox()
    let model = try box.add("model/fanart/0.png", width: 400, height: 300)
    for n in 0..<count {
        let file = box.root.appending(path: "s\(n % 200)/fanart/\(n).png")
        if n < 200 { try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true) }
        guard clonefile(model.path, file.path, 0) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
    let start = ContinuousClock.now
    let scan = try await LibraryScanner.scan(box.root)
    let time = start.duration(to: .now)
    print("SCAN \(scan.pictures.count) pictures in \(time)")
    #expect(scan.pictures.count == count + 1 && time < .seconds(30))
}

/// A long run with the real model: `BURNISH_RUN=1000 swift test -c release`. Memory stays level, and so does the speed.
@Test(.enabled(if: ProcessInfo.processInfo.environment["BURNISH_RUN"] != nil))
func aLongRunStaysFastAndSmall() async throws {
    let count = Int(ProcessInfo.processInfo.environment["BURNISH_RUN"] ?? "") ?? 1000
    let box = try Sandbox()
    for n in 0..<count { try box.add("nes/fanart/\(n).jpg", width: 640, height: 400, type: .jpeg, shade: UInt8(n % 256)) }
    let package = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Models/Clean.mlpackage").standardizedFileURL
    let compiled = try await MLModel.compileModel(at: package)
    defer { try? FileManager.default.removeItem(at: compiled) }
    let network = try await CleanNetwork(compiled: compiled)
    let items = LibraryPlan(try await LibraryScanner.scan(box.root)) { _ in LibraryRule(method: .auto, size: .double) }.items
    let folder = RunFolder(box.url.appending(path: "record")), info = box.info()
    try folder.create(info, items: items)
    let most = OSAllocatedUnfairLock(initialState: 0)
    let ending = await LibraryRunner(info: info) { _, _ in Improver(network: network) }
        .run(items, waiting: Array(items.indices), started: { _ in }, done: { entry in
            try folder.append(entry)
            let used = memoryUsed()
            most.withLock { $0 = max($0, used) }
        })
    let seconds = try #require(try folder.load()).states.compactMap { $0.result?.seconds }
    let first = seconds.prefix(100).reduce(0, +), last = seconds.suffix(100).reduce(0, +)
    print("RUN \(seconds.count) pictures, first 100 in \(first) s, last 100 in \(last) s, at most \(most.withLock { $0 } / 1_000_000) MB")
    #expect(ending == .finished && seconds.count == count && last < first * 1.2 && most.withLock { $0 } < 2_000_000_000)
}

private func memoryUsed() -> Int {
    var info = task_vm_info_data_t()
    var size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size) }
    }
    return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
}

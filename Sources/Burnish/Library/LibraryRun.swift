import AppShellUpdates
import BurnishKit
import Foundation
import LogKitUI
import PictureKitUI
import UserNotifications

/// One run over a library: its pictures, where each stands, and the work on them.
@Observable
final class LibraryRun: Identifiable {
    enum Activity: Equatable {
        case idle, running, pausing
        case placing(Int, of: Int), puttingBack(Int, of: Int)
    }

    /// How many pictures stand where. Failed and skipped are those left as they are.
    struct Counts: Equatable {
        var waiting = 0, kept = 0, rejected = 0, failed = 0, skipped = 0, placed = 0, backups = 0
        var improved: Int { kept + rejected }

        fileprivate mutating func count(_ state: RunItemState, _ by: Int) {
            switch state.status {
            case .waiting: waiting += by
            case .improved: if state.isRejected { rejected += by } else { kept += by }
            case .failed: failed += by
            case .skipped: skipped += by
            }
            if state.isPlaced { placed += by }
            if state.hasBackup { backups += by }
        }
    }

    let id: UUID
    let folder: RunFolder
    private(set) var info: RunInfo
    let items: [RunItem]
    private(set) var states: [RunItemState]
    private(set) var counts = Counts()
    private(set) var activity = Activity.idle
    /// Why the last stretch of work stopped; nil before the first.
    private(set) var ending: LibraryRunner.Ending?
    /// The picture being improved.
    private(set) var current: Int?
    /// Pictures being done again from the review.
    private(set) var redoing: Set<Int> = []
    private(set) var secondsLeft: Double?
    /// What went wrong when putting pictures in place or back.
    var message: String?

    private let engine: Engine
    private let log: LogStore
    private var task: Task<Void, Never>?

    init(folder: RunFolder, record: RunRecord, engine: Engine, log: LogStore) {
        id = record.info.id
        self.folder = folder
        info = record.info
        items = record.items
        states = record.states
        self.engine = engine
        self.log = log
        for state in states { counts.count(state, 1) }
    }

    var name: String { info.root.lastPathComponent }
    var isWorking: Bool { activity != .idle }
    /// Pictures are changing places: nothing is rejected or done again until that is over.
    var isMoving: Bool {
        switch activity {
        case .placing, .puttingBack: true
        case .idle, .running, .pausing: false
        }
    }
    var isFinished: Bool { counts.waiting == 0 }
    var placement: Placement { Placement(info: info) }
    /// Results that can go in the library now.
    var readyToPlace: [Int] { states.indices.filter { states[$0].status == .improved && !states[$0].isRejected && !states[$0].isPlaced } }
    var record: RunRecord { RunRecord(info: info, items: items, states: states) }
    /// Left alone, before the run and during it.
    var skippedCount: Int { counts.skipped + info.skipped.values.reduce(0, +) }

    func original(_ index: Int) -> URL { states[index].isPlaced ? placement.backup(items[index]) : placement.library(items[index]) }
    func result(_ index: Int) -> URL { states[index].isPlaced ? placement.library(items[index]) : info.results.appending(path: items[index].picture.path) }

    func close() {
        info.isClosed = true
        try? folder.save(info)
    }

    private func apply(_ entry: RunEntry) {
        counts.count(states[entry.item], -1)
        states[entry.item].apply(entry.event)
        counts.count(states[entry.item], 1)
    }

    /// Writes what happened, then shows it.
    private func note(_ index: Int, _ event: RunEntry.Event) throws {
        let entry = RunEntry(index, event)
        try folder.append(entry)
        apply(entry)
    }

    private func runner() -> LibraryRunner { LibraryRunner(info: info) { [engine] in try await engine.improver(for: $0, kind: $1) } }

    // MARK: Improving

    func start(rates: RunRates?) {
        guard activity == .idle, !isFinished else { return }
        activity = .running
        ending = nil
        let waiting = record.waiting, items = items, folder = folder, runner = runner()
        // Before anything is measured, squares and pixels weigh about what they do on these Macs.
        let rates = rates ?? RunRates(secondsPerSquare: 0.12, secondsPerMegapixel: 0.05, bytesPerMegapixel: 400_000)
        var left = rates.seconds(for: waiting.map { items[$0] }), expected = 0.0
        secondsLeft = left
        let start = ContinuousClock.now
        log.post(.info, "Started a run of \(waiting.count) pictures", source: "Library", detail: info.root.path)
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Improving a library")
        task = Task {
            let ending = await runner.run(items, waiting: waiting, started: { index in
                await MainActor.run { self.current = index }
            }, done: { entry in
                try folder.append(entry)
                await MainActor.run {
                    self.apply(entry)
                    if case .failed(let failure) = entry.event {
                        self.log.post(.warning, "Couldn't improve \(items[entry.item].picture.path)", source: "Library", detail: failure.rawValue)
                    }
                    // What is left, corrected by how the last pictures went.
                    let seconds = rates.seconds(for: items[entry.item])
                    left -= seconds
                    expected += seconds
                    let took = start.duration(to: .now) / .seconds(1)
                    self.secondsLeft = max(left * (expected > 0 && took > 5 ? took / expected : 1), 0)
                }
            })
            ProcessInfo.processInfo.endActivity(awake)
            self.ending = ending
            activity = .idle
            current = nil
            secondsLeft = nil
            log.post(ending == .finished || ending == .paused ? .info : .warning, "The run stopped: \(ending)", source: "Library",
                     detail: "\(counts.improved) improved, \(skippedCount) left alone, \(counts.failed) failed, \(counts.waiting) to do")
            if ending != .paused { notify(ending) }
            AppUpdater.shared.notifyIdle()
        }
    }

    /// Stops within one square; the picture being improved is started again next time.
    func pause() {
        guard activity == .running else { return }
        activity = .pausing
        task?.cancel()
    }

    /// Waits for the work under way, for tests.
    func wait() async { await task?.value }

    private func notify(_ ending: LibraryRunner.Ending) {
        guard !Store.isOverridden else { return }
        let content = UNMutableNotificationContent()
        content.title = ending == .finished ? String(localized: "“\(name)” is improved.") : String(localized: "“\(name)” is paused.")
        content.body = Self.explanation(ending) ?? String(localized: "\(counts.improved) improved, \(counts.failed) failed. Look at the results before you put them in place.")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil))
    }

    static func explanation(_ ending: LibraryRunner.Ending) -> String? {
        switch ending {
        case .finished, .paused: nil
        case .diskFull: String(localized: "The disk has less than 5 GB left. Free some space, then resume.")
        case .folderMissing: String(localized: "Burnish can’t reach the library or the results folder. Connect the disk, then resume.")
        case .modelUnavailable: String(localized: "The part of Burnish that cleans pictures is missing. Install Burnish again.")
        }
    }

    // MARK: Reviewing

    func setRejected(_ index: Int, _ isRejected: Bool) {
        guard !isMoving, states[index].status == .improved, !states[index].isPlaced, states[index].isRejected != isRejected else { return }
        write { try note(index, isRejected ? .rejected : .kept) }
    }

    /// Does one picture again, from the original in the library.
    func redo(_ index: Int, method: ImproveMethod, size: SizeChoice) {
        guard !isMoving, !states[index].isPlaced, !redoing.contains(index) else { return }
        redoing.insert(index)
        let item = RunItem(picture: items[index].picture, method: method, size: size), runner = runner(), result = result(index)
        Task {
            defer { redoing.remove(index) }
            do {
                let event = try await runner.improve(item)
                PictureCache.shared.forget(result)
                write { try note(index, event) }
            } catch {
                let failure = error as? RunFailure ?? .other
                message = Self.explanation(failure, name: item.picture.fileName)
                write { try note(index, .failed(failure)) }
            }
        }
    }

    func retry(_ index: Int) { redo(index, method: items[index].method, size: items[index].size) }

    private func write(_ change: () throws -> Void) {
        do { try change() } catch {
            message = String(localized: "Burnish can’t write what you decided. Check that the disk isn’t full.")
            log.post(.error, "Couldn't write the journal of a run", source: "Library", detail: "\(error)")
        }
    }

    // MARK: In place, and back

    /// Puts the kept results in the library, the originals in the backup.
    func placeAll() {
        move(readyToPlace, event: .placed, activity: { .placing($0, of: $1) }) { try $0.place($1, $2) }
    }

    /// Every original, or one that then counts as rejected.
    func putBack(_ index: Int? = nil) {
        move(index.map { [$0] } ?? states.indices.filter { states[$0].isPlaced && states[$0].hasBackup }, event: .putBack, isAlone: index != nil,
             activity: { .puttingBack($0, of: $1) }) { try $0.putBack($1, $2) }
    }

    private func move(_ indices: [Int], event: RunEntry.Event, isAlone: Bool = false, activity show: @escaping (Int, Int) -> Activity,
                      with work: @escaping @Sendable (Placement, RunItem, RunResult) throws -> Void) {
        guard activity == .idle, redoing.isEmpty, !indices.isEmpty else { return }
        activity = show(0, indices.count)
        message = nil
        let placement = placement
        let isPlacing = if case .placed = event { true } else { false }
        task = Task {
            var failures: [(String, RunFailure)] = [], moved = 0
            for (done, index) in indices.enumerated() {
                guard let result = states[index].result else { continue }
                let item = items[index]
                do {
                    try await Self.offMain { try work(placement, item, result) }
                    PictureCache.shared.forget(placement.library(item))
                    try note(index, event)
                    // An original asked for by itself stays when the rest is put in place again.
                    if isAlone { try note(index, .rejected) }
                    moved += 1
                } catch {
                    let failure = error as? RunFailure ?? .cannotWrite
                    failures.append((item.picture.path, failure))
                    // A disk that is gone would fail every picture.
                    if !FileManager.default.fileExists(atPath: info.root.path) { break }
                }
                activity = show(done + 1, indices.count)
            }
            activity = .idle
            log.post(failures.isEmpty ? .info : .warning,
                     isPlacing ? "Put \(moved) pictures in place" : "Put \(moved) originals back", source: "Library",
                     detail: failures.map { "\($0.0): \($0.1.rawValue)" }.joined(separator: "\n"))
            if let first = failures.first {
                let reason = Self.explanation(first.1, name: URL(filePath: first.0).lastPathComponent)
                message = failures.count == 1 ? reason
                    : String(localized: "\(failures.count) pictures were left as they were. The first: \(reason) Activity has the whole list.")
            }
        }
    }

    @concurrent private static func offMain(_ work: @Sendable () throws -> Void) async throws { try work() }

    /// Moves the backup to the Trash.
    func deleteBackup() {
        do {
            let files = FileManager.default
            if files.fileExists(atPath: info.originals.path) {
                // A test leaves nothing in the person's Trash.
                if Store.isOverridden { try files.removeItem(at: info.originals) } else { try files.trashItem(at: info.originals, resultingItemURL: nil) }
            }
            for index in states.indices where states[index].hasBackup { try note(index, .backupDeleted) }
            log.post(.info, "Moved a backup to the Trash", source: "Library", detail: info.originals.path)
        } catch {
            message = String(localized: "Burnish can’t delete this backup. Delete it in the Finder.")
        }
    }

    static func explanation(_ failure: RunFailure, name: String) -> String {
        switch failure {
        case .missing: String(localized: "“\(name)” is gone from the library.")
        case .unreadable: String(localized: "Burnish can’t read “\(name)”.")
        case .cannotWrite: String(localized: "Burnish can’t write “\(name)”. Check the disk and its permissions.")
        case .modelUnavailable: String(localized: "The part of Burnish that cleans pictures is missing. Install Burnish again.")
        case .tooLarge: String(localized: "“\(name)” is too large for Burnish.")
        case .changedSince: String(localized: "“\(name)” changed since the run, so Burnish left it alone.")
        case .resultMissing: String(localized: "The result of “\(name)” is missing or damaged. Do it again.")
        case .backupDamaged: String(localized: "The saved original of “\(name)” is missing or damaged, so Burnish left the library alone.")
        case .other: String(localized: "Burnish couldn’t improve “\(name)”.")
        }
    }
}

extension LibraryPicture {
    var fileName: String { path.split(separator: "/").last.map(String.init) ?? path }
}

import AppKit
import AppTestKit
import BurnishKit

extension SelfTest {
    /// Every file of a folder with its content's fingerprint and its date.
    private static func contents(_ folder: URL) throws -> [String: String] {
        guard let walker = FileManager.default.enumerator(atPath: folder.path) else { return [:] }
        var found: [String: String] = [:]
        for case let path as String in walker {
            let attributes = try FileManager.default.attributesOfItem(atPath: folder.appending(path: path).path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            found[path] = "\(try Fingerprint.of(folder.appending(path: path))) \(attributes[.modificationDate]!) \(attributes[.creationDate]!)"
        }
        return found
    }

    /// S-010 to S-018, on a small library drawn in code.
    static func library(_ model: AppModel) async throws {
        let root = try SeedPictures.makeLibrary(), before = try contents(root), library = model.library
        model.sidebar = .library
        library.open(root)
        await library.settle()
        check("an ES-DE library is read", library.scan?.isESDE == true && library.scan?.pictures.count == 17 && library.scan?.leftOut == 2,
              "\(library.scan?.pictures.count ?? 0)")
        check("reading writes nothing in the library", try contents(root) == before)
        check("systems have the names people use", SystemNames.name(for: "megadrive") == "Mega Drive" && SystemNames.name(for: "my-system") == "my-system")
        check("a few pictures are timed before the start", (library.forecast.seconds ?? 0) > 0 && (library.forecast.bytes ?? 0) > 0)
        let whole = library.forecast
        library.includesSystem("megadrive").wrappedValue = false
        library.includesType("logos").wrappedValue = false
        await library.settle()
        check("the count and the time follow the choices", library.forecast.plan.items.count == 7 && (library.forecast.seconds ?? 0) < (whole.seconds ?? 0),
              "\(library.forecast.plan.items.count)")
        library.binding(ESDELayout.systemArt, \.limit).wrappedValue = .fullHD
        library.binding("screenshots", \.size).wrappedValue = .same
        await library.settle()
        check("pictures with nothing to do are counted apart", library.forecast.plan.skipped == [.alreadySharp: 3] && library.forecast.plan.items.count == 4)
        library.rules = [:]
        library.leftOutSystems = []
        library.leftOutTypes = []
        await library.settle()

        // Quit in the middle, open again.
        guard let run = library.start(quality: 0.9) else { check("a run starts", false, library.message ?? ""); return }
        _ = await wait(upTo: .seconds(60)) { run.counts.improved >= 2 }
        run.pause()
        await run.wait()
        let done = run.counts.improved
        check("a run pauses", run.activity == .idle && run.ending == .paused && run.counts.waiting == 17 - done, "\(run.counts)")
        let reopened = LibraryModel(store: Store.folder, resultsFolder: Store.libraryResults, engine: Engine(restoreFolder: Store.restoreModel), log: model.log)
        await reopened.restore()
        check("a run is there again after a restart, with nothing lost", reopened.activeRun?.counts == run.counts && reopened.root?.path == root.path)
        guard let again = reopened.activeRun else { return }
        reopened.resume(again)
        await again.wait()
        check("a run finishes", again.isFinished && again.counts.improved == 17 && again.counts.failed == 0, "\(again.counts)")
        check("the library isn't touched by a run", try contents(root) == before)
        let pictures = Set(before.keys.filter { !$0.contains("videos") && !$0.contains("manuals") })
        check("results have the same folders and names", Set(try contents(again.info.results).keys) == pictures)

        // Review
        reopened.openReview(again)
        guard let review = reopened.review, let first = review.selected else { check("a review opens", false); return }
        let changes = review.order.compactMap { again.states[$0].result?.change }
        check("the results that changed most come first", changes == changes.sorted(by: >) && changes.first ?? 0 > 0, "\(changes)")
        review.toggleRejected()
        check("X rejects and goes to the next", again.counts.rejected == 1 && review.selected == review.order[1])
        review.select(offset: -1)
        check("the arrows move in a review", review.selected == first)
        let method = again.states[first].result?.method
        review.redoWithOther()
        _ = await wait(upTo: .seconds(60)) { again.redoing.isEmpty }
        check("R does it again with the other method", again.states[first].result?.method != method && again.counts.kept == 17, "\(again.counts)")
        review.toggleRejected()

        // In place, and back
        again.placeAll()
        await again.wait()
        let after = try contents(root)
        let changed = before.keys.filter { before[$0] != after[$0] }.count
        check("the kept results are in place, the rejected one isn't", again.counts.placed == 16 && changed == 16 && after.keys == before.keys, "\(changed)")
        check("dates stay the same", before.allSatisfy { after[$0.key]?.dropFirst(64) == $0.value.dropFirst(64) })
        check("the originals are in the backup", try contents(again.info.originals).allSatisfy { before[$0.key] == $0.value })
        let one = review.order[1]
        again.putBack(one)
        await again.wait()
        let path = again.items[one].picture.path, now = try contents(root)[path]
        check("one original can be put back by itself", again.counts.placed == 15 && again.states[one].isRejected && now == before[path])
        again.setRejected(one, false)
        again.placeAll()
        await again.wait()
        check("and its result can go in place again", again.counts.placed == 16)
        reopened.finish(again)
        await reopened.settle()
        check("a second run on the same library has nothing to do",
              reopened.forecast.plan.items.isEmpty && reopened.forecast.plan.skipped[.unchanged] == 17, "\(reopened.forecast.plan.skipped)")

        let later = LibraryModel(store: Store.folder, resultsFolder: Store.libraryResults, engine: Engine(restoreFolder: Store.restoreModel), log: model.log)
        await later.restore()
        guard let old = later.runs.last else { check("runs stay in Activity", false); return }
        old.putBack()
        await old.wait()
        check("the originals come back identical after a restart", try contents(root) == before, old.message ?? "")
        old.deleteBackup()
        check("a backup can be deleted", old.counts.backups == 0 && !FileManager.default.fileExists(atPath: old.info.originals.path))
        await later.settle()
        later.readAgain()
        await later.settle()
        check("pictures whose original came back are new again", later.forecast.plan.items.count == 16, "\(later.forecast.plan.items.count)")

        // A picture that breaks after the folder was read, then is repaired.
        let logo = root.appending(path: "nes/logos/Stone Path.png"), good = try Data(contentsOf: logo)
        try Data("broken".utf8).write(to: logo)
        if let second = later.start(quality: 0.9) {
            await second.wait()
            let failed = second.states.firstIndex { if case .failed = $0.status { true } else { false } }
            check("a broken picture doesn't stop a run", second.isFinished && second.counts.failed == 1 && second.counts.improved == 15, "\(second.counts)")
            try good.write(to: logo)
            if let failed { second.retry(failed) }
            _ = await wait(upTo: .seconds(60)) { second.redoing.isEmpty }
            check("a failed picture can be tried again", second.counts.failed == 0 && second.counts.improved == 16, "\(second.counts)")
        }
        check("the log has the run", model.log.entries.contains { $0.message.hasPrefix("Put 16 pictures in place") })
    }
}

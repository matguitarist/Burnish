import AppKit
import AppTestKit
import BurnishKit
import DownloadKit
import SwiftUI

/// Screenshot mode for agents (tools/snap.sh):
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots Burnish
/// writes <page>-light.png and <page>-dark.png for every page and state, and settings-<tab>-….png, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=pictures,settings limits the pages; APP_SNAPSHOT_MIN=1 shrinks the window first.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            await run.shoot("pictures-empty", show: { model.sidebar = .pictures }, hide: {})
            if run.wantsAny(["pictures", "pictures-improving", "pictures-done", "compare-zoomed", "compare-same-size", "pictures-logo", "pictures-pixelart", "pictures-error", "model-download", "pictures-restore"]) {
                await shootPictures(run, model)
            }
            if run.wantsAny(["library-empty", "library", "library-running", "library-done", "review", "put-in-place", "activity"]) { await shootLibrary(run, model) }
            await run.shoot("log", show: { model.activityTab = .log; model.sidebar = .activity }, hide: { model.sidebar = .pictures })
            await run.shootSettings(tabs: SettingsTab.allCases.map(\.rawValue), open: { openSettings() },
                                    select: { tab in if let tab = SettingsTab(rawValue: tab) { model.settingsTab = tab } })
            run.finish()
        }
    }

    /// The Library page from the empty page to a review, then the run in Activity.
    private static func shootLibrary(_ run: SnapshotRun, _ model: AppModel) async {
        let library = model.library
        await run.shoot("library-empty", show: { model.sidebar = .library }, hide: {})
        guard let root = try? SeedPictures.makeLibrary() else { return }
        model.sidebar = .library
        library.open(root)
        await library.settle()
        await run.shoot("library", show: {}, hide: {})
        // One picture breaks after the folder was read.
        try? Data("broken".utf8).write(to: root.appending(path: "nes/logos/Stone Path.png"))
        guard let first = library.start(quality: 0.9) else { return }
        _ = await SelfTest.wait(upTo: .seconds(60)) { first.counts.improved >= 3 }
        first.pause()
        await first.wait()
        await run.shoot("library-running", show: { library.resume(first); await run.pause() }, hide: {})
        await first.wait()
        await run.shoot("library-done", show: {}, hide: {})
        await run.shoot("review", show: {
            library.openReview(first)
            if let index = library.review?.selected { first.setRejected(index, true) }
            library.review?.select(offset: 1)
            await run.pause()
        }, hide: {})
        await run.shoot("put-in-place", show: { library.review?.isAskingToPlace = true; await run.pause() }, hide: { library.review?.isAskingToPlace = false })
        library.closeReview()
        first.placeAll()
        await first.wait()
        await run.shoot("activity", show: { model.activityTab = .runs; model.sidebar = .activity }, hide: { model.sidebar = .pictures })
    }

    /// Restore's download, then its result. The model isn't there: Clean's result stands for it.
    private static func shootRestore(_ run: SnapshotRun, _ model: AppModel) async {
        guard let picture = model.pictures.first(where: { $0.name == "Lighthouse" }), let clean = picture.result, let bitmap = try? Bitmap(clean.image) else { return }
        let before = model.restore.state
        model.selectedID = picture.id
        picture.method = .restore
        picture.result = nil
        await run.shoot("restore-needed", show: { model.restore.state = .missing }, hide: {})
        await run.shoot("model-download", show: { model.restore.state = .downloading(.init(received: 1_300_000_000, total: model.restore.model.bytes)) }, hide: {})
        await run.shoot("pictures-restore", show: {
            model.restore.state = .installed
            picture.result = try? ImprovedPicture(bitmap, origin: clean.origin, method: .restore, size: clean.size, folder: Store.results)
            await run.pause()
        }, hide: {
            model.restore.state = before
            picture.method = .auto
            picture.result = clean
        })
    }

    /// The Pictures page through a whole visit, on pictures drawn in code.
    private static func shootPictures(_ run: SnapshotRun, _ model: AppModel) async {
        guard let urls = try? SeedPictures.make() else { return }
        await model.open(urls)
        _ = await SelfTest.wait(upTo: .seconds(20)) { model.pictures.allSatisfy { $0.kind != nil } }
        let picture = { (name: String) in model.pictures.first { $0.name == name } }
        let select = { (name: String) in model.selectedID = picture(name)?.id }
        select("Lighthouse")
        await run.shoot("pictures", show: {}, hide: {})
        await run.shoot("pictures-improving", show: { picture("Lighthouse")?.state = .improving(0.4) }, hide: { picture("Lighthouse")?.state = .ready })
        await run.shoot("pictures-error", show: {
            model.banner = String(localized: "Burnish can’t read “\("Poster.psd")”.")
            picture("Lighthouse")?.state = .failed(AppModel.message(for: ImproveError.cannotWrite))
        }, hide: { model.banner = nil; picture("Lighthouse")?.state = .ready })
        model.improve(model.pictures)
        _ = await SelfTest.wait(upTo: .seconds(120)) { !model.isWorking }
        await run.shoot("pictures-done", show: { select("Lighthouse") }, hide: {})
        await run.shoot("compare-zoomed", show: {
            select("Lighthouse")
            await run.pause()
            model.viewer.setScale(4)
            model.viewer.center = CGPoint(x: 0.27, y: 0.42)
        }, hide: { model.viewer.reset() })
        await shootRestore(run, model)
        await run.shoot("pictures-logo", show: { select("Logo") }, hide: {})
        await run.shoot("pictures-pixelart", show: { select("Game") }, hide: {})
        if let lighthouse = picture("Lighthouse") {
            select("Lighthouse")
            lighthouse.size = .same
            model.improve([lighthouse])
            _ = await SelfTest.wait(upTo: .seconds(60)) { !model.isWorking }
            await run.shoot("compare-same-size", show: {
                await run.pause()
                model.viewer.setScale(4)
                model.viewer.center = CGPoint(x: 0.27, y: 0.42)
            }, hide: { model.viewer.reset() })
        }
        model.removeAll()
    }
}

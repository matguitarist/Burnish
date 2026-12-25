import AppKit
import AppTestKit
import BurnishKit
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
            if run.wantsAny(["pictures", "pictures-improving", "pictures-done", "compare-zoomed", "compare-same-size", "pictures-logo", "pictures-pixelart", "pictures-error"]) {
                await shootPictures(run, model)
            }
            await run.shoot("activity", show: { model.sidebar = .activity }, hide: { model.sidebar = .pictures })
            await run.shootSettings(tabs: SettingsTab.allCases.map(\.rawValue), open: { openSettings() },
                                    select: { tab in if let tab = SettingsTab(rawValue: tab) { model.settingsTab = tab } })
            run.finish()
        }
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

import AppKit
import AppTestKit
import SwiftUI

/// Screenshot mode for agents (tools/snap.sh):
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots Burnish
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and settings-<tab>-….png, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=pictures,settings limits the pages; APP_SNAPSHOT_MIN=1 shrinks the window first.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            let pages = SidebarItem.allCases
            await run.shootPages(pages.map(\.rawValue)) { name in
                if let page = pages.first(where: { $0.rawValue == name }) { model.sidebar = page }
            }
            await run.shootSettings(tabs: SettingsTab.allCases.map(\.rawValue), open: { openSettings() },
                                    select: { tab in if let tab = SettingsTab(rawValue: tab) { model.settingsTab = tab } })
            run.finish()
        }
    }
}

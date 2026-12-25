import AppShellUpdates
import AppTestKit
import LogKitUI
import SwiftUI

/// What the window shows and the app's settings.
@Observable
final class AppModel {
    var sidebar: SidebarItem? = .pictures
    var settingsTab: SettingsTab = .general
    var language = AppLanguage.current {
        didSet { if language != oldValue { language.apply() } }
    }
    var checksForUpdates = AppUpdater.shared.automaticallyChecks {
        didSet { AppUpdater.shared.automaticallyChecks = checksForUpdates }
    }

    let log: LogStore
    let logViewer: LogViewerModel

    init(log: LogStore) {
        self.log = log
        logViewer = LogViewerModel(store: log)
        logViewer.newestFirst = true
    }
}

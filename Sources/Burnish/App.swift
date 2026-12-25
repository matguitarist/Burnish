import AppKit
import AppShellUpdates
import AppTestKit
import LogKitUI
import SwiftUI

// Burnish
//   Burnish                         the app
//   APP_STORE=<file> Burnish        settings and log next to <file> (in /tmp); never touches the real ones
//   APP_SNAPSHOT=<dir> Burnish      save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 Burnish              with APP_STORE: pictures drawn in code, and sample log lines (tools/snap.sh)
//   APP_RESTORE_MODEL=<folder>      with APP_STORE: the Restore model to test with (4.4 GB, not needed)
//   Burnish --selftest              run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> Burnish         run with another accent
//   APP_GRID=1 Burnish              draw the 8 pt grid and the layout probes over the window

@main
struct BurnishApp: App {
    static let repository = "matguitarist/Burnish"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel

    init() {
        ThemeStore.configure(brand: AccentOption(id: "brand", name: "Amber",
                                                 shades: .init(light: 0xFFCF7D, base: 0xF2A633, deep: 0x8A5200), darkText: true))
        let model = AppModel(log: Store.log, defaults: Store.defaults, results: Store.results,
                             folder: Store.folder, libraryResults: Store.libraryResults,
                             restoreFolder: Store.restoreModel)
        _model = State(initialValue: model)
        AppDelegate.model = model
    }

    var body: some Scene {
        Window("Burnish", id: "main") {
            ContentView()
                .environment(model)
                .whatsNew(app: "Burnish", repository: Self.repository)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 860, minHeight: 560)
        }
        .defaultSize(width: 1180, height: 780)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            BurnishCommands(model: model)
            StandardCommands(app: "Burnish", repository: Self.repository,
                             updates: AppUpdates(isAvailable: AppUpdater.shared.isAvailable) { AppUpdater.shared.checkForUpdates() },
                             log: .page { model.activityTab = .log; model.sidebar = .activity }, logShortcut: KeyboardShortcut("l", modifiers: [.command, .option]))
            PageCommands(pages: SidebarItem.allCases, title: \.title) { model.sidebar = $0 }
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        _ = AppUpdater.shared
        Store.log.post(.info, "Burnish \(UpdateSettings.version) started", source: "App")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    static weak var model: AppModel?
    /// Opens the main window again when the person closed it, then chose not to quit.
    static var reopenWindow: (() -> Void)?

    /// Pictures opened from the Finder, or dropped on the Dock icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { await Self.model?.open(urls) }
    }

    /// Quitting, or closing the window, with results that aren't saved asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.model, !Store.isOverridden, !model.unsaved.isEmpty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = Self.unsavedQuestion(model.unsaved.count)
        alert.informativeText = String(localized: "Copies are saved beside the originals. If you don’t save, the results are lost.")
        alert.addButton(withTitle: String(localized: "Save"))
        // Escape cancels in French too: AppKit only knows the English title.
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        let discard = alert.addButton(withTitle: String(localized: "Don’t Save"))
        discard.hasDestructiveAction = true
        discard.keyEquivalent = "d"
        discard.keyEquivalentModifierMask = .command
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task {
                let saved = await model.saveAll()
                if !saved { Self.reopenWindow?() }
                sender.reply(toApplicationShouldTerminate: saved)
            }
            return .terminateLater
        case .alertSecondButtonReturn:
            Self.reopenWindow?()
            return .terminateCancel
        default:
            return .terminateNow
        }
    }

    static func unsavedQuestion(_ count: Int) -> String {
        count == 1 ? String(localized: "Save the result?") : String(localized: "Save \(count) results?")
    }
}

/// Where the app keeps its settings and log. With APP_STORE set (tests, snapshots), next to that file in /tmp.
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, self-test).
    static var isOverridden: Bool { TestRun.isTestRun() }

    /// APP_STORE outside /tmp quits with 1 before anything is read or written.
    static let testURL: URL? = TestRun.store()

    static let log = LogStore(fileURL: testURL?.deletingPathExtension().appendingPathExtension("log")
        ?? LogStore.defaultFileURL(app: "Burnish"))

    /// Where results wait until they are saved.
    static let results = testURL?.deletingPathExtension().appendingPathExtension("results")
        ?? URL.cachesDirectory.appending(path: "com.mathieuares.burnish/Results", directoryHint: .isDirectory)

    /// The library's choices and its runs.
    static let folder = testFolder("library") ?? URL.applicationSupportDirectory.appending(path: "Burnish", directoryHint: .isDirectory)

    /// Where runs write their results until the person chooses another folder.
    static let libraryResults = testFolder("runs") ?? URL.picturesDirectory.appending(path: "Burnish", directoryHint: .isDirectory)

    /// The Restore model. A test uses a copy named by APP_RESTORE_MODEL, and never removes it; without one, Restore isn't there.
    static let restoreModel: URL = {
        guard isOverridden else { return folder.appending(path: "Restore", directoryHint: .isDirectory) }
        if let path = ProcessInfo.processInfo.environment["APP_RESTORE_MODEL"] { return URL(filePath: path, directoryHint: .isDirectory) }
        return folder.appending(path: "Restore", directoryHint: .isDirectory)
    }()

    /// A folder next to the test store, without what the last test run left in it.
    private static func testFolder(_ name: String) -> URL? {
        guard let folder = testURL?.deletingPathExtension().appendingPathExtension(name) else { return nil }
        try? FileManager.default.removeItem(at: folder)
        return folder
    }

    /// A test run starts from the default settings and never writes the real ones.
    static let defaults: UserDefaults = {
        guard isOverridden else { return .standard }
        let name = "com.mathieuares.burnish.test"
        let defaults = UserDefaults(suiteName: name) ?? UserDefaults()
        defaults.removePersistentDomain(forName: name)
        return defaults
    }()
}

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
        _model = State(initialValue: AppModel(log: Store.log))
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
            StandardCommands(app: "Burnish", repository: Self.repository,
                             updates: AppUpdates(isAvailable: AppUpdater.shared.isAvailable) { AppUpdater.shared.checkForUpdates() },
                             log: .page { model.sidebar = .activity }, logShortcut: KeyboardShortcut("l", modifiers: [.command, .option]))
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
}

/// Where the app keeps its settings and log. With APP_STORE set (tests, snapshots), next to that file in /tmp.
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, self-test).
    static var isOverridden: Bool { TestRun.isTestRun() }

    /// APP_STORE outside /tmp quits with 1 before anything is read or written.
    static let testURL: URL? = TestRun.store()

    static let log = LogStore(fileURL: testURL?.deletingPathExtension().appendingPathExtension("log")
        ?? LogStore.defaultFileURL(app: "Burnish"))

    /// A test run starts from the default settings and never writes the real ones.
    static let defaults: UserDefaults = {
        guard isOverridden else { return .standard }
        let name = "com.mathieuares.burnish.test"
        let defaults = UserDefaults(suiteName: name) ?? UserDefaults()
        defaults.removePersistentDomain(forName: name)
        return defaults
    }()
}

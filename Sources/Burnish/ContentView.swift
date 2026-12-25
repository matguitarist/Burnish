import AppKit
import AppTestKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    /// Space shows the original while it is held.
    @State private var spaceMonitor: Any?

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $model.sidebar) { item in
                Label(item.title, systemImage: item.symbol).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 280)
        } detail: {
            switch model.sidebar ?? .pictures {
            case .pictures: PicturesPage()
            case .library: LibraryPage()
            case .activity: ActivityPage()
            }
        }
        .noInitialFocus()
        .onAppear { AppDelegate.reopenWindow = { openWindow(id: "main") }; watchSpace() }
        .onDisappear { spaceMonitor.map(NSEvent.removeMonitor); spaceMonitor = nil }
        .task {
            if !Store.isOverridden { await model.library.restore() }
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    private func watchSpace() {
        guard spaceMonitor == nil else { return }
        spaceMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            MainActor.assumeIsolated { model.handleSpace(event) } ? nil : event
        }
    }
}

extension AppModel {
    /// True when the key was Space, held to see the original. Buttons and text fields keep their Space.
    func handleSpace(_ event: NSEvent) -> Bool {
        guard event.keyCode == 49, event.modifierFlags.isDisjoint(with: [.command, .option, .control]), let viewer = shownViewer else { return false }
        if event.type == .keyUp, viewer.showsOriginal { viewer.showsOriginal = false; return true }
        let focus = event.window?.firstResponder
        guard event.type == .keyDown, event.window?.identifier?.rawValue.contains("main") == true, event.window?.attachedSheet == nil,
              !(focus is NSText), !(focus is NSControl) else { return false }
        viewer.showsOriginal = true
        return true
    }
}

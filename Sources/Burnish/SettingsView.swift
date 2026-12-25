import AppKit
import AppShellUpdates
import BurnishKit
import SwiftUI

/// The Settings window (Command-Comma). One tab per topic, at most about
/// six. Each tab is a grouped Form that sizes to its content, so the
/// window grows to fit and shows no scroll bar it does not need.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            case .models: ModelSettings()
            case .updates: UpdateSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance, models, updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .appearance: String(localized: "Appearance")
        case .models: String(localized: "Models")
        case .updates: String(localized: "Updates")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .models: "square.stack.3d.up"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section("Pictures") {
            Picker("Default size", selection: $model.defaultSize) {
                ForEach(SizeChoice.allCases) { Text($0.title).tag($0) }
            }
            Toggle(isOn: $model.improvesOnOpen) {
                Text("Improve pictures when they open")
                Text("With the method Burnish chooses. Nothing is saved until you ask.")
            }
        }
        Section("Copies") {
            Picker("Save copies as", selection: $model.saveFormat) {
                ForEach(SaveFormat.allCases) { Text($0.title).tag($0) }
            }
            QualitySlider(quality: $model.quality)
                .disabled(model.saveFormat == .png)
                .help("For JPEG and HEIC")
        }
        Section("Language") {
            Picker("Language", selection: $model.language) {
                Text("System (\(AppLanguage.systemName))").tag(AppLanguage.system)
                // Every language the app is translated into, each named in itself.
                ForEach(AppLanguage.available, id: \.self) { language in
                    Text(verbatim: language.name).tag(language)
                }
            }
            if model.language != AppLanguage.atLaunch {
                HStack {
                    Text("The new language applies after a restart.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Restart Now") { AppLanguage.relaunch() }
                }
            }
        }
    }
}

/// Settings > Models: what each method works with, and Restore's download.
struct ModelSettings: View {
    @Environment(AppModel.self) private var model
    @State private var isAskingToRemove = false

    var body: some View {
        let restore = model.restore
        Section("Clean") {
            LabeledContent {
                Text("Included")
            } label: {
                Text(verbatim: "Real-ESRGAN")
                Text("License: \("BSD 3-Clause")")
            }
        }
        Section {
            LabeledContent {
                Link("Web Page", destination: RestoreModel.page)
            } label: {
                Text(verbatim: RestoreModel.name)
                Text("License: \(RestoreModel.license)")
            }
            if restore.isInstalled {
                LabeledContent("On this Mac: \(restore.model.bytes.bytesText)") {
                    Button("Remove…") { isAskingToRemove = true }.disabled(model.isWorking)
                }
            } else {
                RestoreSetupRow(setup: restore, showsLicense: false)
            }
        } header: {
            Text("Restore")
        } footer: {
            Text("Works on this Mac, without the internet once downloaded.")
        }
        .alert("Remove Restore?", isPresented: $isAskingToRemove) {
            Button("Remove", role: .destructive) { model.removeRestore() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This frees \(restore.model.bytes.bytesText). You can download it again at any time.")
        }
    }
}

/// Settings > Updates: Sparkle's automatic checks.
struct UpdateSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section("Automatic Updates") {
            Toggle(isOn: $model.checksForUpdates) {
                Text("Check for updates automatically")
                Text(updatesNote)
            }
            .disabled(!AppUpdater.shared.isAvailable)
            LabeledContent("Version \(Self.version)") {
                Button("Check Now") { AppUpdater.shared.checkForUpdates() }
                    .disabled(!AppUpdater.shared.isAvailable)
            }
        }
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }

    private var updatesNote: String {
        guard AppUpdater.shared.isAvailable else { return String(localized: "Updates are off in this build.") }
        guard let last = AppUpdater.shared.lastCheck else { return String(localized: "Looks once a day for a new version on GitHub.") }
        return String(localized: "Looks once a day for a new version on GitHub. Last checked \(last.formatted(.relative(presentation: .named))).")
    }
}

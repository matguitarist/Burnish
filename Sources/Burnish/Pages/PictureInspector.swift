import AppKit
import BurnishKit
import SwiftUI

/// Method and size for the selected picture, and where its result went.
struct PictureInspector: View {
    @Environment(AppModel.self) private var model
    @Bindable var picture: OpenPicture

    var body: some View {
        Form {
            Section {
                Picker("Method", selection: $picture.method) {
                    ForEach(ImproveMethod.allCases) { method in
                        Text(method == .auto ? String(localized: "Auto (\(automatic.title))") : method.title).tag(method)
                    }
                }
                .disabled(picture.isWorking)
                if picture.method == .auto {
                    LabeledContent("Kind") {
                        if let kind = picture.kind { Text(kind.title) } else { ProgressView().controlSize(.mini) }
                    }
                }
                if picture.method == .restore { RestoreSetupRow(setup: model.restore) }
            } footer: {
                Text(picture.effectiveMethod.summary)
            }
            Section {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("Size").accessibilityHidden(true)
                    Picker("Size", selection: $picture.size) {
                        ForEach(SizeChoice.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .buttonSizing(.flexible)
                    .disabled(picture.isWorking)
                }
                LabeledContent("Original", value: pixels(1))
                LabeledContent("Result", value: pixels(picture.size.rawValue))
                if picture.result?.method == .restore {
                    Label("Restored: some detail is redrawn", systemImage: "wand.and.sparkles").foregroundStyle(.secondary).font(.callout)
                }
                if let obstacle = picture.obstacle {
                    Label(obstacle, systemImage: "info.circle").foregroundStyle(.secondary).font(.callout)
                }
            }
            if picture.result != nil {
                Section("Copies") {
                    if let saved = picture.savedURL {
                        LabeledContent("Saved") {
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                        }
                        Text(saved.lastPathComponent).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    } else {
                        Button("Save a Copy") { Task { await model.saveCopy(picture) } }
                        Button("Save As…") { Task { await model.saveAs(picture) } }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var automatic: ImproveMethod { picture.kind?.method ?? .clean }

    private func pixels(_ factor: Int) -> String {
        let style = IntegerFormatStyle<Int>.number.grouping(.never)
        return "\((picture.width * factor).formatted(style)) × \((picture.height * factor).formatted(style))"
    }
}

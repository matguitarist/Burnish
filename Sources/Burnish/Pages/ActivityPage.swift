import AppKit
import BurnishKit
import FileKit
import LogKitUI
import SwiftUI

/// Every run over a library, and the app's log.
struct ActivityPage: View {
    enum Tab: String, CaseIterable, Identifiable {
        case runs, log
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.activityTab {
            case .runs: RunList()
            case .log: LogViewer(model: model.logViewer)
            }
        }
        .navigationTitle("Activity")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("Show", selection: $model.activityTab) {
                    Text("Runs").tag(Tab.runs)
                    Text("Log").tag(Tab.log)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }
}

private struct RunList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.library.runs.isEmpty {
            ContentUnavailableView("No Runs", systemImage: "list.bullet.rectangle", description: Text("The runs of the Library page are listed here."))
        } else {
            Form {
                ForEach(model.library.runs.reversed()) { RunSection(run: $0) }
            }
            .formStyle(.grouped)
        }
    }
}

private struct RunSection: View {
    @Environment(AppModel.self) private var model
    let run: LibraryRun
    @State private var backupSize: Int64?
    @State private var isAskingToPutBack = false
    @State private var isAskingToDelete = false
    @State private var showsFailures = false

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(alignment: .firstTextBaseline) {
                    Text(run.name).font(.headline)
                    Text(run.info.created, format: .dateTime.day().month().year().hour().minute()).foregroundStyle(.secondary)
                    Spacer()
                    Text(status).foregroundStyle(.secondary).monospacedDigit()
                }
                RunCounts(run: run)
                if time > 0 { Text("Worked for \(Wording.about(time).lowercasedFirst)").foregroundStyle(.secondary).font(.callout) }
                if let message = run.message { BannerView(text: message) { run.message = nil } }
                HStack(spacing: Space.sm) {
                    Button("Review") { model.sidebar = .library; model.library.openReview(run) }
                        .disabled(run.counts.improved + run.counts.failed == 0)
                    Button("Put Originals Back…") { isAskingToPutBack = true }
                        .disabled(run.isWorking || run.counts.placed == 0 || run.counts.backups == 0)
                    Button("Delete Backup…") { isAskingToDelete = true }
                        .disabled(run.isWorking || run.counts.backups == 0)
                    Spacer()
                    Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([run.info.output]) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Show the results and the saved originals in the Finder")
                }
            }
            .padding(.vertical, Space.xs)
            if !failed.isEmpty {
                DisclosureGroup(isExpanded: $showsFailures) {
                    ForEach(failed.prefix(200), id: \.self) { index in
                        LabeledContent {
                            Button("Try Again") { run.retry(index) }.disabled(run.redoing.contains(index))
                        } label: {
                            Text(run.items[index].picture.path).lineLimit(1).truncationMode(.middle)
                            if case .failed(let failure) = run.states[index].status {
                                Text(LibraryRun.explanation(failure, name: run.items[index].picture.fileName))
                            }
                        }
                    }
                } label: {
                    Text("Failed pictures")
                }
            }
        }
        .task(id: run.counts.backups) {
            backupSize = run.counts.backups == 0 ? nil : await FolderSize.allocated(of: run.info.originals)
        }
        .alert(run.counts.placed == 1 ? String(localized: "Put 1 Original Back?") : String(localized: "Put \(run.counts.placed.formatted()) Originals Back?"),
               isPresented: $isAskingToPutBack) {
            Button("Put Back") { run.putBack() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The originals take their places again in “\(run.name)”. The results are kept in the results folder.")
        }
        .alert("Delete the Saved Originals?", isPresented: $isAskingToDelete) {
            Button("Move to Trash", role: .destructive) { run.deleteBackup() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The backup takes \((backupSize ?? 0).bytesText). Without it, Burnish can’t put the originals back.")
        }
    }

    private var failed: [Int] {
        run.counts.failed == 0 ? [] : run.states.indices.filter { if case .failed = run.states[$0].status { true } else { false } }
    }

    private var time: Double { run.states.reduce(0) { $0 + ($1.result?.seconds ?? 0) } }

    private var status: String {
        switch run.activity {
        case .running, .pausing: String(localized: "Improving")
        case .placing(let done, let count): String(localized: "Putting in place: \(done.formatted()) of \(count.formatted())")
        case .puttingBack(let done, let count): String(localized: "Putting back: \(done.formatted()) of \(count.formatted())")
        case .idle: run.isFinished ? String(localized: "Finished") : String(localized: "\(run.counts.waiting.formatted()) to do")
        }
    }
}

private extension String {
    /// "About 2 days" inside a sentence.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

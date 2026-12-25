import BurnishKit
import PictureKitUI
import SwiftUI

/// A run on its way, paused or finished.
struct RunPage: View {
    @Environment(AppModel.self) private var model
    let run: LibraryRun

    var body: some View {
        VStack(spacing: Space.xl) {
            Spacer(minLength: 0)
            preview
            VStack(spacing: Space.sm) {
                Text(title).font(.title2.weight(.semibold))
                Text(details).foregroundStyle(.secondary).monospacedDigit().multilineTextAlignment(.center)
            }
            ProgressView(value: Double(done), total: Double(max(run.items.count, 1)))
                .frame(maxWidth: 480)
                .accessibilityLabel("Pictures done")
            RunCounts(run: run)
            if let message = run.message {
                BannerView(text: message) { run.message = nil }.frame(maxWidth: 480)
            }
            buttons
            Spacer(minLength: 0)
        }
        .padding(Space.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            ToolbarItem {
                Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([run.info.results]) }
                    .help("Show the results in the Finder")
            }
        }
    }

    private var done: Int { run.items.count - run.counts.waiting }

    @ViewBuilder private var preview: some View {
        let shown = run.current ?? run.record.waiting.first
        if let shown, !run.isFinished {
            VStack(spacing: Space.sm) {
                AsyncPicture(.file(run.original(shown)), contentMode: .fit) { Rectangle().fill(.quaternary) }
                    .frame(width: 320, height: 200)
                    .clipShape(.rect(cornerRadius: Radius.control, style: .continuous))
                Text(caption(run.items[shown].picture)).foregroundStyle(.secondary).font(.callout).lineLimit(1).truncationMode(.middle)
            }
            .accessibilityElement(children: .combine)
        } else {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Palette.accent).accessibilityHidden(true)
        }
    }

    private func caption(_ picture: LibraryPicture) -> String {
        guard let system = picture.system, let type = picture.mediaType else { return picture.fileName }
        return "\(SystemNames.name(for: system)) · \(MediaTypes.title(for: type)) · \(picture.fileName)"
    }

    private var title: String {
        switch run.activity {
        case .running: String(localized: "Improving")
        case .pausing: String(localized: "Pausing…")
        case .placing: String(localized: "Putting pictures in place…")
        case .puttingBack: String(localized: "Putting originals back…")
        case .idle: run.isFinished ? String(localized: "The run is finished") : String(localized: "Paused")
        }
    }

    private var details: String {
        switch run.activity {
        case .placing(let done, let count), .puttingBack(let done, let count):
            return String(localized: "\(done.formatted()) of \(count.formatted())")
        case .running, .pausing, .idle:
            if let ending = run.ending, let reason = LibraryRun.explanation(ending) { return reason }
            let progress = String(localized: "\(done.formatted()) of \(Wording.pictures(run.items.count))")
            if run.isFinished {
                return run.counts.improved > 0 && run.counts.placed == 0
                    ? String(localized: "Look at the results, then put them in your library. Nothing in it has changed yet.") : progress
            }
            guard let left = run.secondsLeft else { return progress }
            return progress + " · " + String(localized: "\(Wording.about(left)) left")
        }
    }

    private var buttons: some View {
        HStack(spacing: Space.md) {
            if run.activity == .running {
                Button("Pause") { run.pause() }.keyboardShortcut(.cancelAction)
            } else if !run.isFinished {
                Button("Resume") { model.library.resume(run) }.disabled(run.isWorking)
            }
            Button("Review Results") { model.library.openReview(run) }
                .disabled(run.counts.improved + run.counts.failed == 0)
                .buttonStyle(.borderedProminent)
                .foregroundStyle(run.counts.improved + run.counts.failed == 0 ? Color.secondary : Palette.onAccent)
            Button("Done") { model.library.finish(run) }
                .help("Go back to the library. The run stays in Activity.")
                .disabled(run.isWorking)
        }
        .controlSize(.large)
    }
}

/// Kept, rejected, failed and left alone, always in this order.
struct RunCounts: View {
    let run: LibraryRun

    var body: some View {
        HStack(spacing: Space.sm) {
            Tag(String(localized: "\(run.counts.kept.formatted()) kept"), symbol: "checkmark")
            if run.counts.placed > 0 { Tag(String(localized: "\(run.counts.placed.formatted()) in place"), symbol: "tray.and.arrow.down") }
            Tag(String(localized: "\(run.counts.rejected.formatted()) rejected"), symbol: "xmark")
            Tag(String(localized: "\(run.counts.failed.formatted()) failed"), symbol: "exclamationmark.triangle")
            Tag(String(localized: "\(run.skippedCount.formatted()) left alone"), symbol: "arrow.right.to.line")
        }
        .monospacedDigit()
    }
}

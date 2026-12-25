import AppKit
import BurnishKit
import SwiftUI

/// The app's own menus. Their items are views, so they follow the model as it changes.
struct BurnishCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { model.openWithPanel() }.keyboardShortcut("o")
        }
        CommandGroup(replacing: .saveItem) { SaveItems(model: model) }
        CommandGroup(replacing: .pasteboard) { PasteboardItems(model: model) }
        CommandGroup(before: .toolbar) { ZoomItems(model: model) }
        CommandMenu("Picture") { PictureItems(model: model) }
        CommandMenu("Library") { LibraryItems(model: model) }
    }
}

private struct SaveItems: View {
    let model: AppModel

    var body: some View {
        Button("Save a Copy") { if let picture = model.selected { Task { await model.saveCopy(picture) } } }
            .keyboardShortcut("s")
            .disabled(model.selected?.hasUnsavedResult != true)
        Button("Save As…") { if let picture = model.selected { Task { await model.saveAs(picture) } } }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(model.selected?.result == nil)
        Button("Save All Copies") { Task { await model.saveAll() } }
            .keyboardShortcut("s", modifiers: [.command, .option])
            .disabled(model.unsaved.isEmpty)
    }
}

/// Cut, Copy and Paste go to the text field being edited, if any; else Copy and Paste are for pictures.
private struct PasteboardItems: View {
    let model: AppModel

    var body: some View {
        Button("Cut") { send(#selector(NSText.cut(_:))) }.keyboardShortcut("x")
        Button("Copy") {
            if !send(#selector(NSText.copy(_:))), let picture = model.selected { Task { await model.copyResult(of: picture) } }
        }
        .keyboardShortcut("c")
        Button("Paste") { if !send(#selector(NSText.paste(_:))), !model.paste() { NSSound.beep() } }.keyboardShortcut("v")
        Button("Select All") { send(#selector(NSText.selectAll(_:))) }.keyboardShortcut("a")
    }

    @discardableResult private func send(_ action: Selector) -> Bool { NSApp.sendAction(action, to: nil, from: nil) }
}

private struct ZoomItems: View {
    let model: AppModel
    /// The picture on screen, improved or not.
    private var viewer: ViewerState? { model.sidebar == .pictures && model.selected != nil ? model.viewer : model.shownViewer }

    var body: some View {
        Group {
            Button("Zoom In") { viewer?.zoomIn() }.keyboardShortcut("+")
            Button("Zoom Out") { viewer?.zoomOut() }.keyboardShortcut("-")
            Button("Actual Size") { viewer?.actualSize() }.keyboardShortcut("0")
            Button("Zoom to Fit") { viewer?.fit() }.keyboardShortcut("9")
            Button(model.showsInspector ? "Hide Inspector" : "Show Inspector") { model.showsInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .control])
                .disabled(model.sidebar != .pictures)
        }
        .disabled(viewer == nil)
        Divider()
    }
}

private struct PictureItems: View {
    let model: AppModel

    var body: some View {
        let picture = model.selected
        Button("Improve") { if let picture { model.improve([picture]) } }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(picture?.canImprove != true || model.sidebar == .library)
        Button("Improve All") { model.improve(model.pictures) }
            .keyboardShortcut(.return, modifiers: [.command, .option])
            .disabled(!model.pictures.contains(where: \.canImprove))
        Button("Cancel") { model.cancelAll() }
            .keyboardShortcut(".")
            .disabled(!model.isWorking)
        Divider()
        Menu("Method") {
            ForEach(Array(ImproveMethod.allCases.enumerated()), id: \.element) { index, method in
                Toggle(method.title, isOn: Binding(get: { picture?.method == method }, set: { _ in picture?.method = method }))
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.command, .option])
            }
        }
        .disabled(picture == nil || picture?.isWorking == true)
        Menu("Size") {
            ForEach(Array(SizeChoice.allCases.enumerated()), id: \.element) { index, size in
                Toggle(size.title, isOn: Binding(get: { picture?.size == size }, set: { _ in picture?.size = size }))
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.command, .control])
            }
        }
        .disabled(picture == nil || picture?.isWorking == true)
        Divider()
        Button("Show in Finder") { if let url = picture?.savedURL ?? picture?.url { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(picture?.url == nil && picture?.savedURL == nil)
        Button("Remove from List") { if let picture { model.remove(picture) } }
            .disabled(picture == nil)
    }
}

private struct LibraryItems: View {
    let model: AppModel

    var body: some View {
        let library = model.library, run = library.activeRun, review = model.sidebar == .library ? library.review : nil
        Button("Choose Folder…") { model.sidebar = .library; library.chooseFolder() }
            .keyboardShortcut("o", modifiers: [.command, .shift])
            .disabled(run != nil)
        Button("Read Again") { library.readAgain() }
            .disabled(library.root == nil || run != nil || library.filesFound != nil)
        Divider()
        if let run {
            Button(run.activity == .running ? "Pause" : "Resume") {
                if run.activity == .running { run.pause() } else { library.resume(run) }
            }
            .disabled(run.isFinished || (run.isWorking && run.activity != .running))
            Button("Review Results") { model.sidebar = .library; library.openReview(run) }
                .disabled(run.counts.improved + run.counts.failed == 0)
        } else {
            Button("Start") { library.start(quality: model.quality) }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!library.canStart || model.sidebar != .library)
        }
        Divider()
        // Plain keys: there is no text field in a review.
        Button(review?.selected.map { review?.run.states[$0].isRejected == true } == true ? "Keep" : "Reject") { review?.toggleRejected() }
            .keyboardShortcut("x", modifiers: [])
            .disabled(review?.selected == nil)
        Button("Do Again with the Other Method") { review?.redoWithOther() }
            .keyboardShortcut("r", modifiers: [])
            .disabled(review?.selected == nil)
    }
}

/// The context menu of a thumbnail.
struct PictureActions: View {
    @Environment(AppModel.self) private var model
    let picture: OpenPicture

    var body: some View {
        Button("Improve") { model.improve([picture]) }.disabled(!picture.canImprove)
        Button("Save a Copy") { Task { await model.saveCopy(picture) } }.disabled(!picture.hasUnsavedResult)
        Button("Save As…") { Task { await model.saveAs(picture) } }.disabled(picture.result == nil)
        Divider()
        if let url = picture.savedURL ?? picture.url {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        Button("Remove from List") { model.remove(picture) }
    }
}

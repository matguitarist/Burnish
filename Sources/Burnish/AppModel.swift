import AppKit
import AppShellUpdates
import AppTestKit
import BurnishKit
import LogKitUI
import PictureKitUI
import SwiftUI
import UniformTypeIdentifiers

/// The open pictures, what is done with them, and the app's settings.
@Observable
final class AppModel {
    var sidebar: SidebarItem? = .pictures
    var settingsTab: SettingsTab = .general
    var showsInspector = true
    var activityTab: ActivityPage.Tab = .runs
    let library: LibraryModel
    let restore: RestoreSetup

    // MARK: Pictures

    private(set) var pictures: [OpenPicture] = []
    var selectedID: OpenPicture.ID? { didSet { if selectedID != oldValue { viewer.reset() } } }
    /// A message over the page, until closed or replaced.
    var banner: String?
    let viewer = ViewerState()

    var selected: OpenPicture? { pictures.first { $0.id == selectedID } }
    var isWorking: Bool { pictures.contains(where: \.isWorking) }
    /// The before and after on screen, when there is one.
    var shownViewer: ViewerState? {
        switch sidebar ?? .pictures {
        case .pictures: selected?.result == nil ? nil : viewer
        case .library: library.review.flatMap { $0.selected == nil ? nil : $0.viewer }
        case .activity: nil
        }
    }
    var unsaved: [OpenPicture] { pictures.filter(\.hasUnsavedResult) }

    // MARK: Settings

    var language = AppLanguage.current {
        didSet { if language != oldValue { language.apply() } }
    }
    var checksForUpdates = AppUpdater.shared.automaticallyChecks {
        didSet { AppUpdater.shared.automaticallyChecks = checksForUpdates }
    }
    var defaultSize: SizeChoice { didSet { defaults.set(defaultSize.rawValue, forKey: Key.defaultSize) } }
    var saveFormat: SaveFormat { didSet { defaults.set(saveFormat.rawValue, forKey: Key.saveFormat) } }
    /// For JPEG and HEIC, 0.5 to 1.
    var quality: Double { didSet { defaults.set(quality, forKey: Key.quality) } }
    var improvesOnOpen: Bool { didSet { defaults.set(improvesOnOpen, forKey: Key.improvesOnOpen) } }

    private enum Key {
        static let defaultSize = "defaultSize", saveFormat = "saveFormat", quality = "quality", improvesOnOpen = "improvesOnOpen"
    }

    let log: LogStore
    let logViewer: LogViewerModel
    private let defaults: UserDefaults
    private let engine: Engine
    private var runner: Task<Void, Never>?
    private var resting: Task<Void, Never>?
    /// Results wait here; emptied at launch, in case the last run crashed.
    private let results: URL

    init(log: LogStore, defaults: UserDefaults, results: URL, folder: URL, libraryResults: URL, restoreFolder: URL) {
        let engine = Engine(restoreFolder: restoreFolder)
        self.engine = engine
        library = LibraryModel(store: folder, resultsFolder: libraryResults, engine: engine, log: log)
        restore = RestoreSetup(folder: restoreFolder, log: log)
        self.log = log
        self.defaults = defaults
        self.results = results
        logViewer = LogViewerModel(store: log)
        logViewer.newestFirst = true
        defaultSize = SizeChoice(rawValue: defaults.integer(forKey: Key.defaultSize)) ?? .double
        saveFormat = defaults.string(forKey: Key.saveFormat).flatMap(SaveFormat.init) ?? .original
        quality = defaults.object(forKey: Key.quality) as? Double ?? 0.9
        improvesOnOpen = defaults.bool(forKey: Key.improvesOnOpen)
        try? FileManager.default.removeItem(at: results)
        AppUpdater.shared.isBusy = { [weak self] in self.map { $0.isWorking || $0.library.isWorking || $0.restore.isDownloading || !$0.unsaved.isEmpty } ?? false }
    }

    // MARK: Opening

    func open(_ urls: [URL]) async { add(await PictureWork.find(urls)) }

    func openPasted(_ data: Data) {
        add([.init(source: .pasted(data), name: String(localized: "Pasted Picture"), size: PictureReader.size(of: data))])
    }

    private func add(_ found: [PictureWork.Found]) {
        let known = Set(pictures.compactMap(\.url))
        let new = found.filter { item in
            if case .file(let url) = item.source { return !known.contains(url) }
            return true
        }
        let added = new.compactMap { item in
            item.size.map { OpenPicture(source: item.source, name: item.name, size: $0, defaultSize: defaultSize, restore: restore) }
        }
        let unreadable = new.filter { $0.size == nil }.map { item in
            if case .file(let url) = item.source { url.lastPathComponent } else { item.name }
        }
        pictures += added
        if let first = added.first {
            sidebar = .pictures
            selectedID = first.id
        } else if case .file(let url)? = found.first?.source, let open = pictures.first(where: { $0.url == url }) {
            selectedID = open.id
        }
        if unreadable.count == 1 {
            banner = String(localized: "Burnish can’t read “\(unreadable[0])”.")
        } else if unreadable.count > 1 {
            banner = String(localized: "Burnish can’t read \(unreadable.count) files: \(unreadable.formatted()).")
        }
        for name in unreadable { log.post(.warning, "Can't read \(name)", source: "Open") }
        if !added.isEmpty { log.post(.info, "Opened \(added.count) pictures", source: "Open", detail: added.map(\.name).joined(separator: "\n")) }
        Task {
            for picture in added {
                picture.kind = await PictureWork.kind(of: picture.source)
                if improvesOnOpen, picture.canImprove { improve([picture]) }
            }
        }
    }

    func openWithPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK else { return }
        Task { await open(panel.urls) }
    }

    /// Pictures on the pasteboard: files first, else a copied picture. False when there are none.
    @discardableResult
    func paste(from pasteboard: NSPasteboard = .general) -> Bool {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            Task { await open(urls) }
            return true
        }
        for type in [NSPasteboard.PasteboardType.png, .init(UTType.jpeg.identifier), .init(UTType.heic.identifier), .tiff] {
            if let data = pasteboard.data(forType: type) { openPasted(data); return true }
        }
        return false
    }

    // MARK: The list

    /// Takes a picture off the list; its file stays where it is.
    func remove(_ picture: OpenPicture) {
        guard let index = pictures.firstIndex(where: { $0.id == picture.id }) else { return }
        if picture.isWorking { cancel(picture) }
        pictures.remove(at: index)
        if selectedID == picture.id { selectedID = pictures.isEmpty ? nil : pictures[min(index, pictures.count - 1)].id }
    }

    func select(offset: Int) {
        guard let index = pictures.firstIndex(where: { $0.id == selectedID }), pictures.indices.contains(index + offset) else { return }
        selectedID = pictures[index + offset].id
    }

    // MARK: Improving

    func improve(_ chosen: [OpenPicture]) {
        let ready = chosen.filter(\.canImprove)
        for picture in ready { picture.state = .waiting }
        guard !ready.isEmpty, runner == nil else { return }
        runNext()
    }

    /// One picture at a time: the Neural Engine is the bottleneck.
    private func runNext() {
        guard let picture = pictures.first(where: { if case .waiting = $0.state { true } else { false } }) else {
            runner = nil
            AppUpdater.shared.notifyIdle()
            // Restore keeps 5 GB: they go back when nothing else comes.
            resting = Task { [engine] in
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { await engine.rest() }
            }
            return
        }
        resting?.cancel()
        runner = Task {
            await run(picture)
            runNext()
        }
    }

    private func run(_ picture: OpenPicture) async {
        let method = picture.effectiveMethod, size = picture.size
        picture.state = .improving(nil)
        let start = Date.now
        do {
            if picture.kind == nil { picture.kind = await PictureWork.kind(of: picture.source) }
            let improver = try await engine.improver(for: method, kind: picture.kind)
            try Task.checkCancellation()
            let (steps, step) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
            let watcher = Task { for await value in steps { if case .improving = picture.state { picture.state = .improving(value) } } }
            defer { step.finish(); watcher.cancel() }
            let result = try await PictureWork.improve(picture.source, with: improver, method: method, size: size, folder: results) { step.yield($0) }
            picture.result = result
            picture.state = .ready
            let seconds = start.distance(to: .now).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US")))
            log.post(.info, "Improved \(picture.name) in \(seconds) s", source: "Improve",
                     detail: "\(method.rawValue), \(picture.width) × \(picture.height) to \(picture.width * size.rawValue) × \(picture.height * size.rawValue)")
            if picture.id == selectedID {
                AccessibilityNotification.Announcement(String(localized: "“\(picture.name)” is improved.")).post()
            }
        } catch is CancellationError {
            picture.state = .ready
        } catch {
            picture.state = .failed(Self.message(for: error))
            log.post(.error, "Couldn't improve \(picture.name)", source: "Improve", detail: "\(error)")
        }
    }

    /// Deletes Restore's files, after its memory is given back.
    func removeRestore() {
        Task {
            await engine.rest()
            restore.remove()
        }
    }

    /// Stops one picture; those that wait go on.
    func cancel(_ picture: OpenPicture) {
        if case .improving = picture.state { runner?.cancel() } else if case .waiting = picture.state { picture.state = .ready }
    }

    func cancelAll() {
        for picture in pictures { if case .waiting = picture.state { picture.state = .ready } }
        runner?.cancel()
    }

    static func message(for error: any Error) -> String {
        switch error as? ImproveError {
        case .unreadable: String(localized: "Burnish can’t read this picture any more. It may have been moved or changed.")
        case .restoreUnavailable: String(localized: "The files of Restore are missing or damaged. Remove them in Settings, then download them again.")
        case .modelUnavailable: String(localized: "The part of Burnish that cleans pictures is missing. Install Burnish again.")
        default: String(localized: "Burnish couldn’t improve this picture. Close other apps, or choose a smaller size.")
        }
    }

    // MARK: Saving

    /// Saves beside the original, under a new name. A pasted picture has no folder: the person chooses.
    @discardableResult
    func saveCopy(_ picture: OpenPicture) async -> Bool {
        guard let result = picture.result else { return false }
        guard let url = picture.url else { return await saveAs(picture) }
        let folder = url.deletingLastPathComponent()
        do {
            let saved = try await PictureWork.saveCopy(result, name: picture.name, suffix: Self.suffix, format: saveFormat, quality: quality,
                                                       in: folder, original: url)
            didSave(picture, result, at: saved)
            return true
        } catch {
            banner = String(localized: "Burnish can’t save in “\(folder.lastPathComponent)”. Choose another folder with Save As.")
            log.post(.error, "Couldn't save a copy of \(picture.name)", source: "Save", detail: "\(error)")
            return false
        }
    }

    @discardableResult
    func saveAs(_ picture: OpenPicture) async -> Bool {
        guard let result = picture.result else { return false }
        let options = SaveOptions(format: saveFormat, quality: quality, result: result)
        let panel = NSSavePanel()
        panel.directoryURL = picture.url?.deletingLastPathComponent()
        panel.nameFieldStringValue = "\(picture.name) (\(Self.suffix))"
        panel.allowedContentTypes = [options.type]
        panel.accessoryView = SaveOptionsView.accessory(options) { panel.allowedContentTypes = [options.type] }
        guard panel.runModal() == .OK, let target = panel.url else { return false }
        do {
            try await PictureWork.save(result, format: options.format, quality: options.quality, to: target, original: picture.url)
            didSave(picture, result, at: target)
            return true
        } catch {
            banner = String(localized: "Burnish can’t save in “\(target.deletingLastPathComponent().lastPathComponent)”. Choose another folder.")
            log.post(.error, "Couldn't save \(target.lastPathComponent)", source: "Save", detail: "\(error)")
            return false
        }
    }

    /// Saves every unsaved result; false when one couldn't be, or the person cancelled.
    func saveAll() async -> Bool {
        for picture in unsaved where await !saveCopy(picture) { return false }
        return true
    }

    private func didSave(_ picture: OpenPicture, _ result: ImprovedPicture, at url: URL) {
        PictureCache.shared.forget(url)
        if picture.result === result { picture.savedURL = url }
        log.post(.info, "Saved \(url.lastPathComponent)", source: "Save", detail: url.path)
    }

    /// The word added to the names of saved copies.
    static var suffix: String { String(localized: "improved", comment: "Added to the name of a saved copy: “photo (improved).png”") }

    func copyResult(of picture: OpenPicture) async {
        guard let result = picture.result, let data = try? await Task.detached(operation: { try result.encode(as: .png, quality: 1) }).value else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
    }

    // MARK: Snapshots

    /// Empties the page without asking.
    func removeAll() {
        cancelAll()
        pictures = []
        selectedID = nil
        banner = nil
    }
}

import AppKit
import BurnishKit
import FileKit
import LogKitUI
import SwiftUI
import UserNotifications

/// The Library page: the folder, what each media type gets, and the runs.
@Observable
final class LibraryModel {
    /// The one row of a folder that isn't an ES-DE library.
    static let everything = "*"

    /// What the choices would do, and what it takes.
    struct Forecast: Equatable, Sendable {
        var plan = LibraryPlan()
        /// Nil until this Mac's speed is measured.
        var seconds: Double?
        var bytes: Int64?
    }

    private(set) var root: URL?
    private(set) var scan: LibraryScan?
    /// Files seen so far, while the folder is read.
    private(set) var filesFound: Int?
    private(set) var systemCounts: [String: Int] = [:]
    private(set) var typeCounts: [String: Int] = [:]
    private(set) var formatCounts: [String: Int] = [:]
    private(set) var smallCount = 0
    var message: String?

    var leftOutSystems: Set<String> = [] { didSet { if leftOutSystems != oldValue { choicesChanged() } } }
    var leftOutTypes: Set<String> = [] { didSet { if leftOutTypes != oldValue { choicesChanged() } } }
    var rules: [String: LibraryRule] = [:] { didSet { if rules != oldValue { choicesChanged() } } }
    var skipsUnchanged = true { didSet { if skipsUnchanged != oldValue { choicesChanged() } } }
    var resultsFolder: URL { didSet { save() } }

    private(set) var forecast = Forecast()
    private(set) var isPlanning = false
    private(set) var isMeasuring = false
    private(set) var runs: [LibraryRun] = []
    private(set) var review: Review?

    private var unchanged: Set<String> = []
    private var rates: RunRates?
    /// The measured pictures had some for the model.
    private var measuredModel = false
    private var isRestoring = true
    private var scanning: Task<Void, Never>?
    private var planning: Task<Void, Never>?
    private var measuring: Task<Void, Never>?

    private let store: URL
    private let engine: Engine
    private let log: LogStore

    /// Everything is kept in `store`: the choices in library.json, the runs in Runs.
    init(store: URL, resultsFolder: URL, engine: Engine, log: LogStore) {
        self.store = store
        self.engine = engine
        self.log = log
        self.resultsFolder = resultsFolder
        if let saved = try? file.load() {
            root = saved.root
            leftOutSystems = saved.leftOutSystems
            leftOutTypes = saved.leftOutTypes
            rules = saved.rules
            skipsUnchanged = saved.skipsUnchanged
            self.resultsFolder = saved.resultsFolder
            rates = saved.rates
            measuredModel = saved.measuredModel
        }
        isRestoring = false
    }

    // MARK: Keeping the choices

    private struct Saved: Codable {
        var root: URL?
        var leftOutSystems: Set<String>
        var leftOutTypes: Set<String>
        var rules: [String: LibraryRule]
        var skipsUnchanged: Bool
        var resultsFolder: URL
        var rates: RunRates?
        var measuredModel: Bool
    }

    private var file: JSONFile<Saved> { JSONFile(store.appending(path: "library.json")) }
    private var runsFolder: URL { store.appending(path: "Runs", directoryHint: .isDirectory) }

    private func save() {
        guard !isRestoring else { return }
        do {
            try file.save(Saved(root: root, leftOutSystems: leftOutSystems, leftOutTypes: leftOutTypes, rules: rules, skipsUnchanged: skipsUnchanged,
                                resultsFolder: resultsFolder, rates: rates, measuredModel: measuredModel))
        } catch {
            log.post(.error, "Couldn't save the library's choices", source: "Library", detail: "\(error)")
        }
    }

    /// The runs of earlier days, then the folder: called when the app opens.
    func restore() async {
        let known = Set(runs.map(\.id))
        runs = await RunFolder.loadAll(in: runsFolder).filter { !known.contains($0.1.info.id) }
            .map { LibraryRun(folder: $0.0, record: $0.1, engine: engine, log: log) } + runs
        if let root, scan == nil, activeRun == nil { read(root) }
    }

    // MARK: The folder

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Choose a folder of pictures, or the media folder of ES-DE.")
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ folder: URL) {
        if folder.standardizedFileURL.path != root?.standardizedFileURL.path {
            leftOutSystems = []
            leftOutTypes = []
            rules = [:]
        }
        root = folder
        scan = nil
        save()
        read(folder)
    }

    func readAgain() { if let root { read(root) } }

    private func read(_ folder: URL) {
        scanning?.cancel()
        planning?.cancel()
        measuring?.cancel()
        filesFound = 0
        message = nil
        scanning = Task {
            do {
                let (steps, step) = AsyncStream.makeStream(of: Int.self, bufferingPolicy: .bufferingNewest(1))
                let watcher = Task { for await count in steps where filesFound != nil { filesFound = count } }
                defer { step.finish(); watcher.cancel() }
                let scan = try await LibraryScanner.scan(folder) { step.yield($0) }
                let unchanged = try await RunRecord.unchanged(scan.pictures, root: scan.root, in: runs.map(\.record))
                try Task.checkCancellation()
                self.unchanged = unchanged
                show(scan)
                log.post(.info, "Read \(scan.pictures.count) pictures in \(folder.lastPathComponent)", source: "Library",
                         detail: "\(folder.path)\n\(scan.leftOut) other files, \(scan.unreadable.count) unreadable\n" + scan.unreadable.prefix(100).joined(separator: "\n"))
            } catch is CancellationError {
                return
            } catch {
                message = String(localized: "Burnish can’t read “\(folder.lastPathComponent)”. Check that its disk is connected.")
                log.post(.error, "Couldn't read \(folder.path)", source: "Library", detail: "\(error)")
            }
            filesFound = nil
        }
    }

    private func show(_ scan: LibraryScan) {
        self.scan = scan
        filesFound = nil
        systemCounts = scan.counts(by: \.system)
        typeCounts = scan.isESDE ? scan.counts(by: \.mediaType) : [Self.everything: scan.pictures.count]
        formatCounts = scan.counts(by: \.format)
        smallCount = scan.pictures.count(where: \.isSmall)
        updateForecast()
    }

    /// Waits until the folder is read and the forecast is up to date, for tests.
    func settle() async {
        await scanning?.value
        await planning?.value
        await measuring?.value
        await planning?.value
    }

    // MARK: Rules

    func rule(for type: String) -> LibraryRule { rules[type] ?? .standard(for: type) }

    /// A binding to one part of a media type's rule.
    func binding<Value>(_ type: String, _ part: WritableKeyPath<LibraryRule, Value>) -> Binding<Value> {
        Binding { self.rule(for: type)[keyPath: part] } set: { value in
            var rule = self.rule(for: type)
            rule[keyPath: part] = value
            self.rules[type] = rule
        }
    }

    func includesType(_ type: String) -> Binding<Bool> { membership(type, \.leftOutTypes) }
    func includesSystem(_ system: String) -> Binding<Bool> { membership(system, \.leftOutSystems) }

    private func membership(_ name: String, _ leftOut: ReferenceWritableKeyPath<LibraryModel, Set<String>>) -> Binding<Bool> {
        Binding { !self[keyPath: leftOut].contains(name) } set: { isIn in
            if isIn { self[keyPath: leftOut].remove(name) } else { self[keyPath: leftOut].insert(name) }
        }
    }

    private func choicesChanged() {
        save()
        updateForecast()
    }

    private func updateForecast() {
        guard !isRestoring, let scan else { return }
        planning?.cancel()
        isPlanning = true
        let types = typeCounts.keys.reduce(into: [String: LibraryRule]()) { if !leftOutTypes.contains($1) { $0[$1] = rule(for: $1) } }
        let systems = leftOutSystems, unchanged = skipsUnchanged ? unchanged : [], rates = rates, everything = Self.everything
        planning = Task {
            let forecast = await Self.plan(scan, unchanged: unchanged, rates: rates) { picture in
                if let system = picture.system, systems.contains(system) { return nil }
                return types[picture.mediaType ?? everything]
            }
            guard !Task.isCancelled else { return }
            self.forecast = forecast
            isPlanning = false
            measureIfNeeded()
        }
    }

    @concurrent
    private static func plan(_ scan: LibraryScan, unchanged: Set<String>, rates: RunRates?,
                             rule: @Sendable (LibraryPicture) -> LibraryRule?) async -> Forecast {
        let plan = LibraryPlan(scan, unchanged: unchanged, rule: rule)
        return Forecast(plan: plan, seconds: rates?.seconds(for: plan.items), bytes: rates?.bytes(for: plan.items))
    }

    /// Improves a few of the library's pictures aside, to tell how long the whole takes.
    private func measureIfNeeded() {
        let items = forecast.plan.items, usesModel = items.contains { $0.squares > 0 }
        guard let scan, !items.isEmpty, !isMeasuring, activeRun?.isWorking != true, rates == nil || (usesModel && !measuredModel) else { return }
        isMeasuring = true
        measuring = Task {
            defer { isMeasuring = false }
            let samples = RunRates.samples(of: items)
            let aside = FileManager.default.temporaryDirectory.appending(path: "Burnish-\(UUID().uuidString)", directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: aside) }
            let runner = LibraryRunner(info: RunInfo(root: scan.root, output: aside, quality: 0.9, skipped: [:])) { [engine] in try await engine.improver(for: $0, kind: $1) }
            // The first picture also pays for loading the model.
            if let first = samples.last { _ = try? await runner.improve(first) }
            var measured: [(item: RunItem, seconds: Double, bytes: Int64)] = []
            for sample in samples {
                guard !Task.isCancelled else { return }
                if case .improved(let result)? = try? await runner.improve(sample) {
                    // Auto counts as Clean in a forecast, so it is measured as what it really did.
                    let did = RunItem(picture: sample.picture, method: result.method, size: result.size)
                    measured.append((did, result.seconds, result.bytes))
                }
            }
            guard !Task.isCancelled, let found = RunRates(measured) else { return }
            rates = found
            measuredModel = usesModel
            save()
            updateForecast()
        }
    }

    // MARK: Runs

    /// The run on the Library page, until the person is done with it.
    var activeRun: LibraryRun? { runs.last { !$0.info.isClosed } }
    var isWorking: Bool { runs.contains { $0.isWorking } }

    var canStart: Bool { !forecast.plan.items.isEmpty && !isPlanning && activeRun == nil && filesFound == nil }

    @discardableResult
    func start(quality: Double) -> LibraryRun? {
        guard canStart, let scan else { return nil }
        measuring?.cancel()
        let created = Date.now
        let stamp = created.formatted(Date.VerbatimFormatStyle(format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
                                                               timeZone: .current, calendar: .current))
        let output = resultsFolder.appending(path: "\(scan.root.lastPathComponent) \(stamp)", directoryHint: .isDirectory)
        let info = RunInfo(created: created, root: scan.root, output: output, quality: quality, skipped: forecast.plan.skipped)
        let folder = RunFolder(runsFolder.appending(path: info.id.uuidString, directoryHint: .isDirectory))
        do {
            try FileManager.default.createDirectory(at: info.results, withIntermediateDirectories: true)
            try folder.create(info, items: forecast.plan.items)
        } catch {
            message = String(localized: "Burnish can’t write in “\(resultsFolder.lastPathComponent)”. Choose another folder for the results.")
            log.post(.error, "Couldn't start a run", source: "Library", detail: "\(error)")
            return nil
        }
        let run = LibraryRun(folder: folder, record: RunRecord(info: info, items: forecast.plan.items), engine: engine, log: log)
        runs.append(run)
        resume(run)
        return run
    }

    func resume(_ run: LibraryRun) {
        if !Store.isOverridden { Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) } }
        run.start(rates: rates)
    }

    /// Back to the choices, with the library read again.
    func finish(_ run: LibraryRun) {
        guard !run.isWorking else { return }
        run.close()
        review = nil
        readAgain()
    }

    func openReview(_ run: LibraryRun, filter: Review.Filter = .all) { review = Review(run, filter: filter) }
    func closeReview() { review = nil }

    // MARK: Results folder

    func chooseResultsFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = resultsFolder
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let root, url.standardizedFileURL.path == root.path || url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") {
            message = String(localized: "Choose a folder outside the library, or the results would be read as new pictures.")
        } else {
            resultsFolder = url
        }
    }
}

/// Going through the results of a run.
@Observable
final class Review {
    enum Filter: String, CaseIterable, Identifiable {
        case all, kept, rejected, failed
        var id: String { rawValue }
    }

    let run: LibraryRun
    let viewer = ViewerState()
    var isAskingToPlace = false
    var filter: Filter { didSet { if filter != oldValue { refresh(); selected = order.first } } }
    /// The pictures shown, those that changed most first.
    private(set) var order: [Int] = []
    var selected: Int? { didSet { if selected != oldValue { viewer.reset() } } }

    init(_ run: LibraryRun, filter: Filter = .all) {
        self.run = run
        self.filter = filter
        refresh()
        selected = order.first
    }

    func count(_ filter: Filter) -> Int {
        switch filter {
        case .all: run.counts.improved
        case .kept: run.counts.kept
        case .rejected: run.counts.rejected
        case .failed: run.counts.failed
        }
    }

    /// Sorted once: a picture doesn't move or vanish under the pointer when it is rejected.
    func refresh() {
        order = run.states.indices.filter { index in
            let state = run.states[index]
            return switch filter {
            case .all: state.status == .improved
            case .kept: state.status == .improved && !state.isRejected
            case .rejected: state.status == .improved && state.isRejected
            case .failed: if case .failed = state.status { true } else { false }
            }
        }
        .sorted { (run.states[$0].result?.change ?? 0, $1) > (run.states[$1].result?.change ?? 0, $0) }
        if let selected, !order.contains(selected) { self.selected = order.first }
    }

    func select(offset: Int) {
        guard let selected, let place = order.firstIndex(of: selected), order.indices.contains(place + offset) else { return }
        self.selected = order[place + offset]
    }

    /// Rejects the picture, or keeps it again, and goes to the next one.
    func toggleRejected() {
        guard let selected, !run.isMoving, !run.states[selected].isPlaced else { return }
        let reject = !run.states[selected].isRejected
        run.setRejected(selected, reject)
        if reject { select(offset: 1) }
    }

    /// The other method: Clean for what kept its pixels, Keep Pixels for what was cleaned.
    func redoWithOther() {
        guard let selected else { return }
        let state = run.states[selected], used = state.result?.method ?? run.items[selected].method
        redo(used == .keepPixels ? .clean : .keepPixels, run.items[selected].size)
    }

    func redo(_ method: ImproveMethod, _ size: SizeChoice) {
        guard let selected else { return }
        // Pixels can only be kept in a larger picture.
        run.redo(selected, method: method, size: method == .keepPixels && size == .same ? .double : size)
    }
}

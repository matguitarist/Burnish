import BurnishKit
import SwiftUI

/// The library: what to improve and how, then the run, then its review.
struct LibraryPage: View {
    @Environment(AppModel.self) private var model
    @State private var isTargeted = false

    var body: some View {
        let library = model.library
        Group {
            if let review = library.review {
                ReviewPage(review: review)
            } else if let run = library.activeRun {
                RunPage(run: run).navigationTitle(run.name)
            } else if let scan = library.scan {
                LibrarySetup(scan: scan).navigationTitle(scan.root.lastPathComponent)
            } else if let found = library.filesFound {
                reading(found).navigationTitle(library.root?.lastPathComponent ?? String(localized: "Library"))
            } else {
                empty.navigationTitle("Library")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let message = library.message {
                BannerView(text: message) { library.message = nil }.padding([.horizontal, .top], Space.margin)
            }
        }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Palette.accent, lineWidth: 2)
                    .padding(Space.sm)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard library.activeRun == nil, library.review == nil, let folder = urls.first(where: \.isDirectory) else { return false }
            library.open(folder)
            return true
        } isTargeted: { isTargeted = $0 && library.activeRun == nil && library.review == nil }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No Library", systemImage: "square.stack.3d.up")
        } description: {
            Text("Choose a folder of pictures, or the media folder of ES-DE. Burnish shows what it can improve before it changes anything.")
        } actions: {
            Button("Choose Folder…") { model.library.chooseFolder() }
        }
    }

    private func reading(_ found: Int) -> some View {
        VStack(spacing: Space.md) {
            ProgressView()
            Text("Reading the folder…")
            Text("\(found) files").foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension URL {
    var isDirectory: Bool { (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
}

/// What the folder holds, and what each media type gets.
private struct LibrarySetup: View {
    @Environment(AppModel.self) private var model
    let scan: LibraryScan
    private var library: LibraryModel { model.library }

    var body: some View {
        @Bindable var library = model.library
        Form {
            Section("Folder") {
                LabeledContent {
                    Button("Change…") { library.chooseFolder() }
                } label: {
                    Text(scan.root.lastPathComponent)
                    Text(scan.root.path).truncationMode(.middle).lineLimit(1).help(scan.root.path)
                }
                LabeledContent("Pictures", value: scan.pictures.count.formatted())
                LabeledContent("Smaller than 1920 × 1080", value: library.smallCount.formatted())
                LabeledContent("Formats", value: formats)
            }
            Section {
                RuleTitles()
                ForEach(MediaTypes.sorted(library.typeCounts.keys), id: \.self) { RuleRow(type: $0) }
            } header: {
                Text(scan.isESDE ? "Media Types" : "Pictures")
            } footer: {
                Text("“2× if small” makes pictures under 1920 × 1080 twice as large, and cleans the others at their own size.")
                    .foregroundStyle(.secondary).font(.callout)
            }
            if scan.isESDE {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 176), alignment: .leading)], alignment: .leading, spacing: Space.sm) {
                        ForEach(systems, id: \.folder) { system in
                            Toggle(isOn: library.includesSystem(system.folder)) {
                                HStack(spacing: Space.xs) {
                                    Text(system.name).lineLimit(1)
                                    Text(system.count, format: .number).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                            .toggleStyle(.checkbox)
                            .help(system.folder)
                        }
                    }
                } header: {
                    HStack {
                        Text("Systems")
                        Spacer()
                        Button("All") { library.leftOutSystems = [] }.disabled(library.leftOutSystems.isEmpty)
                        Button("None") { library.leftOutSystems = Set(library.systemCounts.keys) }
                            .disabled(library.leftOutSystems.count == library.systemCounts.count)
                    }
                    .buttonStyle(.borderless)
                }
            }
            Section("Results") {
                LabeledContent {
                    Button("Change…") { library.chooseResultsFolder() }
                } label: {
                    Text(library.resultsFolder.lastPathComponent)
                    Text(library.resultsFolder.path).truncationMode(.middle).lineLimit(1).help(library.resultsFolder.path)
                }
                Toggle(isOn: $library.skipsUnchanged) {
                    Text("Only new or changed pictures")
                    Text("Leaves out what an earlier run already improved.")
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom, spacing: 0) { StartBar() }
        .toolbar {
            ToolbarItem {
                Button("Read Again", systemImage: "arrow.clockwise") { library.readAgain() }
                    .help("Read the folder again")
                    .disabled(library.filesFound != nil)
            }
        }
    }

    private var formats: String {
        library.formatCounts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { "\($0.key) \($0.value.formatted())" }.joined(separator: ", ")
    }

    private var systems: [(folder: String, name: String, count: Int)] {
        library.systemCounts.map { ($0.key, SystemNames.name(for: $0.key), $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// The widths of the three menus of a media type, shared with their titles.
private enum RuleColumn {
    static let method: CGFloat = 140, size: CGFloat = 128, limit: CGFloat = 104
}

private struct RuleTitles: View {
    var body: some View {
        HStack(spacing: Space.md) {
            Spacer()
            Text("Method").frame(width: RuleColumn.method, alignment: .trailing)
            Text("Size").frame(width: RuleColumn.size, alignment: .trailing)
            Text("Longest side").frame(width: RuleColumn.limit, alignment: .trailing)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

/// One media type: in or out, its method, size and limit.
private struct RuleRow: View {
    @Environment(AppModel.self) private var model
    let type: String

    var body: some View {
        let library = model.library, isIn = library.includesType(type)
        HStack(spacing: Space.md) {
            Toggle(isOn: isIn) {
                HStack(spacing: Space.xs) {
                    Text(MediaTypes.title(for: type)).lineLimit(1)
                    Text(library.typeCounts[type] ?? 0, format: .number).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                Picker("Method", selection: library.binding(type, \.method)) { ForEach(ImproveMethod.forLibrary) { Text($0.title).tag($0) } }
                    .frame(width: RuleColumn.method, alignment: .trailing)
                Picker("Size", selection: library.binding(type, \.size)) { ForEach(LibrarySize.allCases) { Text($0.title).tag($0) } }
                    .frame(width: RuleColumn.size, alignment: .trailing)
                Picker("Skip larger pictures", selection: library.binding(type, \.limit)) { ForEach(LibraryLimit.allCases) { Text($0.title).tag($0) } }
                    .frame(width: RuleColumn.limit, alignment: .trailing)
                    .help("Pictures with a longer side than this are left as they are")
            }
            .labelsHidden()
            .disabled(!isIn.wrappedValue)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(MediaTypes.title(for: type))
    }
}

/// How much there is to do, how long it takes, and Start.
private struct StartBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let library = model.library, plan = library.forecast.plan
        HStack(spacing: Space.lg) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title(plan)).font(.headline).monospacedDigit()
                Text(details).foregroundStyle(.secondary).font(.callout).monospacedDigit().lineLimit(2)
            }
            Spacer(minLength: 0)
            if library.isMeasuring || library.isPlanning { ProgressView().controlSize(.small) }
            Button("Start") { library.start(quality: model.quality) }
                .mainAction(isEnabled: library.canStart)
                .controlSize(.large)
                .help("Improve these pictures into the results folder (⌘Return)")
        }
        .padding(.horizontal, Space.margin)
        .padding(.vertical, Space.md)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func title(_ plan: LibraryPlan) -> String {
        guard plan.items.isEmpty else { return Wording.pictures(plan.items.count) }
        return (plan.skipped[.unchanged] ?? 0) > 0 ? String(localized: "Everything is already improved") : String(localized: "Nothing to improve")
    }

    private var details: String {
        let library = model.library, forecast = library.forecast
        var parts: [String] = []
        if !forecast.plan.items.isEmpty {
            if let seconds = forecast.seconds, let bytes = forecast.bytes {
                parts.append(String(localized: "\(Wording.about(seconds)), up to \(bytes.bytesText) on the disk"))
            } else {
                parts.append(String(localized: "Timing a few pictures…"))
            }
        }
        parts += SkipReason.allCases.compactMap { reason in forecast.plan.skipped[reason].map { Wording.skipped($0, reason) } }
        return parts.joined(separator: " · ")
    }
}

/// Sentences with numbers and times, shared by the Library and Activity pages.
enum Wording {
    static func pictures(_ count: Int) -> String {
        count == 1 ? String(localized: "1 picture") : String(localized: "\(count.formatted()) pictures")
    }

    /// "About 2 days".
    static func about(_ seconds: Double) -> String {
        guard seconds >= 60 else { return String(localized: "Less than a minute") }
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds >= 86_400 ? [.days, .hours] : [.hours, .minutes]
        let time = Duration.seconds(seconds).formatted(.units(allowed: units, width: .wide, maximumUnitCount: seconds >= 36_000 && seconds < 86_400 ? 1 : 2))
        return String(localized: "About \(time)")
    }

    /// "9 of 17 pictures · about 2 days left".
    static func left(_ seconds: Double) -> String {
        let time = about(seconds)
        return String(localized: "\(time.prefix(1).lowercased() + time.dropFirst()) left", comment: "Time left")
    }

    static func skipped(_ count: Int, _ reason: SkipReason) -> String {
        let count = count.formatted()
        return switch reason {
        case .tooLarge: String(localized: "\(count) too large")
        case .alreadySharp: String(localized: "\(count) already sharp")
        case .cannotWrite: String(localized: "\(count) in formats Burnish can’t write")
        case .unchanged: String(localized: "\(count) already improved")
        }
    }
}

extension LibrarySize {
    var title: String {
        switch self {
        case .automatic: String(localized: "2× if small", comment: "Size: twice as large for small pictures, the same for others")
        case .same: SizeChoice.same.title
        case .double: SizeChoice.double.title
        case .quadruple: SizeChoice.quadruple.title
        }
    }
}

extension LibraryLimit {
    var title: String {
        self == .none ? String(localized: "No limit", comment: "Pictures of any size are improved")
            : "\(rawValue.formatted(.number.grouping(.never))) px"
    }
}

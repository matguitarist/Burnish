import BurnishKit
import PictureKitUI
import SwiftUI

/// Flipping through a run's results, before and after, to reject the bad ones.
struct ReviewPage: View {
    @Environment(AppModel.self) private var model
    @Bindable var review: Review
    private var run: LibraryRun { review.run }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $review.filter) {
                ForEach(Review.Filter.allCases) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .monospacedDigit()
            .fixedSize()
            .padding(.vertical, Space.md)
            Divider()
            if let index = review.selected {
                ReviewViewer(review: review, index: index).id(ViewerID(index: index, state: run.states[index]))
                Divider()
                ReviewStrip(review: review)
            } else {
                ContentUnavailableView(emptyTitle, systemImage: "photo.stack")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let message = run.message {
                BannerView(text: message) { run.message = nil }.padding([.horizontal, .top], Space.margin)
            }
        }
        .navigationTitle(run.name)
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .alert(question, isPresented: $review.isAskingToPlace) {
            Button("Put in Place") { run.placeAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The results take the place of the originals in “\(run.name)”. The originals are saved first, and you can put them back from Activity.")
        }
    }

    /// The view is made again when the picture's files change.
    private struct ViewerID: Hashable { let index: Int; let result: RunResult?; let isPlaced: Bool
        init(index: Int, state: RunItemState) { self.index = index; result = state.result; isPlaced = state.isPlaced }
    }

    private var question: String {
        run.readyToPlace.count == 1 ? String(localized: "Put 1 Picture in Place?") : String(localized: "Put \(run.readyToPlace.count.formatted()) Pictures in Place?")
    }

    private var emptyTitle: String {
        switch review.filter {
        case .all, .kept: String(localized: "No Results")
        case .rejected: String(localized: "Nothing Rejected")
        case .failed: String(localized: "Nothing Failed")
        }
    }

    private var subtitle: String {
        switch run.activity {
        case .placing(let done, let count): return String(localized: "Putting in place: \(done.formatted()) of \(count.formatted())")
        case .puttingBack(let done, let count): return String(localized: "Putting back: \(done.formatted()) of \(count.formatted())")
        default: break
        }
        guard let index = review.selected else { return "" }
        let item = run.items[index], picture = item.picture
        guard let system = picture.system, let type = picture.mediaType else { return picture.fileName }
        return "\(SystemNames.name(for: system)) · \(MediaTypes.title(for: type)) · \(picture.fileName)"
    }

    private func title(_ filter: Review.Filter) -> String {
        let count = review.count(filter).formatted()
        return switch filter {
        case .all: String(localized: "All \(count)", comment: "Which results are shown, and how many")
        case .kept: String(localized: "Kept \(count)", comment: "Which results are shown, and how many")
        case .rejected: String(localized: "Rejected \(count)", comment: "Which results are shown, and how many")
        case .failed: String(localized: "Failed \(count)", comment: "Which results are shown, and how many")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button("Back", systemImage: "chevron.left") { model.library.closeReview() }
                .help("Back to the run")
        }
        ToolbarItemGroup {
            let state = review.selected.map { run.states[$0] }
            Button(state?.isRejected == true ? "Keep" : "Reject", systemImage: state?.isRejected == true ? "arrow.uturn.backward" : "xmark") {
                review.toggleRejected()
            }
            .help(state?.isRejected == true ? "Keep this result after all (X)" : "Leave the original in the library (X)")
            .disabled(state?.status != .improved || state?.isPlaced == true)
            Menu("Do Again", systemImage: "arrow.clockwise") { RedoItems(review: review) }
                .help("Do this picture again with another method or size (R)")
                .disabled(state == nil || state?.isPlaced == true)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button { review.isAskingToPlace = true } label: {
                Label("Put in Place…", systemImage: "tray.and.arrow.down").labelStyle(.titleAndIcon)
            }
            .mainAction(isEnabled: canPlace)
            .help("Put the kept results in the library, and save the originals")
        }
    }

    private var canPlace: Bool { !run.isWorking && run.redoing.isEmpty && !run.readyToPlace.isEmpty }
}

/// The methods and sizes a picture can be done again with.
struct RedoItems: View {
    let review: Review

    var body: some View {
        ForEach([ImproveMethod.clean, .keepPixels]) { method in
            Section(method.title) {
                ForEach(SizeChoice.allCases.filter { method == .clean || $0 != .same }) { size in
                    Button("\(method.title), \(size.title)") { review.redo(method, size) }
                }
            }
        }
    }
}

private struct ReviewViewer: View {
    let review: Review
    let index: Int
    @State private var before: CGImage?
    @State private var after: CGImage?
    @State private var isLoaded = false

    var body: some View {
        let run = review.run, picture = run.items[index].picture, state = run.states[index]
        ZStack {
            if let before {
                CompareStage(before: before, after: after, size: CGSize(width: picture.width, height: picture.height),
                             isPixelArt: state.result?.method == .keepPixels, viewer: review.viewer)
                    .opacity(state.isRejected ? 0.5 : 1)
            } else if isLoaded {
                ContentUnavailableView("Can’t Show This Picture", systemImage: "photo.badge.exclamationmark",
                                       description: Text("It may have been moved or changed."))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { status(run, state).padding(Space.margin) }
        .task {
            before = await PictureWork.display(.file(run.original(index)))
            if state.result != nil { after = await PictureWork.display(.file(run.result(index))) }
            isLoaded = true
        }
    }

    @ViewBuilder private func status(_ run: LibraryRun, _ state: RunItemState) -> some View {
        if run.redoing.contains(index) {
            HStack(spacing: Space.sm) { ProgressView().controlSize(.small); Text("Doing it again…") }.modifier(Pill())
        } else if case .failed(let failure) = state.status {
            HStack(spacing: Space.md) {
                Text(LibraryRun.explanation(failure, name: run.items[index].picture.fileName))
                Button("Try Again") { run.retry(index) }.buttonStyle(.borderless)
            }
            .modifier(Pill())
        } else if state.isRejected {
            Label("Rejected", systemImage: "xmark").modifier(Pill())
        } else if state.isPlaced {
            HStack(spacing: Space.md) {
                Label("In place", systemImage: "tray.and.arrow.down")
                if state.hasBackup {
                    Button("Put Original Back") { run.putBack(index) }.buttonStyle(.borderless).disabled(run.isWorking)
                        .help("Put this original back in the library, and reject the result")
                }
            }
            .modifier(Pill())
        }
    }
}

/// The results, small, those that changed most first.
private struct ReviewStrip: View {
    let review: Review
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.sm) {
                    ForEach(review.order, id: \.self) { index in
                        thumbnail(index)
                            .onTapGesture { review.selected = index; isFocused = true }
                            .id(index)
                    }
                }
                .padding(.horizontal, Space.margin)
                .padding(.vertical, Space.md)
            }
            .frame(height: PictureStrip.side + 2 * Space.md)
            .onChange(of: review.selected) { if let index = review.selected { proxy.scrollTo(index) } }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(.leftArrow) { review.select(offset: -1); return .handled }
        .onKeyPress(.rightArrow) { review.select(offset: 1); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Results")
    }

    private func thumbnail(_ index: Int) -> some View {
        let run = review.run, state = run.states[index], picture = run.items[index].picture, isSelected = index == review.selected
        return AsyncPicture(.file(state.result == nil ? run.original(index) : run.result(index)), contentMode: .fit) { Rectangle().fill(.quaternary) }
            .opacity(state.isRejected ? 0.4 : 1)
            .padding(Space.xs)
            .frame(width: PictureStrip.side, height: PictureStrip.side)
            .clipShape(.rect(cornerRadius: Radius.control, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(isSelected ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.separator), lineWidth: isSelected ? 3 : 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if let symbol = badge(state) {
                    Image(systemName: symbol).font(.caption2.weight(.semibold)).padding(Space.xs).background(.regularMaterial, in: .circle).padding(Space.xs)
                }
            }
            .contentShape(.rect)
            .help(picture.path)
            .accessibilityElement()
            .accessibilityLabel(picture.fileName)
            .accessibilityValue(value(state))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func badge(_ state: RunItemState) -> String? {
        if case .failed = state.status { return "exclamationmark.triangle.fill" }
        if state.isRejected { return "xmark" }
        return state.isPlaced ? "tray.and.arrow.down.fill" : nil
    }

    private func value(_ state: RunItemState) -> String {
        if case .failed = state.status { return String(localized: "Failed") }
        if state.isRejected { return String(localized: "Rejected") }
        return state.isPlaced ? String(localized: "In place") : String(localized: "Kept")
    }
}

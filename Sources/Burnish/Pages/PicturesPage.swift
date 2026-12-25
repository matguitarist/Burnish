import AppKit
import BurnishKit
import PictureKitUI
import SwiftUI
import UniformTypeIdentifiers

/// The pictures that are open: a large view, a strip of thumbnails, and an inspector for the method.
struct PicturesPage: View {
    @Environment(AppModel.self) private var model
    @State private var isTargeted = false

    var body: some View {
        @Bindable var model = model
        content
            .navigationTitle(model.selected?.name ?? String(localized: "Pictures"))
            .navigationSubtitle(subtitle)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let banner = model.banner {
                    BannerView(text: banner) { model.banner = nil }
                        .padding([.horizontal, .top], Space.margin)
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
            .onDrop(of: [.fileURL, .image], isTargeted: $isTargeted) { providers in
                Task { await model.open(dropped: providers) }
                return true
            }
            .inspector(isPresented: Binding(get: { model.showsInspector && model.selected != nil }, set: { model.showsInspector = $0 })) {
                if let picture = model.selected {
                    PictureInspector(picture: picture).inspectorColumnWidth(min: 300, ideal: 300, max: 360)
                }
            }
            .toolbar { toolbar }
    }

    @ViewBuilder private var content: some View {
        if let picture = model.selected {
            VStack(spacing: 0) {
                PictureViewer(picture: picture).id(picture.id)
                Divider()
                PictureStrip()
            }
        } else {
            ContentUnavailableView {
                Label("No Pictures", systemImage: "photo.on.rectangle.angled")
            } description: {
                Text("Drop pictures here, paste one, or open a file. Burnish cleans them up and makes them larger.")
            } actions: {
                Button("Open…") { model.openWithPanel() }
            }
        }
    }

    private var subtitle: String {
        guard let picture = model.selected else { return "" }
        return "\(picture.width.formatted(.number.grouping(.never))) × \(picture.height.formatted(.number.grouping(.never)))"
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button("Open…", systemImage: "plus") { model.openWithPanel() }
                .help("Open pictures (⌘O)")
            Button("Save a Copy", systemImage: "square.and.arrow.down") {
                if let picture = model.selected { Task { await model.saveCopy(picture) } }
            }
            .help("Save the result beside the original (⌘S)")
            .disabled(model.selected?.hasUnsavedResult != true)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button { if let picture = model.selected { model.improve([picture]) } } label: {
                Label("Improve", systemImage: "wand.and.sparkles").labelStyle(.titleAndIcon)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(model.selected?.canImprove == true ? Palette.onAccent : Color.secondary)
            .help("Improve this picture (⌘Return)")
            .disabled(model.selected?.canImprove != true)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button("Inspector", systemImage: "sidebar.trailing") { model.showsInspector.toggle() }
                .help("Show or hide the method and size (⌃⌘I)")
                .disabled(model.selected == nil)
        }
    }
}

extension AppModel {
    /// Files dropped from the Finder, or a picture dropped from another app.
    func open(dropped providers: [NSItemProvider]) async {
        var urls: [URL] = []
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
               let data = await provider.data(for: .fileURL), let url = URL(dataRepresentation: data, relativeTo: nil) {
                urls.append(url.standardizedFileURL)
            } else if let id = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }),
                      let type = UTType(id), let data = await provider.data(for: type) {
                openPasted(data)
            }
        }
        if !urls.isEmpty { await open(urls) }
    }
}

private extension NSItemProvider {
    func data(for type: UTType) async -> Data? {
        await withCheckedContinuation { done in
            _ = loadDataRepresentation(for: type) { @Sendable data, _ in done.resume(returning: data) }
        }
    }
}

struct BannerView: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Close this message")
        }
        .padding(Space.md)
        .cardBackground(Radius.banner)
    }
}

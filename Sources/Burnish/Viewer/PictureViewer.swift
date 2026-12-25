import BurnishKit
import SwiftUI

/// The large view of one picture, with its progress and what went wrong over it.
struct PictureViewer: View {
    @Environment(AppModel.self) private var model
    let picture: OpenPicture
    @State private var before: CGImage?
    @State private var after: CGImage?
    @State private var isUnreadable = false

    var body: some View {
        ZStack {
            if let before {
                CompareView(before: before, after: after, size: CGSize(width: picture.width, height: picture.height),
                            isPixelArt: (picture.result?.method ?? picture.effectiveMethod) == .keepPixels, state: model.viewer, export: export)
            } else if isUnreadable {
                ContentUnavailableView("Can’t Show This Picture", systemImage: "photo.badge.exclamationmark",
                                       description: Text("It may have been moved or changed."))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { if after != nil { labels } }
        .overlay(alignment: .bottom) { status.padding(Space.margin) }
        // The progress takes the zoom's place, so they never meet in a small window.
        .overlay(alignment: .bottomTrailing) { if before != nil, !picture.isWorking { zoom.padding(Space.margin) } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if case .failed(let message) = picture.state {
                BannerView(text: message) { picture.state = .ready }
                    .padding([.horizontal, .bottom], Space.margin)
            }
        }
        .task { before = await PictureWork.display(picture.source); isUnreadable = before == nil }
        .task(id: picture.result.map(ObjectIdentifier.init)) {
            guard let result = picture.result else { after = nil; return }
            after = await PictureWork.upright(result)
        }
    }

    private var labels: some View {
        HStack {
            Text("Before").modifier(Pill()).opacity(model.viewer.divider > 0.05 || model.viewer.showsOriginal ? 1 : 0)
            Spacer()
            Text("After").modifier(Pill()).opacity(model.viewer.divider < 0.95 && !model.viewer.showsOriginal ? 1 : 0)
        }
        .padding(Space.margin)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var zoom: some View {
        Button { model.viewer.toggleFit() } label: {
            Text(model.viewer.zoom, format: .percent.precision(.fractionLength(0))).monospacedDigit()
        }
        .buttonStyle(.plain)
        .modifier(Pill())
        .help("Switch between the whole picture and its real size")
    }

    @ViewBuilder private var status: some View {
        switch picture.state {
        case .waiting:
            HStack(spacing: Space.md) {
                Text("Waiting…")
                cancel
            }
            .modifier(Pill())
        case .improving(let progress):
            HStack(spacing: Space.md) {
                if let progress {
                    ProgressView(value: progress).frame(width: 120)
                    Text(picture.effectiveMethod == .clean ? "Cleaning… \(Int(progress * 100))%" : "Enlarging… \(Int(progress * 100))%")
                        .monospacedDigit()
                } else {
                    ProgressView().controlSize(.small)
                    Text("Getting ready…")
                }
                cancel
            }
            .modifier(Pill())
        case .ready, .failed:
            EmptyView()
        }
    }

    private var cancel: some View {
        Button("Cancel") { model.cancel(picture) }
            .buttonStyle(.borderless)
            .keyboardShortcut(.cancelAction)
    }

    private var export: DragExport? {
        guard let result = picture.result else { return nil }
        let type = result.type(for: model.saveFormat), quality = model.quality, original = picture.url
        let name = "\(picture.name) (\(AppModel.suffix)).\(PictureWriter.fileExtension(for: type, original: original))"
        return DragExport(name: name, type: type) { url in
            try PictureWriter.save(result.encode(as: type, quality: quality), to: url, original: original)
        }
    }
}

/// A small floating label over the picture.
private struct Pill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.callout)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .glassEffect(.regular, in: .capsule)
    }
}

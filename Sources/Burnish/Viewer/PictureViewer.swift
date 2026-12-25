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
                // The progress takes the zoom's place, so they never meet in a small window.
                CompareStage(before: before, after: after, size: CGSize(width: picture.width, height: picture.height),
                             isPixelArt: (picture.result?.method ?? picture.effectiveMethod) == .keepPixels, viewer: model.viewer,
                             showsZoom: !picture.isWorking, export: export)
            } else if isUnreadable {
                ContentUnavailableView("Can’t Show This Picture", systemImage: "photo.badge.exclamationmark",
                                       description: Text("It may have been moved or changed."))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { status.padding(Space.margin) }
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
                    Text(title(Int(progress * 100))).monospacedDigit()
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

    private func title(_ percent: Int) -> LocalizedStringKey {
        switch picture.effectiveMethod {
        case .restore: "Restoring… \(percent)%"
        case .keepPixels: "Enlarging… \(percent)%"
        case .clean, .auto: "Cleaning… \(percent)%"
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

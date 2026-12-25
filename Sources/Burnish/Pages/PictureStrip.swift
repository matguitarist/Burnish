import AppKit
import PictureKitUI
import SwiftUI

/// The open pictures, small, under the large one.
struct PictureStrip: View {
    @Environment(AppModel.self) private var model
    @FocusState private var isFocused: Bool
    static let side: CGFloat = 64

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.sm) {
                    ForEach(model.pictures) { picture in
                        Thumbnail(picture: picture, isSelected: picture.id == model.selectedID)
                            .onTapGesture { model.selectedID = picture.id; isFocused = true }
                            .contextMenu { PictureActions(picture: picture) }
                            .id(picture.id)
                    }
                }
                .padding(.horizontal, Space.margin)
                .padding(.vertical, Space.md)
            }
            .scrollIndicators(.automatic)
            .frame(height: Self.side + 2 * Space.md)
            .onChange(of: model.selectedID) { if let id = model.selectedID { proxy.scrollTo(id) } }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(.leftArrow) { model.select(offset: -1); return .handled }
        .onKeyPress(.rightArrow) { model.select(offset: 1); return .handled }
        .onDeleteCommand { if let picture = model.selected { model.remove(picture) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Open pictures")
    }
}

private struct Thumbnail: View {
    let picture: OpenPicture
    let isSelected: Bool

    var body: some View {
        // Wide logos and tall banners show whole; the others fill the square.
        AsyncPicture(picture.thumbnail, contentMode: isLong ? .fit : .fill) {
            Rectangle().fill(.quaternary)
        }
        .padding(isLong ? Space.xs : 0)
        .frame(width: PictureStrip.side, height: PictureStrip.side)
        .clipShape(.rect(cornerRadius: Radius.control, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(isSelected ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.separator), lineWidth: isSelected ? 3 : 1)
        }
        .overlay(alignment: .bottomTrailing) { badge.padding(Space.xs) }
        .contentShape(.rect)
        .help(picture.name)
        .accessibilityElement()
        .accessibilityLabel("\(picture.name), \(picture.width) by \(picture.height) pixels")
        .accessibilityValue(status)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var isLong: Bool { max(picture.width, picture.height) > 2 * min(picture.width, picture.height) }

    private var status: String {
        switch picture.state {
        case .waiting: String(localized: "Waiting")
        case .improving: String(localized: "Improving")
        case .failed: String(localized: "Failed")
        case .ready: picture.result == nil ? "" : picture.savedURL == nil ? String(localized: "Improved") : String(localized: "Saved")
        }
    }

    @ViewBuilder private var badge: some View {
        switch picture.state {
        case .waiting: symbol("clock.fill")
        case .improving: ProgressView().controlSize(.mini).padding(Space.xs).background(.regularMaterial, in: .circle)
        case .failed: symbol("exclamationmark.triangle.fill")
        case .ready: if picture.result != nil { symbol(picture.savedURL == nil ? "wand.and.sparkles" : "checkmark") }
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.caption2.weight(.semibold)).padding(Space.xs).background(.regularMaterial, in: .circle)
    }
}

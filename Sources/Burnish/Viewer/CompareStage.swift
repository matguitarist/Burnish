import BurnishKit
import SwiftUI

/// Before and after, with their labels and the zoom: the same on the Pictures page and in a review.
struct CompareStage: View {
    let before: CGImage
    let after: CGImage?
    let size: CGSize
    let isPixelArt: Bool
    let viewer: ViewerState
    var showsZoom = true
    var export: DragExport?

    var body: some View {
        CompareView(before: before, after: after, size: size, isPixelArt: isPixelArt, state: viewer, export: export)
            .overlay(alignment: .top) { if after != nil { labels } }
            .overlay(alignment: .bottomTrailing) { if showsZoom { zoom.padding(Space.margin) } }
    }

    private var labels: some View {
        HStack {
            Text("Before").modifier(Pill()).opacity(viewer.divider > 0.05 || viewer.showsOriginal ? 1 : 0)
            Spacer()
            Text("After").modifier(Pill()).opacity(viewer.divider < 0.95 && !viewer.showsOriginal ? 1 : 0)
        }
        .padding(Space.margin)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var zoom: some View {
        Button { viewer.toggleFit() } label: {
            Text(viewer.zoom, format: .percent.precision(.fractionLength(0))).monospacedDigit()
        }
        .buttonStyle(.plain)
        .modifier(Pill())
        .help("Switch between the whole picture and its real size")
    }
}

/// A small floating label over the picture.
struct Pill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.callout)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .glassEffect(.regular, in: .capsule)
    }
}

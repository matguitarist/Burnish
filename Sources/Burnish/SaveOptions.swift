import AppKit
import BurnishKit
import SwiftUI
import UniformTypeIdentifiers

/// Format and quality in the Save As panel.
@Observable
final class SaveOptions {
    var format: SaveFormat
    var quality: Double
    private let result: ImprovedPicture

    /// PNG, JPEG and HEIC, without JPEG when it would lose the transparency.
    let formats: [SaveFormat]
    var type: UTType { result.type(for: format) }
    var hasQuality: Bool { type == .jpeg || type == .heic }

    init(format: SaveFormat, quality: Double, result: ImprovedPicture) {
        self.result = result
        self.quality = quality
        let formats = [SaveFormat.png, .jpeg, .heic].filter { !(result.isTransparent && $0 == .jpeg) }
        self.formats = formats
        let type = result.type(for: format)
        self.format = formats.first { result.type(for: $0) == type } ?? .png
    }
}

struct SaveOptionsView: View {
    @Bindable var options: SaveOptions
    let changed: () -> Void

    var body: some View {
        Form {
            Picker("Format", selection: $options.format) {
                ForEach(options.formats) { Text($0.title).tag($0) }
            }
            .fixedSize()
            QualitySlider(quality: $options.quality)
                .disabled(!options.hasQuality)
        }
        .padding(Space.lg)
        .frame(width: 360)
        .onChange(of: options.format) { changed() }
    }

    static func accessory(_ options: SaveOptions, changed: @escaping () -> Void) -> NSView {
        let view = NSHostingView(rootView: SaveOptionsView(options: options, changed: changed))
        view.frame.size = view.fittingSize
        return view
    }
}

struct QualitySlider: View {
    @Binding var quality: Double

    var body: some View {
        LabeledContent("Quality") {
            HStack(spacing: Space.sm) {
                Slider(value: $quality, in: 0.5...1, step: 0.05) { Text("Quality") }
                    .labelsHidden()
                Text(quality, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 40, alignment: .trailing)
            }
        }
    }
}

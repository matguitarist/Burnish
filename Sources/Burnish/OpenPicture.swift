import AppShellKit
import BurnishKit
import CoreGraphics
import Foundation
import PictureKitUI

/// One picture in the Pictures page.
@Observable
final class OpenPicture: Identifiable {
    enum State {
        case ready
        case waiting
        /// Nil until the model is loaded.
        case improving(Double?)
        case failed(String)
    }

    /// Where its bytes are: a file, or what was pasted.
    enum Source: Sendable {
        case file(URL)
        case pasted(Data)

        nonisolated func data() throws -> Data {
            switch self {
            case .file(let url): try Data(contentsOf: url, options: .mappedIfSafe)
            case .pasted(let data): data
            }
        }
    }

    let id = UUID()
    let source: Source
    /// Without the extension.
    let name: String
    let width: Int
    let height: Int
    /// Nil until Burnish has looked at it.
    var kind: PictureKind?
    var method: ImproveMethod = .auto
    var size: SizeChoice
    var state = State.ready
    var result: ImprovedPicture? { didSet { savedURL = nil } }
    private let restore: RestoreSetup
    /// Where the current result was saved.
    var savedURL: URL?

    init(source: Source, name: String, size: PictureSize, defaultSize: SizeChoice, restore: RestoreSetup) {
        self.source = source
        self.restore = restore
        self.name = name
        width = size.width
        height = size.height
        let largest = SizeChoice.largest(width: size.width, height: size.height) ?? .same
        self.size = defaultSize.rawValue > largest.rawValue ? largest : defaultSize
    }

    var url: URL? { if case .file(let url) = source { url } else { nil } }

    var thumbnail: PictureSource {
        switch source {
        case .file(let url): .file(url)
        case .pasted(let data): .data(id: id.uuidString) { data }
        }
    }

    /// What Improve will do: Auto becomes the method of the picture's kind.
    var effectiveMethod: ImproveMethod { method == .auto ? (kind?.method ?? .clean) : method }

    var isWorking: Bool {
        switch state {
        case .waiting, .improving: true
        case .ready, .failed: false
        }
    }

    var hasUnsavedResult: Bool { result != nil && savedURL == nil }

    /// Why Improve would do nothing, or nil when it can run.
    var obstacle: String? {
        if !size.fits(width: width, height: height) {
            let megapixels = (width * size.rawValue * height * size.rawValue + 500_000) / 1_000_000
            guard let largest = SizeChoice.largest(width: width, height: height) else {
                return String(localized: "This picture is too large for Burnish.")
            }
            return String(localized: "The result would be \(megapixels) megapixels. Choose \(largest.title).")
        }
        if effectiveMethod == .restore, !restore.isInstalled { return String(localized: "Restore needs a download first.") }
        if effectiveMethod == .keepPixels, size == .same {
            return String(localized: "Pixel art is already sharp. Choose 2× or 4×.")
        }
        return nil
    }

    /// True when the result on screen is already what Improve would give.
    var isUpToDate: Bool { result.map { $0.method == effectiveMethod && $0.size == size } ?? false }

    var canImprove: Bool { !isWorking && obstacle == nil && !isUpToDate }
}

extension SizeChoice {
    var title: String {
        switch self {
        case .same: String(localized: "Same", comment: "Size: the result is as large as the original")
        case .double: String(localized: "2×")
        case .quadruple: String(localized: "4×")
        }
    }
}

extension ImproveMethod {
    var title: String {
        switch self {
        case .auto: String(localized: "Auto", comment: "Method")
        case .keepPixels: String(localized: "Keep Pixels", comment: "Method")
        case .clean: String(localized: "Clean", comment: "Method")
        case .restore: String(localized: "Restore", comment: "Method")
        }
    }

    var summary: String {
        switch self {
        case .auto: String(localized: "Burnish chooses for each picture.")
        case .keepPixels: String(localized: "Enlarges pixel art and leaves every pixel a sharp square.")
        case .clean: String(localized: "Removes noise and compression marks, and sharpens edges.")
        case .restore: String(localized: "Redraws lost detail in hair, skin and texture. Takes up to a few minutes, and may invent some of it.")
        }
    }
}

extension PictureKind {
    var title: String {
        switch self {
        case .photo: String(localized: "Photo", comment: "Kind of picture")
        case .artwork: String(localized: "Artwork", comment: "Kind of picture")
        case .pixelArt: String(localized: "Pixel Art", comment: "Kind of picture")
        }
    }
}

extension SaveFormat {
    var title: String {
        switch self {
        case .original: String(localized: "Same as Original", comment: "Format of saved copies")
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        }
    }
}

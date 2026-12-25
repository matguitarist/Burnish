import Foundation

/// What a picture is, which decides the method Auto uses.
public enum PictureKind: String, CaseIterable, Codable, Sendable {
    case photo, artwork, pixelArt

    /// The method Auto uses.
    public var method: ImproveMethod { self == .pixelArt ? .keepPixels : .clean }
}

/// The two networks behind Clean: the owner picked each on its own kind of picture in a blind test
/// (docs/research/clean-models.md).
public enum CleanModel: String, CaseIterable, Sendable {
    /// Real-ESRGAN x4plus.
    case photos
    /// Real-ESRGAN x4plus anime 6B: smaller, so faster too.
    case drawings

    /// A kind that isn't known counts as a photo: that model was made for every picture.
    public init(for kind: PictureKind?) {
        self = switch kind {
        case .artwork, .pixelArt: .drawings
        case .photo, nil: .photos
        }
    }

    /// Its name in Models/ and in the app.
    public var resource: String { self == .photos ? "Clean" : "CleanDrawings" }
}

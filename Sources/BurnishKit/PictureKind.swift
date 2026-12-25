import Foundation

/// What a picture is, which decides the method Auto uses.
public enum PictureKind: String, CaseIterable, Codable, Sendable {
    case photo, artwork, pixelArt

    /// The method Auto uses.
    public var method: ImproveMethod { self == .pixelArt ? .keepPixels : .clean }
}

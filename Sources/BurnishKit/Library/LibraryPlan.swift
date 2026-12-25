import Foundation

/// The size a media type gets.
public enum LibrarySize: String, CaseIterable, Codable, Sendable, Identifiable {
    /// 2× for pictures smaller than a full HD screen, the same size for the others.
    case automatic
    case same, double, quadruple

    public var id: String { rawValue }

    public func size(for picture: LibraryPicture) -> SizeChoice {
        switch self {
        case .automatic: picture.isSmall ? .double : .same
        case .same: .same
        case .double: .double
        case .quadruple: .quadruple
        }
    }
}

/// Pictures with a longer side than this are left as they are.
public enum LibraryLimit: Int, CaseIterable, Codable, Sendable, Identifiable {
    case fullHD = 1920, quadHD = 2560, ultraHD = 3840, none = 0

    public var id: Int { rawValue }
    public func allows(_ picture: LibraryPicture) -> Bool { self == .none || max(picture.width, picture.height) <= rawValue }
}

/// What a media type gets.
public struct LibraryRule: Codable, Hashable, Sendable {
    public var method: ImproveMethod
    public var size: LibrarySize
    public var limit: LibraryLimit

    public init(method: ImproveMethod = .auto, size: LibrarySize = .automatic, limit: LibraryLimit = .ultraHD) {
        self.method = method
        self.size = size
        self.limit = limit
    }

    /// Screenshots of games keep their pixels; Burnish chooses for the rest.
    public static func standard(for mediaType: String?) -> LibraryRule {
        LibraryRule(method: mediaType == "screenshots" || mediaType == "titlescreens" ? .keepPixels : .auto)
    }
}

/// Why a picture is left as it is.
public enum SkipReason: String, CaseIterable, Codable, Sendable {
    /// Larger than its rule's limit, or its result would be larger than Burnish can make.
    case tooLarge
    /// Pixel art at the same size.
    case alreadySharp
    /// Burnish can read this format but not write it (WebP, GIF), or the picture moves.
    case cannotWrite
    /// Improved in an earlier run, and the same since.
    case unchanged
}

/// One picture of a run, with what is asked for it.
public struct RunItem: Codable, Hashable, Sendable {
    public let picture: LibraryPicture
    public let method: ImproveMethod
    public let size: SizeChoice

    public init(picture: LibraryPicture, method: ImproveMethod, size: SizeChoice) {
        self.picture = picture
        self.method = method
        self.size = size
    }

    /// Squares the network works on; 0 without it. Auto counts as Clean, the longer of the two.
    public var squares: Int { method == .keepPixels ? 0 : TileRunner.count(width: picture.width, height: picture.height) }
    /// Millions of pixels in the result.
    public var megapixels: Double { Double(picture.width * picture.height * size.rawValue * size.rawValue) / 1_000_000 }
}

/// What a run would do.
public struct LibraryPlan: Sendable, Equatable {
    public private(set) var items: [RunItem] = []
    public private(set) var skipped: [SkipReason: Int] = [:]

    public init() {}

    /// `rule` is asked for each picture; nil leaves it out without counting it. `unchanged` holds the paths already improved.
    public init(_ scan: LibraryScan, unchanged: Set<String> = [], rule: (LibraryPicture) -> LibraryRule?) {
        for picture in scan.pictures {
            guard let rule = rule(picture) else { continue }
            let item = RunItem(picture: picture, method: rule.method, size: rule.size.size(for: picture))
            if let reason = Self.reasonToSkip(item, limit: rule.limit, isUnchanged: unchanged.contains(picture.path)) {
                skipped[reason, default: 0] += 1
            } else {
                items.append(item)
            }
        }
    }

    static let writable: Set<String> = ["PNG", "JPEG", "HEIC", "TIFF", "BMP"]

    static func reasonToSkip(_ item: RunItem, limit: LibraryLimit, isUnchanged: Bool) -> SkipReason? {
        if isUnchanged { return .unchanged }
        if !writable.contains(item.picture.format) { return .cannotWrite }
        if !limit.allows(item.picture) || !item.size.fits(width: item.picture.width, height: item.picture.height) { return .tooLarge }
        if item.method == .keepPixels, item.size == .same { return .alreadySharp }
        return nil
    }
}

/// How fast this Mac is and how large results get, measured on a few pictures of the library.
public struct RunRates: Codable, Sendable, Equatable {
    public var secondsPerSquare: Double
    /// Reading, enlarging and writing, per million pixels of the result.
    public var secondsPerMegapixel: Double
    public var bytesPerMegapixel: Double

    public init(secondsPerSquare: Double, secondsPerMegapixel: Double, bytesPerMegapixel: Double) {
        self.secondsPerSquare = secondsPerSquare
        self.secondsPerMegapixel = secondsPerMegapixel
        self.bytesPerMegapixel = bytesPerMegapixel
    }

    /// Up to three pictures of each sort of work: a small, a middle and a large one.
    public static func samples(of items: [RunItem]) -> [RunItem] {
        [items.filter { $0.squares == 0 }, items.filter { $0.squares > 0 }].flatMap { group -> [RunItem] in
            let sorted = group.sorted { $0.megapixels < $1.megapixels }
            guard sorted.count > 3 else { return sorted }
            return [sorted.count / 6, sorted.count / 2, sorted.count * 5 / 6].map { sorted[$0] }
        }
    }

    /// From measured pictures: what each asked for, how long it took, and the size of its file.
    public init?(_ measured: [(item: RunItem, seconds: Double, bytes: Int64)]) {
        guard !measured.isEmpty else { return nil }
        let plain = measured.filter { $0.item.squares == 0 }, network = measured.filter { $0.item.squares > 0 }
        func sum(_ list: [(item: RunItem, seconds: Double, bytes: Int64)], _ value: (RunItem) -> Double) -> Double { list.reduce(0) { $0 + value($1.item) } }
        // Without a plain picture to measure, a typical value for these Macs.
        secondsPerMegapixel = plain.isEmpty ? 0.05 : plain.reduce(0) { $0 + $1.seconds } / max(sum(plain, \.megapixels), 0.001)
        let rest = network.reduce(0) { $0 + $1.seconds } - (plain.isEmpty ? 0 : sum(network, \.megapixels) * min(secondsPerMegapixel, 0.1))
        secondsPerSquare = network.isEmpty ? 0.12 : max(rest / max(sum(network) { Double($0.squares) }, 1), 0.001)
        bytesPerMegapixel = Double(measured.reduce(0) { $0 + $1.bytes }) / max(sum(measured, \.megapixels), 0.001)
    }

    public func seconds(for item: RunItem) -> Double {
        Double(item.squares) * secondsPerSquare + item.megapixels * secondsPerMegapixel
    }

    public func seconds(for items: [RunItem]) -> Double { items.reduce(0) { $0 + seconds(for: $1) } }

    /// Room for the results, and for the originals kept when they are put in place.
    public func bytes(for items: [RunItem]) -> Int64 {
        items.reduce(0) { $0 + Int64($1.megapixels * bytesPerMegapixel) + $1.picture.bytes }
    }
}

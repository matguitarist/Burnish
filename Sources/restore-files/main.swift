import BurnishRestore
import CoreGraphics
import Foundation
import ImageIO
import MLX
import UniformTypeIdentifiers

// restore-files <model folder> <output folder> <factor> <picture>...
let arguments = CommandLine.arguments.dropFirst()
guard arguments.count >= 4, let factor = Int(arguments[3]) else {
    print("usage: restore-files <model folder> <output folder> <1, 2 or 4> <picture>...")
    exit(2)
}
let output = URL(filePath: arguments[2])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let restorer = Restorer(folder: URL(filePath: arguments[1]))
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func read(_ url: URL) -> RestorePicture? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    var rgba = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let isDrawn = rgba.withUnsafeMutableBytes { bytes in
        guard let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return true
    }
    guard isDrawn else { return nil }
    let rgb = (0..<image.width * image.height * 3).map { rgba[$0 / 3 * 4 + $0 % 3] }
    return RestorePicture(width: image.width, height: image.height, rgb: rgb)
}

func write(_ picture: RestorePicture, to url: URL) -> Bool {
    guard let provider = CGDataProvider(data: Data(picture.rgb) as CFData),
          let image = CGImage(width: picture.width, height: picture.height, bitsPerComponent: 8, bitsPerPixel: 24,
                              bytesPerRow: picture.width * 3, space: sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                              provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
          let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(file, image, nil)
    return CGImageDestinationFinalize(file)
}

for path in arguments.dropFirst(3) {
    let url = URL(filePath: path)
    guard let picture = read(url) else { print("can't read \(path)"); exit(1) }
    Memory.peakMemory = 0
    let clock = ContinuousClock(), start = clock.now
    let result = try await restorer.restore(picture, factor: factor)
    let seconds = (clock.now - start) / .seconds(1)
    guard write(result, to: output.appending(path: url.lastPathComponent)) else { print("can't write \(url.lastPathComponent)"); exit(1) }
    print("\(url.lastPathComponent),\(result.width),\(result.height),\(String(format: "%.1f", seconds)),\(String(format: "%.2f", Double(Memory.peakMemory) / 1e9))")
}

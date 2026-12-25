import CoreML
import Foundation
import Testing
@testable import BurnishKit

/// The real model. tools/convert_model.py compares it with the original weights when it is made.
@Test func theCleanModelLeavesNoSeam() async throws {
    let package = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Models/Clean.mlpackage").standardizedFileURL
    let compiled = try await MLModel.compileModel(at: package)
    defer { try? FileManager.default.removeItem(at: compiled) }
    let improver = Improver(network: try await CleanNetwork(compiled: compiled))
    let gray = try await improver.improve(Bitmap(width: 300, height: 100, color: (128, 128, 128, 255)), method: .clean, size: .double)
    let edge = TileRunner.step * 2
    for y in stride(from: 0, to: 200, by: 5) {
        for x in edge - 40..<edge + 40 { #expect(abs(Int(gray[x, y].0) - Int(gray[x - 1, y].0)) <= 1) }
    }
    let ramp = try await improver.improve(gradient(width: 300, height: 100), method: .clean, size: .double)
    // The model draws small steps of its own on a ramp: where squares meet, none is larger than inside a square.
    func largestStep(_ columns: some Sequence<Int>) -> Int {
        var largest = 0
        for y in 0..<ramp.height { for x in Array(columns) { largest = max(largest, abs(Int(ramp[x, y].0) - Int(ramp[x - 1, y].0))) } }
        return largest
    }
    let inside = largestStep([Array(100..<edge - 40), Array(edge + 40..<580)].joined()), across = largestStep(edge - 40..<edge + 40)
    #expect(across <= inside + 1, "\(across) where squares meet, \(inside) inside one")
}

import CoreML
import Foundation
import Testing
@testable import BurnishKit

/// The real model. tools/convert_model.py compares it with the original weights when it is made.
/// On the processor alone it rounds differently and flat colors get a fine grain, so both are tried: CI's Macs have no Neural Engine.
@Test(arguments: [false, true])
func theCleanModelLeavesNoSeam(processorOnly: Bool) async throws {
    let package = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Models/Clean.mlpackage").standardizedFileURL
    let compiled = try await MLModel.compileModel(at: package)
    defer { try? FileManager.default.removeItem(at: compiled) }
    let improver = Improver(network: try await CleanNetwork(compiled: compiled, units: processorOnly ? .cpuOnly : .cpuAndNeuralEngine))
    let edge = TileRunner.step * 2
    let gray = try await improver.improve(Bitmap(width: 300, height: 100, color: (128, 128, 128, 255)), method: .clean, size: .double)
    let ramp = try await improver.improve(gradient(width: 300, height: 100), method: .clean, size: .double)
    for (name, picture) in [("gray", gray), ("ramp", ramp)] {
        // The model draws small steps of its own: where squares meet, none is larger than inside a square.
        func largestStep(_ columns: some Sequence<Int>) -> Int {
            var largest = 0
            for x in columns { for y in 0..<picture.height { largest = max(largest, abs(Int(picture[x, y].0) - Int(picture[x - 1, y].0))) } }
            return largest
        }
        let inside = largestStep([Array(100..<edge - 40), Array(edge + 40..<580)].joined()), across = largestStep(edge - 40..<edge + 40)
        #expect(across <= inside + 1, "\(name): \(across) where squares meet, \(inside) inside one")
    }
    // A line is a whole column that changes at once.
    func mean(_ x: Int) -> Double { Double((0..<gray.height).reduce(0) { $0 + Int(gray[x, $1].0) }) / Double(gray.height) }
    for x in edge - 40..<edge + 40 { #expect(abs(mean(x) - mean(x - 1)) <= 0.5, "column \(x)") }
}

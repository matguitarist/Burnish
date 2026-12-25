import CoreML
import Foundation
import os

/// What enlarges one square of a picture four times. The app uses the Clean model; tests use simple stand-ins.
public protocol TileNetwork: Sendable {
    /// Red, green and blue planes of `TileRunner.tile` squared, from 0 to 1, to planes four times as wide and high.
    func enlarge(_ planes: [Float]) throws -> [Float]
}

/// One of Clean's models through Core ML, on the Neural Engine when it is free.
public final class CleanNetwork: TileNetwork {
    /// Core ML asks that a model be used from one thread at a time.
    private let model: OSAllocatedUnfairLock<MLModel>

    /// `compiled` is one of the .mlmodelc folders in the app.
    public init(compiled: URL, units: MLComputeUnits = .cpuAndNeuralEngine) async throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        do {
            model = OSAllocatedUnfairLock(uncheckedState: try await MLModel.load(contentsOf: compiled, configuration: configuration))
        } catch {
            throw ImproveError.modelUnavailable
        }
    }

    public func enlarge(_ planes: [Float]) throws -> [Float] {
        let side = TileRunner.tile, large = side * TileRunner.scale
        let input = try MLMultiArray(shape: [1, 3, NSNumber(value: side), NSNumber(value: side)], dataType: .float16)
        input.withUnsafeMutableBufferPointer(ofType: Float16.self) { out, strides in
            for c in 0..<3 {
                for y in 0..<side {
                    let from = (c * side + y) * side, to = c * strides[1] + y * strides[2]
                    for x in 0..<side { out[to + x * strides[3]] = Float16(planes[from + x]) }
                }
            }
        }
        let result = try model.withLockUnchecked { try $0.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input": input])) }
        guard let output = result.featureValue(for: "output")?.multiArrayValue, output.count == 3 * large * large
        else { throw ImproveError.modelUnavailable }
        let strides = output.strides.map(\.intValue)
        return output.withUnsafeBufferPointer(ofType: Float16.self) { source in
            [Float](unsafeUninitializedCapacity: 3 * large * large) { out, count in
                for c in 0..<3 {
                    for y in 0..<large {
                        let from = c * strides[1] + y * strides[2], to = (c * large + y) * large
                        for x in 0..<large { out[to + x] = Float(source[from + x * strides[3]]) }
                    }
                }
                count = 3 * large * large
            }
        }
    }
}

import Foundation
import MLX

public enum RestoreError: Error, Equatable, Sendable {
    /// A file of the model is missing, damaged, or of another model.
    case modelUnavailable(String)
    case unsupportedSize(Int)
}

/// The arrays of a model, asked for by name.
struct Weights {
    private let arrays: [String: MLXArray]
    private let prefix: String

    /// Every safetensors file of a folder.
    init(folder: URL) throws {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "safetensors" }
        guard !files.isEmpty else { throw RestoreError.modelUnavailable(folder.lastPathComponent) }
        var all: [String: MLXArray] = [:]
        for file in files { all.merge(try loadArrays(url: file)) { first, _ in first } }
        arrays = all
        prefix = ""
    }

    private init(arrays: [String: MLXArray], prefix: String) {
        self.arrays = arrays
        self.prefix = prefix
    }

    /// The part of the model under a name.
    func at(_ name: String) -> Weights { Weights(arrays: arrays, prefix: prefix + name + ".") }

    func array(_ name: String) throws -> MLXArray {
        guard let array = arrays[prefix + name] else { throw RestoreError.modelUnavailable(prefix + name) }
        return array
    }

    func optional(_ name: String) -> MLXArray? { arrays[prefix + name] }
}

/// A linear layer, plain or stored in fewer bits.
struct Linear {
    private static let groupSize = 64
    private let weight: MLXArray
    private let bias: MLXArray?
    private let packed: (scales: MLXArray, biases: MLXArray, bits: Int)?

    init(_ weights: Weights) throws {
        bias = weights.optional("bias")
        let stored = try weights.array("weight")
        if let scales = weights.optional("scales") {
            packed = (scales, try weights.array("biases"), stored.dim(-1) * 32 / (scales.dim(-1) * Self.groupSize))
            weight = stored
        } else {
            packed = nil
            weight = stored.T
        }
    }

    func callAsFunction(_ x: MLXArray) -> MLXArray {
        let y = if let packed {
            quantizedMM(x, weight, scales: packed.scales, biases: packed.biases, groupSize: Self.groupSize, bits: packed.bits)
        } else {
            matmul(x, weight)
        }
        return if let bias { y + bias } else { y }
    }
}

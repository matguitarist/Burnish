import Foundation
import MLX

/// Kandinsky ImageSR 2.0's one-step model: from the latent of a damaged picture, what to take away from it.
///
/// Written from the reference in mflux (MIT). Text and time are baked in: 26 strengths, each with its own tables.
struct RestoreTransformer {
    static let strengths: [Float] = [
        0.005, 0.01, 0.015, 0.02, 0.025, 0.035, 0.05, 0.07, 0.086, 0.1, 0.118, 0.134, 0.15,
        0.17, 0.18, 0.1885, 0.207, 0.21, 0.2255, 0.244, 0.27, 0.278, 0.3, 0.312, 0.346, 0.38,
    ]
    private static let blockCount = 50

    private let embed: Linear
    private let blocks: [Block]
    private let lastModulation: Linear
    private let last: Linear
    private let timeTable: MLXArray

    init(_ weights: Weights) throws {
        embed = try Linear(weights.at("visual_embeddings.in_layer"))
        blocks = try (0..<Self.blockCount).map { try Block(weights.at("visual_transformer_blocks.\($0)")) }
        lastModulation = try Linear(weights.at("out_layer.modulation.out_layer"))
        last = try Linear(weights.at("out_layer.out_layer"))
        timeTable = try weights.array("time_embed_table")
    }

    /// `latent` is height x width x 16, both even. `index` is a place in `strengths`. `progress` comes every few blocks,
    /// and may throw to stop.
    func callAsFunction(_ latent: MLXArray, strength index: Int, progress: (Double) throws -> Void) rethrows -> MLXArray {
        let rows = latent.dim(0) / 2, columns = latent.dim(1) / 2
        // Each point the model sees is a square of 2 x 2 latent points.
        let patches = latent.asType(.bfloat16).reshaped(rows, 2, columns, 2, 16).transposed(0, 2, 1, 3, 4).reshaped(1, rows * columns, 64)
        let rotation = Rotation(rows: rows, columns: columns)
        var x = embed(patches)
        for (n, block) in blocks.enumerated() {
            x = block(x, rotation: rotation, strength: index)
            guard n % 5 == 4 else { continue }
            eval(x)
            try progress(Double(n + 1) / Double(blocks.count))
        }

        let modulation = lastModulation(silu(timeTable[index..<index + 1])).split(parts: 2, axis: -1)
        x = (layerNorm(x) * (modulation[1] + 1) + modulation[0]).asType(.bfloat16)
        return last(x).reshaped(rows, columns, 16, 2, 2).transposed(0, 3, 1, 4, 2).reshaped(rows * 2, columns * 2, 16)
    }

    /// Where each point is, as turns of the query and key.
    struct Rotation {
        let cosines: MLXArray, sines: MLXArray

        init(rows: Int, columns: Int) {
            func turns(_ count: Int) -> MLXArray { exp(MLXArray(0..<count).asType(.float32) * Float(-log(10_000.0) / Double(count))) }
            // The first 16 pairs are for time: one picture, so no turn.
            let still = MLXArray.zeros([rows, columns, 16])
            let down = broadcast(MLXArray(0..<rows).asType(.float32).reshaped(rows, 1, 1) * turns(24), to: [rows, columns, 24])
            let across = broadcast(MLXArray(0..<columns).asType(.float32).reshaped(1, columns, 1) * turns(24), to: [rows, columns, 24])
            let angles = concatenated([still, down, across], axis: -1).reshaped(1, rows * columns, 1, 64)
            cosines = cos(angles)
            sines = sin(angles)
        }

        func callAsFunction(_ x: MLXArray) -> MLXArray {
            let pairs = x.asType(.float32).reshaped(x.shape.dropLast() + [64, 2])
            let even = pairs[.ellipsis, 0], odd = pairs[.ellipsis, 1]
            return stacked([even * cosines - odd * sines, even * sines + odd * cosines], axis: -1).reshaped(x.shape).asType(x.dtype)
        }
    }

    struct Block {
        private static let headSize = 128
        private let query: Linear, key: Linear, value: Linear, out: Linear
        private let queryScale: MLXArray, keyScale: MLXArray
        private let widen: Linear, narrow: Linear
        private let modulationTable: MLXArray, textTable: MLXArray

        init(_ weights: Weights) throws {
            let attention = weights.at("self_attention"), forward = weights.at("feed_forward")
            query = try Linear(attention.at("to_query"))
            key = try Linear(attention.at("to_key"))
            value = try Linear(attention.at("to_value"))
            out = try Linear(attention.at("out_layer"))
            queryScale = try attention.array("query_norm.weight").asType(.float32)
            keyScale = try attention.array("key_norm.weight").asType(.float32)
            widen = try Linear(forward.at("in_layer"))
            narrow = try Linear(forward.at("out_layer"))
            modulationTable = try weights.array("visual_modulation_table")
            textTable = try weights.array("xattn_bias_table")
        }

        func callAsFunction(_ input: MLXArray, rotation: Rotation, strength: Int) -> MLXArray {
            let kept = input.dtype
            let m = modulationTable[strength].asType(.float32).split(parts: 6, axis: -1)
            var x = input.asType(.float32)
            // Sums are rounded to the stored type after each step, as in the reference.
            let seen = attend((layerNorm(x) * (m[1] + 1) + m[0]).asType(.bfloat16), rotation: rotation)
            x = (x + m[2] * seen.asType(.float32)).asType(kept).asType(.float32)
            x = (x + textTable[strength]).asType(kept).asType(.float32)
            let thought = narrow(gelu(widen((layerNorm(x) * (m[4] + 1) + m[3]).asType(.bfloat16))))
            return (x + m[5] * thought.asType(.float32)).asType(kept)
        }

        private func attend(_ x: MLXArray, rotation: Rotation) -> MLXArray {
            let count = x.dim(1)
            func heads(_ y: MLXArray) -> MLXArray { y.reshaped(1, count, -1, Self.headSize) }
            func leveled(_ y: MLXArray, _ scale: MLXArray) -> MLXArray {
                MLXFast.rmsNorm(y.asType(.float32), weight: scale, eps: Float.ulpOfOne).asType(y.dtype)
            }
            let q = rotation(leveled(heads(query(x)), queryScale)).transposed(0, 2, 1, 3)
            let k = rotation(leveled(heads(key(x)), keyScale)).transposed(0, 2, 1, 3)
            let v = heads(value(x)).transposed(0, 2, 1, 3)
            let seen = MLXFast.scaledDotProductAttention(queries: q, keys: k, values: v, scale: 1 / Float(Self.headSize).squareRoot(), mask: .none)
            return out(seen.transposed(0, 2, 1, 3).reshaped(1, count, -1))
        }
    }
}

func layerNorm(_ x: MLXArray, eps: Float = 1e-5) -> MLXArray { MLXFast.layerNorm(x.asType(.float32), eps: eps) }
func silu(_ x: MLXArray) -> MLXArray { x * sigmoid(x) }
func gelu(_ x: MLXArray) -> MLXArray { x * (1 + erf(x / Float(2).squareRoot())) / 2 }

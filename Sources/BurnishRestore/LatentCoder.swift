import Foundation
import MLX

/// Turns pictures into latents an eighth of the size, and back: FLUX.1-schnell's autoencoder.
///
/// Pictures and latents are 1 x height x width x channels.
struct LatentCoder {
    private static let scale: Float = 0.3611
    private let encoder: Encoder
    private let decoder: Decoder

    init(_ weights: Weights) throws {
        encoder = try Encoder(weights.at("encoder"))
        decoder = try Decoder(weights.at("decoder"))
    }

    /// Color from 0 to 1.
    func encode(_ picture: MLXArray) -> MLXArray {
        let both = encoder((picture * 2 - 1).asType(.bfloat16))
        return (both[.ellipsis, 0..<16] * Self.scale).asType(.float32)
    }

    func decode(_ latent: MLXArray) -> MLXArray {
        let picture = decoder(latent.asType(.bfloat16) / Self.scale).asType(.float32)
        return (clip(picture, min: -1, max: 1) + 1) * 0.5
    }

    private struct Encoder {
        let first: Convolution, down: [(blocks: [Residual], shrink: Convolution?)], middle: Middle, norm: GroupNorm, last: Convolution

        init(_ weights: Weights) throws {
            first = try Convolution(weights.at("conv_in.conv2d"), padding: 1)
            down = try (0..<4).map { level in
                let part = weights.at("down_blocks.\(level)")
                return (try (0..<2).map { try Residual(part.at("resnets.\($0)")) },
                        level < 3 ? try Convolution(part.at("downsamplers.0.conv"), stride: 2) : nil)
            }
            middle = try Middle(weights.at("mid_block"))
            norm = try GroupNorm(weights.at("conv_norm_out.norm"))
            last = try Convolution(weights.at("conv_out.conv2d"), padding: 1)
        }

        func callAsFunction(_ picture: MLXArray) -> MLXArray {
            var x = first(picture)
            for level in down {
                for block in level.blocks { x = block(x) }
                if let shrink = level.shrink { x = shrink(padded(x, widths: [0, [0, 1], [0, 1], 0])) }
            }
            return last(silu(norm(middle(x))))
        }
    }

    private struct Decoder {
        let first: Convolution, middle: Middle, up: [(blocks: [Residual], grow: Convolution?)], norm: GroupNorm, last: Convolution

        init(_ weights: Weights) throws {
            first = try Convolution(weights.at("conv_in.conv2d"), padding: 1)
            middle = try Middle(weights.at("mid_block"))
            up = try (0..<4).map { level in
                let part = weights.at("up_blocks.\(level)")
                return (try (0..<3).map { try Residual(part.at("resnets.\($0)")) },
                        level < 3 ? try Convolution(part.at("upsamplers.0.conv"), padding: 1) : nil)
            }
            norm = try GroupNorm(weights.at("conv_norm_out.norm"))
            last = try Convolution(weights.at("conv_out.conv2d"), padding: 1)
        }

        func callAsFunction(_ latent: MLXArray) -> MLXArray {
            var x = middle(first(latent))
            for level in up {
                for block in level.blocks { x = block(x) }
                if let grow = level.grow {
                    let (height, width, channels) = (x.dim(1), x.dim(2), x.dim(3))
                    x = broadcast(x.reshaped(1, height, 1, width, 1, channels), to: [1, height, 2, width, 2, channels])
                    x = grow(x.reshaped(1, height * 2, width * 2, channels))
                }
            }
            return last(silu(norm(x).asType(.bfloat16)))
        }
    }

    private struct Middle {
        let before: Residual, after: Residual, norm: GroupNorm, query: Linear, key: Linear, value: Linear, out: Linear

        init(_ weights: Weights) throws {
            before = try Residual(weights.at("resnets.0"))
            after = try Residual(weights.at("resnets.1"))
            let attention = weights.at("attentions.0")
            norm = try GroupNorm(attention.at("group_norm"), eps: 1e-5)
            query = try Linear(attention.at("to_q"))
            key = try Linear(attention.at("to_k"))
            value = try Linear(attention.at("to_v"))
            out = try Linear(attention.at("to_out.0"))
        }

        func callAsFunction(_ input: MLXArray) -> MLXArray {
            let x = before(input), channels = x.dim(3)
            let y = norm(x).asType(.bfloat16)
            func points(_ z: MLXArray) -> MLXArray { z.reshaped(1, 1, -1, channels) }
            let seen = MLXFast.scaledDotProductAttention(queries: points(query(y)), keys: points(key(y)), values: points(value(y)),
                                                         scale: 1 / Float(channels).squareRoot(), mask: .none)
            return after(x + out(seen.reshaped(x.shape)))
        }
    }

    private struct Residual {
        let firstNorm: GroupNorm, first: Convolution, secondNorm: GroupNorm, second: Convolution, shortcut: Convolution?

        init(_ weights: Weights) throws {
            firstNorm = try GroupNorm(weights.at("norm1"))
            first = try Convolution(weights.at("conv1"), padding: 1)
            secondNorm = try GroupNorm(weights.at("norm2"))
            second = try Convolution(weights.at("conv2"), padding: 1)
            shortcut = weights.optional("conv_shortcut.weight") == nil ? nil : try Convolution(weights.at("conv_shortcut"))
        }

        func callAsFunction(_ x: MLXArray) -> MLXArray {
            let y = second(silu(secondNorm(first(silu(firstNorm(x).asType(.bfloat16)))).asType(.bfloat16)))
            return (shortcut?(x) ?? x) + y
        }
    }

    private struct Convolution {
        let weight: MLXArray, bias: MLXArray, stride: Int, padding: Int

        init(_ weights: Weights, stride: Int = 1, padding: Int = 0) throws {
            weight = try weights.array("weight")
            bias = try weights.array("bias")
            self.stride = stride
            self.padding = padding
        }

        func callAsFunction(_ x: MLXArray) -> MLXArray { conv2d(x, weight, stride: .init(stride), padding: .init(padding)) + bias }
    }

    /// 32 groups of channels, each brought to the same level over the whole picture.
    private struct GroupNorm {
        private static let groups = 32
        let weight: MLXArray, bias: MLXArray, eps: Float

        init(_ weights: Weights, eps: Float = 1e-6) throws {
            weight = try weights.array("weight")
            bias = try weights.array("bias")
            self.eps = eps
        }

        func callAsFunction(_ x: MLXArray) -> MLXArray {
            let size = x.dim(3) / Self.groups
            var y = x.asType(.float32).reshaped(1, -1, Self.groups, size).transposed(0, 2, 1, 3).reshaped(1, Self.groups, -1)
            y = layerNorm(y, eps: eps)
            y = y.reshaped(1, Self.groups, -1, size).transposed(0, 2, 1, 3).reshaped(x.shape)
            return weight * y + bias
        }
    }
}

# Restore

Kandinsky ImageSR 2.0 (4B) in Swift with [MLX](https://github.com/ml-explore/mlx-swift), for the Restore method. A package of its own until S-020 connects it to the app, so the app builds without MLX.

- The model (MIT) uses the autoencoder of FLUX.1-schnell (Apache-2.0). Weights: [mflux-community/kandinsky-imagesr-2.0-mflux-q8](https://huggingface.co/mflux-community/kandinsky-imagesr-2.0-mflux-q8), 4.4 GB, never in the repo.
- Written from the Python version in [mflux](https://github.com/mflux-community/mflux) (MIT, [LICENSE-mflux](LICENSE-mflux)). Compared with it in [restore-models.md](../docs/research/restore-models.md).

## Build

MLX's GPU code needs Apple's Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`). Without it, build the old way and put the `mlx.metallib` of the same MLX (0.32.5, from the `mlx-metal` Python package) beside the program:

```zsh
out=~/Library/Developer/Burnish/restore-build
swift build -c release --build-system native --package-path Restore --scratch-path $out
ln -s <folder of mlx-metal>/mlx/lib/mlx.metallib $out/release/mlx.metallib
$out/release/restore-files <model folder> <output folder> 2 picture.png   # name, width, height, seconds, GB
```

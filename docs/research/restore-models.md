# Choosing the Restore model (S-019)

Measured on 2026-12-24, M4 with 16 GB, macOS 27.3. The owner's blind picks are still to come: this page has time, memory and numbers, not the choice.

## The candidates

| | License | Weights used | Size on disk |
| --- | --- | --- | --- |
| [SeedVR2 3B](https://huggingface.co/numz/SeedVR2_comfyUI) | Apache-2.0 | 16-bit file, made 8-bit when loaded | 7.3 GB, about 4.7 GB as 8-bit |
| [Kandinsky ImageSR 2.0](https://huggingface.co/mflux-community/kandinsky-imagesr-2.0-mflux-q8), 4B | MIT | 8-bit | 4.4 GB |
| [Kandinsky ImageSR 2.0 Flash](https://huggingface.co/mflux-community/kandinsky-imagesr-2.0-flash-mflux-q6), 2B, out 2026-12-18 | MIT | 6-bit | 1.9 GB |

The two Kandinsky use the autoencoder of FLUX.1-schnell (Apache-2.0). All ran in [mflux](https://github.com/mflux-community/mflux) (MIT), commit `cc34ca0`, on MLX 0.32.5.

## Time and memory [V]

Seconds for one picture with the model loaded; most memory MLX held, weights included.

| Result | SeedVR2 3B | Kandinsky 4B | Kandinsky Flash | Goal (S-020) |
| --- | --- | --- | --- | --- |
| 768 × 512 | 5.8 s | 24 s | 5.2 s | |
| 1280 × 720 | 14 s | 49 s | 13 s | |
| 1920 × 1080 | 32 s | 139 s | 32 s | |
| 2048 × 1152 | 36 s | 144 s | 36 s | under 60 s |
| Memory | 7.3 GB | 6.5 GB | 4.0 to 4.4 GB | under 8 GB |

- The autoencoder decides the memory. In one 1024 px piece it takes 9.4 GB more than the weights (14 GB in all for the 4B); in 512 px pieces, 2.4 GB. Flash's own model takes 1.2 GB more at 1024 × 1024.
- The 4B always works on whole 1024 px squares, so a small picture costs as much as a large one.
- Flash works on the whole picture at once, with a small window around each point: no squares to join in the model, only in the autoencoder.
- SeedVR2 rounds sizes down to 16 px: pad before, crop after.

## Numbers [V]

| | Clean | SeedVR2 | Kandinsky 4B | Kandinsky Flash |
| --- | --- | --- | --- | --- |
| Color shift, average of 20 (worst) | 0.87% (2.81%) | 0.28% (1.75%) | 0.66% (1.33%) | 0.04% (0.16%) |
| Closeness to the real photo, 5 damaged photos (PSNR) | 24.8 dB | 23.2 dB | 22.1 dB | 22.5 dB |

S-020 allows a color shift of 2%. PSNR rewards smooth pictures, so it says little about which one looks best: that is what the blind picks are for.

## The 20 pictures

Four old photos in the public domain, five photos from the Kodak set (shrunk by half, with noise and JPEG at 35), seven fanart and four box fronts copied from a real library. Results at 1×, 2× or 4×, 512 to 2048 px wide. Kandinsky at creativity 4 and SeedVR2 at softness 0, their defaults.

The owner sees each picture before, then the results of the three models and of Clean, without names and in a new order each time, and picks the best or none.

## Still to do
- [ ] The owner's picks.
- [ ] The winner in Swift with MLX, matching these results.

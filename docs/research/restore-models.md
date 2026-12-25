# Choosing the Restore model (S-019)

Measured on 2026-12-24, M4 with 16 GB, macOS 27.3. The owner's blind picks came on 2026-12-25.

**Choice: Kandinsky ImageSR 2.0, 4B.** It won 15 of the 20 pictures, and it runs from Swift with the same results.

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

## The owner's picks

| Kandinsky 4B | Kandinsky Flash | SeedVR2 3B | Clean | None |
| --- | --- | --- | --- | --- |
| **15** | 3 | 2 | 0 | 0 |

- 4B: the four old photos, three of the five damaged photos, five of the seven fanart, three of the four box fronts.
- Flash: the child's face, the family fanart and the monsters fanart. SeedVR2: the rafting photo and the castle box.
- Only the best was picked for each picture, so this doesn't say how close the second was.

## In Swift [V]

`Sources/BurnishRestore` runs the 4B with mlx-swift 0.33.1 (MLX 0.32.5, the version of the trial). Same 20 pictures, 1024 px squares, 8-bit weights, compared with mflux's results:

| | Swift | mflux |
| --- | --- | --- |
| Closeness between the two | 46.7 dB on average, 40.1 dB at worst | |
| Color difference between the two | 0.01% at worst | |
| 768 × 512 | 25 s | 24 s |
| 2048 × 1152 | 152 s | 144 s |
| Memory | 6.4 GB | 6.5 GB |

Memory is what MLX held. The whole Swift program peaked at 7.7 GB on 05-face-woman (`time -l`), so the 8 GB goal has little room left.

The difference is rounding: mflux with noise of about 0.1% on the latent, less than its own 16-bit rounding, moves 43.5 dB from itself on 05-face-woman; Swift is at 44.0 dB on the same picture.

## Faster: squares cut to fit [V]

mflux refuses any square but 1024 px. Without that check, the 4B works at other sizes:

| Result | 1024 px squares | Cut to fit |
| --- | --- | --- |
| 512 × 768 | 25 s | 13 s (one square of 768) |
| 736 × 832 | 24 s | 18 s (one of 896) |
| 2048 × 1152 | 144 s, six squares | 65 s, two of 1152 |

Four pictures looked at closely: other fine detail (29 to 35 dB between the two), no loss seen, no seam.

## In the app: rectangles cut to fit (S-020) [V]

A picture is cut in as few parts as possible, each up to 1152 px a side, sharing about 128 px with the next. The autoencoder's 512 px pieces share 64 px instead of a quarter. Same 20 pictures:

| Result | 1024 px squares | Rectangles |
| --- | --- | --- |
| 512 × 768 | 25 s | 8 s |
| 1280 × 720 | | 21 s |
| 1920 × 1080 | | 47 s |
| 2048 × 1152 | 152 s | 54 to 57 s |
| Memory held by MLX | 6.4 GB | 6.4 to 6.7 GB |

- The whole program peaks at 7.7 GB on 2048 × 1152, and the app at 7.5 GB in its self-test (a 1280 px result or smaller).
- Colors move by 1.56% at worst. The app brings back what goes past 1%.
- Eight pictures compared side by side with the squares the owner picked from: other fine detail (24 to 41 dB over the 20), no loss seen, no seam.

Measure again with `restore-files <model folder> <output folder> 2 picture.png` (name, width, height, seconds, GB): `swift build -c release --product restore-files`. MLX needs Apple's Metal Toolchain to build (`xcodebuild -downloadComponent MetalToolchain`).

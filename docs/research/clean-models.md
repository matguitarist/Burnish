# Choosing Clean's models (S-031)

Measured on 2026-12-25, M4 with 16 GB, macOS 27.3, with the owner's blind picks of the same day.

**Choice: Real-ESRGAN x4plus stays for photos; Real-ESRGAN x4plus anime 6B is added for drawings.** Auto and Clean both choose by the picture's kind.

## The candidates

| | For | License | Size of the weights |
| --- | --- | --- | --- |
| [Real-ESRGAN x4plus](https://github.com/xinntao/Real-ESRGAN), Clean until now | both | BSD-3-Clause | 64 MB |
| 4xNomosWebPhoto (RealPLKSR) | photos | CC-BY-4.0 | |
| 4xNomos2 (DAT2) | photos | CC-BY-4.0 | |
| [Real-ESRGAN x4plus anime 6B](https://github.com/xinntao/Real-ESRGAN) | drawings | BSD-3-Clause | 18 MB |
| 4xHFA2k | drawings | CC-BY-4.0 | |

Left out because their license (CC-BY-NC-SA) doesn't fit an MIT app: UltraSharp, UltraSharpV2, Remacri, AnimeSharp and IllustrationJaNai.

## The owner's picks [V]

20 pictures, three unlabeled results each: today's Clean and the two candidates for that kind.

| | Today's Clean | Candidate | Candidate |
| --- | --- | --- | --- |
| 8 photos | **6** | NomosWebPhoto 2 (both old gray photos) | Nomos2 DAT2 0 |
| 12 drawings | 4 | **Anime 6B 8** | HFA2k 0 |

All results were shown with the original's large-scale colors given back, because the two PLKSR models fade them and leave lines between squares. Neither chosen model needs that: their colors move by 0.65% (x4plus) and 0.52% (anime 6B) on average.

## In the app [V]

Core ML on the Neural Engine, seconds for one picture with the model loaded:

| Original, result | x4plus | Anime 6B |
| --- | --- | --- |
| 384 × 256, 2× | 0.63 | 0.21 |
| 960 × 540, 2× | 2.4 | 0.79 |
| 1920 × 1080, same size | 7.1 | 2.3 |

- Converted from the original weights: at most 0.16 levels of 255 apart on average on five tiles, single pixels up to 19.
- On the 12 drawings of the test, the app's results are 0.15 to 0.41 levels from the ones the owner picked.
- The app takes 9 MB more.

## Telling photos from drawings

The choice depends on `KindDetector`. On the test's pictures it took the two old gray photos for pixel art, because a gray picture never has more than 256 colors; that is fixed. It names 123 of 129 labeled pictures right, as before.

It still takes 2 of the 8 photos for drawings (the parrots, and the family fanart, a photo with painted effects). They get the drawings model.

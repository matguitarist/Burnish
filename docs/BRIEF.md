# Burnish

Makes small, noisy or badly compressed pictures clean and sharp on this Mac, one at a time or a whole library, and picks the right method for each. For game media first, then photos.

Name decided by the agent (2026-12-24): to burnish is to polish by rubbing. No Mac App Store app has it. Confirmed by the owner the same day.

## Replaces
Topaz Photo for casual use ($199 a year), and Upscayl or HiPixel for batches. It doesn't try to beat Topaz on paid photo work.

## Main jobs
1. **Improve a picture**: drop it, see before and after, save a copy.
2. **Improve a library**: point at an ES-DE media folder or any folder, choose systems and kinds, let it run, review, put the results in place.
3. **Restore a damaged picture**: bring back faces and texture in small or badly compressed photos, with a strength I control.

## Data
- Picture: file, size, kind (photo, artwork, pixel art), has transparency, faces found.
- Method: Auto, Keep Pixels, Clean, Restore; with a size (same, 2×, 4×) and, for Restore, a strength.
- Run: folder, systems and kinds chosen, method per kind, output folder, state of each picture, time taken.
- Model: name, license, download size, version, on disk or not.

## Platforms
Mac only, Apple silicon, macOS 26: Swift 6, SwiftUI, SwiftPM at the root (`new-mac-app`). No Rust: the time goes to the Neural Engine and the GPU, not the language.

## Shape
One sidebar window: Pictures, Library, Activity. Local data, works offline once a model is on disk, no accounts, nothing uploaded. Developer ID, notarized, Sparkle, no sandbox.

## Engines
- **Clean**: Real-ESRGAN x4plus for photos and x4plus anime 6B for drawings, through Core ML on the Neural Engine (BSD-3-Clause), converted again from the original weights and shipped in the app.
- **Keep Pixels**: whole-number enlargement, no model.
- **Restore**: SeedVR2 3B (Apache 2.0) or Kandinsky ImageSR 2.0 (MIT) through MLX Swift; S-019 decides. Downloaded on first use.
- **Video**: VideoToolbox's temporal noise filter, part of macOS.

## System hooks
Vision (faces, kind of picture), Core ML, MLX, VideoToolbox, notifications when a run ends, no sleep during a run, Finder Quick Action, Shortcuts.

## Reference
HiPixel for drop and compare, OpenRestore for trying one area first. Ideas only: both are AGPL, so no code is taken.

## Look
Native, accent amber (decided by the agent). English and French. The picture is the biggest thing on screen.

## Rules
- Originals never change without a confirmation, and can always be put back.
- Restore says that it redraws detail.
- Code: MIT. No GPL or AGPL code, no non-commercial model (SUPIR, CodeFormer, Remacri, UltraSharp).

## Not in version one
- Video upscaling: 1080p runs under 1 frame a second on an M4.
- RAW development and RAW denoise: DxO's ground.
- Editing: crop, color, object removal. Photos does it.

## Accepted gaps
Custom models (Upscayl, HiPixel) and 16× enlargement: asked for by enthusiasts, not needed for the three jobs.

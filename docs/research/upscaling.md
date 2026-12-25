# Upscaling and cleaning pictures on a Mac

Research for Burnish. Done 2026-12-24.
[V] verified in a source or measured on this Mac, [K] from knowledge, [U] unverified, test first.
Question: is a native local app worth building, and what goes in version one?

## Findings

### Measured on this Mac (M4, 16 GB, macOS 27.3) [V]
Tool: `~/Developer/macos/UpscaleBench`. 4× enlargement, except SeedVR2 (sizes given).

| Engine | 640×480 in | 1080p in | Notes |
| --- | --- | --- | --- |
| Real-ESRGAN x4v3 (5 MB), Neural Engine | 0.21 s | 1.08 s | before the correction below |
| Real-ESRGAN x4v3, GPU | 0.41 s | 1.90 s | |
| Real-ESRGAN x4plus (33 MB), Neural Engine | 1.5 s | 7.7 s | best default look |
| Real-ESRGAN x4plus, GPU | 6.4 s | 31.8 s | |
| VideoToolbox super resolution, photo | 0.20 s | 2.8 s | soft, closest to the original; 1920×1920 at most |
| VideoToolbox super resolution, video | 0.23 s | 1.55 s | 1920×1080 at most |
| SeedVR2 3B 8-bit (Draw Things CLI) | 10 to 13 s for 512×768 out | 37 to 42 s for 2048×1152 out | 2.2 GB and 8 GB of memory; 70 s and 11.8 GB for 1792×2560 |
| VideoToolbox noise filter | | about 150 fps | easy clip: a slow pan over a smooth photo |

- The published Core ML conversions of x4v3 draw a grid: they add a bilinear copy of the input where the network adds a nearest one. Convert from the original weights. [V]
- What won, by picture:

| Picture | Best | Why |
| --- | --- | --- |
| Damaged photos (Kodak set) | SeedVR2 | only one to bring back hair, feathers, separate pickets; also invents (grass clumps) |
| Fanart with faces, 1280×720 | SeedVR2 on faces, x4plus elsewhere | SeedVR2 adds grain and red skin |
| Fanart 640×360 | SeedVR2 | readable sign, natural face |
| Digital artwork, 1080p | x4plus | SeedVR2 draws outlines that weren't there |
| Printed cartridge label | x4plus | SeedVR2 sharpens the print dots |
| Game screenshot | none | every model breaks pixel art |

### Scale of a real library [V]
A large ES-DE library, for scale: about 210 systems, 51 GB. 2D boxes 14,742, 3D boxes 13,775, logos 15,148, fanart 8,023, physical media 11,442, bezels 4,950, screenshots 15,673, plus videos and manuals. HEIC, PNG and JPEG. Of 718 NES fanart, 710 are already 1920×1080: most need cleaning, not enlarging. Logos have transparency.
At 7.7 s each, all the fanart is about 17 hours; with SeedVR2, over 80.

### Platform
- macOS 27's Photos adds Extend, Reframe and a better Clean Up; no upscaling or restoration found. [V](https://macrumors.com/guide/ios-27-photos-app/)
- Topaz's Starlight Mini wants 36 GB on a Mac. [V](https://docs.topazlabs.com/topaz-video/project-starlight-series/starlight-mini)
- SeedVR2 in MLX Swift: `xocialize/seedvr2-mlx-swift` runs the whole model, but is archived, has no tiling, and says MIT in its README with no license file. Its reference, mflux, is MIT. [V](https://github.com/xocialize/seedvr2-mlx-swift)
- Kandinsky ImageSR 2.0 (weights out 2026-11-24) is MIT, with an MLX conversion. OpenRestore prefers it to SeedVR2 for faces. [V](https://github.com/leogaudin/openrestore) Quality on our pictures: [U]
- Draw Things' engine is GPL: usable for tests, not inside an MIT app. [V](https://github.com/drawthingsai/draw-things-community)
- Core AI (macOS 27) runs the small Real-ESRGAN on the Neural Engine; needs macOS 27, so not now. [V](https://github.com/xocialize/coreai-realesrgan-swift)

## Likes and dislikes

| App | People like | People dislike | Sources |
| --- | --- | --- | --- |
| Topaz Photo / Gigapixel | results on very small pictures; all in one | subscription only since October 2025; bugs; previews that stall on faces | [forum](https://community.topazlabs.com/t/feedback-perpetual-vs-subsription/105887), [DPReview post](https://community.topazlabs.com/t/a-personal-review-of-topaz-labs-posted-in-dpreview-warning-very-long-post/92205) |
| Upscayl | free, offline, whole folders, simple | can't fix blur; heavy above 4× | [App Store](https://apps.apple.com/us/app/upscayl/id6468265473), [PC Watch](https://pc.watch.impress.co.jp/docs/column/macinfo/1669073.html) |
| HiPixel (free, AGPL) | native, drop to process, folder watching, Shortcuts, compare view (its own list) | no reviews found | [GitHub](https://github.com/okooo5km/HiPixel) |
| OpenRestore (AGPL, 1.0 coming) | faces, try one area, folders that resume, 16-bit (its own list) | not out yet; no reviews found | [GitHub](https://github.com/leogaudin/openrestore) |
| Pixelmator Pro | one click, fast on Apple silicon | 3× at most; artifacts | [Cult of Mac](https://www.cultofmac.com/news/pixelmator-pro-ml-super-resolution), [Fstoppers](https://fstoppers.com/aerial/did-photoshops-new-feature-just-crush-ai-product-554275) |
| chaiNNer | any model, any pipeline | a node editor to learn [K] | [Korben](https://korben.info/en/download/chainner-node-editor-image-processing/) |

Few user reviews turned up, and no Reddit threads: treat this table as thin.

Patterns: must have local work, whole folders, a before and after, one-click results. Our chance: none of these lists picking the method per picture, pixel art, or game media folders.

## Feature matrix

| Feature | Topaz | Upscayl | HiPixel | OpenRestore | Version one? |
| --- | --- | --- | --- | --- | --- |
| Drop a picture, 4× | yes | yes | yes | yes | yes, S-001, S-002 |
| Before and after | yes | yes | yes | yes | yes, S-003 |
| Clean at the same size | yes [K] | no [K] | not listed | not listed | yes, S-004 |
| Keep metadata and color profile | yes [K] | not checked | EXIF | yes | yes, S-005 |
| Transparency | not checked | not checked | not listed | not listed | yes, S-006 |
| Pixel art untouched | no [K] | no [K] | not listed | not listed | yes, S-007 |
| Picks the method | partly (autopilot) | no | not listed | not listed | yes, S-008 |
| Folders | yes | yes | yes | yes | yes, S-010 |
| Game media library | no | no | no | no | yes, S-011 |
| Pause and resume | not checked | not checked | not listed | yes | yes, S-013 |
| Put results in place with a backup | no [K] | no [K] | not listed | no | yes, S-015 |
| Restore faces and texture | yes | no [K] | not listed | yes | yes, S-020 |
| Try one area | yes | no [K] | not listed | yes | yes, S-022 |
| Shortcuts, Finder | plug-ins | no [K] | yes | not listed | yes, S-025, S-026 |
| Watch a folder | no [K] | no [K] | yes | not listed | later |
| Custom models | no | yes | yes | no | no, accepted gap |

## Decisions
1. Build it, around game media and choosing the method; for plain upscaling, HiPixel already exists.
2. Clean (x4plus on the Neural Engine) is the default, because it won or tied on every artwork measured.
3. Restore is a separate method with a strength, because it invents detail and takes about five times as long.
4. The Restore model isn't chosen yet. Planned test: S-019, SeedVR2 against Kandinsky on the same 20 pictures.
5. Pixel art never goes through a model.
6. Restore on faces only, Clean elsewhere. Planned test: S-021 on the Addams Family fanart. [U]
7. No video upscaling; video noise removal comes last. Planned test: S-029 on real footage. [U]
8. Keep every picture's file name and format, because ES-DE finds media by name. [K] Planned test: S-015.

## Open questions
- [U] Telling photo, artwork and pixel art apart: S-008 wants 9 of 10 right on 60 labeled pictures.
- [U] Core ML speed holds over hours (heat, memory): S-013's long run.
- [U] HEIC with transparency survives a round trip: S-006.

# Burnish — User stories

Source of truth for the "Burnish" project in Slipway. Brief: docs/BRIEF.md. Research: docs/research/upscaling.md. Words: docs/GLOSSARY.md.
Snapshot pages named in `Screens:` are built by snapshot mode (`tools/snap.sh`) on seed pictures that are generated or in the public domain: the owner's game media never goes in the repo.
Tests never touch `~/Emulation`: they run on a copy in /tmp.

---

## M1 One picture (0.1.0)

### S-001 Open pictures
As the user, I drop pictures on the window, paste one, or choose File › Open, and they appear in the Pictures page.
Screens: pictures-empty, pictures
Acceptance:
- [self] Dropping, ⌘V and ⌘O each add PNG, JPEG, HEIC, TIFF and WebP pictures.
- [self] A file that can't be read is named in a banner; the others still open.
- [snap] The empty page says what to do and has an "Open…" button.
- [self] 200 pictures scroll without dropped frames (thumbnails from PictureKit).
UX:
- Flow: drop, ⌘V, ⌘O → pictures in the strip, the first one selected and shown large
- Surface: sidebar page "Pictures": a large view, a strip of thumbnails under it, an inspector for the method
- States: empty "No Pictures" with "Open…"; unreadable "Burnish can't read “name.psd”." in a banner
- Words: "Pictures", "Open…" / « Images », « Ouvrir… »
- Access: arrow keys move in the strip; Delete removes from the list, never from the disk; VoiceOver reads name and size
Status: built (scrolling 200 pictures still needs a look for dropped frames)

### S-002 Clean a picture
As the user, I press Improve and the picture comes back clean and sharp.
Screens: pictures-improving, pictures-done
Depends: S-001
Acceptance:
- [unit] The converted model matches the original PyTorch weights within 1 level in 255 on five tiles.
- [unit] Tiles leave no seam: a flat gray and a gradient come out without a line at tile edges.
- [live] A 1920×1080 picture takes under 10 s on the owner's M4, and the window stays responsive.
- [self] Escape stops within one tile and keeps the original.
UX:
- Flow: ⌘Return or the toolbar's Improve → progress on the picture → result shown in place
- Surface: toolbar button; progress inline over the picture
- States: "Cleaning… 40%" with Cancel; error "Burnish ran out of memory. Close other apps, or choose a smaller size."
- Words: "Improve", "Cleaning…" / « Améliorer », « Nettoyage… »
- Access: ⌘Return improves, Escape cancels; VoiceOver announces the end
Status: done (the model's mean difference is under 1 level on every tile; single pixels reach 33)

### S-003 Compare before and after
As the user, I drag a divider over the picture to compare it with the original, and zoom in to see details.
Screens: compare, compare-zoomed
Depends: S-002
Acceptance:
- [snap] Before and after line up to the pixel at every zoom, with a label on each side.
- [self] Pinch, ⌘+ and ⌘− zoom from fit to 800%; both sides move together.
- [self] Holding Space shows the original.
UX:
- Flow: result arrives → divider in the middle → drag, or hold Space
- Surface: inline on the picture
- States: no result yet, no divider
- Words: "Before", "After" / « Avant », « Après »
- Access: left and right arrows move the focused divider by 5%; VoiceOver value "50% after"
Status: built (pinching and dragging the divider need a try by hand)

### S-004 Choose the size
As the user, I choose Same Size, 2× or 4×, and see the resulting size in pixels.
Screens: inspector
Depends: S-002
Acceptance:
- [unit] 2× and Same Size are the 4× result reduced with a Lanczos filter, centered to a tenth of a pixel.
- [self] The inspector shows the size before running; a result over 100 megapixels asks for a smaller size.
- [snap] Same Size on a blocky JPEG removes the blocks.
UX:
- Flow: inspector › Size → pixel size updates → Improve
- Surface: inspector, segmented control
- States: too large "The result would be 132 megapixels. Choose 2×."
- Words: "Size", "Same", "2×", "4×" / « Taille », « Identique », « 2× », « 4× »
- Access: full keyboard; VoiceOver reads the size in pixels
Status: done

### S-005 Save the result
As the user, I save a copy beside the original or drag the result out, with its date, camera and color profile kept.
Screens: pictures-done
Depends: S-002
Acceptance:
- [unit] EXIF, orientation, color profile and dates are the original's; a Display P3 picture stays P3.
- [self] The copy is named "name (improved).ext" in the original's format; an existing file is never replaced.
- [self] Save As offers PNG, JPEG and HEIC with a quality.
- [self] Closing with unsaved results asks "Save 3 Results?".
UX:
- Flow: ⌘S saves beside the original → "Saved" with "Show in Finder"; ⇧⌘S Save As; drag from the picture
- Surface: toolbar and menu; sheet for Save As
- States: read-only folder "Burnish can't save in “Folder”. Choose another folder."
- Words: "Save a Copy", "Save As…" / « Enregistrer une copie », « Enregistrer sous… »
- Access: all in the File menu
Status: built (the Save As panel, dragging the result out, and the question on closing need a try by hand)

### S-006 Keep transparency
As the user, I improve a logo with a transparent background and its edges stay clean.
Screens: pictures-logo
Depends: S-002
Acceptance:
- [unit] Transparent and opaque areas keep their exact alpha; edges have no dark or light fringe on white, black and magenta.
- [self] PNG and HEIC with transparency survive a round trip.
Status: done

### S-007 Keep pixels in pixel art
As the user, I enlarge a game screenshot and every pixel stays a sharp square.
Screens: pictures-pixelart
Depends: S-004
Acceptance:
- [unit] 2× and 4× of a test sprite are exact copies of each pixel; no new color appears.
- [self] With Same Size, Burnish says that there's nothing to improve.
UX:
- Flow: inspector › Method › Keep Pixels → Improve
- Surface: inspector, menu
- States: Same Size "Pixel art is already sharp. Choose 2× or 4×." inline
- Words: "Method", "Keep Pixels" / « Méthode », « Garder les pixels »
- Access: in the Picture menu with a shortcut for each method
Status: done

### S-008 Let Burnish choose the method
As the user, I leave Method on Auto and each picture gets the method that suits it, with the reason shown.
Screens: inspector-auto
Depends: S-007
Acceptance:
- [unit] On 60 labeled pictures (20 photos, 20 artworks, 20 pixel art), at least 54 are named right and no pixel art goes to Clean.
- [self] Choosing another method by hand wins over Auto for that picture.
- [snap] The inspector shows the kind and the method, as in "Pixel Art: Keep Pixels".
UX:
- Flow: picture opens → kind found → Method shows "Auto (Clean)" → change it in the same menu
- Surface: inspector
- States: unsure → Clean
- Words: "Auto", "Photo", "Artwork", "Pixel Art" / « Auto », « Photo », « Illustration », « Pixel art »
- Access: VoiceOver reads kind and method
Status: built (123 of 129 labeled pictures right, but one JPEG game screenshot of 45 goes to Clean, and the line asks for none)

### S-009 Settings, menus and updates
As the user, I find every action in the menus, choose the default size and format in Settings, and get updates through Sparkle.
Screens: settings-general, settings-updates
Depends: S-005
Acceptance:
- [snap] Tabs General, Appearance and Updates, in English and French.
- [self] The default size, format and "Improve pictures when they open" apply to the next picture.
UX:
- Flow: ⌘, → tab → change applies at once
- Surface: Settings window
- States: none
- Words: "Default size", "Save copies as", "Improve pictures when they open" / « Taille par défaut », « Enregistrer les copies en », « Améliorer les images à l’ouverture »
- Access: full keyboard
Status: built (settings proven; the menus need a look by hand)

## M2 The library (0.2.0)

### S-010 Add a folder
As the user, I add a folder in Library and see how many pictures it holds, by size and format.
Screens: library-empty, library
Depends: S-008
Acceptance:
- [self] 90,000 files are counted in under 30 s without blocking the window, and nothing is written in the folder.
- [snap] Shows total, how many are under 1920×1080, and formats.
Status: done (90,001 files read in 3.3 s)

### S-011 Read an ES-DE library
As the user, I add my ES-DE media folder and see its systems and media types, not a pile of files.
Screens: library-esde
Depends: S-010
Acceptance:
- [unit] `<system>/<media type>/<name>.<ext>` is recognized; videos and manuals are left out.
- [self] I tick systems and media types; the count and the time follow.
- [snap] Systems show the names people use ("NES", "Mega Drive"), with the folder's name as a fallback.
Status: done

### S-012 Choose what each media type gets
As the user, I set a method, a size and a "skip pictures larger than" limit for each media type, starting from good defaults.
Screens: library-rules
Depends: S-011
Acceptance:
- [unit] Defaults: screenshots Keep Pixels; everything else Auto at the same size when already 1080p, 2× when smaller.
- [self] Pictures over the limit are skipped and counted.
- [self] Before starting, Burnish times three pictures and shows the total time and disk space needed.
Status: done

### S-013 Run, pause and resume
As the user, I start a run, pause it, quit, and pick it up later where it stopped.
Screens: library-running
Depends: S-012
Acceptance:
- [self] Quitting in the middle and reopening redoes at most one picture.
- [self] Results go to a separate output folder with the same tree and file names; the library isn't touched.
- [live] 1,000 pictures on the M4: memory stays under 2 GB and the last 100 are no more than 20% slower than the first.
- [self] The Mac doesn't sleep during a run; a notification says when it ends.
- [self] Under 5 GB of free disk, the run pauses and says so.
Status: built (1,000 pictures: the last 100 took 3% longer than the first, 68 MB at most; the notification at the end needs a look by hand)

### S-014 Review a run
As the user, I flip through the results with before and after, and reject the bad ones.
Screens: review
Depends: S-013, S-003
Acceptance:
- [self] Arrow keys move, X rejects, R redoes with another method; the results that changed most come first.
- [snap] Counts of kept, rejected and failed are always visible.
Status: built (the arrow, X and R keys need a try by hand)

### S-015 Put results in place
As the user, I put the kept results in my library in one step, with the originals saved in a backup folder.
Screens: put-in-place
Depends: S-014
Acceptance:
- [unit] Every original is copied to the backup and checked before its place is taken; a failure in the middle leaves each file either old or new, never missing.
- [self] File names, extensions and dates stay the same.
- [manual] ES-DE shows the new pictures (tried on one system).
- [self] A confirmation names the counts: "Put 412 Pictures in Place?".
Status: built (still to see: the new pictures in ES-DE)

### S-016 Put the originals back
As the user, I undo a run that was put in place, whole or for chosen pictures.
Screens: put-back
Depends: S-015
Acceptance:
- [self] The files come back identical (checksum); works after a restart.
- [self] Deleting a backup asks first and shows its size.
Status: built (the question before deleting a backup needs a look by hand)

### S-017 See what happened
As the user, I open Activity and read each run's counts, times and failures, and the log.
Screens: activity
Depends: S-013
Acceptance:
- [snap] Runs newest first, each with done, skipped and failed; the log is LogKit's viewer.
- [self] A failed picture can be retried from its row.
Status: done

### S-018 Only new pictures
As the user, I run the same library again and only new or changed pictures are done.
Screens: library
Depends: S-015
Acceptance:
- [self] A second run on an unchanged library does nothing and says so.
- [unit] A replaced original is found by its content, not only its date.
Status: done

### S-031 Clean drawings with a model of their own
As the user, I press Improve on a drawing or a photo, and each is cleaned by the model that suits it.
Depends: S-002, S-008
Acceptance:
- [manual] The owner picks from unlabeled results on 20 pictures (docs/research/clean-models.md).
- [unit] The converted model matches the original PyTorch weights within 1 level in 255 on five tiles, and leaves no seam.
- [unit] A run asks for the model of each picture's kind, also when Clean is chosen by hand.
- [unit] A gray photo isn't taken for pixel art.
Status: done (photos keep Real-ESRGAN x4plus, drawings get x4plus anime 6B, 3 times faster; 2 of the 8 photos tried still count as drawings)

## M3 Restore (0.3.0)

### S-019 Choose the Restore model
As the user, I get the model that restores my pictures best: SeedVR2 3B or Kandinsky ImageSR 2.0, tried on the same 20 pictures.
Acceptance:
- [live] 20 pictures (faces, fanart, box art, old photos) through both, with time and memory, in docs/research/restore-models.md.
- [manual] The owner picks from unlabeled pairs.
- [live] The winner runs from Swift (MLX) with results matching its reference, in 512 to 1024 px tiles, under 8 GB of memory.
Status: done (Kandinsky ImageSR 2.0 4B, picked by the owner on 15 of 20 pictures on 2026-12-25; in Swift in Sources/BurnishRestore, see docs/research/restore-models.md)

### S-020 Restore a damaged picture
As the user, I choose Restore and lost detail comes back in hair, skin and texture.
Screens: pictures-restore
Depends: S-019, S-024
Acceptance:
- [live] A 2048×1152 result takes under 60 s on the M4, under 8 GB, with no visible tile seam.
- [unit] Overall color stays within 2% of the original's average, per channel.
- [snap] The result is marked "Restored: some detail is redrawn".
- [self] Real-time progress, Escape cancels; Clean stays usable while the model isn't on disk.
Status: built (54 to 57 s and 6.4 GB for 2048×1152, the whole app at 7.5 GB; worst color shift 1.6% on 20 pictures, and the app corrects what goes past 1%; cancels in 0.4 s. In the Pictures page only: Restore is too slow for a library)

### S-021 Restore faces only
As the user, I restore the faces and keep Clean for the rest, so skin and grain stay natural.
Screens: pictures-faces
Depends: S-020
Acceptance:
- [unit] Faces found by Vision are blended with a soft edge; no line shows on a flat background.
- [manual] On the Addams Family fanart, the owner prefers it to Restore on the whole picture.
- [self] Auto uses it for photos with faces under 200 px, once the model is on disk.
Status: todo

### S-022 Try one area first
As the user, I click a spot and see each method on that area in a few seconds, before running the whole picture.
Screens: try-area
Depends: S-020
Acceptance:
- [live] Three methods on a 256 px area in under 8 s once loaded.
- [self] Clicking a preview chooses that method.
Status: todo

### S-023 Set the strength
As the user, I move a slider to keep more or less of Restore's new detail, and see it at once.
Screens: pictures-restore
Depends: S-020
Acceptance:
- [unit] 0% equals Clean, 100% equals Restore; moving it doesn't run the model again.
Status: todo

### S-024 Get and remove models
As the user, I download the Restore model when I first need it, see its size, and remove it in Settings.
Screens: settings-models, model-download
Depends: S-009
Acceptance:
- [self] The size and license show before the download; it resumes after a cut and is checked by SHA-256 (DownloadKit).
- [self] Without a network, a message says so and the other methods work.
Status: built (resuming, SHA-256 and a full disk in unit tests; the real server tried with the 166 MB file, stopped at 66 MB and resumed)

## M4 In the system (0.4.0)

### S-025 Improve from Finder
As the user, I right-click pictures in Finder and choose Improve with Burnish.
Depends: S-005
Acceptance:
- [manual] The Quick Action opens Burnish with those pictures, on one or many files.
Status: todo

### S-026 Shortcuts
As the user, I use an "Improve Pictures" action in Shortcuts with a method and a size.
Depends: S-008
Acceptance:
- [manual] A shortcut takes files and returns the results without showing the window.
Status: todo

### S-027 Command line for scripts and agents
As the user, I run `burnish improve <files or folder>` with `--json` (AgentKit).
Depends: S-013
Acceptance:
- [self] Same results as the app; originals are never changed; exit codes are documented.
Status: todo

### S-028 Icon, Help and public release
As the user, I install Burnish from GitHub, with its icon, a Help window and a README in English and French.
Depends: S-015
Acceptance:
- [manual] The owner picks the icon.
- [live] Notarized, updates itself through Sparkle; the About window lists each model's license.
Status: in_progress (icon picked by the owner on 2026-12-24 and in the app; the rest is to do)

## M5 Video (0.5.0)

### S-029 Try the noise filter on real video
As the user, I know if macOS's noise filter is good enough on my own footage before a page is built for it.
Acceptance:
- [live] Five clips (dark phone video, old camera, game capture, film grain, cartoon) at three strengths, with speed.
- [manual] The owner says build or drop.
Status: todo

### S-030 Clean a video
As the user, I drop a video, set the strength on a preview, and save a clean copy with its sound.
Screens: video
Depends: S-029
Acceptance:
- [live] 1080p faster than real time on the M4; same length, frame rate, HDR and audio tracks.
- [self] Cancel leaves no partial file.
Status: todo

## Later
- Watch a folder and improve new pictures.
- Choose a different Clean model for cartoons and drawings.
- Send a system's pictures straight from Attic, RenChan or Kamiro.
- Smoother or slower video with VideoToolbox's frame interpolation.
- Core AI version of the models, once the app needs macOS 27.

## Dropped
- Video upscaling: under 1 frame a second in 1080p on an M4.
- VideoToolbox super resolution as a method: softer than Clean, and slower than the small Real-ESRGAN.
- RAW denoise: DxO does it better.
- Custom models and 16×: accepted gap in the brief.
- A Rust core: the work is on the Neural Engine and the GPU.
- SUPIR, CodeFormer, Remacri, UltraSharp: non-commercial licenses.

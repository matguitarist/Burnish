# Burnish

A native macOS app in SwiftUI that cleans up and enlarges pictures on the Mac itself, first of all the
game media of an ES-DE library. Brief in docs/BRIEF.md, words in docs/GLOSSARY.md, stories in
docs/STORIES.md (the source for the "Burnish" project in Slipway).

Shared rules for my Mac apps (build and check, design rules, skills, git):
@~/.claude/mac-app-conventions.md

Shared rules for how every project is laid out and named:
@~/.claude/project-layout.md

## Layout

- `Sources/Burnish/` the app. `App.swift` has the window, menus, and where settings and the log live.
- `Sources/BurnishKit/` reading, improving and writing pictures, with no SwiftUI and no on-screen text. Tests in `Tests/BurnishKitTests/`.
- `Package.swift` a Swift package. There is no Xcode project.
- `Sources/BurnishRestore/` the Restore model in Swift with MLX, the only part that knows MLX. Building it needs Apple's Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`). Its 4.4 GB of files are downloaded by the app, never in the repo.
- `Sources/restore-files/` restores files from the command line, to measure the model.
- `APP_RESTORE_MODEL=<model folder> tools/selftest.sh` also tests Restore with the real model.
- `build.sh` builds, signs, and installs `~/Applications/Burnish.app`, and compiles the models in `Models/` into it.
- `tools/convert_model.py` makes Clean's two models, `Clean` (photos) and `CleanDrawings`, from the original Real-ESRGAN weights and compares them. Choice in docs/research/clean-models.md.
- Release: `tools/release.sh <version>` (settings in `release.conf`, version in `Info.plist.in`). Use the mac-release skill.
- `Icon/AppIcon.icon` the app icon, an Icon Composer file (JSON plus SVG layers). `build.sh` compiles it with `tools/make_icon.sh`; `tools/icon_review.sh` renders every look into one PNG.
- `docs/` the brief, research, glossary, and user stories.

## Models and licenses

- Only code and models that an MIT app may ship: Real-ESRGAN (BSD-3-Clause), SeedVR2 (Apache-2.0), Kandinsky (MIT).
- HiPixel, OpenRestore (AGPL-3.0) and Draw Things (GPL-3.0) are ideas only: never copy their code.
- Convert a model from its original weights and compare it with them: a public Core ML conversion drew a grid over pictures.

## Checks specific to this app

- `APP_SNAPSHOT_MIN=1 tools/snap.sh` shoots the window at its smallest size.
- Never test on `~/Emulation` or on the owner's own pictures: work on a copy in /tmp. Game media never goes in the repo; snapshots use pictures drawn in code.
- An original never changes, moves or goes away without a confirmation.

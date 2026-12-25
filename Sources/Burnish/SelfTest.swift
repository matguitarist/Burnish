import AppKit
import AppTestKit
import BurnishKit
import UniformTypeIdentifiers

/// Self-test for agents: drives the app model, prints PASS or FAIL per check, and quits with 0 or 1.
/// tools/selftest.sh runs it on a store in /tmp, with pictures drawn in code. Add a check for every story with logic.
extension SelfTest {
    static func runIfRequested(model: AppModel) {
        run(allowed: Store.isOverridden) {
            do {
                try await opening(model)
                try await improving(model)
                try await saving(model)
                try await settings(model)
                try await restoring(model)
                try await library(model)
            } catch {
                check("the self-test ran to its end", false, "\(error)")
            }
            finish()
        }
    }

    /// S-001
    private static func opening(_ model: AppModel) async throws {
        let seeds = try SeedPictures.make(), image = SeedPictures.landscape()
        let files = try [UTType.heic, .tiff, .png].map { try SeedPictures.write(image, "Format-\($0.preferredFilenameExtension ?? "")", $0) }
        let webP = SeedPictures.folder.appending(path: "Tiny.webp"), broken = SeedPictures.folder.appending(path: "Broken.psd")
        try Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA")!.write(to: webP)
        try Data("nothing".utf8).write(to: broken)
        await model.open([seeds[0], webP, broken] + files)
        check("JPEG, HEIC, TIFF, PNG and WebP open", model.pictures.count == 5, "\(model.pictures.map(\.name))")
        check("a file that can't be read is named in the banner", model.banner?.contains("Broken.psd") == true, model.banner ?? "none")
        check("the first picture opened is selected", model.selected?.url == seeds[0])
        await model.open([files[0]])
        check("opening a picture again selects it", model.pictures.count == 5 && model.selected?.url == files[0])

        await model.open(dropped: [NSItemProvider(object: seeds[1] as NSURL)])
        check("dropping a file opens it", model.pictures.count == 6)
        let pasteboard = NSPasteboard(name: .init("com.mathieuares.burnish.test"))
        pasteboard.clearContents()
        pasteboard.setData(try Data(contentsOf: seeds[2]), forType: .png)
        check("pasting a copied picture opens it", model.paste(from: pasteboard) && model.pictures.count == 7 && model.selected?.url == nil)
        pasteboard.releaseGlobally()

        model.selectedID = model.pictures[0].id
        model.select(offset: 1)
        check("the arrows move in the strip", model.selectedID == model.pictures[1].id)
        model.remove(model.pictures[1])
        check("removing a picture keeps its file", model.pictures.count == 6 && FileManager.default.fileExists(atPath: webP.path))
        model.removeAll()

        let many = SeedPictures.folder.appending(path: "Many", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: many, withIntermediateDirectories: true)
        for n in 0..<200 { try FileManager.default.copyItem(at: seeds[0], to: many.appending(path: "Copy \(n).jpg")) }
        let start = ContinuousClock.now
        await model.open([many])
        let time = ContinuousClock.now - start
        check("a folder of 200 pictures opens in under 2 seconds, in the Finder's order",
              model.pictures.count == 200 && model.pictures[2].name == "Copy 2" && time < .seconds(2), "\(model.pictures.count) in \(time)")
        model.removeAll()
    }

    /// S-002, S-003, S-004, S-006, S-007, S-008
    private static func improving(_ model: AppModel) async throws {
        let seeds = try SeedPictures.make()
        await model.open(seeds)
        await check("each picture's kind is found", within: .seconds(20), { model.pictures.allSatisfy { $0.kind != nil } })
        guard model.pictures.count == 3 else { return }
        let landscape = model.pictures[0], logo = model.pictures[1], game = model.pictures[2]
        check("the game screen is pixel art, and Auto keeps its pixels", game.kind == .pixelArt && game.effectiveMethod == .keepPixels, "\(String(describing: game.kind))")
        check("the logo is artwork, and Auto cleans it", logo.kind == .artwork && logo.effectiveMethod == .clean, "\(String(describing: logo.kind))")
        game.method = .clean
        check("a method chosen by hand wins", game.effectiveMethod == .clean)
        game.method = .auto
        game.size = .same
        check("pixel art at the same size has nothing to improve", !game.canImprove && game.obstacle != nil)
        game.size = .quadruple

        model.improve([landscape])
        await check("improving starts", within: .seconds(60), { if case .improving(.some) = landscape.state { true } else { false } })
        model.cancel(landscape)
        let cancelled = ContinuousClock.now
        await check("Cancel stops within a square and keeps the original", within: .seconds(2), { !landscape.isWorking && landscape.result == nil },
                    detail: { "\(ContinuousClock.now - cancelled)" })

        model.improve(model.pictures)
        check("the others wait their turn", logo.isWorking && game.isWorking)
        // The window answers while the pictures are worked on.
        var longest = Duration.zero, last = ContinuousClock.now
        while model.isWorking, ContinuousClock.now - cancelled < .seconds(90) {
            try await Task.sleep(for: .milliseconds(5))
            longest = max(longest, ContinuousClock.now - last)
            last = .now
        }
        check("the window stays responsive", longest < .milliseconds(250), "\(longest)")
        check("the result is twice as large", landscape.result?.image.width == 1280 && landscape.result?.image.height == 800)
        check("improving again has nothing to do until something changes", !landscape.canImprove)
        landscape.size = .same
        check("another size can be improved", landscape.canImprove)
        check("the logo keeps its clear background", logo.result?.isTransparent == true)
        let colors = try PictureReader.read(seeds[2]).bitmap, large = try game.result.map { try Bitmap($0.image) }
        check("every pixel of the game screen is copied", large == PixelScaler.enlarge(colors, by: 4))

        let viewer = model.viewer
        model.selectedID = landscape.id
        await check("the result shows", within: .seconds(5), { viewer.factor == 2 })
        for _ in 0..<10 { viewer.zoomIn() }
        check("zooming in stops at 800%", abs(viewer.zoom - 8) < 0.01, "\(viewer.zoom)")
        for _ in 0..<10 { viewer.zoomOut() }
        check("zooming out stops when the picture fits", viewer.scale == nil)
        if let window = WindowShot.mainWindow() {
            func space(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                 characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)
            }
            window.makeFirstResponder(nil)
            let down = space(.keyDown).map(model.handleSpace) ?? false, shows = viewer.showsOriginal
            let up = space(.keyUp).map(model.handleSpace) ?? false
            check("holding Space shows the original", down && shows && up && !viewer.showsOriginal, "\(down) \(shows) \(up)")
        }
        model.removeAll()

        // A full HD picture, as large as most game artwork.
        let context = CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.draw(SeedPictures.landscape(), in: CGRect(x: 0, y: -60, width: 1920, height: 1200))
        guard let image = context?.makeImage() else { return }
        await model.open([try SeedPictures.write(image, "Full HD", .jpeg)])
        guard let hd = model.pictures.first else { return }
        let start = ContinuousClock.now
        model.improve([hd])
        _ = await wait(upTo: .seconds(60)) { !hd.isWorking }
        let time = ContinuousClock.now - start
        check("a 1920 × 1080 picture takes under 10 seconds", hd.result != nil && time < .seconds(10), "\(time)")
        print("TIME 1920 × 1080 at 2×: \(time)")
        model.removeAll()
    }

    /// S-005, S-006
    private static func saving(_ model: AppModel) async throws {
        let seeds = try SeedPictures.make(), originals = try seeds.map { try Data(contentsOf: $0) }
        await model.open(seeds)
        _ = await wait(upTo: .seconds(20)) { model.pictures.allSatisfy { $0.kind != nil } }
        model.improve(model.pictures)
        _ = await wait(upTo: .seconds(60)) { !model.isWorking }
        check("three results wait to be saved", model.unsaved.count == 3)
        check("closing asks about them", AppDelegate.unsavedQuestion(3).contains("3"))
        let landscape = model.pictures[0], suffix = AppModel.suffix
        await model.saveCopy(landscape)
        check("the copy lies beside the original, in its format", landscape.savedURL == SeedPictures.folder.appending(path: "Lighthouse (\(suffix)).jpeg"),
              landscape.savedURL?.path ?? model.banner ?? "nowhere")
        landscape.savedURL = nil
        await model.saveCopy(landscape)
        check("a second copy never replaces the first", landscape.savedURL?.lastPathComponent == "Lighthouse (\(suffix) 2).jpeg", landscape.savedURL?.lastPathComponent ?? "")
        check("Save All saves the rest", await model.saveAll() && model.unsaved.isEmpty)
        check("originals don't change", try seeds.map { try Data(contentsOf: $0) } == originals)
        if let saved = model.pictures[1].savedURL, let result = model.pictures[1].result {
            check("the saved logo is still clear", try PictureReader.read(saved).bitmap == Bitmap(result.image))
            let options = SaveOptions(format: .jpeg, quality: 0.8, result: result)
            check("Save As leaves JPEG out for a clear picture", options.formats == [.png, .heic] && options.type == .png)
        }
        if let result = landscape.result {
            let options = SaveOptions(format: .original, quality: 0.8, result: result)
            check("Save As offers PNG, JPEG and HEIC, starting with the original's", options.formats == [.png, .jpeg, .heic] && options.type == .jpeg && options.hasQuality)
        }
        let locked = SeedPictures.folder.appending(path: "Locked", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        let inside = locked.appending(path: "Game.png")
        try FileManager.default.copyItem(at: seeds[2], to: inside)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        model.removeAll()
        await model.open([inside])
        _ = await wait(upTo: .seconds(20)) { model.pictures.first?.kind != nil }
        model.improve(model.pictures)
        _ = await wait(upTo: .seconds(20)) { !model.isWorking }
        let saved = await model.saveAll()
        check("a folder that can't be written is named in the banner", !saved && model.banner?.contains("Locked") == true, model.banner ?? "none")
        model.removeAll()
    }

    /// S-020 and S-024. With APP_RESTORE_MODEL, also with the real model.
    private static func restoring(_ model: AppModel) async throws {
        let seeds = try SeedPictures.make()
        model.improvesOnOpen = false
        model.defaultSize = .same
        await model.open([seeds[0]])
        guard let picture = model.pictures.first else { check("a picture to restore", false); return }
        _ = await wait(upTo: .seconds(20)) { picture.kind != nil }
        defer { model.removeAll() }
        picture.method = .restore
        guard model.restore.isInstalled else {
            check("without its files, Restore says it needs a download", !picture.canImprove && picture.obstacle != nil)
            check("Restore says what it weighs before the download", model.restore.state == .missing && model.restore.model.bytes == 4_409_314_856)
            check("without a network, the message says so", RestoreSetup.message(for: URLError(.notConnectedToInternet)) != RestoreSetup.message(for: URLError(.badURL)))
            picture.method = .clean
            model.improve([picture])
            await check("Clean works without Restore's files", within: .seconds(60), { picture.result?.method == .clean })
            return
        }
        var steps: Set<Int> = []
        model.improve([picture])
        _ = await wait(upTo: .seconds(300)) {
            if case .improving(let value?) = picture.state { steps.insert(Int(value * 100)) }
            return !picture.isWorking
        }
        check("a picture is restored, with its progress", picture.result?.method == .restore && steps.count > 5, "\(steps.sorted()) \(picture.state)")
        picture.result = nil
        model.improve([picture])
        _ = await wait(upTo: .seconds(60)) { if case .improving(let value?) = picture.state { value > 0.15 } else { false } }
        let start = ContinuousClock.now
        model.cancelAll()
        await check("Cancel stops Restore within 5 seconds", within: .seconds(5), { !picture.isWorking })
        print("TIME cancel \(start.duration(to: .now))")
        check("a cancelled picture keeps its original", picture.result == nil)
    }

    /// S-009
    private static func settings(_ model: AppModel) async throws {
        let seeds = try SeedPictures.make()
        model.defaultSize = .quadruple
        model.saveFormat = .heic
        model.improvesOnOpen = true
        await model.open([seeds[2]])
        await check("a picture is improved when it opens, at the default size", within: .seconds(20), { model.pictures.first?.result?.size == .quadruple })
        if let game = model.pictures.first { await model.saveCopy(game) }
        check("copies are saved in the chosen format", model.pictures.first?.savedURL?.pathExtension == "heic")
        check("settings are kept", Store.defaults.integer(forKey: "defaultSize") == 4 && Store.defaults.string(forKey: "saveFormat") == "heic")
        check("the log has the pictures improved and saved", model.log.entries.contains { $0.message.hasPrefix("Improved Game") }
              && model.log.entries.contains { $0.message.hasPrefix("Saved Game") })
        model.removeAll()
    }
}

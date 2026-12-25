import AppKit
import MaskBarCore
import SwiftUI

enum OverlaySmokeChecks {
    @MainActor static func run() {
        let panel = OverlayPanel()
        precondition(panel.ignoresMouseEvents, "Overlay must pass clicks through")
        precondition(!panel.canBecomeKey && !panel.canBecomeMain, "Overlay must not take focus")
        precondition(panel.styleMask.contains(.nonactivatingPanel))
        precondition(panel.level.rawValue > NSWindow.Level.mainMenu.rawValue)
        precondition(panel.level.rawValue < NSWindow.Level.popUpMenu.rawValue)
        precondition(!panel.hidesOnDeactivate)
        precondition(panel.collectionBehavior.contains(.canJoinAllSpaces))
        // Draw only our own off-screen view; no screen capture or other app access.
        panel.setFrame(NSRect(x: 0, y: 0, width: 120, height: 26), display: false)
        let view = panel.contentView as! NameView
        view.alias = "Finder"
        var settings = OverlaySettings()
        settings.theme = .dark
        view.settings = settings
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            fatalError("Cannot create overlay bitmap")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        precondition(bitmap.pixelsWide >= 120 && bitmap.pixelsHigh >= 26)
        precondition((bitmap.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) > 0.99, "Background must cover original text")
        for width in 8...20 {
            let blank = render(alias: "", theme: .light, background: nil, width: CGFloat(width))
            for label in ["Notes", "测", "⌘🗂"] {
                let narrow = render(alias: label, theme: .light, background: nil, width: CGFloat(width))
                precondition(narrow.representation(using: .png, properties: [:]) == blank.representation(using: .png, properties: [:]))
            }
        }
        for i in -20...120 {
            let rgb = NSColor(srgbRed: CGFloat(i)/100, green: 1-CGFloat(i)/100, blue: 0.5, alpha: 1).rgbHex!
            precondition(rgb.count == 6 && NSColor.hex(rgb)?.rgbHex == rgb)
        }
        precondition(NSColor.hex("+12345") == nil)
        checkBlankMaskRendering()
        checkMatchedRendering()
        checkFirstFrame(panel)
        checkInsetInspectionEdges()
        checkSettingsEdits()
        checkRelaunch()
        checkShortcutKeycaps()
        checkAppearanceIsolation(panel)
        precondition(NSColor(srgbRed: 1.2, green: -0.1, blue: 0.5, alpha: 1).rgbHex == "FF0080",
                     "Wide-gamut components must produce exactly six valid hex digits")
        if let flag = CommandLine.arguments.firstIndex(of: "--preview"),
           CommandLine.arguments.indices.contains(flag + 1),
           let png = bitmap.representation(using: .png, properties: [:]) {
            do {
                try png.write(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
            } catch { fatalError("Preview write failed: \(error)") }
        }
        panel.close()
        print("Overlay checks passed: click-through, no activation, window level, Spaces, opaque rendering, blank mask, sampled image color/orientation, first frame after switching targets.")
    }

    @MainActor private static func checkBlankMaskRendering() {
        let blank = render(alias: "", theme: .dark, background: nil)
        let corner = blank.colorAt(x: 2, y: 2)!.usingColorSpace(.sRGB)!
        let center = blank.colorAt(x: blank.pixelsWide / 2, y: blank.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
        precondition(abs(corner.redComponent - center.redComponent) < 0.01
                     && abs(corner.greenComponent - center.greenComponent) < 0.01
                     && abs(corner.blueComponent - center.blueComponent) < 0.01,
                     "Blank mask must render an uninterrupted surface without text")
    }

    @MainActor private static func checkFirstFrame(_ panel: OverlayPanel) {
        let screen = NSScreen.screens.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        var rect = CGRect(x: screen.maxX + 100, y: screen.maxY + 100, width: 78, height: 33)
        var settings = OverlaySettings()
        settings.theme = .matched
        let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let widths = [78, 110, 78, 78] + (0..<16).map { 22 + ($0*71)%475 }
        for (index, width) in (widths + Array(repeating: 78, count: 16)).enumerated() {
            let blue = index.isMultiple(of: 2)
            context.setFillColor(CGColor(srgbRed: blue ? 0 : 1, green: 0, blue: blue ? 1 : 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
            let sample = MatchedBackground(image: context.makeImage()!, lightText: true)
            rect.size.width = CGFloat(width)
            if index.isMultiple(of: 2) {
                panel.dismiss()
            } else {
                // A waiting presentation must retire its predecessor even
                // if its frame is identical and there was no explicit dismiss.
                panel.present(rect: rect, alias: "", settings: settings, background: nil, allowSolidFallback: false)
            }
            let alias = index.isMultiple(of: 3) ? "" : "Test"
            precondition(!panel.isVisible && (panel.contentView as? NameView)?.matchedBackground == nil)
            panel.present(rect: rect, alias: alias, settings: settings, background: nil, allowSolidFallback: false)
            precondition(!panel.isVisible, "A fresh target must stay hidden while sampling")
            panel.present(rect: rect, alias: alias, settings: settings, background: sample, allowSolidFallback: false)
            precondition(panel.isVisible && panel.frame == rect)
            precondition((panel.contentView as? NameView)?.alias == alias)
            let view = panel.contentView!
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let color = bitmap.colorAt(x: 2, y: 2)!.usingColorSpace(.sRGB)!
            if alias.isEmpty {
                for x in stride(from: 2, to: bitmap.pixelsWide - 2, by: 3) {
                    let pixel = bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
                    precondition(pixel.greenComponent < 0.3 && (blue ? pixel.blueComponent : pixel.redComponent) > 0.7,
                                 "A blank alias must not retain lettering from the previous frame")
                }
            }
            precondition(color.greenComponent < 0.3 && (blue ? color.blueComponent - color.redComponent
                                                            : color.redComponent - color.blueComponent) > 0.6,
                         "Unexpected first-frame color \(color) at width \(width)")
        }
        panel.dismiss()
        panel.present(rect: rect, alias: "Test", settings: settings, background: nil, allowSolidFallback: true)
        precondition(panel.isVisible, "An explicit fallback must still cover the name")
        panel.dismiss()
        settings.theme = .dark
        panel.present(rect: rect, alias: "Test", settings: settings, background: nil, allowSolidFallback: false)
        precondition(panel.isVisible, "Solid themes must appear immediately")
        panel.dismiss()
    }

    @MainActor private static func checkInsetInspectionEdges() {
        let width = 40, height = 33
        let rect = CGRect(x: 5, y: 3, width: 10, height: 8)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        func image(_ bytes: [UInt8]) -> CGImage {
            let provider = CGDataProvider(data: Data(bytes) as CFData)!
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        }
        let original = image(pixels)
        // Only the top row of the inset name rectangle changes in the second image.
        for x in 5..<15 {
            let offset = (3 * width + x) * 4
            for channel in 0..<3 { pixels[offset + channel] = 175 }
        }
        let metrics = MenuBarInspectionWindow.edgeDifference(original: original, actual: image(pixels), rect: rect)
        precondition(metrics == LocalizedText(.edgeErrors, "10.00", "10.00", "80.00", "0.00"))
        for x in [CGFloat.nan, .infinity, -.infinity, 1e90, -1e90] {
            let outside = CGRect(x: x, y: 0, width: 10, height: 8)
            precondition(MenuBarInspectionWindow.edgeDifference(original: original, actual: original, rect: outside) == LocalizedText(.noBoundary))
        }
        for width in 2...30 {
            let region = CGRect(x: 3, y: 6, width: width, height: 4)
            var changed = [UInt8](repeating: 255, count: pixels.count)
            for x in 3..<(3+width) {
                for c in 0..<3 { changed[(6*40+x)*4+c] = 175 }
            }
            let difference = MenuBarInspectionWindow.edgeDifference(original: original, actual: image(changed), rect: region)
            precondition(difference == LocalizedText(.edgeErrors, "20.00", "20.00", "80.00", "0.00"))
        }
    }

    @MainActor private static func checkSettingsEdits() {
        let suite = "io.github.touka2014.MaskBar.OverlayChecks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        // Exercise the real published-settings setter without AX, timers or capture.
        let model = OverlayController(defaults: defaults, monitorSystem: false)
        model.settings.defaultAlias = "keep {0} 100%"
        model.settings.fontSize = .infinity
        model.settings.manualWidth = -12
        precondition(model.settings.fontSize == 13 && model.settings.manualWidth == 8)
        let saved = SettingsStore.load(from: defaults, defaultAlias: "unused")
        precondition(saved == model.settings && saved.defaultAlias == "keep {0} 100%")
        model.stop()
    }

    @MainActor private static func checkShortcutKeycaps() {
        let recorder = HotkeyRecorder()
        for (code, name) in HotkeyShortcut.keyLabels where name.count > 1 {
            let shortcut = HotkeyShortcut(keyCode: code, command: true, option: true, control: true, shift: true)
            let button = HotkeyRecorderButton(shortcut: .constant(shortcut), recordingLabel: "",
                                              recorder: recorder, target: .toggle)
            // A compressed table row must leave each key name on a single line.
            let host = NSHostingView(rootView: button.frame(width: 117))
            precondition(host.fittingSize.height <= 23, "Wrapped keycap \(name)")
        }
    }

    @MainActor private static func checkRelaunch() {
        let suite = "MaskBar.RelaunchChecks.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = OverlayController(defaults: defaults, monitorSystem: false)
        @MainActor final class QuitCounter { var count = 0 }
        let quits = QuitCounter()
        var completions: [OverlayController.LaunchCompletion] = []
        @MainActor func start() {
            model.requestRelaunch(open: { _, complete in completions.append(complete) }, quit: { quits.count += 1 })
        }
        for i in 0..<32 {
            model.settings.defaultAlias = "Editing \(i)"
            defaults.removeObject(forKey: SettingsStore.key)
            start()
            precondition(SettingsStore.load(from: defaults, defaultAlias: "missing") == model.settings)
            for _ in 0..<(i % 5) { start() }
            precondition(completions.count == i + 1)
            for stale in completions.dropLast() { stale(true) }
            precondition(quits.count == 0 && model.relaunch.pending)
            completions[i](false)
            completions[i](true)
            precondition(quits.count == 0 && model.relaunch == .failed)
        }
        start()
        for ready in [true, true, false] { completions.last!(ready) }
        start()
        precondition(quits.count == 1 && completions.count == 33 && model.relaunch == .handedOff)
        var replacement = model.settings
        replacement.defaultAlias = "New instance"
        SettingsStore.save(replacement, to: defaults)
        model.stop()
        precondition(SettingsStore.load(from: defaults, defaultAlias: "missing") == replacement)
        print("Relaunch checks passed: coalescing, retries, stale callbacks and settings handoff.")
    }

    @MainActor private static func checkMatchedRendering() {
        let width = 320, height = 56
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let flags = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        var rows = [[NSBitmapImageRep]]()
        for isDark in [false, true] {
            var pixels = [UInt8](repeating: 255, count: width * height * 4)
            for y in 0..<height {
                for x in 0..<width {
                    let u = Double(x) / Double(width - 1), v = Double(y) / Double(height - 1)
                    let base: [Double] = isDark ? [24, 38, 62] : [190, 213, 222]
                    for c in 0..<3 {
                        pixels[(y * width + x) * 4 + c] = UInt8(base[c] + 23 * u + 9 * v)
                    }
                }
            }
            let provider = CGDataProvider(data: Data(pixels) as CFData)!
            let background = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                     bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: flags),
                                     provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
            let original = render(alias: "OriginalApp", theme: .matched,
                                  background: MatchedBackground(image: background, lightText: isDark))
            let reconstructed = try! BackgroundSampler.reconstruct(image: original.cgImage!, scale: 2)
            precondition(reconstructed.lightText == isDark)
            let matched = render(alias: "Finder", theme: .matched, background: reconstructed)
            // Check both vertical ends to catch flipped screenshot coordinates,
            // color-space/bitmap order mistakes, and unintended transparency.
            for point in [(2, 2), (matched.pixelsWide - 3, matched.pixelsHigh - 3)] {
                let before = original.colorAt(x: point.0, y: point.1)!.usingColorSpace(.sRGB)!
                let after = matched.colorAt(x: point.0, y: point.1)!.usingColorSpace(.sRGB)!
                precondition(abs(before.redComponent - after.redComponent) < 0.025)
                precondition(abs(before.blueComponent - after.blueComponent) < 0.025)
                precondition(after.alphaComponent > 0.99)
            }
            rows.append([original, render(alias: "Finder", theme: isDark ? .dark : .light, background: nil), matched])
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--comparison"),
           CommandLine.arguments.indices.contains(flag + 1) {
            let canvas = NSImage(size: NSSize(width: 580, height: 220))
            canvas.lockFocus()
            NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 580, height: 220).fill()
            let labels = ["Original", "Solid Color", "MaskBar Blend"]
            for column in 0..<3 {
                (labels[column] as NSString).draw(at: NSPoint(x: 25 + column * 185, y: 175),
                    withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.black])
                for row in 0..<2 {
                    let image = NSImage(cgImage: rows[row][column].cgImage!, size: NSSize(width: width, height: 28))
                    image.draw(in: NSRect(x: 25 + column * 185, y: 120 - row * 55, width: width, height: 28))
                }
            }
            ("Synthetic algorithm comparison, not a live menu-bar capture" as NSString).draw(at: NSPoint(x: 25, y: 20),
                withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.darkGray])
            canvas.unlockFocus()
            let png = NSBitmapImageRep(data: canvas.tiffRepresentation!)!.representation(using: .png, properties: [:])!
            try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
        }
    }

    @MainActor private static func checkAppearanceIsolation(_ panel: OverlayPanel) {
        let suite = "io.github.touka2014.MaskBar.AppearanceChecks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let appearance = AppAppearance(defaults: defaults)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 120),
                              styleMask: [.titled], backing: .buffered, defer: false)
        precondition(appearance.preference == .system)
        appearance.apply(to: window)
        precondition(window.appearance == nil)

        appearance.preference = .dark
        appearance.apply(to: window)
        precondition(window.appearance?.name == .darkAqua)
        precondition(NSApp.appearance == nil, "Window appearance must never mutate NSApp.appearance")
        precondition(panel.appearance == nil, "Overlay panel must stay on system appearance")

        appearance.preference = .light
        appearance.apply(to: window)
        precondition(window.appearance?.name == .aqua)

        let restored = AppAppearance(defaults: defaults)
        precondition(restored.preference == .light, "Appearance preference must persist across launches")

        appearance.preference = .system
        appearance.apply(to: window)
        precondition(window.appearance == nil)
    }

    @MainActor private static func render(alias: String, theme: OverlayTheme, background: MatchedBackground?, width: CGFloat = 160) -> NSBitmapImageRep {
        let view = NameView(frame: NSRect(x: 0, y: 0, width: width, height: 28))
        view.alias = alias
        view.settings.theme = theme
        view.matchedBackground = background
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }
}

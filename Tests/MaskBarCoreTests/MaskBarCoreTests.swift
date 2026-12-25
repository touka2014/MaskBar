import Foundation
import CoreGraphics
import Testing
import MaskBarCore

@Suite("MaskBarCore Tests")
struct MaskBarCoreTests {
    @Test func menuPreviewPreservesNativeGapsAndNeverOverlapsTheMask() {
        let items = [
            PreviewMenuItem(title: "File", offset: 0, width: 42),
            PreviewMenuItem(title: "Edit", offset: 42, width: 44),
            PreviewMenuItem(title: "View", offset: 86, width: 50)
        ]
        for end: CGFloat in [68, 106, 117, 152, 168, 552] {
            let slots = PreviewMenuItem.positions(items, nameEnd: 106, maskEnd: end, availableWidth: 700)
            #expect(slots.count == 3)
            #expect(slots[0].minX == max(end, 106))
            #expect(slots[1].minX == slots[0].maxX)
            #expect(slots[2].minX == slots[1].maxX)
        }
        let clipped = PreviewMenuItem.positions(items, nameEnd: 106, maskEnd: 152, availableWidth: 235)
        #expect(clipped.count == 1)
        #expect(clipped.first?.maxX == 194)
        let empty = PreviewMenuItem.positions(items, nameEnd: 106, maskEnd: 500, availableWidth: 440)
        #expect(empty.isEmpty)
    }

    @Test func inspectionUsesReservedStrip() {
        // The Dock reduces the usable width. A negative origin simulates a left display.
        let screen = CGRect(x: -1440, y: 200, width: 1440, height: 900)
        let visible = CGRect(x: -1380, y: 200, width: 1380, height: 867)
        let name = CGRect(x: -1396, y: 1071, width: 73, height: 24)
        let bar = CGRect(x: -1440, y: 1067, width: 1440, height: 33)
        #expect(OverlayGeometry.inspectionStrip(for: name, screen: screen, visibleFrame: visible) == bar)
        #expect(OverlayGeometry.inspectionStrip(for: name, screen: screen, visibleFrame: screen) == nil)
        let overhang = CGRect(x: name.minX, y: screen.maxY - 16 - 48, width: name.width, height: 48)
        #expect(OverlayGeometry.isNameRegion(overhang, on: screen))
        #expect(OverlayGeometry.inspectionStrip(for: overhang, screen: screen, visibleFrame: visible) == nil)
    }

    @Test func damagedSettingPreservesOtherRulesAndBlankMask() {
        let suite = "MaskBar.recovery.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let original = Data(#"""
        {"enabled":false,"manualWidth":"bad","rules":[
          {"bundleIdentifier":"a","applicationName":"Notes","alias":"{1}%"},
          {"alias":7},
          {"bundleIdentifier":"b","applicationName":"Editor","alias":""}]}
        """#.utf8)
        prefs.set(original, forKey: SettingsStore.key)
        let recovered = SettingsStore.load(from: prefs, defaultAlias: "Finder")
        #expect(!recovered.enabled)
        #expect(recovered.manualWidth == 100)
        #expect(recovered.defaultAlias == "Finder")
        #expect(recovered.rules.count == 2)
        #expect(recovered.mask(for: "a") == .masked("{1}%"))
        #expect(recovered.mask(for: "b") == .masked(""))
        #expect(SettingsStore.load(from: prefs, defaultAlias: "Notes") == recovered)
        #expect(prefs.data(forKey: SettingsStore.recoveryKey) == original)
        prefs.set("invalid storage type", forKey: SettingsStore.key)
        _ = SettingsStore.load(from: prefs, defaultAlias: "Finder")
        #expect(prefs.string(forKey: SettingsStore.recoveryKey) == "invalid storage type")
    }

    @Test func partialSettingsPreserveAliases() throws {
        let data = Data(#"{"defaultAlias":"Keep me","theme":"futureTheme","positionMode":"futureMode","fontSize":1e100,"rules":[{"bundleIdentifier":"app.editor","applicationName":"Editor","alias":"My notes"}]}"#.utf8)
        let settings = try JSONDecoder().decode(OverlaySettings.self, from: data)
        #expect(settings.defaultAlias == "Keep me")
        #expect(settings.mask(for: "app.editor") == .masked("My notes"))
        #expect(settings.theme == .matched)
        #expect(settings.positionMode == .automatic)
        #expect(settings.fontSize == 18)
        #expect(settings.manualHeight == 24)
        #expect(settings.toggleHotkey == .defaultToggle)
    }

    @Test func settingsNormalizeInvalidEdits() {
        var settings = OverlaySettings()
        settings.defaultAlias = "  Leave my text {0}%  "
        settings.fontSize = .infinity
        settings.manualX = .nan
        settings.manualTop = -100
        settings.manualWidth = -.infinity
        settings.manualHeight = 1e100
        settings.toggleHotkey = HotkeyShortcut(keyCode: 999, command: false, option: false, control: false, shift: false)
        settings.settingsHotkey = HotkeyShortcut(keyCode: 999, command: false, option: false, control: false, shift: false)
        settings.rules = [
            AliasRule(bundleIdentifier: "app.one", applicationName: "One", alias: "first"),
            AliasRule(bundleIdentifier: "app.one", applicationName: "One", alias: "second"),
            AliasRule(bundleIdentifier: "", applicationName: "Invalid", alias: "skip")
        ]
        let normalized = settings.normalized()
        #expect(normalized.defaultAlias == settings.defaultAlias)
        #expect(normalized.fontSize == 13)
        #expect(normalized.manualX == 52)
        #expect(normalized.manualTop == 0)
        #expect(normalized.manualWidth == 100)
        #expect(normalized.manualHeight == 48)
        #expect(normalized.hideDockIcon == true)
        #expect(normalized.toggleHotkey == .defaultToggle)
        #expect(normalized.settingsHotkey == .defaultSettings)
        #expect(normalized.rules.count == 1)
        #expect(normalized.mask(for: "app.one") == .masked("first"))
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(screen.contains(OverlayGeometry.manualRect(settings: settings, screen: screen)))
        #expect(OverlayGeometry.manualRect(settings: settings, screen: .zero) == .zero)
    }

    @Test func unreadableSettingsBackupAndExplicitTheme() throws {
        let suite = "io.github.touka2014.MaskBar.CoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let broken = Data("{broken settings".utf8)
        defaults.set(broken, forKey: SettingsStore.key)
        let fresh = SettingsStore.load(from: defaults, defaultAlias: "Finder")
        #expect(fresh.defaultAlias == "Finder")
        #expect(defaults.data(forKey: SettingsStore.recoveryKey) == broken)
        _ = SettingsStore.load(from: defaults, defaultAlias: "unused")
        #expect(defaults.data(forKey: SettingsStore.recoveryKey) == broken)

        defaults.removeObject(forKey: "backgroundMatchingIntroduced")
        var userChoice = fresh
        userChoice.theme = .system
        SettingsStore.save(userChoice, to: defaults)
        #expect(SettingsStore.load(from: defaults, defaultAlias: "unused").theme == .system)
        #expect(defaults.object(forKey: "backgroundMatchingIntroduced") == nil)
    }

    @Test func firstLaunchFlagIsConsumedOnce() {
        let suite = "MaskBar.firstLaunch.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(SettingsStore.consumeFirstLaunch(in: defaults))
        #expect(!SettingsStore.consumeFirstLaunch(in: defaults))
    }

    @Test func targetGenerationRejectsReturningGeometry() {
        func target(_ width: CGFloat, display: UInt32 = 1, scale: Double = 2) -> OverlayTarget {
            OverlayTarget(processID: 42, displayID: display,
                          rect: CGRect(x: 44, y: 867, width: width, height: 33), scale: scale)
        }
        var state = OverlayTargetState()
        let firstActivated = state.activate(target(80))
        #expect(firstActivated)
        let startedAtA = state.generation
        let sameTargetActivated = state.activate(target(80))
        #expect(!sameTargetActivated)
        #expect(state.generation == startedAtA)
        let resizedActivated = state.activate(target(120))
        #expect(resizedActivated)
        let returnedActivated = state.activate(target(80))
        #expect(returnedActivated)
        #expect(state.generation != startedAtA)
        let beforeHiding = state.generation
        state.invalidate()
        #expect(state.target == nil)
        state.activate(target(80))
        #expect(state.generation != beforeHiding)
        let displayChanged = state.activate(target(80, display: 2))
        #expect(displayChanged)
        let scaleChanged = state.activate(target(80, display: 2, scale: 1))
        #expect(scaleChanged)
    }

    @Test func inspectionTimeoutAndReplacement() {
        let now = ContinuousClock.now
        var requests = InspectionRequestState()
        let first = requests.start(at: now)
        let second = requests.start(at: now + .seconds(1))
        #expect(!requests.isCurrent(first, at: now + .seconds(2)))
        #expect(requests.isCurrent(second, at: now + .seconds(2)))
        #expect(!requests.isCurrent(second, at: second.deadline))
        let expired = requests.expire(at: second.deadline)
        #expect(expired)
        #expect(requests.request == nil)
        let third = requests.start(at: now)
        requests.cancel()
        #expect(!requests.isCurrent(third, at: now))
    }

    @Test func menuVisibilityOnTargetDisplay() {
        let display = CGRect(x: -1470, y: -100, width: 1470, height: 956)
        let bar = CGRect(x: -1470, y: -100, width: 1470, height: 33)
        let item = CGRect(x: -149, y: -100, width: 151, height: 33)
        #expect(MenuBarLayout.isVisible(on: display, bars: [bar], statusItems: [item]))
        #expect(!MenuBarLayout.isVisible(on: display, bars: [bar], statusItems: []))
        #expect(!MenuBarLayout.isVisible(on: display, bars: [bar], statusItems: [item.offsetBy(dx: 1470, dy: 0)]))
        #expect(!MenuBarLayout.isVisible(on: display, bars: [bar.offsetBy(dx: 100, dy: 0)], statusItems: [item]))
        #expect(!MenuBarLayout.isVisible(on: display, bars: [bar.offsetBy(dx: 0, dy: -27)], statusItems: [item]))
        #expect(!MenuBarLayout.isVisible(on: display, bars: [], statusItems: [item]))
    }

    @Test func menuLayoutRejectsMissingChildren() {
        let apple = CGRect(x: 12, y: 0, width: 32, height: 33)
        let name = CGRect(x: 44, y: 0, width: 80, height: 33)
        let file = CGRect(x: 124, y: 0, width: 40, height: 33)
        #expect(MenuBarLayout.nameIndex(in: [apple, name, file]) == 1)
        #expect(MenuBarLayout.nameIndex(in: [apple, name]) == 1)
        #expect(MenuBarLayout.nameIndex(in: [apple, nil, file]) == nil)
        #expect(MenuBarLayout.nameIndex(in: [nil, name, file]) == nil)
        #expect(MenuBarLayout.nameIndex(in: [apple, name, nil]) == nil)
        #expect(MenuBarLayout.nameIndex(in: [name, apple, file]) == nil)
        #expect(MenuBarLayout.nameIndex(in: [apple, name, name]) == nil)
    }

    @Test func blankMaskAndExplicitExclusionAreDecoupled() {
        var settings = OverlaySettings()
        settings.defaultAlias = "Finder"
        settings.rules = [
            AliasRule(bundleIdentifier: "app.named", applicationName: "Named", alias: "Notes", isExcluded: false),
            AliasRule(bundleIdentifier: "app.blank", applicationName: "Blank", alias: "   ", isExcluded: false),
            AliasRule(bundleIdentifier: "app.excluded", applicationName: "Excluded", alias: "Unused", isExcluded: true)
        ]
        #expect(settings.mask(for: "app.named") == .masked("Notes"))
        #expect(settings.mask(for: "app.blank") == .masked(""))
        #expect(settings.mask(for: "app.excluded") == .excluded)
        #expect(settings.mask(for: "app.other") == .masked("Finder"))

        // Empty default alias masks unconfigured apps with a clean blank surface.
        settings.defaultAlias = "  "
        #expect(settings.mask(for: "app.other") == .masked(""))

        // Enabling onlyMappedApplications excludes unconfigured apps.
        settings.onlyMappedApplications = true
        #expect(settings.mask(for: "app.other") == .excluded)
        #expect(settings.mask(for: nil) == .excluded)
        #expect(settings.mask(for: "app.named") == .masked("Notes"))
        #expect(settings.mask(for: "app.blank") == .masked(""))
    }

    @Test func hotkeyFormattingAndValidation() {
        #expect(HotkeyShortcut.defaultToggle.displayString == "⌃⌥⌘M")
        #expect(HotkeyShortcut.defaultToggle.isValid)
        #expect(HotkeyShortcut.defaultSettings.displayString == "⌃⌥⌘,")
        #expect(HotkeyShortcut.defaultSettings.isValid)
        let noModifier = HotkeyShortcut(keyCode: 46, command: false, option: false, control: false, shift: false)
        #expect(!noModifier.isValid)
        let custom = HotkeyShortcut(keyCode: 49, command: true, option: false, control: false, shift: true)
        #expect(custom.isValid)
        #expect(custom.displayString == "⇧⌘Space")
    }

    @Test func systemLanguageSelectionAndOverrides() {
        for (tags, expected): ([String], InterfaceLanguage) in [
            (["en-US"], .english), (["zh-Hans-CN"], .chinese), (["zh_Hant_TW"], .chinese),
            (["ja-JP", "en"], .japanese), (["ko_KR"], .korean),
            (["fr-FR", "ja-JP", "en-US"], .japanese), (["de-DE"], .english), ([], .english)
        ] {
            #expect(InterfaceLanguage.matching(tags) == expected)
            #expect(LanguagePreference.system.resolved(preferredLanguages: tags) == expected)
        }
        #expect(LanguagePreference(savedValue: nil) == .system)
        #expect(LanguagePreference(savedValue: "future-language") == .system)
        #expect(LanguagePreference(savedValue: "ko").resolved(preferredLanguages: ["en-US"]) == .korean)
        #expect(LanguagePreference.japanese.resolved(preferredLanguages: ["zh-CN"]) == .japanese)
    }

    @Test func allTranslationsAndPlaceholdersAreComplete() throws {
        let expected = Set(LocalizationKey.allCases.map(\.rawValue))
        let english = try LocalizationCatalog.translations(for: .english)
        let regex = try NSRegularExpression(pattern: #"\{\d+\}"#)
        func placeholders(_ text: String) -> Set<String> {
            let source = text as NSString
            return Set(regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map {
                source.substring(with: $0.range)
            })
        }
        for language in InterfaceLanguage.allCases {
            let table = try LocalizationCatalog.translations(for: language)
            #expect(Set(table.keys) == expected)
            #expect(table["appName"] == "MaskBar")
            for key in LocalizationKey.allCases {
                let value = try #require(table[key.rawValue])
                #expect(!value.isEmpty)
                #expect(placeholders(value) == placeholders(english[key.rawValue]!))
                let message = LocalizedText(key, "A", "B", "C", "D")
                let rendered = LocalizationCatalog.text(message, language: language)
                #expect(rendered != key.rawValue)
                #expect(placeholders(rendered).isEmpty)
            }
        }
    }

    @Test func localizedMessagesPreserveUserTextAcrossLanguages() {
        let userName = "Notes {1} 100% 📝"
        let error = LocalizedText(.errorSystem, "CaptureDomain", "42")
        let message = LocalizedText.localized(.diagnosticCounts, [.literal("7"), .literal("1"), .literal("2"), error])
        var versions = Set<String>()
        for language in InterfaceLanguage.allCases {
            let text = LocalizationCatalog.text(LocalizedText(.covering, userName), language: language)
            #expect(text.contains(userName))
            #expect(LocalizationCatalog.text(.literal(userName), language: language) == userName)
            let diagnostic = LocalizationCatalog.text(message, language: language)
            #expect(diagnostic.contains("CaptureDomain") && diagnostic.contains("42"))
            versions.insert(diagnostic)
        }
        #expect(versions.count == 4)
        #expect(LocalizationCatalog.format("{1} / {0} / {1}", arguments: ["{1}%", "B"]) == "B / {1}% / B")
    }

    @Test func coordinateConversionAcrossDisplays() {
        let primaryTop: CGFloat = 900
        #expect(OverlayGeometry.cocoaRect(fromAX: CGRect(x: 50, y: 0, width: 100, height: 24), primaryTop: primaryTop)
                == CGRect(x: 50, y: 876, width: 100, height: 24))
        let above = OverlayGeometry.cocoaRect(fromAX: CGRect(x: 50, y: -1080, width: 100, height: 24), primaryTop: primaryTop)
        #expect(above == CGRect(x: 50, y: 1956, width: 100, height: 24))
        #expect(OverlayGeometry.isNameRegion(above, on: CGRect(x: 0, y: 900, width: 1920, height: 1080)))
        let left = OverlayGeometry.cocoaRect(fromAX: CGRect(x: -1230, y: 200, width: 100, height: 24), primaryTop: primaryTop)
        #expect(left == CGRect(x: -1230, y: 676, width: 100, height: 24))
        #expect(OverlayGeometry.isNameRegion(left, on: CGRect(x: -1280, y: -20, width: 1280, height: 720)))
    }

    @Test func rejectsGeometryThatCouldCoverDocumentContent() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(OverlayGeometry.isNameRegion(CGRect(x: 50, y: 876, width: 100, height: 24), on: screen))
        #expect(!OverlayGeometry.isNameRegion(CGRect(x: 50, y: 400, width: 100, height: 24), on: screen))
        #expect(!OverlayGeometry.isNameRegion(CGRect(x: 1400, y: 876, width: 100, height: 24), on: screen))
        #expect(!OverlayGeometry.isNameRegion(CGRect(x: 50, y: 876, width: 800, height: 24), on: screen))
        #expect(!OverlayGeometry.isNameRegion(CGRect(x: 50, y: 800, width: 100, height: 100), on: screen))
    }

    @Test func manualCalibrationStaysWithinScreenBounds() {
        var settings = OverlaySettings()
        settings.manualX = 5000
        settings.manualWidth = 4000
        settings.manualTop = -100
        settings.manualHeight = 200
        let screen = CGRect(x: -1280, y: 0, width: 1280, height: 720)
        let rect = OverlayGeometry.manualRect(settings: settings, screen: screen)
        #expect(rect.maxX == screen.maxX)
        #expect(rect.maxY == screen.maxY)
        #expect(rect.width == 8)
        #expect(rect.height == 48)
    }

    @Test func settingsRoundTripPreservesRulesAndPrivacyOptions() throws {
        var settings = OverlaySettings()
        settings.positionMode = .manual
        settings.theme = .custom
        settings.manualX = 62
        settings.hideDockIcon = false
        settings.hideMenuBarIcon = true
        settings.hotkeyEnabled = false
        settings.toggleHotkey = HotkeyShortcut(keyCode: 8, command: true, option: true, control: false, shift: true)
        settings.settingsHotkey = HotkeyShortcut(keyCode: 47, command: true, option: true, control: false, shift: false)
        settings.rules = [
            AliasRule(bundleIdentifier: "com.example.editor", applicationName: "Editor", alias: "Notes", isExcluded: false),
            AliasRule(bundleIdentifier: "com.example.hidden", applicationName: "Hidden", alias: "", isExcluded: false),
            AliasRule(bundleIdentifier: "com.example.skip", applicationName: "Skip", alias: "Keep", isExcluded: true)
        ]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(OverlaySettings.self, from: data) == settings)
    }

    @Test func backgroundReconstructionRemovesTextAndPreservesGradient() {
        for scale in [1, 2] {
            for lightBackground in [false, true] {
                let width = 160 * scale, height = 28 * scale
                var clean = [UInt8](repeating: 255, count: width * height * 4)
                for y in 0..<height {
                    for x in 0..<width {
                        for c in 0..<3 {
                            let base = lightBackground ? 175.0 : 25.0
                            let value = base + 35 * Double(x) / Double(width - 1) + 15 * Double(y) / Double(height - 1) + Double(c) * 5
                            clean[(y * width + x) * 4 + c] = UInt8(value.rounded())
                        }
                    }
                }
                var withText = clean
                for y in 8 * scale..<21 * scale {
                    for x in 12 * scale..<90 * scale where (x / scale) % 10 < 5 {
                        for c in 0..<3 { withText[(y * width + x) * 4 + c] = lightBackground ? 0 : 255 }
                    }
                }
                let rebuilt = BackgroundReconstruction.reconstruct(rgba: withText, width: width, height: height, scale: Double(scale))!
                let maxError = zip(clean, rebuilt.rgba).map { abs(Int($0.0) - Int($0.1)) }.max()!
                #expect(maxError <= 3)
                #expect(rebuilt.lightText == !lightBackground)
                #expect(stride(from: 3, to: rebuilt.rgba.count, by: 4).allSatisfy { rebuilt.rgba[$0] == 255 })
            }
        }
    }

    @Test func backgroundReconstructionRejectsInvalidBuffers() {
        #expect(BackgroundReconstruction.reconstruct(rgba: [], width: 100, height: 26, scale: 2) == nil)
        #expect(BackgroundReconstruction.reconstruct(rgba: [], width: Int.max, height: Int.max, scale: 2) == nil)
        #expect(BackgroundReconstruction.reconstruct(rgba: [UInt8](repeating: 0, count: 12 * 12 * 4), width: 12, height: 12, scale: .nan) == nil)
        #expect(BackgroundReconstruction.reconstruct(rgba: [UInt8](repeating: 0, count: 12 * 12 * 4), width: 12, height: 12, scale: Double.greatestFiniteMagnitude) == nil)
    }

    @Test func inkTouchingCaptureEdgesDoesNotBecomeStripes() {
        let width = 200, height = 48
        for base: UInt8 in [45, 210] {
            var input = [UInt8](repeating: 255, count: width * height * 4)
            for i in stride(from: 0, to: input.count, by: 4) {
                for c in 0..<3 { input[i + c] = base }
            }
            for y in 0..<height {
                for x in 0..<width {
                    if (y > height - 8 && x > 20 && x < 150 && x % 14 < 4) || (x < 5 && y > 20 && y < 26) {
                        for c in 0..<3 { input[(y * width + x) * 4 + c] = base > 100 ? 0 : 255 }
                    }
                }
            }
            let output = BackgroundReconstruction.reconstruct(rgba: input, width: width, height: height, scale: 2)!
            #expect(stride(from: 0, to: output.rgba.count, by: 4).allSatisfy { abs(Int(output.rgba[$0]) - Int(base)) <= 1 })
        }
    }

    @Test func curvedBackgroundMeetsAllFourEdges() {
        for scale in [1, 2] {
            let w = 127 * scale, h = 33 * scale
            var original = [UInt8](repeating: 255, count: w * h * 4)
            for y in 0..<h {
                for x in 0..<w {
                    let u = Double(x) / Double(w - 1), v = Double(y) / Double(h - 1)
                    for c in 0..<3 {
                        original[(y * w + x) * 4 + c] = UInt8((160 + Double(c) * 18 + 27 * u * u + 11 * v * v).rounded())
                    }
                }
            }
            var ink = original
            for y in 9 * scale..<23 * scale {
                for x in 12 * scale..<100 * scale where x % (8 * scale) < 3 * scale {
                    for c in 0..<3 { ink[(y * w + x) * 4 + c] = 0 }
                }
            }
            let result = BackgroundReconstruction.reconstruct(rgba: ink, width: w, height: h, scale: Double(scale))!
            for y in 0..<h {
                for x in 0..<w {
                    for c in 0..<3 {
                        let delta = abs(Int(result.rgba[(y * w + x) * 4 + c]) - Int(original[(y * w + x) * 4 + c]))
                        #expect(delta <= 2)
                        if x == 0 || y == 0 || x == w - 1 || y == h - 1 { #expect(delta == 0) }
                    }
                }
            }
        }
    }

    @Test func changesInTheSampleResetTheCaptureInterval() {
        var recovery = SamplingRecovery()
        let now = ContinuousClock.now
        for _ in 0..<3 { _ = recovery.succeeded(at: now) }
        #expect(recovery.succeeded(at: now, changed: true) == 1.5)
        #expect(recovery.succeeded(at: now, changed: true) == 1.5)
        #expect(recovery.succeeded(at: now) == 5)
        #expect(recovery.succeeded(at: now) == 12)
    }

    @Test func samplingRecoveryAdaptsIntervalAndDoesNotFlashStaleImages() {
        var recovery = SamplingRecovery()
        let start = ContinuousClock.now
        #expect(!recovery.allowsSolidFallback(at: start + .seconds(60)))
        #expect(!recovery.failed(at: start, permissionGranted: true).keepBackground)
        #expect(!recovery.failed(at: start + .seconds(2), permissionGranted: true).keepBackground)
        #expect(!recovery.allowsSolidFallback(at: start + .seconds(4.99)))
        #expect(recovery.allowsSolidFallback(at: start + .seconds(5)))

        // Adaptive steady-state cadence: 1.5s -> 5.0s -> 12.0s
        #expect(recovery.succeeded(at: start) == 1.5)
        #expect(recovery.succeeded(at: start + .seconds(1.5)) == 5.0)
        #expect(recovery.succeeded(at: start + .seconds(6.5)) == 12.0)
        #expect(recovery.succeeded(at: start + .seconds(18.5)) == 12.0)
        #expect(!recovery.allowsSolidFallback(at: start + .seconds(60)))

        let temporary = recovery.failed(at: start + .seconds(19.0), permissionGranted: true)
        #expect(temporary.keepBackground)
        #expect(temporary.retryDelay == 0.35)
        #expect(recovery.consecutiveSuccesses == 0)
        let expiredEarly = recovery.expireRetainedBackground(at: start + .seconds(23.49))
        #expect(!expiredEarly)
        let expiredOnTime = recovery.expireRetainedBackground(at: start + .seconds(23.5))
        #expect(expiredOnTime)
        #expect(recovery.allowsSolidFallback(at: start + .seconds(23.5)))
        let expiredAgain = recovery.expireRetainedBackground(at: start + .seconds(25))
        #expect(!expiredAgain)

        _ = recovery.succeeded(at: start)
        #expect(!recovery.failed(at: start + .seconds(1), permissionGranted: false).keepBackground)
        #expect(!recovery.failed(at: start + .seconds(5.1), permissionGranted: true).keepBackground)
        for _ in 0..<20 {
            #expect(recovery.failed(at: start + .seconds(10), permissionGranted: true).retryDelay <= 3)
        }
        #expect(recovery.succeeded(at: start + .seconds(20)) == 1.5)
        #expect(recovery.consecutiveFailures == 0)

        recovery = SamplingRecovery()
        #expect(!recovery.failed(at: start + .seconds(21), permissionGranted: true).keepBackground)
    }

    @Test func wallpaperPatternSurvivesOutsideTextRepairs() {
        let w = 254, h = 66
        for light in [false, true] {
            var background = [UInt8](repeating: 255, count: w * h * 4)
            for y in 0..<h {
                for x in 0..<w {
                    let dx = Double(x - 145) / 120, dy = Double(y + 52) / 90
                    let curve = max(0, 1 - sqrt(dx * dx + dy * dy))
                    let base: [Double] = light ? [222, 211, 248] : [28, 35, 70]
                    let change: [Double] = light ? [-70, -105, -12] : [22, -15, 50]
                    for c in 0..<3 { background[(y * w + x) * 4 + c] = UInt8((base[c] + curve * change[c]).rounded()) }
                }
            }
            var input = background
            var ink = Set<Int>()
            for y in 21..<45 {
                for x in 27..<185 where x % 16 < 5 {
                    ink.insert(y * w + x)
                    for c in 0..<3 { input[(y * w + x) * 4 + c] = light ? 0 : 255 }
                }
            }
            let result = BackgroundReconstruction.reconstruct(rgba: input, width: w, height: h, scale: 2)!
            #expect(result.lightText == !light)
            for y in 0..<h {
                for x in 0..<w {
                    let nearInk = (max(0, y - 2)...min(h - 1, y + 2)).contains { yy in
                        (max(0, x - 2)...min(w - 1, x + 2)).contains { ink.contains(yy * w + $0) }
                    }
                    for c in 0..<3 {
                        let error = abs(Int(result.rgba[(y * w + x) * 4 + c]) - Int(background[(y * w + x) * 4 + c]))
                        if !nearInk { #expect(error == 0) }
                        else { #expect(error < 15) }
                    }
                }
            }
        }
    }

    @Test func interfaceAppearanceDefaultsAndRestores() {
        #expect(InterfaceAppearance(savedValue: nil) == .system)
        #expect(InterfaceAppearance(savedValue: "unknown") == .system)
        #expect(InterfaceAppearance(savedValue: "light") == .light)
        #expect(InterfaceAppearance(savedValue: "dark") == .dark)
        #expect(InterfaceAppearance(savedValue: "system") == .system)
    }
}

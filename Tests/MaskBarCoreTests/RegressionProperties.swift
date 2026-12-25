import Foundation
import Testing
import MaskBarCore

/// Fixed seeds make failures replayable. Each operation also checks the prefix
/// of its trace so a failing sequence can be truncated at the first mismatch.
private struct Samples {
    var seed: UInt64
    mutating func pick(_ limit: Int) -> Int {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Int((seed >> 32) % UInt64(limit))
    }
    mutating func number() -> Double {
        [.nan, .infinity, -.infinity, -0.125, 0, 15.5, 64, 501, Double(pick(1200)-300)][pick(9)]
    }
    mutating func name() -> String {
        ["", " ", "  Notes\n", "日本語", "{1}% 👩‍💻", "예시", "  中文 ", "\u{a0}e\u{301}", "A\u{2028}"][pick(9)]
    }
}

@Suite("Generated regression properties")
struct RegressionProperties {
    @Test(arguments: 1...12)
    func captureSourcesNeverMixTwoEnumerations(seed: Int) throws {
        var g = Samples(seed: UInt64(seed)), sources = CaptureSources<Int, Int>()
        var time = ContinuousClock.now
        for index in 0..<100 {
            let old = sources.generation
            if g.pick(3) == 0 { sources.invalidate() }
            let missing = g.pick(4) == 0
            let token = sources.generation
            let accepted = sources.replace(token, displays: [index, index + 1],
                                           overlay: missing ? nil : index, at: time)
            #expect(accepted == !missing)
            let late = sources.replace(old, displays: [-1], overlay: -1, at: time)
            #expect(!late)
            let snapshot = sources.current(at: time)
            if missing { #expect(snapshot == nil) }
            else {
                let valid = try #require(snapshot)
                #expect(valid.overlay == index && valid.displays == [index, index + 1])
                #expect(sources.current(at: time + .seconds(5) - .nanoseconds(1))?.overlay == index)
            }
            #expect(sources.current(at: time + .seconds(5)) == nil)
            if g.pick(2) == 1 {
                sources.invalidate()
                #expect(sources.current(at: time) == nil)
            }
            time += .seconds(6)
        }
    }

    @Test(arguments: 1...16)
    func lateFrameUsesOnlyTheLiveTargetAndRule(seed: Int) {
        var g = Samples(seed: UInt64(seed)), targets = OverlayTargetState()
        for i in 0..<128 {
            let rect = CGRect(x: 44, y: 923, width: 25 + g.pick(240), height: 33)
            let a = OverlayTarget(processID: 9, displayID: 1, rect: rect, scale: 2)
            targets.activate(a)
            let stamp = targets.generation
            var settings = OverlaySettings()
            settings.defaultAlias = "Old"
            func alias(_ foreground: Int32? = 9, awake: Bool = true, active: Bool = true) -> String? {
                targets.currentAlias(stamp, pid: 9, rect: rect, foreground: foreground,
                                     bundleIdentifier: "lab.test", settings: settings,
                                     sessionActive: active, displayAwake: awake)
            }
            #expect(alias() == "Old")
            let replacement = i.isMultiple(of: 2) ? "" : "New \(i)"
            settings.rules = [AliasRule(bundleIdentifier: "lab.test", applicationName: "Test", alias: replacement)]
            #expect(alias() == replacement)
            #expect(alias(nil) == nil && alias(10) == nil)
            #expect(alias(awake: false) == nil && alias(active: false) == nil)
            settings.editRule("lab.test", excluded: true)
            #expect(alias() == nil)
            settings.rules = []
            settings.onlyMappedApplications = true
            #expect(alias() == nil)
            settings.onlyMappedApplications = false
            settings.enabled = false
            #expect(alias() == nil)
            settings.enabled = true
            settings.theme = .system
            #expect(alias() == nil)
            settings.theme = .matched
            let change = g.pick(4)
            targets.activate(OverlayTarget(processID: change == 0 ? 10 : 9, displayID: change == 1 ? 2 : 1,
                                           rect: change == 2 ? rect.offsetBy(dx: 1, dy: 0) : rect,
                                           scale: change == 3 ? 1 : 2))
            #expect(alias() == nil)
            targets.activate(a)
            #expect(alias() == nil)
        }
    }

    @Test(arguments: 1...12)
    func backgroundPreviewCoalescesWithoutDelayingForeground(seed: Int) {
        var g = Samples(seed: UInt64(seed)), redraw = PreviewRedraw()
        var previous: UUID?
        for _ in 0..<100 {
            let action = redraw.change(deferred: true)
            guard case .schedule(let ticket) = action else {
                Issue.record("First change lost")
                return
            }
            if let previous {
                let stale = redraw.flush(previous)
                #expect(!stale)
            }
            for _ in 0...g.pick(8) {
                let more = redraw.change(deferred: true)
                #expect(more == .none)
            }
            switch g.pick(3) {
            case 0:
                let activate = redraw.flush()
                #expect(activate)
            case 1:
                let foreground = redraw.change(deferred: false)
                #expect(foreground == .now)
            default:
                let deadline = redraw.flush(ticket)
                #expect(deadline)
            }
            let duplicate = redraw.flush(ticket)
            #expect(!duplicate)
            previous = ticket
        }
    }

    @Test(arguments: 1...12)
    func returningToSameSizeCannotReuseThePreviousFirstFrame(seed: Int) {
        var g = Samples(seed: UInt64(seed)), targets = OverlayTargetState()
        let now = ContinuousClock.now
        for _ in 0..<100 {
            let rect = CGRect(x: 44, y: 923, width: 22 + g.pick(300), height: 33)
            let a = OverlayTarget(processID: 1, displayID: 1, rect: rect, scale: 2)
            let b = OverlayTarget(processID: 2, displayID: 1, rect: rect, scale: 2)
            targets.activate(a)
            let old = targets.generation
            targets.activate(b)
            let middle = targets.generation
            targets.activate(a)
            var recovery = SamplingRecovery()
            for stamp in (g.pick(2) == 0 ? [middle, old] : [old, middle]) {
                let accepted = targets.accepts(stamp, pid: a.processID, rect: rect)
                let visible = SamplingRecovery.canPresent(theme: .matched, hasSample: accepted,
                                                          fallback: recovery.allowsSolidFallback(at: now))
                #expect(!visible)
            }
            _ = recovery.failed(at: now, permissionGranted: true)
            let before = now + .milliseconds(g.pick(5000))
            #expect(!SamplingRecovery.canPresent(theme: .matched, hasSample: false,
                                                 fallback: recovery.allowsSolidFallback(at: before)))
            let fresh = targets.accepts(targets.generation, pid: a.processID, rect: rect)
            #expect(SamplingRecovery.canPresent(theme: .matched, hasSample: fresh, fallback: false))
        }
    }

    @Test(arguments: 1...12)
    func neighboringMenusRecoverWithoutMovingTheName(seed: Int) throws {
        var g = Samples(seed: UInt64(seed)), state = PreviewMenuRefresh()
        let a = OverlayTarget(processID: 12, displayID: 1, rect: CGRect(x: 44, y: 0, width: 53, height: 33), scale: 2)
        var now = ContinuousClock.now
        var expected: [PreviewMenuItem]?
        var failures = 0
        for step in 0..<100 {
            let idTicket = state.begin(target: a, title: "Atlas", at: now)
            let id = try #require(idTicket)
            let simultaneous = state.begin(target: a, title: "Atlas", at: now + .seconds(10))
            #expect(simultaneous == nil)
            let previous = expected
            let kind = step < 6 ? 0 : step < 8 ? 2 : g.pick(4)
            let result: [PreviewMenuItem]?
            if kind == 0 {
                result = nil
                failures += 1
                if failures >= 3 { expected = nil }
            } else {
                result = kind == 1 ? [] : [PreviewMenuItem(title: step % 2 == 0 ? "File" : "Project",
                                                           offset: CGFloat(g.pick(8)), width: CGFloat(25 + g.pick(70)))]
                expected = result
                failures = 0
            }
            now += .milliseconds(g.pick(125))
            let changed = state.finish(id, items: result, at: now)
            #expect(changed == (expected != previous))
            #expect(state.items == expected)
            let duplicate = state.finish(id, items: [], at: now)
            #expect(!duplicate && state.items == expected)
            now += .milliseconds([2000, 350, 700, 1400, 2800][min(failures, 4)])
            let early = state.begin(target: a, title: "Atlas", at: now - .nanoseconds(1))
            #expect(early == nil)
        }
    }

    @Test(arguments: 0..<5)
    func stalePreviewCannotWinAfterReturningToTheSameName(change: Int) throws {
        let rect = CGRect(x: 44, y: 0, width: 53, height: 33)
        let a = OverlayTarget(processID: 9, displayID: 1, rect: rect, scale: 2)
        let b = OverlayTarget(processID: change == 0 ? 10 : 9, displayID: change == 1 ? 2 : 1,
                              rect: change == 2 ? rect.offsetBy(dx: 1, dy: 0) : rect, scale: change == 3 ? 1 : 2)
        var state = PreviewMenuRefresh()
        let now = ContinuousClock.now
        let oldTicket = state.begin(target: a, title: "Atlas", at: now)
        let old = try #require(oldTicket)
        let middleTicket = state.begin(target: b, title: change == 4 ? "Other" : "Atlas", at: now)
        let middle = try #require(middleTicket)
        let currentTicket = state.begin(target: a, title: "Atlas", at: now)
        let current = try #require(currentTicket)
        for stale in [old, middle] {
            let changed = state.finish(stale, items: [], at: now)
            #expect(!changed && state.items == nil)
        }
        state.finish(current, items: [], at: now)
        #expect(state.items == [])
    }

    @Test(arguments: 1...12)
    func manualMaskStaysInsideBothTheStripAndMeasuredName(seed: Int) throws {
        var g = Samples(seed: UInt64(seed))
        for _ in 0..<160 {
            let screen = CGRect(x: g.pick(800) - 400, y: g.pick(900) - 450, width: 800, height: 700)
            let bar = CGFloat(16 + g.pick(49))
            let strip = CGRect(x: screen.minX, y: screen.maxY - bar, width: screen.width, height: bar)
            let apple = CGRect(x: screen.minX, y: strip.minY, width: 44, height: bar)
            let name = CGRect(x: apple.maxX + CGFloat(g.pick(4) - 1), y: strip.minY,
                              width: CGFloat(10 + g.pick(250)), height: bar)
            let next = CGRect(x: name.maxX + CGFloat(g.pick(4) - 1), y: strip.minY, width: 42, height: bar)
            let safe = try #require(MenuBarLayout.manualName(in: [apple, name, next]))
            #expect(MenuBarLayout.manualName(in: [apple, nil, next]) == nil)
            #expect(MenuBarLayout.manualName(in: [apple, name, nil]) == nil)
            var config = OverlaySettings()
            config.manualX = Double(g.pick(301))
            config.manualWidth = Double(8 + g.pick(493))
            config.manualTop = Double(g.pick(17))
            config.manualHeight = Double(16 + g.pick(33))
            let raw = try #require(ManualBounds(barHeight: bar, name: nil).mask(settings: config, screen: screen))
            #expect(strip.contains(raw))
            #expect(raw.width == config.manualWidth && raw.minX == screen.minX + config.manualX)
            let actual = ManualBounds(barHeight: bar, name: safe).mask(settings: config, screen: screen)
            let left = max(raw.minX, name.minX, apple.maxX), right = min(raw.maxX, name.maxX, next.minX)
            if right - left < 8 { #expect(actual == nil) }
            else {
                let mask = try #require(actual)
                #expect(raw.contains(mask) && name.contains(mask))
                #expect(mask.minX == left && mask.maxX == right && mask.height == raw.height)
            }
        }
    }

    @Test func manualRegressionCases() {
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let name = CGRect(x: 44, y: 923, width: 53, height: 33)
        let settings = OverlaySettings()
        let actual = ManualBounds(barHeight: 33, name: name).mask(settings: settings, screen: screen)
        #expect(actual == CGRect(x: 52, y: 932, width: 45, height: 24))
        for height in [CGFloat.nan, -.infinity, 15, 65, .infinity] {
            #expect(ManualBounds(barHeight: height, name: nil).mask(settings: settings, screen: screen) == nil)
        }
        for invalid in [CGRect.null, .zero, name.offsetBy(dx: -100, dy: 0), name.offsetBy(dx: 0, dy: -20)] {
            #expect(ManualBounds(barHeight: 33, name: invalid).mask(settings: settings, screen: screen) == nil)
        }
    }

    @Test(arguments: 1...16)
    func busyWorkWakesOnlyTheLatestLiveGeneration(seed: Int) {
        var g = Samples(seed: UInt64(seed)), state = OverlayTargetState()
        var placement = OverlayWorkGate(), capture = OverlayWorkGate()
        for cycle in 0..<100 {
            state.invalidate()
            let initial = state.generation
            let started = placement.begin(initial), sampling = capture.begin(initial)
            #expect(started && sampling)
            let changes = g.pick(10)
            for i in 0...changes {
                if i > 0 {
                    state.activate(OverlayTarget(processID: Int32(1 + (cycle + i) % 2), displayID: 1,
                                                 rect: CGRect(x: 44, y: 0, width: 53, height: 33), scale: 2))
                }
                for _ in 0...g.pick(3) {
                    let read = placement.begin(state.generation), sample = capture.begin(state.generation)
                    #expect(!read && !sample)
                }
            }
            let invalidated = g.pick(4) == 0
            if invalidated { state.invalidate() }
            let expected = changes > 0 && !invalidated
            let read = placement.finish(current: state.generation), sample = capture.finish(current: state.generation)
            #expect(read == expected && sample == expected)
            let twice = capture.finish(current: state.generation)
            #expect(!twice)
        }
    }

    @Test(arguments: 1...24)
    func rulesRemainOrderedAndMatchLinearOracle(seed: Int) throws {
        var g = Samples(seed: UInt64(seed)), settings = OverlaySettings()
        var reference: [AliasRule] = []
        for step in 0..<96 {
            let id = "app.\(g.pick(13))", name = g.name()
            switch g.pick(8) {
            case 0, 1, 2:
                let rule = AliasRule(bundleIdentifier: g.pick(12) == 0 ? "" : id, applicationName: name, alias: name)
                reference.append(rule)
                settings.rules.append(rule)
            case 3:
                reference.reverse()
                settings.rules.reverse()
            case 4:
                settings.rules.removeAll { $0.id == id }
                reference.removeAll { $0.id == id }
            case 5:
                if let i = reference.firstIndex(where: { $0.id == id }) {
                    reference[i].bundleIdentifier = "app.0"
                    settings.rules[i].bundleIdentifier = "app.0"
                }
            default:
                let flag = g.pick(2) == 0
                settings.editRule(id, alias: name, excluded: flag)
                if let i = reference.firstIndex(where: { $0.id == id }) {
                    reference[i].alias = name
                    reference[i].isExcluded = flag
                }
            }
            let copy = settings
            settings.onlyMappedApplications = g.pick(2) == 1
            settings.defaultAlias = g.name()
            var seen = Set<String>()
            reference = reference.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
            settings = settings.normalized(previous: copy)
            #expect(settings.rules == reference, "step \(step)")
            #expect(settings.normalized() == settings)
            if step.isMultiple(of: 7) {
                let data = try JSONEncoder().encode(settings)
                let reloaded = try JSONDecoder().decode(OverlaySettings.self, from: data)
                #expect(reloaded == settings)
                settings = reloaded
            }
            for key in [nil, id, "app.0", "unknown"] as [String?] {
                let rule = reference.first { $0.id == key }
                let text = (rule?.alias ?? settings.defaultAlias).trimmingCharacters(in: .whitespacesAndNewlines)
                let expected: MaskResolution = (rule?.isExcluded ?? settings.onlyMappedApplications) ? .excluded : .masked(text)
                #expect(settings.mask(for: key) == expected, "step \(step)")
            }
        }
    }

    @Test func recoveryPreservesIndependentFieldsAndBacksUpDamagedData() throws {
        let suite = "MaskBar.Tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for excluded in [true, false] {
            for field in ["enabled", "fontSize", "manualX", "theme", "hideDockIcon", "toggleHotkey"] {
                for position in 0...2 {
                    defaults.removePersistentDomain(forName: suite)
                    var rules: [Any] = [
                        ["bundleIdentifier":"a", "applicationName":"A", "alias":" ", "isExcluded":excluded] as [String:Any],
                        ["bundleIdentifier":"b", "applicationName":"B", "alias":"", "isExcluded":false] as [String:Any]
                    ]
                    rules.insert(["bad":true], at: position)
                    let raw = try JSONSerialization.data(withJSONObject: ["rules":rules, "defaultAlias":"{0}%", field:[1]])
                    defaults.set(raw, forKey: SettingsStore.key)
                    let s = SettingsStore.load(from: defaults, defaultAlias: "unused")
                    #expect(defaults.data(forKey: SettingsStore.recoveryKey) == raw)
                    #expect(s.defaultAlias == "{0}%")
                    #expect(s.mask(for: "a") == (excluded ? .excluded : .masked("")))
                    #expect(s.mask(for: "b") == .masked(""))
                    #expect(SettingsStore.load(from: defaults, defaultAlias: "other") == s)
                    #expect(defaults.data(forKey: SettingsStore.recoveryKey) == raw)
                }
            }
        }
    }

    @Test(arguments: 1...8)
    func geometryAndInspectionAreConfined(seed: Int) {
        var g = Samples(seed: UInt64(seed))
        for _ in 0..<200 {
            var s = OverlaySettings()
            s.manualX = g.number()
            s.manualTop = g.number()
            s.manualWidth = g.number()
            s.manualHeight = g.number()
            s.fontSize = g.number()
            let n = s.normalized()
            #expect(n == n.normalized() && (10...18).contains(n.fontSize))
            let screen = CGRect(x: g.pick(7000)-3500, y: g.pick(5000)-2500, width: g.pick(3000)+8, height: g.pick(2000)+16)
            let rect = OverlayGeometry.manualRect(settings: s, screen: screen)
            #expect(screen.contains(rect))
            #expect(OverlayGeometry.isNameRegion(rect, on: screen))
            let top = CGFloat(g.pick(2000))
            let flipped = OverlayGeometry.cocoaRect(fromAX: rect, primaryTop: top)
            #expect(OverlayGeometry.cocoaRect(fromAX: flipped, primaryTop: top) == rect)
            let reserve = CGFloat(g.pick(90))
            let visible = CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: max(0, screen.height-reserve))
            let strip = OverlayGeometry.inspectionStrip(for: rect, screen: screen, visibleFrame: visible)
            let allowed = (16...64).contains(reserve) && !visible.isEmpty && rect.minY >= visible.maxY
            #expect((strip != nil) == allowed)
            if let strip { #expect(strip.contains(rect) && strip.minY == visible.maxY && strip.maxY == screen.maxY) }
        }
    }

    @Test func fullScreenVisibilityAndAXOrdering() {
        for height in [16, 24, 33, 64] {
            for x in [-1920,0,1920] {
                let screen = CGRect(x:x, y:-100, width:1920, height:1080)
                let bar = CGRect(x:x, y:-100, width:1920, height:height)
                let item = CGRect(x:x+1600, y:-100, width:50, height:height)
                for shift in [-1920,0,1920] {
                    let visible = MenuBarLayout.isVisible(on: screen, bars: [bar], statusItems: [item.offsetBy(dx: CGFloat(shift), dy: 0)])
                    #expect(visible == (shift == 0))
                }
                #expect(!MenuBarLayout.isVisible(on: screen, bars: [bar], statusItems: []))
                #expect(!MenuBarLayout.isVisible(on: screen, bars: [], statusItems: [item]))
                let menus: [CGRect?] = [10,44,106].enumerated().map { i, offset in
                    CGRect(x: x+offset, y:-100, width:[34,62,42][i], height:height)
                }
                for index in menus.indices {
                    for w in [CGFloat.nan, -.infinity, .infinity, 0, -1] {
                        var invalid = menus
                        invalid[index]?.size.width = w
                        #expect(MenuBarLayout.nameIndex(in: invalid) == nil)
                    }
                }
                for bits in 0..<8 {
                    let read = menus.indices.map { bits & (1 << $0) == 0 ? menus[$0] : nil }
                    #expect(MenuBarLayout.nameIndex(in: read) == (bits == 0 ? 1 : nil))
                }
            }
        }
    }

    @Test func previewNeverPaintsPartialOrOverlappingNeighbors() {
        var g = Samples(seed: 90)
        for _ in 0..<1500 {
            let name = CGFloat(44 + g.pick(500)), mask = CGFloat(g.pick(801))
            let limit = CGFloat(g.pick(1000))
            var dx: CGFloat = 0
            let items = (0..<8).map { i in
                let width = CGFloat(g.pick(80)+10)
                let item = PreviewMenuItem(title:"\(i)", offset:dx, width:width)
                dx += width + CGFloat(g.pick(18))
                return item
            }
            let frames = PreviewMenuItem.positions(items, nameEnd:name, maskEnd:mask, availableWidth:limit)
            let origin = max(name, mask)
            #expect(frames.count == items.prefix { origin + $0.offset + $0.width <= limit }.count)
            for (i,f) in frames.enumerated() {
                #expect(f.minX == origin + items[i].offset && f.width == items[i].width)
                #expect(f.minX >= (i == 0 ? origin : frames[i-1].maxX) && f.maxX <= limit)
            }
        }
    }

    @Test func generationsExpiryCancellationAndReplacement() {
        var g = Samples(seed: 91), targets = OverlayTargetState(), requests = InspectionRequestState()
        let now = ContinuousClock.now
        for i in 0..<400 {
            let a = OverlayTarget(processID:1, displayID:2, rect:CGRect(x:44,y:0,width:62,height:33), scale:2)
            let b = OverlayTarget(processID:i%4 == 0 ? 2 : 1, displayID:i%4 == 1 ? 3 : 2,
                                  rect:i%4 == 2 ? a.rect.offsetBy(dx:1,dy:0) : a.rect, scale:i%4 == 3 ? 1 : 2)
            targets.activate(a)
            let stamp = targets.generation
            let changed = targets.activate(a)
            #expect(!changed)
            #expect(targets.accepts(stamp, pid:1, rect:a.rect))
            if g.pick(2) == 0 { targets.invalidate() } else { targets.activate(b) }
            targets.activate(a)
            #expect(!targets.accepts(stamp, pid:1, rect:a.rect))
            let r = requests.start(at:now)
            let delay = g.pick(90002)
            let t = now + .milliseconds(delay)
            #expect(requests.isCurrent(r, at:t) == (delay < 90000))
            if i.isMultiple(of:2) { requests.cancel() } else { requests.start(at:t) }
            #expect(!requests.isCurrent(r, at:t))
        }
    }

    @Test func noFlashAndRecovery() {
        for theme in OverlayTheme.allCases {
            for sample in [true,false] {
                for fallback in [true,false] {
                    let show = SamplingRecovery.canPresent(theme:theme, hasSample:sample, fallback:fallback)
                    #expect(!show == (theme == .matched && !sample && !fallback))
                }
            }
        }
        let start = ContinuousClock.now
        for elapsed in [0,1,349,350,4999,5000,5001,12000] {
            for success in [true,false] {
                for permission in [true,false] {
                    var state = SamplingRecovery()
                    if success { state.succeeded(at:start) }
                    let t = start + .milliseconds(elapsed)
                    let failure = state.failed(at:t, permissionGranted:permission)
                    #expect(failure.keepBackground == (success && permission && elapsed < 5000))
                    for i in 0..<16 {
                        let next = state.failed(at:t + .seconds(i), permissionGranted:permission)
                        #expect((0.35...3).contains(next.retryDelay))
                        if i >= 5 { #expect(!next.keepBackground && state.allowsSolidFallback(at:t + .seconds(i))) }
                    }
                    for delay in [1.5,5.0,12.0,12.0] {
                        let actual = state.succeeded(at:t + .seconds(20))
                        #expect(actual == delay)
                    }
                    let reset = state.succeeded(at:t + .seconds(21), changed:true)
                    #expect(reset == 1.5 && !state.allowsSolidFallback(at:t + .seconds(25)))
                }
            }
        }
    }

    @Test func recordingOnlyDeliversOnceToLatestRow() {
        var session = HotkeyRecording()
        for i in 0..<256 {
            let row: HotkeyRecording.Row = i.isMultiple(of:2) ? .settings : .toggle
            let old = session.start(row)
            let fresh = session.start(i.isMultiple(of:3) ? row : (row == .toggle ? .settings : .toggle))
            let stale = session.finish(old, with:.defaultToggle)
            #expect(stale == nil && session.current == fresh)
            if i.isMultiple(of:5) { session.cancel() }
            let candidate = HotkeyShortcut(keyCode:UInt32(i%128),command:i%7 != 0,option:false,control:false,shift:false)
            let accepted = session.finish(fresh, with:candidate)
            #expect(accepted == (!i.isMultiple(of:5) && candidate.isValid ? fresh.row : nil))
            let repeated = session.finish(fresh, with:candidate)
            #expect(repeated == nil)
        }
    }

    @Test func userStringsAreNeverReinterpreted() {
        var g = Samples(seed: 92)
        for lang in InterfaceLanguage.allCases {
            for _ in 0..<64 {
                let user = g.name() + " %{0} {1} 👋"
                let message = LocalizationCatalog.text(.init(.covering, user), language:lang)
                #expect(message.contains(user))
                #expect(LocalizationCatalog.format("{0}/{1}/{0}", arguments:[user,"b"]) == user+"/b/"+user)
                #expect(InterfaceLanguage.matching(["zz",lang.rawValue,"en"]) == lang)
            }
        }
    }

    @Test func firstLaunchIgnoresRetiredPreferences() throws {
        let suite = "MaskBar.Tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let oldKey = "overlay.settings.v1", marker = "backgroundMatchingIntroduced"
        let old = Data(#"{"enabled":false,"defaultAlias":"Old","theme":"dark","rules":[{"bundleIdentifier":"id","applicationName":"A","alias":""}]}"#.utf8)
        for language in InterfaceLanguage.allCases {
            let initial = LocalizationCatalog.text(.init(.defaultAliasValue), language: language)
            for value in [old, Data("invalid".utf8), Data()] {
                for flag in [nil, false, true] as [Bool?] {
                    defaults.removePersistentDomain(forName: suite)
                    defaults.set(value, forKey: oldKey)
                    if let flag { defaults.set(flag, forKey: marker) }
                    #expect(SettingsStore.consumeFirstLaunch(in: defaults))
                    var expected = OverlaySettings()
                    expected.defaultAlias = initial
                    let settings = SettingsStore.load(from: defaults, defaultAlias: initial)
                    #expect(settings == expected)
                    #expect(defaults.object(forKey: SettingsStore.recoveryKey) == nil)
                    #expect(defaults.data(forKey: oldKey) == value)
                    #expect(defaults.object(forKey: marker) as? Bool == flag)
                    #expect(!SettingsStore.consumeFirstLaunch(in: defaults))
                    #expect(SettingsStore.load(from: defaults, defaultAlias: "different") == expected)
                }
            }
        }
    }

    @Test func currentPreferencesKeepExplicitChoicesAcrossLaunches() throws {
        let suite = "MaskBar.Tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var g = Samples(seed: 93)
        for i in 0..<48 {
            defaults.removePersistentDomain(forName: suite)
            let alias = g.name()
            var row: [String: Any] = ["bundleIdentifier":"id", "applicationName":"A", "alias":alias]
            if i % 3 != 0 { row["isExcluded"] = i % 3 == 1 }
            let raw = try JSONSerialization.data(withJSONObject: ["theme":"system", "rules":[row]])
            defaults.set(raw, forKey: SettingsStore.key)
            defaults.set(Data(#"{"defaultAlias":"Old"}"#.utf8), forKey: "overlay.settings.v1")
            defaults.set(i.isMultiple(of: 2), forKey: "backgroundMatchingIntroduced")
            let s = SettingsStore.load(from: defaults, defaultAlias: alias)
            #expect(s.theme == .system)
            #expect(s.rules.first?.isExcluded == (i % 3 == 1))
            let next = SettingsStore.load(from: defaults, defaultAlias:"replacement")
            #expect(next == s && next.defaultAlias == alias)
        }
    }

    @Test func strokesOnTheBoundaryDoNotTurnIntoStripes() throws {
        var g = Samples(seed: 94)
        for i in 0..<24 {
            let w = 76 + g.pick(58), h = 32 + g.pick(17)
            let base = UInt8(i.isMultiple(of: 2) ? 25 + g.pick(35) : 180 + g.pick(55))
            var pixels = [UInt8](repeating: base, count: w*h*4)
            for y in 0..<h {
                for x in 0..<w {
                    let dx = (i & 2 == 0) ? x : w-1-x
                    let dy = (i & 4 == 0) ? y : h-1-y
                    if (dx < 5 && abs(dy-h/2) <= 2) || (dy < 6 && dx > 12 && dx < w-12 && dx%14 < 3) {
                        for c in 0..<3 { pixels[(y*w+x)*4+c] = base < 100 ? 255 : 0 }
                    }
                }
            }
            let result = try #require(BackgroundReconstruction.reconstruct(rgba: pixels, width:w, height:h, scale:2))
            #expect(result.lightText == (base < 100))
            #expect(result.rgba.enumerated().allSatisfy { k, b in
                k%4 == 3 ? b == 255 : abs(Int(b)-Int(base)) <= 1
            }, "case \(i)")
        }
    }

    @Test func cacheMatchesIndependentReconstruction() throws {
        var cache = BackgroundReconstruction.Cache()
        for step in 0..<24 {
            let w = step%3 == 1 ? 16 : 24, h = 384/w
            let scale = step.isMultiple(of:2) ? 1.0 : 2.0
            var pixels = [UInt8](repeating:step%4 < 2 ? 210 : 36, count:w*h*4)
            let ink = step%4 < 2 ? UInt8(0) : UInt8(255)
            let x = step%w
            for y in 3..<h-3 {
                for c in 0..<3 { pixels[(y*w+x)*4+c] = ink }
            }
            for delta in [0,0,1] {
                pixels[0] &+= UInt8(delta)
                let expected = try #require(BackgroundReconstruction.reconstruct(rgba:pixels,width:w,height:h,scale:scale))
                let result = cache.reconstruct(rgba:pixels,width:w,height:h,scale:scale)
                let actual = try #require(result)
                #expect(actual.rgba == expected.rgba && actual.lightText == expected.lightText)
                #expect(stride(from:3,to:actual.rgba.count,by:4).allSatisfy { actual.rgba[$0] == 255 })
            }
            let invalid = cache.reconstruct(rgba:pixels,width:w,height:h+1,scale:scale)
            #expect(invalid == nil)
        }
    }
}

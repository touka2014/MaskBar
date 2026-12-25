import AppKit
// Legacy AX headers expose immutable option keys as mutable C globals.
@preconcurrency import ApplicationServices
import Combine
import MaskBarCore

enum StatusTone: Equatable {
    case active
    case idle
    case warning
}

@MainActor
final class OverlayController: NSObject, ObservableObject {
    enum Relaunch: Equatable {
        case idle, starting(UUID), failed, handedOff

        var pending: Bool {
            if case .starting = self { return true }
            return self == .handedOff
        }
    }

    @Published private(set) var relaunch: Relaunch = .idle
    private var relaunchTimeout: Task<Void, Never>?
    @Published var settings: OverlaySettings {
        didSet {
            let normalized = settings.normalized(previous: oldValue)
            if settings != normalized {
                settings = normalized
            }
            handleSettingsChange(from: oldValue, to: settings)
        }
    }
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var screenCaptureGranted = false
    @Published private(set) var hotkeyRegistered = false
    @Published private(set) var settingsHotkeyRegistered = false
    @Published var statusItemObscured = false
    @Published private(set) var blendStatus = LocalizedText(.waitingSample)
    @Published private(set) var status = LocalizedText(.starting)
    @Published private(set) var statusTone: StatusTone = .idle
    @Published private(set) var lastApplicationName = ""
    @Published private(set) var lastBundleIdentifier = ""
    @Published private(set) var detectedRegion = LocalizedText(.notRead)
    @Published private(set) var samplingDiagnostics = LocalizedText(.noSamples)
    @Published private(set) var inspectionStatus = LocalizedText.literal("")

    // Keep the last actual presentation while the settings window is in front.
    // The capture is scoped to its target and is discarded on invalidation.
    private(set) var previewTarget: OverlayTarget?
    private(set) var previewBackground: MatchedBackground?
    private(set) var previewAllowsFallback = false
    private(set) var previewOriginalTitle: String?
    private var menuRefresh = PreviewMenuRefresh()
    var previewItems: [PreviewMenuItem]? { menuRefresh.items }
    private(set) var manualBounds: ManualBounds?
    private var menuRead: Task<Void, Never>?

    private func clearPreview(keeping bounds: ManualBounds? = nil) {
        guard previewTarget != nil || manualBounds != bounds else { return }
        objectWillChange.send()
        menuRead?.cancel()
        previewTarget = nil
        previewBackground = nil
        previewOriginalTitle = nil
        menuRefresh = PreviewMenuRefresh()
        manualBounds = bounds
        previewAllowsFallback = false
    }

    private let panel = OverlayPanel()
    private let sampler = BackgroundSampler()
    private var hotkeyManager: GlobalHotkeyManager?
    private var captureWork = OverlayWorkGate()
    private var nextSampleTime: ContinuousClock.Instant?
    private var recovery = SamplingRecovery()
    private var matchedBackground: MatchedBackground?
    private var successfulSamples = 0
    private var failedSamples = 0
    private var discardedSamples = 0
    private var lastSamplingError = LocalizedText(.noError)
    private var inspectionRequests = InspectionRequestState()
    private var inspectionBusy = false
    private let inspectionWindow = MenuBarInspectionWindow()
    private let worker = DispatchQueue(label: "io.github.touka2014.MaskBar.accessibility", qos: .userInitiated)
    private var placementWork = OverlayWorkGate()
    private var targetState = OverlayTargetState()
    private var generation: Int { targetState.generation }
    private var timer: Timer?
    private var saveTask: Task<Void, Never>?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var sessionActive = true
    private var displayAwake = true
    private var lastPID: pid_t = -1
    private let defaults: UserDefaults
    private let monitorSystem: Bool
    var onOpenSettingsRequested: (@MainActor () -> Void)?

    init(defaults: UserDefaults = .standard, monitorSystem: Bool = true) {
        self.defaults = defaults
        self.monitorSystem = monitorSystem
        settings = SettingsStore.load(from: defaults, defaultAlias: AppLocalization.shared.text(.defaultAliasValue))
        super.init()
        guard monitorSystem else { return }

        let manager = GlobalHotkeyManager(
            onToggle: { [weak self] in self?.settings.enabled.toggle() },
            onOpenSettings: { [weak self] in self?.onOpenSettingsRequested?() }
        )
        hotkeyManager = manager
        updateHotkeys()

        observe(NSWorkspace.didActivateApplicationNotification, center: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.invalidateGeometry()
            if NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier { self?.clearPreview() }
            self?.refresh()
        }
        observe(NSWorkspace.activeSpaceDidChangeNotification, center: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.clearPreview()
            self?.invalidateGeometry()
            self?.refresh()
        }
        observe(NSApplication.didChangeScreenParametersNotification, center: .default) { [weak self] in
            self?.sampler.invalidate()
            self?.clearPreview()
            self?.invalidateGeometry()
            self?.refresh()
        }
        observe(Notification.Name("AppleInterfaceThemeChangedNotification"), center: DistributedNotificationCenter.default()) { [weak self] in
            self?.clearPreview()
            self?.invalidateGeometry()
            self?.refresh()
        }
        observe(NSWorkspace.sessionDidResignActiveNotification, center: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.clearPreview()
            self?.sessionActive = false
            self?.invalidateGeometry()
        }
        observe(NSWorkspace.sessionDidBecomeActiveNotification, center: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.sessionActive = true
            self?.refresh()
        }
        observe(NSWorkspace.screensDidSleepNotification, center: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.clearPreview()
            self?.displayAwake = false
            self?.invalidateGeometry()
        }
        observe(NSWorkspace.screensDidWakeNotification, center: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.displayAwake = true
            self?.refresh()
        }
        let poll = Timer(timeInterval: 0.45, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        poll.tolerance = 0.1
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
        refresh()
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func requestScreenCapture() {
        // Explicit user action only. Never prompt from a timer or at launch.
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func relaunchApplication() {
        requestRelaunch(open: Self.openReplacement, quit: { NSApp.terminate(nil) })
    }

    typealias LaunchCompletion = @MainActor @Sendable (Bool) -> Void

    func requestRelaunch(open: (ContinuousClock.Instant, @escaping LaunchCompletion) -> Void,
                         quit: @escaping @MainActor () -> Void) {
        guard !relaunch.pending else { return }
        let id = UUID()
        flushPendingSave()
        relaunch = .starting(id)
        // Release Carbon registrations before the replacement tries to claim them.
        updateHotkeys()
        let complete: LaunchCompletion = { [weak self] ready in
            guard let self, self.relaunch == .starting(id) else { return }
            self.relaunchTimeout?.cancel()
            self.relaunchTimeout = nil
            if ready {
                self.relaunch = .handedOff
                quit()
            } else {
                self.relaunch = .failed
                self.updateHotkeys()
            }
        }
        // A missing system callback must not leave Settings and shortcuts disabled.
        let deadline = ContinuousClock.now + .seconds(8)
        relaunchTimeout = Task {
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            complete(false)
        }
        open(deadline, complete)
    }

    private static func openReplacement(until deadline: ContinuousClock.Instant, _ complete: @escaping LaunchCompletion) {
        let bundleURL = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--show-settings"]
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) { app, error in
            Task { @MainActor in
                guard error == nil, let app, app.processIdentifier > 0,
                      app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                      let identifier = Bundle.main.bundleIdentifier, app.bundleIdentifier == identifier,
                      app.bundleURL?.resolvingSymlinksInPath().path == bundleURL.resolvingSymlinksInPath().path
                else { complete(false); return }
                while !app.isFinishedLaunching && !app.isTerminated && ContinuousClock.now < deadline {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                complete(ContinuousClock.now < deadline && app.isFinishedLaunching && !app.isTerminated)
            }
        }
    }

    var canAddLastApplication: Bool {
        !lastBundleIdentifier.isEmpty && settings.ruleIndex(lastBundleIdentifier) == nil
    }

    func addLastApplication() {
        guard canAddLastApplication else { return }
        settings.rules.append(AliasRule(bundleIdentifier: lastBundleIdentifier, applicationName: lastApplicationName,
                                        alias: settings.defaultAlias, isExcluded: false))
    }

    func requestInspection() {
        guard screenCaptureGranted else { inspectionStatus = LocalizedText(.needScreen); return }
        guard settings.enabled, settings.theme == .matched else { return }
        inspectionRequests.start(at: .now)
        inspectionStatus = LocalizedText(.inspectionPending)
        // Trigger a prompt sample so the user does not wait for the steady-state interval.
        nextSampleTime = nil
    }

    private func cancelInspection() {
        guard inspectionRequests.request != nil else { return }
        inspectionRequests.cancel()
        inspectionStatus = LocalizedText(.inspectionCancelled)
    }

    func flushPendingSave() {
        saveTask?.cancel()
        saveTask = nil
        SettingsStore.save(settings, to: defaults)
    }

    func stop() {
        relaunchTimeout?.cancel()
        relaunchTimeout = nil
        // After handoff the new instance owns the settings. Never overwrite its edits.
        if relaunch != .handedOff {
            relaunch = .idle
            flushPendingSave()
        }
        clearPreview()
        cancelInspection()
        hotkeyManager?.stop()
        hotkeyManager = nil
        timer?.invalidate()
        timer = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        invalidateGeometry()
    }

    private func updateHotkeys() {
        let status = hotkeyManager?.update(
            enabled: settings.hotkeyEnabled && !relaunch.pending,
            toggleShortcut: settings.toggleHotkey,
            settingsShortcut: settings.settingsHotkey
        ) ?? GlobalHotkeyManager.Status(toggleRegistered: false, settingsRegistered: false)
        hotkeyRegistered = status.toggleRegistered
        settingsHotkeyRegistered = status.settingsRegistered
    }

    private func handleSettingsChange(from oldValue: OverlaySettings, to newValue: OverlaySettings) {
        if !newValue.enabled || newValue.theme != .matched { cancelInspection() }
        if monitorSystem && (oldValue.hotkeyEnabled != newValue.hotkeyEnabled
                             || oldValue.toggleHotkey != newValue.toggleHotkey
                             || oldValue.settingsHotkey != newValue.settingsHotkey) {
            updateHotkeys()
        }

        if monitorSystem {
            saveTask?.cancel()
            saveTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, let self else { return }
                SettingsStore.save(self.settings, to: self.defaults)
            }
        } else {
            flushPendingSave()
        }
        let moved = oldValue.positionMode != newValue.positionMode
            || oldValue.manualX != newValue.manualX || oldValue.manualTop != newValue.manualTop
            || oldValue.manualWidth != newValue.manualWidth || oldValue.manualHeight != newValue.manualHeight
        if moved { clearPreview(keeping: oldValue.positionMode == newValue.positionMode ? manualBounds : nil) }
        if oldValue.theme != newValue.theme || !newValue.enabled {
            previewBackground = nil
            previewAllowsFallback = false
        }
        if moved || oldValue.theme != newValue.theme || oldValue.enabled != newValue.enabled {
            invalidateGeometry()
        }
        // While editing, the panel is hidden. The activation observer will refresh
        // permissions and placement before the next application can be covered.
        guard monitorSystem else { return }
        if NSApp.isActive {
            setStatus(LocalizedText(settings.enabled ? .ownForeground : .paused), tone: .idle)
        } else {
            refresh()
        }
    }

    private func observe(_ name: Notification.Name, center: NotificationCenter, action: @escaping @MainActor @Sendable () -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { action() }
        }
        observers.append((center, token))
    }

    private func invalidateGeometry() {
        targetState.invalidate()
        resetBackground()
    }

    private func resetBackground() {
        panel.dismiss()
        sampler.clearFrame()
        matchedBackground = nil
        nextSampleTime = nil
        recovery = SamplingRecovery()
        setBlendStatus(LocalizedText(screenCaptureGranted ? .waitingSample : .screenFallback))
    }

    private func show(name: CGRect?, screen: NSScreen, pid: pid_t, alias: String, placement: LocalizedText, originalTitle: String? = nil) {
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let height = MenuBarVisibility.visibleHeight(on: displayID) else { hide(LocalizedText(.menuHidden), tone: .idle); return }
        let rect: CGRect
        if settings.positionMode == .manual {
            let bounds = ManualBounds(barHeight: height, name: name)
            guard let mask = bounds.mask(settings: settings, screen: screen.frame) else {
                clearPreview(keeping: bounds)
                if targetState.target != nil { invalidateGeometry() }
                setStatus(LocalizedText(.manualOutside), tone: .warning)
                return
            }
            if manualBounds != bounds {
                objectWillChange.send()
                manualBounds = bounds
            }
            rect = mask
        } else if let name {
            rect = name
        } else { return }
        if targetState.activate(OverlayTarget(processID: pid, displayID: displayID, rect: rect,
                                              scale: screen.backingScaleFactor)) {
            resetBackground()
        }
        if previewTarget != targetState.target || previewOriginalTitle != originalTitle {
            objectWillChange.send()
            previewTarget = targetState.target
            previewOriginalTitle = originalTitle
        }
        present(rect: rect, alias: alias)
        let missingScreenForBlend = settings.theme == .matched && !screenCaptureGranted
        let tone: StatusTone = missingScreenForBlend ? .warning : (panel.isVisible ? .active : .idle)
        setStatus(panel.isVisible ? placement : LocalizedText(.waitingSample), tone: tone)
        updateBackground(rect: rect, screen: screen, pid: pid)
    }

    private func present(rect: CGRect, alias: String) {
        let fallback = recovery.allowsSolidFallback(at: .now)
        if fallback && matchedBackground == nil && screenCaptureGranted { setBlendStatus(LocalizedText(.retrySolid)) }
        if previewBackground?.image !== matchedBackground?.image || previewAllowsFallback != fallback {
            objectWillChange.send()
            previewBackground = matchedBackground
            previewAllowsFallback = fallback
        }
        panel.present(rect: rect, alias: alias, settings: settings, background: matchedBackground,
                      allowSolidFallback: !screenCaptureGranted || fallback)
    }

    private func hide(_ message: LocalizedText, tone: StatusTone) {
        if message != LocalizedText(.ownForeground) { clearPreview() }
        if targetState.target != nil || panel.isVisible { invalidateGeometry() }
        setStatus(message, tone: tone)
    }

    private func refresh() {
        if inspectionRequests.expire(at: .now) {
            inspectionStatus = LocalizedText(.inspectionTimedOut)
        }
        if recovery.expireRetainedBackground(at: .now) {
            matchedBackground = nil
        }
        let trusted = AXIsProcessTrusted()
        if accessibilityGranted != trusted {
            accessibilityGranted = trusted
            clearPreview()
            invalidateGeometry()
        }
        let captureAllowed = CGPreflightScreenCaptureAccess()
        if screenCaptureGranted != captureAllowed {
            clearPreview()
            screenCaptureGranted = captureAllowed
            sampler.invalidate()
            invalidateGeometry()
            if !captureAllowed { cancelInspection() }
        }
        if settings.theme == .matched, !captureAllowed {
            setBlendStatus(LocalizedText(.screenFallback))
        }
        guard sessionActive, displayAwake else { hide(LocalizedText(.inactiveSession), tone: .idle); return }
        guard let app = NSWorkspace.shared.frontmostApplication else { hide(LocalizedText(.waitingApp), tone: .idle); return }
        let pid = app.processIdentifier
        if pid != ProcessInfo.processInfo.processIdentifier {
            let name = app.localizedName ?? ""
            let identifier = app.bundleIdentifier ?? ""
            if let previewTarget, previewTarget.processID != pid { clearPreview() }
            if lastApplicationName != name { lastApplicationName = name }
            if lastBundleIdentifier != identifier { lastBundleIdentifier = identifier }
        }
        guard settings.enabled else { hide(LocalizedText(.paused), tone: .idle); return }
        guard pid != ProcessInfo.processInfo.processIdentifier else { hide(LocalizedText(.ownForeground), tone: .idle); return }
        if lastPID != pid {
            lastPID = pid
            invalidateGeometry()
        }
        guard case .masked(let alias) = settings.mask(for: app.bundleIdentifier) else {
            hide(LocalizedText(.appExcluded), tone: .idle)
            return
        }
        guard NSMenu.menuBarVisible() else { hide(LocalizedText(.menuHidden), tone: .idle); return }

        let manual = settings.positionMode == .manual
        if manual && !trusted {
            guard let primary = NSScreen.screens.first else { hide(LocalizedText(.noDisplay), tone: .warning); return }
            show(name: nil, screen: primary, pid: pid, alias: alias, placement: LocalizedText(.manualMenuWarning))
            return
        }
        guard trusted else { hide(LocalizedText(.needAccessibility), tone: .warning); return }
        let requestGeneration = generation
        guard placementWork.begin(requestGeneration) else {
            if let target = targetState.target, panel.isVisible, !MenuBarVisibility.isVisible(on: target.displayID) {
                hide(LocalizedText(.menuHidden), tone: .idle)
            }
            return
        }
        worker.async { [weak self] in
            let region = AccessibilityReader.readMenuRegion(pid: pid, readTitle: !manual)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.placementWork.finish(current: self.generation) { self.refresh(); return }
                guard requestGeneration == self.generation,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                      self.settings.enabled, self.sessionActive, self.displayAwake,
                      AXIsProcessTrusted(), NSMenu.menuBarVisible() else { return }
                guard let region, let primary = NSScreen.screens.first else {
                    self.hide(LocalizedText(.cannotReadRegion), tone: .warning)
                    return
                }
                let rect = OverlayGeometry.cocoaRect(fromAX: region.rect, primaryTop: primary.frame.maxY)
                guard let screen = NSScreen.screens.first(where: { OverlayGeometry.isNameRegion(rect, on: $0.frame) }),
                      case .masked(let currentAlias) = self.settings.mask(for: app.bundleIdentifier) else {
                    self.hide(LocalizedText(.outsideMenu), tone: .warning)
                    return
                }
                if manual {
                    guard screen == primary else { self.hide(LocalizedText(.outsideMenu), tone: .warning); return }
                    self.show(name: rect, screen: primary, pid: pid, alias: currentAlias,
                              placement: LocalizedText(.manualStatus, app.localizedName ?? "–"))
                    return
                }
                let summary = "\(region.originalTitle) · x=\(Int(rect.minX)) · \(Int(rect.width)) × \(Int(rect.height)) pt"
                if self.detectedRegion != .literal(summary) { self.detectedRegion = .literal(summary) }
                self.show(name: rect, screen: screen, pid: pid, alias: currentAlias, placement: LocalizedText(.covering, app.localizedName ?? "–"), originalTitle: region.originalTitle)
                if let target = self.previewTarget {
                    self.loadPreviewItems(target: target, region: region)
                }
            }
        }
    }

    private func loadPreviewItems(target: OverlayTarget, region: MenuRegion) {
        guard let ticket = menuRefresh.begin(target: target, title: region.originalTitle, at: .now) else { return }
        menuRead?.cancel()
        menuRead = Task { [weak self] in
            let items = await Task.detached(priority: .utility) { [pid = target.processID] in
                AccessibilityReader.previewItems(pid: pid, name: region)
            }.value
            guard !Task.isCancelled, let self, self.previewTarget == target, self.previewOriginalTitle == region.originalTitle,
                  self.settings.positionMode == .automatic, self.accessibilityGranted else { return }
            if self.menuRefresh.finish(ticket, items: items, at: .now) { self.objectWillChange.send() }
        }
    }

    private func setStatus(_ text: LocalizedText, tone: StatusTone) {
        if status != text { status = text }
        if statusTone != tone { statusTone = tone }
    }

    private func setBlendStatus(_ text: LocalizedText) {
        if blendStatus != text { blendStatus = text }
    }

    private func updateBackground(rect: CGRect, screen: NSScreen, pid: pid_t) {
        guard settings.theme == .matched, screenCaptureGranted,
              nextSampleTime.map({ .now >= $0 }) ?? true, captureWork.begin(generation) else { return }
        let sampleGeneration = generation
        Task { [weak self] in
            guard let self else { return }
            // Inspection takes ownership of the same sampler until it completes.
            defer { if !self.inspectionBusy { self.finishCapture() } }
            do {
                let prepared = try await self.sampler.sample(rect: rect, screen: screen) {
                    self.sampleIsCurrent(generation: sampleGeneration, rect: rect, pid: pid)
                }
                // Permission probing may block. Resolve foreground and current
                // rules afterwards, immediately before committing either result.
                guard let alias = self.completionAlias(generation: sampleGeneration, rect: rect, pid: pid) else {
                    self.discardedSamples += 1
                    self.updateDiagnostics()
                    return
                }
                let background = self.sampler.accept(prepared)
                let changed = self.matchedBackground.map { background.differs(from: $0) } ?? true
                self.matchedBackground = background
                let nextDelay = self.recovery.succeeded(at: .now, changed: changed)
                self.nextSampleTime = .now + .seconds(nextDelay)
                self.present(rect: rect, alias: alias)
                self.successfulSamples += 1
                self.updateDiagnostics()
                self.setBlendStatus(LocalizedText(.blending))
                self.inspectIfRequested(rect: rect, screen: screen, pid: pid, generation: sampleGeneration)
            } catch {
                // Apply the same freshness guards to errors as to successful
                // samples; an old failure must not clear the new app's texture.
                guard !(error is CancellationError),
                      let alias = self.completionAlias(generation: sampleGeneration, rect: rect, pid: pid) else {
                    self.discardedSamples += 1
                    self.updateDiagnostics()
                    return
                }
                self.failedSamples += 1
                self.lastSamplingError = Self.describe(error)
                let decision = self.recovery.failed(at: .now, permissionGranted: self.screenCaptureGranted)
                if !decision.keepBackground { self.matchedBackground = nil }
                self.sampler.invalidate()
                self.nextSampleTime = .now + .seconds(decision.retryDelay)
                self.updateDiagnostics()
                self.setBlendStatus(decision.keepBackground
                    ? LocalizedText(.retryKeeping)
                    : LocalizedText(.waitingSample))
                self.present(rect: rect, alias: alias)
            }
        }
    }

    private func finishCapture() {
        if captureWork.finish(current: generation) { refresh() }
    }

    // The first sample is taken while the panel is hidden. Its logical target,
    // including the generation, remains authoritative across A → B → A switches.
    private func sampleIsCurrent(generation: Int, rect: CGRect, pid: pid_t) -> Bool {
        currentSampleAlias(generation: generation, rect: rect, pid: pid) != nil
    }

    private func completionAlias(generation: Int, rect: CGRect, pid: pid_t) -> String? {
        guard generation == self.generation else { return nil }
        guard CGPreflightScreenCaptureAccess() else {
            // Reconcile a revocation immediately, including clearing any retained
            // texture and taking the existing no-permission fallback path.
            refresh()
            return nil
        }
        return currentSampleAlias(generation: generation, rect: rect, pid: pid)
    }

    private func currentSampleAlias(generation: Int, rect: CGRect, pid: pid_t) -> String? {
        guard let target = targetState.target, targetState.generation == generation,
              MenuBarVisibility.isVisible(on: target.displayID),
              let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return targetState.currentAlias(generation, pid: pid, rect: rect, foreground: app.processIdentifier,
                                        bundleIdentifier: app.bundleIdentifier, settings: settings,
                                        sessionActive: sessionActive, displayAwake: displayAwake)
    }

    private func updateDiagnostics() {
        samplingDiagnostics = .localized(.diagnosticCounts, [
            .literal(String(successfulSamples)), .literal(String(failedSamples)),
            .literal(String(discardedSamples)), lastSamplingError
        ])
    }

    private static func describe(_ error: Error) -> LocalizedText {
        if let error = error as? BackgroundSamplingError {
            switch error {
            case .permission: return LocalizedText(.errorPermission)
            case .inspectionOutsideMenu: return LocalizedText(.inspectionOutsideMenu)
            case .invalidRegion: return LocalizedText(.errorRegion)
            case .unavailableDisplay: return LocalizedText(.errorDisplay)
            case .unavailableApplication: return LocalizedText(.errorApplication)
            case .invalidImage: return LocalizedText(.errorImage)
            }
        }
        let error = error as NSError
        return LocalizedText(.errorSystem, error.domain, String(error.code))
    }

    private func inspectIfRequested(rect: CGRect, screen: NSScreen, pid: pid_t, generation: Int) {
        guard let request = inspectionRequests.request,
              inspectionRequests.isCurrent(request, at: .now), !inspectionBusy else { return }
        inspectionBusy = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.inspectionBusy = false; self.finishCapture() }
            do {
                // Let WindowServer present the latest texture before checking it.
                try await Task.sleep(nanoseconds: 180_000_000)
                guard self.inspectionIsCurrent(request, generation: generation, rect: rect, pid: pid) else { return }
                let images = try await self.sampler.inspect(rect: rect, screen: screen) {
                    self.inspectionIsCurrent(request, generation: generation, rect: rect, pid: pid)
                }
                guard self.inspectionIsCurrent(request, generation: generation, rect: rect, pid: pid) else { return }
                self.inspectionRequests.cancel()
                self.inspectionStatus = LocalizedText(.inspectionDone)
                self.inspectionWindow.show(original: images.original, actual: images.actual,
                    nameRect: images.nameInStrip,
                    scale: screen.backingScaleFactor, application: self.lastApplicationName,
                    diagnostics: self.samplingDiagnostics)
            } catch {
                guard self.inspectionIsCurrent(request, generation: generation, rect: rect, pid: pid),
                      !(error is CancellationError) else { return }
                self.inspectionRequests.cancel()
                self.inspectionStatus = .localized(.inspectionFailed, [Self.describe(error)])
            }
        }
    }

    private func inspectionIsCurrent(_ request: InspectionRequestState.Request, generation: Int, rect: CGRect, pid: pid_t) -> Bool {
        inspectionRequests.isCurrent(request, at: .now) && panel.isVisible && panel.frame == rect
            && CGPreflightScreenCaptureAccess() && sampleIsCurrent(generation: generation, rect: rect, pid: pid)
    }
}

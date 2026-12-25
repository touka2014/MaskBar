import AppKit
import Combine
import SwiftUI
import MaskBarCore

@main
struct MaskBarApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--check-overlay") {
            OverlaySmokeChecks.run()
            return
        }
        if CommandLine.arguments.contains("--check-localization") {
            LocalizationSmokeChecks.run()
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var model: OverlayController!
    private var loginItem: LoginItemManager!
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var toggleItem: NSMenuItem?
    private var settingsItem: NSMenuItem?
    private var addItem: NSMenuItem?
    private var hideIconItem: NSMenuItem?
    private var quitItem: NSMenuItem?
    private var mainSettingsItem: NSMenuItem?
    private var mainQuitItem: NSMenuItem?
    private var languageSubscription: AnyCancellable?
    private var appearanceSubscription: AnyCancellable?
    private var iconVisibilitySubscription: AnyCancellable?
    private var dockVisibilitySubscription: AnyCancellable?
    private var screenObserver: NSObjectProtocol?
    private var statusCheckTask: Task<Void, Never>?
    private let localization = AppLocalization.shared
    private let appearance = AppAppearance.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = OverlayController()
        model.onOpenSettingsRequested = { [weak self] in self?.showSettings() }
        loginItem = LoginItemManager()

        installMainMenu()
        syncDockIconVisibility(hidden: model.settings.hideDockIcon, activateIfShown: false)
        syncStatusItemVisibility(hidden: model.settings.hideMenuBarIcon)

        languageSubscription = NotificationCenter.default.publisher(for: AppLocalization.didChange)
            .sink { [weak self] _ in self?.updateLanguage() }
        appearanceSubscription = appearance.$preference
            .sink { [weak self] preference in
                guard let self else { return }
                self.appearance.apply(preference, to: self.settingsWindow)
            }
        iconVisibilitySubscription = model.$settings
            .map(\.hideMenuBarIcon)
            .removeDuplicates()
            .sink { [weak self] hidden in
                self?.syncStatusItemVisibility(hidden: hidden)
                self?.scheduleStatusItemVisibilityCheck(openSettingsIfObscured: false)
            }
        dockVisibilitySubscription = model.$settings
            .map(\.hideDockIcon)
            .removeDuplicates()
            .sink { [weak self] hidden in
                self?.syncDockIconVisibility(hidden: hidden, activateIfShown: true)
            }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleStatusItemVisibilityCheck(openSettingsIfObscured: false)
            }
        }

        let forceShow = CommandLine.arguments.contains("--show-settings")
        let firstLaunch = SettingsStore.consumeFirstLaunch(in: .standard)
        if forceShow || firstLaunch {
            showSettings()
            scheduleStatusItemVisibilityCheck(openSettingsIfObscured: false)
        } else {
            // If the user expects a menu bar icon while the Dock icon is hidden,
            // detect whether macOS pushed the status item behind a display notch
            // and open Settings automatically so the app is never unreachable.
            scheduleStatusItemVisibilityCheck(openSettingsIfObscured: true)
        }
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let settings = appMenu.addItem(withTitle: localization.text(.menuSettings), action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        let quit = appMenu.addItem(withTitle: localization.text(.menuQuit, AppBranding.name), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
        mainSettingsItem = settings
        mainQuitItem = quit
    }

    private func syncDockIconVisibility(hidden: Bool, activateIfShown: Bool) {
        let targetPolicy: NSApplication.ActivationPolicy = hidden ? .accessory : .regular
        if NSApp.activationPolicy() != targetPolicy {
            NSApp.setActivationPolicy(targetPolicy)
        }
        if !hidden {
            NSApp.applicationIconImage = AppBranding.appIcon
            if activateIfShown {
                NSApp.activate(ignoringOtherApps: true)
                settingsWindow?.makeKeyAndOrderFront(nil)
            }
        }
    }

    private func syncStatusItemVisibility(hidden: Bool) {
        if hidden {
            if let existing = statusItem {
                NSStatusBar.system.removeStatusItem(existing)
                statusItem = nil
                toggleItem = nil
                settingsItem = nil
                addItem = nil
                hideIconItem = nil
                quitItem = nil
            }
            model.statusItemObscured = false
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "io.github.touka2014.MaskBar.statusItem"
        item.button?.image = AppBranding.menuBarIcon
        item.button?.setAccessibilityLabel(AppBranding.name)
        let menu = NSMenu()
        menu.delegate = self
        let toggle = menu.addItem(withTitle: "", action: #selector(toggleOverlay), keyEquivalent: "")
        let settings = menu.addItem(withTitle: "", action: #selector(showSettings), keyEquivalent: ",")
        let add = menu.addItem(withTitle: "", action: #selector(addCurrentApp), keyEquivalent: "")
        menu.addItem(.separator())
        let hideIcon = menu.addItem(withTitle: "", action: #selector(hideStatusIcon), keyEquivalent: "")
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "", action: #selector(quit), keyEquivalent: "q")
        for entry in menu.items { entry.target = self }
        menu.autoenablesItems = false
        item.menu = menu

        statusItem = item
        toggleItem = toggle
        settingsItem = settings
        addItem = add
        hideIconItem = hideIcon
        quitItem = quit
        updateLanguage()
    }

    private func scheduleStatusItemVisibilityCheck(openSettingsIfObscured: Bool) {
        statusCheckTask?.cancel()
        guard !model.settings.hideMenuBarIcon else {
            model.statusItemObscured = false
            return
        }
        statusCheckTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled, let self else { return }
            self.evaluateStatusItemVisibility(openSettingsIfObscured: openSettingsIfObscured)
        }
    }

    private func evaluateStatusItemVisibility(openSettingsIfObscured: Bool) {
        guard !model.settings.hideMenuBarIcon, let statusItem else {
            model.statusItemObscured = false
            return
        }
        let obscured = Self.isStatusItemObscured(statusItem)
        model.statusItemObscured = obscured
        if obscured && openSettingsIfObscured && model.settings.hideDockIcon {
            showSettings()
        }
    }

    private static func isStatusItemObscured(_ statusItem: NSStatusItem) -> Bool {
        guard let window = statusItem.button?.window else { return true }
        if !window.isVisible || !window.occlusionState.contains(.visible) { return true }
        let frame = window.frame
        if frame.width <= 0 || frame.height <= 0 { return true }
        if let screen = window.screen ?? NSScreen.main {
            let rightSafeArea = screen.auxiliaryTopRightArea
            if let rightSafeArea, rightSafeArea.width > 0, frame.minX < rightSafeArea.minX - 1 {
                return true
            }
        }
        return false
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateLanguage()
    }

    private func updateLanguage() {
        toggleItem?.title = localization.text(model.settings.enabled ? .menuPause : .menuResume)
        settingsItem?.title = localization.text(.menuSettings)
        addItem?.title = localization.text(.menuAddLast)
        toggleItem?.isEnabled = !model.relaunch.pending
        hideIconItem?.isEnabled = !model.relaunch.pending
        addItem?.isEnabled = model.canAddLastApplication && !model.relaunch.pending
        hideIconItem?.title = localization.text(.menuHideIcon)
        quitItem?.title = localization.text(.menuQuit, AppBranding.name)
        mainSettingsItem?.title = localization.text(.menuSettings)
        mainQuitItem?.title = localization.text(.menuQuit, AppBranding.name)
        statusItem?.button?.setAccessibilityLabel(AppBranding.name)
        statusItem?.button?.toolTip = localization.text(.menuTooltip, AppBranding.name)
        settingsWindow?.title = AppBranding.name
    }

    @objc private func toggleOverlay() { model.settings.enabled.toggle() }
    @objc private func hideStatusIcon() { model.settings.hideMenuBarIcon = true }
    @objc private func addCurrentApp() {
        model.addLastApplication()
        showSettings()
    }

    @objc private func showSettings() {
        loginItem.refresh()
        evaluateStatusItemVisibility(openSettingsIfObscured: false)
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 800, height: 580),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = AppBranding.name
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            let toolbar = NSToolbar(identifier: "MaskBarSettingsToolbar")
            toolbar.displayMode = .iconOnly
            toolbar.showsBaselineSeparator = false
            window.toolbar = toolbar
            window.toolbarStyle = .unified
            window.isMovableByWindowBackground = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model, loginItem: loginItem))
            window.contentMinSize = NSSize(width: 760, height: 520)
            window.fitContentSize(NSSize(width: 800, height: 580))
            appearance.apply(to: window)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.makeFirstResponder(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        statusCheckTask?.cancel()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        model.stop()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }
}
